-- Step 4 (part 2): product variants (size, flavour...). Additive. A line without variant_id behaves exactly as before.
begin;
create table public.product_variants (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  menu_item_id uuid not null references public.menu_items(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 60),
  price numeric(10,2) not null check (price >= 0),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (menu_item_id, name)
);
create index product_variants_item on public.product_variants (menu_item_id);
alter table public.product_variants enable row level security;
create policy product_variants_read on public.product_variants for select using (is_member(tenant_id));
create policy product_variants_ins on public.product_variants for insert with check (is_tenant_admin(tenant_id));
create policy product_variants_upd on public.product_variants for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy product_variants_del on public.product_variants for delete using (is_tenant_admin(tenant_id));
revoke all on public.product_variants from anon, public, authenticated;
grant select, delete on public.product_variants to authenticated;
grant insert (tenant_id, menu_item_id, name, price), update (name, price, active) on public.product_variants to authenticated;
create trigger audit_product_variants after insert or update or delete on public.product_variants for each row execute function audit_trigger();

create or replace function public.product_variant_guard() returns trigger language plpgsql as $$
begin
  if not exists (select 1 from menu_items where id = new.menu_item_id and tenant_id = new.tenant_id) then
    raise exception 'item not in this tenant';
  end if;
  return new;
end $$;
create trigger product_variants_guard before insert on public.product_variants for each row execute function product_variant_guard();

alter table public.order_items add column variant_id uuid references public.product_variants(id) on delete set null;
create index order_items_variant on public.order_items (variant_id) where variant_id is not null;

create or replace function public.create_order(p_tenant uuid, p_table text, p_note text, p_lines jsonb, p_key uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare oid uuid; num integer; tot numeric(12,2) := 0; ln jsonb; mi menu_items; pv product_variants; q integer; cnt integer; ex orders; vid uuid; up numeric(10,2); nm text;
begin
  perform require_order_access(p_tenant);
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' then raise exception 'invalid lines'; end if;
  cnt := jsonb_array_length(p_lines);
  if cnt < 1 or cnt > 50 then raise exception 'an order needs 1 to 50 lines'; end if;
  perform 1 from tenants where id = p_tenant for update;
  if p_key is not null then
    select * into ex from orders where tenant_id = p_tenant and client_key = p_key;
    if ex.id is not null then
      return jsonb_build_object('id', ex.id, 'number', ex.number, 'total', ex.total);
    end if;
  end if;
  select coalesce(max(number), 0) + 1 into num from orders where tenant_id = p_tenant;
  insert into orders(tenant_id, number, table_label, note, total, client_key)
    values (p_tenant, num, nullif(trim(p_table), ''), nullif(trim(p_note), ''), 0, p_key) returning id into oid;
  for ln in select * from jsonb_array_elements(p_lines) loop
    begin q := (ln->>'qty')::integer; exception when others then raise exception 'invalid quantity'; end;
    if q is null or q < 1 or q > 99 then raise exception 'invalid quantity'; end if;
    select * into mi from menu_items
      where id = nullif(ln->>'menu_item_id', '')::uuid and tenant_id = p_tenant and active;
    if mi.id is null then raise exception 'unknown or inactive menu item'; end if;
    vid := null; up := mi.price; nm := mi.name;
    if nullif(ln->>'variant_id', '') is not null then
      select * into pv from product_variants
        where id = (ln->>'variant_id')::uuid and menu_item_id = mi.id and tenant_id = p_tenant and active;
      if pv.id is null then raise exception 'unknown or inactive variant'; end if;
      vid := pv.id; up := pv.price; nm := mi.name || ' - ' || pv.name;
    end if;
    insert into order_items(order_id, tenant_id, menu_item_id, name, unit_price, qty, variant_id)
      values (oid, p_tenant, mi.id, nm, up, q, vid);
    tot := tot + up * q;
  end loop;
  update orders set total = tot where id = oid;
  return jsonb_build_object('id', oid, 'number', num, 'total', tot);
end $$;
commit;
