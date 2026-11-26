-- Step 7, perfume pack. Additive. Rollback: 0031_perfume_pack_rollback.sql
-- Decanting: bottles (unit piece) become ml of a second material (unit ml). The ml material's average cost is blended,
-- so cost per ml is known to the profit report. Testers and samples use the existing wastage page (reason "tester").
-- Product attributes: free key/value pairs per product (scent family, top notes, concentration). Any business type can use them.
begin;
insert into public.capabilities(code, family, label_ar, label_en) values
  ('decanting','retail','التفريغ من الزجاجة إلى مل','Decanting bottles to ml'),
  ('attributes','retail','خصائص الصنف','Product attributes')
  on conflict (code) do nothing;
insert into public.business_presets(business_type, code) values ('perfume','decanting'),('perfume','attributes'),('clothing','attributes') on conflict do nothing;

create table public.decants (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  bottle_material uuid not null references public.raw_materials(id) on delete cascade,
  ml_material uuid not null references public.raw_materials(id) on delete cascade,
  bottles numeric(14,3) not null check (bottles > 0),
  ml numeric(14,3) not null check (ml > 0),
  cost_per_ml numeric(14,6),
  client_key uuid,
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now(),
  unique (tenant_id, client_key)
);
alter table public.decants enable row level security;
create policy decants_read on public.decants for select using (is_tenant_admin(tenant_id));
revoke all on public.decants from anon, public, authenticated;
grant select on public.decants to authenticated;
create trigger audit_decants after insert or update or delete on public.decants for each row execute function audit_trigger();

create table public.item_attributes (
  menu_item_id uuid not null references public.menu_items(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  key text not null check (length(trim(key)) between 1 and 30),
  value text not null check (length(trim(value)) between 1 and 100),
  primary key (menu_item_id, key)
);
alter table public.item_attributes enable row level security;
create policy item_attributes_read on public.item_attributes for select using (is_member(tenant_id));
revoke all on public.item_attributes from anon, public, authenticated;
grant select on public.item_attributes to authenticated;
create trigger audit_item_attributes after insert or update or delete on public.item_attributes for each row execute function audit_trigger();

-- an empty value removes the attribute
create or replace function public.set_item_attribute(p_item uuid, p_key text, p_value text) returns void
language plpgsql security definer set search_path = public as $$
declare mi menu_items; k text := trim(p_key); v text := nullif(trim(p_value), '');
begin
  select * into mi from menu_items where id = p_item;
  if mi.id is null then raise exception 'not allowed'; end if;
  perform require_feature_admin(mi.tenant_id, 'attributes');
  if k is null or length(k) not between 1 and 30 or (v is not null and length(v) > 100) then raise exception 'invalid attribute'; end if;
  if v is null then
    delete from item_attributes where menu_item_id = mi.id and key = k;
  else
    insert into item_attributes(menu_item_id, tenant_id, key, value) values (mi.id, mi.tenant_id, k, v)
      on conflict (menu_item_id, key) do update set value = excluded.value;
  end if;
end $$;

create or replace function public.decant_bottles(p_bottle uuid, p_ml uuid, p_bottles numeric, p_ml_per_bottle numeric, p_key uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare b raw_materials; m raw_materials; d decants; bc numeric; mc numeric; add_ml numeric; new_cost numeric; did uuid;
begin
  perform 1 from raw_materials where id in (p_bottle, p_ml) order by id for update;
  select * into b from raw_materials where id = p_bottle;
  select * into m from raw_materials where id = p_ml;
  if b.id is null or m.id is null or b.tenant_id <> m.tenant_id or b.id = m.id then raise exception 'not allowed'; end if;
  perform require_feature_admin(b.tenant_id, 'decanting');
  if p_key is not null then
    select * into d from decants where tenant_id = b.tenant_id and client_key = p_key;
    if d.id is not null then return jsonb_build_object('id', d.id, 'repeat', true, 'ml', d.ml); end if;
  end if;
  if b.unit <> 'piece' or m.unit <> 'ml' then raise exception 'invalid decant'; end if;
  if p_bottles is null or p_bottles <= 0 or p_bottles > 100000 or p_ml_per_bottle is null or p_ml_per_bottle <= 0 or p_ml_per_bottle > 100000 then raise exception 'invalid quantity'; end if;
  p_bottles := round(p_bottles, 3);
  if p_bottles > b.stock then raise exception 'insufficient stock'; end if;
  add_ml := round(p_bottles * p_ml_per_bottle, 3);
  select avg_cost into bc from material_costs where raw_material_id = b.id;
  select avg_cost into mc from material_costs where raw_material_id = m.id;
  if bc is not null then
    new_cost := round(((greatest(m.stock, 0) * coalesce(mc, 0)) + (p_bottles * bc)) / (greatest(m.stock, 0) + add_ml), 6);
    -- an existing ml stock with unknown cost makes the blend unknown: keep it unknown rather than invent a cost
    if m.stock > 0 and mc is null then new_cost := null; end if;
  end if;
  insert into decants(tenant_id, bottle_material, ml_material, bottles, ml, cost_per_ml, client_key)
    values (b.tenant_id, b.id, m.id, p_bottles, add_ml, new_cost, p_key) returning id into did;
  update raw_materials set stock = stock - p_bottles where id = b.id;
  update raw_materials set stock = stock + add_ml where id = m.id;
  insert into stock_movements(tenant_id, raw_material_id, delta, reason, note, created_by) values
    (b.tenant_id, b.id, -p_bottles, 'adjust', 'decant:' || did, auth.uid()),
    (b.tenant_id, m.id, add_ml, 'adjust', 'decant:' || did, auth.uid());
  if new_cost is not null then
    insert into material_costs(raw_material_id, tenant_id, avg_cost) values (m.id, m.tenant_id, new_cost)
      on conflict (raw_material_id) do update set avg_cost = excluded.avg_cost, updated_at = now();
  elsif m.stock > 0 and mc is null then
    null;
  end if;
  return jsonb_build_object('id', did, 'repeat', false, 'ml', add_ml, 'cost_per_ml', new_cost);
end $$;

revoke execute on function public.set_item_attribute(uuid, text, text), public.decant_bottles(uuid, uuid, numeric, numeric, uuid) from anon, public;
grant execute on function public.set_item_attribute(uuid, text, text), public.decant_bottles(uuid, uuid, numeric, numeric, uuid) to authenticated;
commit;
