-- Step 5 leftovers: branch stock transfers and batch / expiry with first-expired-first-out. Additive.
-- Rollback: 0028_transfers_batches_rollback.sql
-- Transfers: stock lives per material and every material belongs to one branch, so a transfer moves quantity from a material
-- in one branch to the same-unit material in another branch (two ledger movements, one transfer row, same key = same transfer).
-- Batches: a sub-ledger of what was received and when it expires. A sale takes from the earliest expiry first.
-- raw_materials.stock stays the one total. Stock with no batch is simply not tracked and is used last.
begin;
insert into public.capabilities(code, family, label_ar, label_en) values
  ('transfers','core','تحويل المخزون بين الفروع','Branch transfers'),
  ('batches','core','الدفعات وتواريخ الصلاحية','Batches and expiry') on conflict (code) do nothing;
insert into public.business_presets(business_type, code)
select t.bt, 'transfers' from (values ('restaurant'),('cafe'),('clothing'),('perfume'),('supermarket'),('other')) t(bt) on conflict do nothing;
insert into public.business_presets(business_type, code)
select t.bt, 'batches' from (values ('restaurant'),('cafe'),('perfume'),('supermarket'),('other')) t(bt) on conflict do nothing;

create table public.stock_transfers (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  from_material uuid not null references public.raw_materials(id),
  to_material uuid not null references public.raw_materials(id),
  qty numeric(14,3) not null check (qty > 0),
  note text check (note is null or length(note) <= 150),
  client_key uuid,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  check (from_material <> to_material),
  unique (tenant_id, client_key)
);
alter table public.stock_transfers enable row level security;
create policy stock_transfers_read on public.stock_transfers for select using (is_tenant_admin(tenant_id));
revoke all on public.stock_transfers from anon, public, authenticated;
grant select on public.stock_transfers to authenticated;
create trigger audit_stock_transfers after insert or update or delete on public.stock_transfers for each row execute function audit_trigger();

create table public.stock_batches (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete cascade,
  qty_received numeric(14,3) not null check (qty_received > 0),
  qty_remaining numeric(14,3) not null check (qty_remaining >= 0),
  expires_on date,
  note text check (note is null or length(note) <= 150),
  received_at timestamptz not null default now()
);
create index stock_batches_fefo on public.stock_batches (raw_material_id, expires_on nulls last, received_at) where qty_remaining > 0;
alter table public.stock_batches enable row level security;
create policy stock_batches_read on public.stock_batches for select using (is_tenant_admin(tenant_id));
revoke all on public.stock_batches from anon, public, authenticated;
grant select on public.stock_batches to authenticated;
create trigger audit_stock_batches after insert or update or delete on public.stock_batches for each row execute function audit_trigger();

