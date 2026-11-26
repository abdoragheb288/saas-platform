-- Step 7 (food pack, part 1): modifiers (add-ons / options with a price on the order line). Additive. Rollback: 0023_modifiers_rollback.sql
-- A line without modifier_ids behaves exactly as before. The chosen modifiers are snapshotted on the line and folded into unit_price.
begin;
insert into public.business_presets(business_type, code)
select t.bt, 'modifiers' from (values ('restaurant'),('cafe')) t(bt) on conflict do nothing;
create table public.modifiers (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 40),
  price numeric(10,2) not null default 0 check (price >= 0 and price <= 100000),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (tenant_id, name)
);
alter table public.modifiers enable row level security;
create policy modifiers_read on public.modifiers for select using (is_member(tenant_id));
create policy modifiers_ins on public.modifiers for insert with check (is_tenant_admin(tenant_id));
create policy modifiers_upd on public.modifiers for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy modifiers_del on public.modifiers for delete using (is_tenant_admin(tenant_id));
revoke all on public.modifiers from anon, public, authenticated;
grant select, delete on public.modifiers to authenticated;
grant insert (tenant_id, name, price), update (name, price, active) on public.modifiers to authenticated;
create trigger audit_modifiers after insert or update or delete on public.modifiers for each row execute function audit_trigger();
alter table public.order_items add column modifiers jsonb not null default '[]'::jsonb;

create or replace function public.create_order(p_tenant uuid, p_table text, p_note text, p_lines jsonb, p_key uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare oid uuid; num integer; tot numeric(12,2) := 0; ln jsonb; mi menu_items; pv product_variants; q integer; mods jsonb; msum numeric(10,2); mrow modifiers; mid text; mc integer; cnt integer; ex orders; vid uuid; up numeric(10,2); nm text;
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
    mods := '[]'::jsonb; msum := 0;
    if ln ? 'modifier_ids' and jsonb_typeof(ln->'modifier_ids') = 'array' and jsonb_array_length(ln->'modifier_ids') > 0 then
      if not feature_on(p_tenant, 'modifiers') then raise exception 'feature is off'; end if;
      mc := jsonb_array_length(ln->'modifier_ids');
      if mc > 8 then raise exception 'too many modifiers'; end if;
      for mid in select jsonb_array_elements_text(ln->'modifier_ids') loop
        select * into mrow from modifiers where id = mid::uuid and tenant_id = p_tenant and active;
        if mrow.id is null then raise exception 'unknown or inactive modifier'; end if;
        if mods @> jsonb_build_array(jsonb_build_object('id', mrow.id, 'name', mrow.name, 'price', mrow.price)) then raise exception 'duplicate modifier'; end if;
        mods := mods || jsonb_build_array(jsonb_build_object('id', mrow.id, 'name', mrow.name, 'price', mrow.price));
        msum := msum + mrow.price; nm := nm || ' + ' || mrow.name;
      end loop;
      up := up + msum;
    end if;
    insert into order_items(order_id, tenant_id, menu_item_id, name, unit_price, qty, variant_id, modifiers)
      values (oid, p_tenant, mi.id, nm, up, q, vid, mods);
    tot := tot + up * q;
  end loop;
  update orders set total = tot where id = oid;
  return jsonb_build_object('id', oid, 'number', num, 'total', tot);
end $$;

create or replace function public.apply_price_list(p_order uuid, p_list uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; l price_lists; tot numeric(12,2);
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if o.status = 'cancelled' then raise exception 'order is cancelled'; end if;
  if o.paid_at is not null then raise exception 'order already paid'; end if;
  if o.discount_amount > 0 then raise exception 'remove the discount first'; end if;
  if p_list is not null then
    select * into l from price_lists where id = p_list and tenant_id = o.tenant_id and active;
    if l.id is null then raise exception 'price list not available'; end if;
  end if;
  update order_items oi set unit_price = round(coalesce(
      (select pli.price from price_list_items pli where pli.price_list_id = p_list and pli.menu_item_id = oi.menu_item_id
         and pli.variant_id is not distinct from oi.variant_id),
      (select pv.price from product_variants pv where pv.id = oi.variant_id),
      (select mi.price from menu_items mi where mi.id = oi.menu_item_id),
      oi.unit_price - (select coalesce(sum((x->>'price')::numeric), 0) from jsonb_array_elements(oi.modifiers) x))
      + (select coalesce(sum((x->>'price')::numeric), 0) from jsonb_array_elements(oi.modifiers) x), 2)
    where oi.order_id = p_order;
  select coalesce(sum(unit_price * qty), 0) into tot from order_items where order_id = p_order;
  update orders set total = tot, price_list_id = p_list where id = p_order;
  return jsonb_build_object('total', tot, 'payable', order_payable(p_order));
end $$;

grant execute on function public.apply_price_list(uuid, uuid) to authenticated;
revoke execute on function public.apply_price_list(uuid, uuid) from anon, public;
commit;
