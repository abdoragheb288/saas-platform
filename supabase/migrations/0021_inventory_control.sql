-- Step 5: inventory control. Additive. Rollback: 0021_inventory_control_rollback.sql
-- Stock still changes only through stock_movements (reason 'adjust' with a note prefix, so the reason list is untouched).
-- Reorder point = the existing raw_materials.min_stock.
begin;
insert into public.capabilities(code, family, label_ar, label_en) values
  ('stocktake','core','الجرد','Stocktake'),
  ('purchase_orders','core','أوامر الشراء','Purchase orders'),
  ('supplier_ledger','core','حسابات الموردين','Supplier balances'),
  ('wastage','core','الهالك','Wastage')
on conflict (code) do nothing;
insert into public.business_presets(business_type, code)
select t.bt, c.code from (values ('restaurant'),('cafe'),('clothing'),('perfume'),('supermarket'),('other')) t(bt)
cross join public.capabilities c where c.code in ('stocktake','purchase_orders','supplier_ledger','wastage')
on conflict do nothing;

-- stocktake
create table public.stocktake_sessions (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  status text not null default 'open' check (status in ('open','posted')),
  client_key uuid,
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now(),
  posted_at timestamptz
);
create unique index stocktake_client_key on public.stocktake_sessions (tenant_id, client_key) where client_key is not null;
create table public.stocktake_lines (
  session_id uuid not null references public.stocktake_sessions(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete restrict,
  counted numeric(14,3) not null check (counted >= 0 and counted <= 100000000),
  diff numeric(14,3),
  primary key (session_id, raw_material_id)
);

-- purchase orders
create table public.purchase_orders (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid references public.suppliers(id),
  status text not null default 'ordered' check (status in ('ordered','received','cancelled')),
  note text check (note is null or length(note) <= 200),
  expected_on date,
  purchase_id uuid references public.purchases(id),
  client_key uuid,
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create unique index po_client_key on public.purchase_orders (tenant_id, client_key) where client_key is not null;
create table public.purchase_order_items (
  id bigint generated always as identity primary key,
  po_id uuid not null references public.purchase_orders(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete restrict,
  qty numeric(14,3) not null check (qty > 0),
  est_total numeric(14,2) not null default 0 check (est_total >= 0)
);

-- supplier payments (money paid out to a supplier; kept apart from the sales cash ledger)
create table public.supplier_payments (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null references public.suppliers(id),
  amount numeric(14,2) not null check (amount > 0 and amount <= 1000000000),
  note text check (note is null or length(note) <= 200),
  client_key uuid,
  paid_on date not null default ((now() at time zone 'Africa/Cairo')::date),
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create unique index supplier_payments_client_key on public.supplier_payments (tenant_id, client_key) where client_key is not null;

do $$ declare t text; begin
  foreach t in array array['stocktake_sessions','stocktake_lines','purchase_orders','purchase_order_items','supplier_payments'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy %I on public.%I for select using (is_tenant_admin(tenant_id))', t||'_read', t);
    execute format('revoke all on public.%I from anon, public, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

create or replace function public.require_feature_admin(t uuid, code text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_inventory_admin(t);
  if not feature_on(t, code) then raise exception 'feature is off'; end if;
end $$;
revoke execute on function public.require_feature_admin(uuid, text) from anon, public, authenticated;

-- low stock: materials at or under their reorder point (min_stock > 0)
create or replace function public.low_stock(p_tenant uuid) returns table(raw_material_id uuid, name text, unit text, stock numeric, min_stock numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_inventory_admin(p_tenant);
  return query select r.id, r.name, r.unit, r.stock, r.min_stock from raw_materials r
    where r.tenant_id = p_tenant and r.active and r.min_stock > 0 and r.stock <= r.min_stock order by (r.stock - r.min_stock), r.name;
end $$;

-- wastage: a negative adjust movement with a 'waste:' note
create or replace function public.record_waste(p_material uuid, p_qty numeric, p_reason text) returns numeric
language plpgsql security definer set search_path = public as $$
declare m raw_materials; ns numeric; why text := nullif(trim(p_reason), '');
begin
  select * into m from raw_materials where id = p_material for update;
  if m.id is null then raise exception 'not allowed'; end if;
  perform require_feature_admin(m.tenant_id, 'wastage');
  if p_qty is null or p_qty <= 0 or p_qty > 100000000 then raise exception 'invalid quantity'; end if;
  if why is null or length(why) > 150 then raise exception 'invalid reason'; end if;
  if p_qty > m.stock then raise exception 'insufficient stock'; end if;
  update raw_materials set stock = stock - p_qty where id = m.id returning stock into ns;
  insert into stock_movements(tenant_id, raw_material_id, delta, reason, note) values (m.tenant_id, m.id, -p_qty, 'adjust', 'waste:' || why);
  return ns;
end $$;

create or replace function public.waste_report(p_tenant uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform require_inventory_admin(p_tenant);
  select coalesce(jsonb_agg(x order by x.qty desc), '[]'::jsonb) into r from (
    select m.raw_material_id, rm.name, rm.unit, sum(-m.delta) qty,
           round(sum(-m.delta * coalesce(c.avg_cost, 0)), 2) cost
    from stock_movements m join raw_materials rm on rm.id = m.raw_material_id
    left join material_costs c on c.raw_material_id = m.raw_material_id
    where m.tenant_id = p_tenant and m.reason = 'adjust' and m.note like 'waste:%'
      and (m.created_at at time zone 'Africa/Cairo')::date between coalesce(p_from, date '2000-01-01') and coalesce(p_to, date '2999-01-01')
    group by m.raw_material_id, rm.name, rm.unit) x;
  return r;
end $$;

-- stocktake
create or replace function public.start_stocktake(p_tenant uuid, p_key uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid;
begin
  perform require_feature_admin(p_tenant, 'stocktake');
  if p_key is not null then select id into sid from stocktake_sessions where tenant_id = p_tenant and client_key = p_key; if sid is not null then return sid; end if; end if;
  insert into stocktake_sessions(tenant_id, client_key) values (p_tenant, p_key) returning id into sid;
  return sid;
end $$;

create or replace function public.set_stocktake_count(p_session uuid, p_material uuid, p_counted numeric) returns void
language plpgsql security definer set search_path = public as $$
declare s stocktake_sessions;
begin
  select * into s from stocktake_sessions where id = p_session;
  if s.id is null then raise exception 'not allowed'; end if;
  perform require_feature_admin(s.tenant_id, 'stocktake');
  if s.status <> 'open' then raise exception 'stocktake already posted'; end if;
  if p_counted is null or p_counted < 0 or p_counted > 100000000 then raise exception 'invalid quantity'; end if;
  if not exists(select 1 from raw_materials where id = p_material and tenant_id = s.tenant_id) then raise exception 'not allowed'; end if;
  insert into stocktake_lines(session_id, tenant_id, raw_material_id, counted) values (p_session, s.tenant_id, p_material, p_counted)
    on conflict (session_id, raw_material_id) do update set counted = excluded.counted;
end $$;

create or replace function public.post_stocktake(p_session uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s stocktake_sessions; l record; d numeric; n int := 0;
begin
  select * into s from stocktake_sessions where id = p_session for update;
  if s.id is null then raise exception 'not allowed'; end if;
  perform require_feature_admin(s.tenant_id, 'stocktake');
  if s.status = 'posted' then return jsonb_build_object('posted', true, 'adjusted', (select count(*) from stocktake_lines where session_id = s.id and diff <> 0), 'repeat', true); end if;
  perform 1 from raw_materials where id in (select raw_material_id from stocktake_lines where session_id = s.id) order by id for update;
  for l in select * from stocktake_lines where session_id = s.id order by raw_material_id loop
    select l.counted - stock into d from raw_materials where id = l.raw_material_id;
    update stocktake_lines set diff = d where session_id = s.id and raw_material_id = l.raw_material_id;
    if d <> 0 then
      update raw_materials set stock = stock + d where id = l.raw_material_id;
      insert into stock_movements(tenant_id, raw_material_id, delta, reason, note) values (s.tenant_id, l.raw_material_id, d, 'adjust', 'stocktake:' || s.id);
      n := n + 1;
    end if;
  end loop;
  update stocktake_sessions set status = 'posted', posted_at = now() where id = s.id;
  return jsonb_build_object('posted', true, 'adjusted', n, 'repeat', false);
end $$;

-- purchase orders. p_lines: [{"raw_material_id","qty","est_total"}]
create or replace function public.create_purchase_order(p_tenant uuid, p_supplier uuid, p_note text, p_expected date, p_lines jsonb, p_key uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid; l jsonb; q numeric; e numeric;
begin
  perform require_feature_admin(p_tenant, 'purchase_orders');
  if p_key is not null then select id into pid from purchase_orders where tenant_id = p_tenant and client_key = p_key; if pid is not null then return pid; end if; end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 100 then raise exception 'invalid lines'; end if;
  if p_supplier is not null and not exists(select 1 from suppliers where id = p_supplier and tenant_id = p_tenant) then raise exception 'unknown supplier'; end if;
  insert into purchase_orders(tenant_id, supplier_id, note, expected_on, client_key) values (p_tenant, p_supplier, nullif(trim(p_note), ''), p_expected, p_key) returning id into pid;
  for l in select * from jsonb_array_elements(p_lines) loop
    q := (l->>'qty')::numeric; e := coalesce((l->>'est_total')::numeric, 0);
    if q is null or q <= 0 or q > 100000000 or e < 0 or e > 1000000000 then raise exception 'invalid quantity'; end if;
    if not exists(select 1 from raw_materials where id = (l->>'raw_material_id')::uuid and tenant_id = p_tenant) then raise exception 'not allowed'; end if;
    insert into purchase_order_items(po_id, tenant_id, raw_material_id, qty, est_total) values (pid, p_tenant, (l->>'raw_material_id')::uuid, q, e);
  end loop;
  return pid;
end $$;

create or replace function public.cancel_purchase_order(p_po uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o purchase_orders;
begin
  select * into o from purchase_orders where id = p_po for update;
  if o.id is null then raise exception 'not allowed'; end if;
  perform require_feature_admin(o.tenant_id, 'purchase_orders');
  if o.status = 'received' then raise exception 'already received'; end if;
  update purchase_orders set status = 'cancelled' where id = p_po;
end $$;

-- receive the whole order once through the existing receive_purchase (idempotent: the order id is the key).
-- p_lines optional override with actual totals: [{"raw_material_id","qty","line_total"}]
create or replace function public.receive_purchase_order(p_po uuid, p_lines jsonb default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o purchase_orders; ls jsonb; r jsonb;
begin
  select * into o from purchase_orders where id = p_po for update;
  if o.id is null then raise exception 'not allowed'; end if;
  perform require_feature_admin(o.tenant_id, 'purchase_orders');
  if o.status = 'received' then return jsonb_build_object('id', o.purchase_id, 'repeat', true); end if;
  if o.status = 'cancelled' then raise exception 'order cancelled'; end if;
  if p_lines is not null then ls := p_lines;
  else select jsonb_agg(jsonb_build_object('raw_material_id', raw_material_id, 'qty', qty, 'line_total', est_total)) into ls from purchase_order_items where po_id = o.id; end if;
  r := receive_purchase(o.tenant_id, null, 'PO ' || left(o.id::text, 8), ls, o.id, o.supplier_id);
  update purchase_orders set status = 'received', purchase_id = (r->>'id')::uuid where id = o.id;
  return r;
end $$;

-- supplier payments and balances (balance = purchases billed to the supplier minus payments)
create or replace function public.pay_supplier(p_tenant uuid, p_supplier uuid, p_amount numeric, p_note text default null, p_key uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid;
begin
  perform require_feature_admin(p_tenant, 'supplier_ledger');
  if p_key is not null then select id into pid from supplier_payments where tenant_id = p_tenant and client_key = p_key; if pid is not null then return pid; end if; end if;
  if not exists(select 1 from suppliers where id = p_supplier and tenant_id = p_tenant) then raise exception 'unknown supplier'; end if;
  if p_amount is null or p_amount <= 0 or p_amount > 1000000000 then raise exception 'invalid amount'; end if;
  insert into supplier_payments(tenant_id, supplier_id, amount, note, client_key) values (p_tenant, p_supplier, round(p_amount, 2), nullif(trim(p_note), ''), p_key) returning id into pid;
  return pid;
end $$;

create or replace function public.supplier_balances(p_tenant uuid) returns table(supplier_id uuid, name text, purchased numeric, paid numeric, balance numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_inventory_admin(p_tenant);
  return query select s.id, s.name,
    coalesce((select sum(total) from purchases where tenant_id = p_tenant and purchases.supplier_id = s.id), 0)::numeric,
    coalesce((select sum(amount) from supplier_payments where tenant_id = p_tenant and supplier_payments.supplier_id = s.id), 0)::numeric,
    (coalesce((select sum(total) from purchases where tenant_id = p_tenant and purchases.supplier_id = s.id), 0)
     - coalesce((select sum(amount) from supplier_payments where tenant_id = p_tenant and supplier_payments.supplier_id = s.id), 0))::numeric
  from suppliers s where s.tenant_id = p_tenant order by s.name;
end $$;

grant execute on function
  low_stock(uuid), record_waste(uuid, numeric, text), waste_report(uuid, date, date), start_stocktake(uuid, uuid),
  set_stocktake_count(uuid, uuid, numeric), post_stocktake(uuid), create_purchase_order(uuid, uuid, text, date, jsonb, uuid),
  cancel_purchase_order(uuid), receive_purchase_order(uuid, jsonb), pay_supplier(uuid, uuid, numeric, text, uuid), supplier_balances(uuid)
  to authenticated;
revoke execute on function
  low_stock(uuid), record_waste(uuid, numeric, text), waste_report(uuid, date, date), start_stocktake(uuid, uuid),
  set_stocktake_count(uuid, uuid, numeric), post_stocktake(uuid), create_purchase_order(uuid, uuid, text, date, jsonb, uuid),
  cancel_purchase_order(uuid), receive_purchase_order(uuid, jsonb), pay_supplier(uuid, uuid, numeric, text, uuid), supplier_balances(uuid)
  from anon, public;
commit;