-- a second branch (admin only)
create or replace function public.create_branch(p_tenant uuid, p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare bid uuid;
begin
  if auth.uid() is null or not is_active_member(p_tenant) or not is_tenant_admin(p_tenant) then raise exception 'not allowed'; end if;
  if not feature_on(p_tenant, 'transfers') then raise exception 'feature is off'; end if;
  if p_name is null or length(trim(p_name)) not between 1 and 60 then raise exception 'invalid name'; end if;
  if (select count(*) from branches where tenant_id = p_tenant) >= 10 then raise exception 'too many branches'; end if;
  insert into branches(tenant_id, name) values (p_tenant, trim(p_name)) returning id into bid;
  return bid;
exception when unique_violation then raise exception 'branch name already used';
end $$;

-- the same material in another branch (created empty on first use), so stock can be sent there
create or replace function public.branch_material(p_material uuid, p_branch uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare m raw_materials; b branches; sib uuid; nm text;
begin
  select * into m from raw_materials where id = p_material for update;
  if m.id is null then raise exception 'not allowed'; end if;
  perform require_feature_admin(m.tenant_id, 'transfers');
  select * into b from branches where id = p_branch and tenant_id = m.tenant_id and active;
  if b.id is null then raise exception 'unknown branch'; end if;
  if m.branch_id = b.id then return m.id; end if;
  nm := left(m.name, 80 - length(b.name) - 3) || ' (' || b.name || ')';
  select id into sib from raw_materials where tenant_id = m.tenant_id and branch_id = b.id and unit = m.unit and name = nm;
  if sib is not null then return sib; end if;
  insert into raw_materials(tenant_id, name, unit, min_stock, branch_id) values (m.tenant_id, nm, m.unit, 0, b.id) returning id into sib;
  return sib;
end $$;

create or replace function public.transfer_stock(p_from uuid, p_to uuid, p_qty numeric, p_note text default null, p_key uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a raw_materials; b raw_materials; tid uuid; ex stock_transfers;
begin
  if p_from = p_to then raise exception 'invalid transfer'; end if;
  perform 1 from raw_materials where id in (p_from, p_to) order by id for update;
  select * into a from raw_materials where id = p_from;
  select * into b from raw_materials where id = p_to;
  if a.id is null or b.id is null or a.tenant_id <> b.tenant_id then raise exception 'not allowed'; end if;
  perform require_feature_admin(a.tenant_id, 'transfers');
  if p_key is not null then
    select * into ex from stock_transfers where tenant_id = a.tenant_id and client_key = p_key;
    if ex.id is not null then return jsonb_build_object('id', ex.id, 'repeat', true); end if;
  end if;
  if a.unit <> b.unit or a.branch_id is null or b.branch_id is null or a.branch_id = b.branch_id then raise exception 'invalid transfer'; end if;
  if p_qty is null or p_qty <= 0 or p_qty > 100000000 then raise exception 'invalid quantity'; end if;
  p_qty := round(p_qty, 3);
  if p_qty > a.stock then raise exception 'insufficient stock'; end if;
  insert into stock_transfers(tenant_id, from_material, to_material, qty, note, client_key, created_by)
    values (a.tenant_id, a.id, b.id, p_qty, nullif(trim(p_note), ''), p_key, auth.uid()) returning id into tid;
  update raw_materials set stock = stock - p_qty where id = a.id;
  update raw_materials set stock = stock + p_qty where id = b.id;
  insert into stock_movements(tenant_id, raw_material_id, delta, reason, note, created_by) values
    (a.tenant_id, a.id, -p_qty, 'adjust', 'transfer:' || tid, auth.uid()),
    (a.tenant_id, b.id, p_qty, 'adjust', 'transfer:' || tid, auth.uid());
  if feature_on(a.tenant_id, 'batches') then perform consume_batches(a.id, p_qty); end if;
  return jsonb_build_object('id', tid, 'repeat', false);
end $$;

-- takes qty from the batches of one material, earliest expiry first (no expiry last). Stock without a batch is not touched here.
create or replace function public.consume_batches(p_material uuid, p_qty numeric) returns void
language plpgsql security definer set search_path = public as $$
declare left_q numeric := p_qty; r record; take numeric;
begin
  for r in select id, qty_remaining from stock_batches where raw_material_id = p_material and qty_remaining > 0
           order by expires_on nulls last, received_at, id for update loop
    exit when left_q <= 0;
    take := least(r.qty_remaining, left_q);
    update stock_batches set qty_remaining = qty_remaining - take where id = r.id;
    left_q := left_q - take;
  end loop;
end $$;

create or replace function public.add_batch(p_material uuid, p_qty numeric, p_expires_on date, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare m raw_materials; bid uuid;
begin
  select * into m from raw_materials where id = p_material for update;
  if m.id is null then raise exception 'not allowed'; end if;
  perform require_feature_admin(m.tenant_id, 'batches');
  if p_qty is null or p_qty <= 0 or p_qty > 100000000 then raise exception 'invalid quantity'; end if;
  if p_expires_on is not null and (p_expires_on < current_date - 365 or p_expires_on > current_date + 3650) then raise exception 'invalid date'; end if;
  p_qty := round(p_qty, 3);
  update raw_materials set stock = stock + p_qty where id = m.id;
  insert into stock_movements(tenant_id, raw_material_id, delta, reason, note, created_by)
    values (m.tenant_id, m.id, p_qty, 'purchase', coalesce(nullif(trim(p_note), ''), 'batch'), auth.uid());
  insert into stock_batches(tenant_id, raw_material_id, qty_received, qty_remaining, expires_on, note)
    values (m.tenant_id, m.id, p_qty, p_qty, p_expires_on, nullif(trim(p_note), '')) returning id into bid;
  return bid;
end $$;

-- batches that are expired or expire within p_days, with something left
create or replace function public.expiring_batches(p_tenant uuid, p_days integer default 7) returns table(id uuid, raw_material_id uuid, material text, unit text, qty_remaining numeric, expires_on date, expired boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_inventory_admin(p_tenant);
  if not feature_on(p_tenant, 'batches') then raise exception 'feature is off'; end if;
  return query select b.id, b.raw_material_id, m.name, m.unit, b.qty_remaining, b.expires_on, b.expires_on < current_date
    from stock_batches b join raw_materials m on m.id = b.raw_material_id
    where b.tenant_id = p_tenant and b.qty_remaining > 0 and b.expires_on is not null
      and b.expires_on <= current_date + greatest(least(coalesce(p_days, 7), 365), 0) order by b.expires_on, m.name;
end $$;

-- remove what is left of an expired batch from stock; it shows in the wastage report as expired
create or replace function public.write_off_batch(p_batch uuid) returns numeric
language plpgsql security definer set search_path = public as $$
declare bt stock_batches; m raw_materials; q numeric;
begin
  select * into bt from stock_batches where id = p_batch for update;
  if bt.id is null then raise exception 'not allowed'; end if;
  select * into m from raw_materials where id = bt.raw_material_id for update;
  perform require_feature_admin(bt.tenant_id, 'batches');
  q := bt.qty_remaining;
  if q <= 0 then return 0; end if;
  update stock_batches set qty_remaining = 0 where id = bt.id;
  update raw_materials set stock = stock - q where id = m.id;
  insert into stock_movements(tenant_id, raw_material_id, delta, reason, note, created_by)
    values (bt.tenant_id, m.id, -q, 'adjust', 'waste:منتهي الصلاحية', auth.uid());
  return q;
end $$;

-- set_order_status: same as 0027, plus first-expired-first-out when a sale uses stock
create or replace function public.set_order_status(p_order uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare o orders; prev text; r record; ctot numeric; cok boolean; c numeric; rec boolean;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if p_status not in ('preparing','ready','served','cancelled') then raise exception 'invalid status'; end if;
  if o.status = p_status then return; end if;
  if p_status = 'cancelled' then
    if o.status not in ('new','preparing','ready') then raise exception 'order cannot be cancelled'; end if;
    if o.paid_at is not null then
      -- a paid order can be cancelled only after it was fully refunded; the payment and refund rows stay as history
      if o.refunded_total < (select coalesce(sum(amount), 0) from payments where order_id = p_order) then
        raise exception 'a paid order cannot be cancelled'; end if;
      update orders set status = 'cancelled', cancelled_at = now(), paid_at = null, payment_method = null, paid_by = null where id = p_order;
    else
      update orders set status = 'cancelled', cancelled_at = now() where id = p_order;
    end if;
  else
    prev := case p_status when 'preparing' then 'new' when 'ready' then 'preparing' else 'ready' end;
    if o.status <> prev then raise exception 'invalid status change'; end if;
    if p_status = 'preparing' and has_tenant_module(o.tenant_id, 'inventory') then
      rec := has_tenant_module(o.tenant_id, 'recipes');
      perform 1 from raw_materials where id in (select material from order_consumption(p_order, rec)) order by id for update;
      for r in select rm.id m, rm.name nm, rm.stock st, k.qty d
               from order_consumption(p_order, rec) k join raw_materials rm on rm.id = k.material order by rm.id loop
        if r.st < r.d then
          if coalesce(current_setting('app.offline_replay', true), '') = '1' then
            insert into stock_shortfalls(tenant_id, order_id, raw_material_id, needed, had) values (o.tenant_id, p_order, r.m, r.d, r.st);
          else
            raise exception 'insufficient stock: %', r.nm;
          end if;
        end if;
      end loop;
      ctot := 0; cok := true;
      for r in select k.material m, k.qty d from order_consumption(p_order, rec) k order by k.material loop
        update raw_materials set stock = stock - r.d where id = r.m;
        if feature_on(o.tenant_id, 'batches') then perform consume_batches(r.m, r.d); end if;
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, order_id, created_by)
          values (o.tenant_id, r.m, -r.d, 'sale', p_order, auth.uid());
        select mc.avg_cost into c from material_costs mc where mc.raw_material_id = r.m;
        if c is null then cok := false; else ctot := ctot + c * r.d; end if;
      end loop;
      if exists (select 1 from order_items oi where oi.order_id = p_order
                 and not (rec and exists (select 1 from recipe_items ri where ri.menu_item_id = oi.menu_item_id))
                 and not exists (select 1 from raw_materials rm where rm.product_id = oi.menu_item_id)
                 and not (exists (select 1 from bundle_components b0 where b0.bundle_item_id = oi.menu_item_id)
                          and not exists (select 1 from bundle_components b1 where b1.bundle_item_id = oi.menu_item_id
                                and not (rec and exists (select 1 from recipe_items r1 where r1.menu_item_id = b1.component_item_id))
                                and not exists (select 1 from raw_materials m1 where m1.product_id = b1.component_item_id)))) then cok := false; end if;
      insert into order_costs(order_id, tenant_id, cost_total, complete) values (p_order, o.tenant_id, round(ctot, 2), cok)
        on conflict (order_id) do nothing;
    end if;
    update orders set status = p_status where id = p_order;
  end if;
end $$;

revoke execute on function public.consume_batches(uuid, numeric) from anon, public, authenticated;
revoke execute on function public.create_branch(uuid, text), public.branch_material(uuid, uuid), public.transfer_stock(uuid, uuid, numeric, text, uuid),
  public.add_batch(uuid, numeric, date, text), public.expiring_batches(uuid, integer), public.write_off_batch(uuid) from anon, public;
grant execute on function public.create_branch(uuid, text), public.branch_material(uuid, uuid), public.transfer_stock(uuid, uuid, numeric, text, uuid),
  public.add_batch(uuid, numeric, date, text), public.expiring_batches(uuid, integer), public.write_off_batch(uuid) to authenticated;
commit;
