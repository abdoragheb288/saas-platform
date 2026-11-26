-- Step 7, supermarket pack (part 1). Additive. Rollback: 0032_supermarket_pack_rollback.sql
-- Cost history: every change of a material's average cost is kept (trigger), so a rise in a supplier's price shows.
-- Supplier deals: an agreed unit price per supplier and material for a date range.
-- Held carts: park a cart and recall it later (recalling removes it, so it cannot be recalled twice).
begin;
insert into public.capabilities(code, family, label_ar, label_en) values
  ('cost_history','retail','تاريخ تغيّر التكلفة','Cost change history'),
  ('supplier_deals','retail','اتفاقات الموردين','Supplier deals'),
  ('hold_cart','retail','تعليق السلة واسترجاعها','Hold and recall cart')
  on conflict (code) do nothing;
insert into public.business_presets(business_type, code) values
  ('supermarket','cost_history'),('supermarket','supplier_deals'),('supermarket','hold_cart'),('perfume','cost_history'),('clothing','hold_cart'),('perfume','hold_cart')
  on conflict do nothing;

create table public.material_cost_history (
  id bigint generated always as identity primary key,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete cascade,
  old_cost numeric(14,6),
  new_cost numeric(14,6) not null,
  changed_at timestamptz not null default now()
);
create index material_cost_history_m on public.material_cost_history (raw_material_id, id desc);
alter table public.material_cost_history enable row level security;
create policy mch_read on public.material_cost_history for select using (is_tenant_admin(tenant_id));
revoke all on public.material_cost_history from anon, public, authenticated;
grant select on public.material_cost_history to authenticated;

create or replace function public.material_cost_history_fn() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into material_cost_history(tenant_id, raw_material_id, old_cost, new_cost) values (new.tenant_id, new.raw_material_id, null, new.avg_cost);
  elsif new.avg_cost is distinct from old.avg_cost then
    insert into material_cost_history(tenant_id, raw_material_id, old_cost, new_cost) values (new.tenant_id, new.raw_material_id, old.avg_cost, new.avg_cost);
  end if;
  return new;
end $$;
create trigger material_cost_history_trg after insert or update on public.material_costs for each row execute function public.material_cost_history_fn();
-- start the history from the current costs so the first change has a "before"
insert into public.material_cost_history(tenant_id, raw_material_id, old_cost, new_cost)
  select tenant_id, raw_material_id, null, avg_cost from public.material_costs;

create table public.supplier_deals (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null references public.suppliers(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete cascade,
  unit_price numeric(14,4) not null check (unit_price > 0 and unit_price <= 1000000),
  valid_from date,
  valid_to date,
  note text check (note is null or length(note) <= 150),
  created_at timestamptz not null default now(),
  check (valid_from is null or valid_to is null or valid_to >= valid_from)
);
create index supplier_deals_m on public.supplier_deals (raw_material_id);
alter table public.supplier_deals enable row level security;
create policy supplier_deals_read on public.supplier_deals for select using (is_tenant_admin(tenant_id));
revoke all on public.supplier_deals from anon, public, authenticated;
grant select on public.supplier_deals to authenticated;
create trigger audit_supplier_deals after insert or update or delete on public.supplier_deals for each row execute function audit_trigger();

create or replace function public.upsert_supplier_deal(p_id uuid, p_supplier uuid, p_material uuid, p_price numeric, p_from date, p_to date, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare s suppliers; m raw_materials; did uuid;
begin
  select * into s from suppliers where id = p_supplier;
  select * into m from raw_materials where id = p_material;
  if s.id is null or m.id is null or s.tenant_id <> m.tenant_id then raise exception 'not allowed'; end if;
  perform require_feature_admin(s.tenant_id, 'supplier_deals');
  if p_price is null or p_price <= 0 or p_price > 1000000 or (p_from is not null and p_to is not null and p_to < p_from) then raise exception 'invalid deal'; end if;
  if p_id is null then
    insert into supplier_deals(tenant_id, supplier_id, raw_material_id, unit_price, valid_from, valid_to, note)
      values (s.tenant_id, s.id, m.id, round(p_price, 4), p_from, p_to, nullif(trim(p_note), '')) returning id into did;
  else
    update supplier_deals set supplier_id = s.id, raw_material_id = m.id, unit_price = round(p_price, 4), valid_from = p_from, valid_to = p_to, note = nullif(trim(p_note), '')
      where id = p_id and tenant_id = s.tenant_id returning id into did;
    if did is null then raise exception 'not allowed'; end if;
  end if;
  return did;
end $$;

create or replace function public.remove_supplier_deal(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare d supplier_deals;
begin
  select * into d from supplier_deals where id = p_id;
  if d.id is null then raise exception 'not allowed'; end if;
  perform require_feature_admin(d.tenant_id, 'supplier_deals');
  delete from supplier_deals where id = d.id;
end $$;

create table public.held_carts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  label text not null check (length(trim(label)) between 1 and 40),
  lines jsonb not null check (jsonb_typeof(lines) = 'array' and jsonb_array_length(lines) between 1 and 200),
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
alter table public.held_carts enable row level security;
create policy held_carts_read on public.held_carts for select using (is_member(tenant_id));
revoke all on public.held_carts from anon, public, authenticated;
grant select on public.held_carts to authenticated;

create or replace function public.hold_cart(p_tenant uuid, p_label text, p_lines jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare hid uuid;
begin
  perform require_order_access(p_tenant);
  if not feature_on(p_tenant, 'hold_cart') then raise exception 'feature is off'; end if;
  if nullif(trim(p_label), '') is null or length(trim(p_label)) > 40 or p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 200 then raise exception 'invalid cart'; end if;
  if (select count(*) from held_carts where tenant_id = p_tenant) >= 50 then raise exception 'too many held carts'; end if;
  insert into held_carts(tenant_id, label, lines) values (p_tenant, trim(p_label), p_lines) returning id into hid;
  return hid;
end $$;

-- returns the lines and removes the hold in one step
create or replace function public.recall_cart(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare h held_carts;
begin
  select * into h from held_carts where id = p_id for update;
  if h.id is null then raise exception 'not allowed'; end if;
  perform require_order_access(h.tenant_id);
  if not feature_on(h.tenant_id, 'hold_cart') then raise exception 'feature is off'; end if;
  delete from held_carts where id = h.id;
  return h.lines;
end $$;

revoke execute on function public.upsert_supplier_deal(uuid, uuid, uuid, numeric, date, date, text), public.remove_supplier_deal(uuid),
  public.hold_cart(uuid, text, jsonb), public.recall_cart(uuid) from anon, public;
grant execute on function public.upsert_supplier_deal(uuid, uuid, uuid, numeric, date, date, text), public.remove_supplier_deal(uuid),
  public.hold_cart(uuid, text, jsonb), public.recall_cart(uuid) to authenticated;
commit;
