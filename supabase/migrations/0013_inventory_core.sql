-- 0013: inventory core (step 2). Replaces the unapplied 0011 draft; apply after 0012.
-- One stock ledger for ingredients AND sellable goods: raw_materials gets a kind and an optional product link
-- (a product linked to a stock item deducts 1 per unit sold, no recipe needed). Suppliers, purchases with a
-- moving-average cost, order cost snapshots, profit in the daily report. Additive: nothing dropped or renamed.
-- Costs live in their own tables so only owner/manager can read them. Undo: 0013_inventory_core_rollback.sql.
begin;

alter table public.raw_materials add column kind text not null default 'ingredient' check (kind in ('ingredient','product'));
alter table public.raw_materials add column product_id uuid references public.menu_items(id) on delete set null;
create unique index raw_materials_product on public.raw_materials (product_id) where product_id is not null;

create or replace function public.raw_material_product_same_tenant() returns trigger
language plpgsql as $$
begin
  if new.product_id is not null and not exists (
    select 1 from menu_items i where i.id = new.product_id and i.tenant_id = new.tenant_id) then
    raise exception 'product belongs to another business';
  end if;
  return new;
end $$;
create trigger raw_materials_product_guard before insert or update of product_id, tenant_id on public.raw_materials
  for each row execute function public.raw_material_product_same_tenant();
grant insert (kind, product_id), update (kind, product_id) on public.raw_materials to authenticated;

create table public.suppliers (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  phone text check (phone is null or length(phone) <= 30),
  note text check (note is null or length(note) <= 200),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (tenant_id, name)
);
alter table public.suppliers enable row level security;
create policy sup_read on public.suppliers for select using (is_tenant_admin(tenant_id));
create policy sup_ins on public.suppliers for insert with check (is_tenant_admin(tenant_id));
create policy sup_upd on public.suppliers for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
revoke all on public.suppliers from anon, public, authenticated;
grant select on public.suppliers to authenticated;
grant insert (tenant_id, name, phone, note), update (name, phone, note, active) on public.suppliers to authenticated;
create trigger audit_suppliers after insert or update or delete on public.suppliers for each row execute function audit_trigger();

create table public.material_costs (
  raw_material_id uuid primary key references public.raw_materials(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  avg_cost numeric(14,6) not null check (avg_cost >= 0 and avg_cost <= 1000000),
  updated_at timestamptz not null default now()
);
create index material_costs_tenant on public.material_costs (tenant_id);

create table public.purchases (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier text check (supplier is null or length(supplier) <= 80),
  supplier_id uuid references public.suppliers(id),
  branch_id uuid references public.branches(id),
  note text check (note is null or length(note) <= 200),
  purchased_on date not null default ((now() at time zone 'Africa/Cairo')::date),
  total numeric(14,2) not null check (total >= 0),
  client_key uuid,
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create unique index purchases_client_key on public.purchases (tenant_id, client_key) where client_key is not null;
create trigger purchases_branch before insert on public.purchases for each row execute function public.set_default_branch();
create index purchases_tenant_day on public.purchases (tenant_id, purchased_on desc, created_at desc);

create table public.purchase_items (
  id bigint generated always as identity primary key,
  purchase_id uuid not null references public.purchases(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete restrict,
  qty numeric(14,3) not null check (qty > 0),
  line_total numeric(14,2) not null check (line_total >= 0)
);
create index purchase_items_purchase on public.purchase_items (purchase_id);

-- cost of an order, fixed when preparation starts. complete = every line had a recipe and every ingredient a cost.
create table public.order_costs (
  order_id uuid primary key references public.orders(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  cost_total numeric(14,2) not null,
  complete boolean not null
);
create index order_costs_tenant on public.order_costs (tenant_id);

alter table public.material_costs enable row level security;
alter table public.purchases enable row level security;
alter table public.purchase_items enable row level security;
alter table public.order_costs enable row level security;
create policy mc_read on material_costs for select using (is_tenant_admin(tenant_id));
create policy pur_read on purchases for select using (is_tenant_admin(tenant_id));
create policy pi_read on purchase_items for select using (is_tenant_admin(tenant_id));
create policy oc_read on order_costs for select using (is_tenant_admin(tenant_id));
revoke all on material_costs, purchases, purchase_items, order_costs from anon, public, authenticated;
grant select on material_costs, purchases, purchase_items, order_costs to authenticated;

create trigger audit_material_costs after insert or update or delete on material_costs for each row execute function audit_trigger();
create trigger audit_purchases after insert or update or delete on purchases for each row execute function audit_trigger();

-- Set a material's cost per unit directly (opening stock value, correction). null clears it.
create or replace function public.set_material_cost(p_material uuid, p_unit_cost numeric) returns void
language plpgsql security definer set search_path = public as $$
declare m raw_materials;
begin
  select * into m from raw_materials where id = p_material for update;
  if m.id is null then raise exception 'not allowed'; end if;
  perform require_inventory_admin(m.tenant_id);
  if p_unit_cost is null then
    delete from material_costs where raw_material_id = p_material;
  else
    if p_unit_cost < 0 or p_unit_cost > 1000000 then raise exception 'invalid cost'; end if;
    insert into material_costs(raw_material_id, tenant_id, avg_cost) values (p_material, m.tenant_id, p_unit_cost)
      on conflict (raw_material_id) do update set avg_cost = excluded.avg_cost, updated_at = now();
  end if;
end $$;

-- Receive a purchase: stock goes up and the moving average cost is updated.
-- p_lines: [{raw_material_id, qty, line_total}]. p_key makes a retry return the first purchase.
create or replace function public.receive_purchase(p_tenant uuid, p_supplier text, p_note text, p_lines jsonb, p_key uuid default null, p_supplier_id uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare pid uuid; tot numeric := 0; sname text; l jsonb; m raw_materials; q numeric; lt numeric; oldavg numeric; newavg numeric; n int;
begin
  perform require_inventory_admin(p_tenant);
  if p_key is not null then
    select id, total into pid, tot from purchases where tenant_id = p_tenant and client_key = p_key;
    if pid is not null then return jsonb_build_object('id', pid, 'total', tot, 'repeat', true); end if;
    tot := 0;
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' then raise exception 'invalid lines'; end if;
  n := jsonb_array_length(p_lines);
  if n < 1 or n > 100 then raise exception 'invalid lines'; end if;
  -- lock every material involved in a fixed order before touching stock
  perform 1 from raw_materials where id in (select (x->>'raw_material_id')::uuid from jsonb_array_elements(p_lines) x) order by id for update;
  if p_supplier_id is not null then
    select name into sname from suppliers where id = p_supplier_id and tenant_id = p_tenant;
    if sname is null then raise exception 'unknown supplier'; end if;
  else sname := nullif(trim(p_supplier), ''); end if;
  insert into purchases(tenant_id, supplier, supplier_id, note, total, client_key)
    values (p_tenant, sname, p_supplier_id, nullif(trim(p_note), ''), 0, p_key) returning id into pid;
  for l in select * from jsonb_array_elements(p_lines) loop
    q := (l->>'qty')::numeric; lt := (l->>'line_total')::numeric;
    if q is null or q <= 0 or q > 100000000 or lt is null or lt < 0 or lt > 1000000000 then raise exception 'invalid quantity'; end if;
    select * into m from raw_materials where id = (l->>'raw_material_id')::uuid and tenant_id = p_tenant;
    if m.id is null then raise exception 'not allowed'; end if;
    select avg_cost into oldavg from material_costs where raw_material_id = m.id;
    if oldavg is null or m.stock <= 0 then newavg := lt / q;
    else newavg := (m.stock * oldavg + lt) / (m.stock + q); end if;
    update raw_materials set stock = stock + q where id = m.id;
    insert into stock_movements(tenant_id, raw_material_id, delta, reason, note)
      values (p_tenant, m.id, q, 'purchase', sname);
    insert into material_costs(raw_material_id, tenant_id, avg_cost) values (m.id, p_tenant, round(newavg, 6))
      on conflict (raw_material_id) do update set avg_cost = excluded.avg_cost, updated_at = now();
    insert into purchase_items(purchase_id, tenant_id, raw_material_id, qty, line_total) values (pid, p_tenant, m.id, q, lt);
    tot := tot + lt;
  end loop;
  update purchases set total = tot where id = pid;
  return jsonb_build_object('id', pid, 'total', tot, 'repeat', false);
end $$;

-- what an order consumes: recipe ingredients (recipes module) plus stock items linked directly to a sold product
create or replace function public.order_consumption(p_order uuid, p_recipes boolean)
returns table(material uuid, qty numeric) language sql stable security definer set search_path = public as $f$
  select x.m, sum(x.q) from (
    select ri.raw_material_id m, ri.qty * oi.qty q from order_items oi
      join recipe_items ri on ri.menu_item_id = oi.menu_item_id where oi.order_id = p_order and p_recipes
    union all
    select rm.id, oi.qty::numeric from order_items oi
      join raw_materials rm on rm.product_id = oi.menu_item_id where oi.order_id = p_order
  ) x group by x.m $f$;
revoke execute on function public.order_consumption(uuid, boolean) from anon, public, authenticated;

-- set_order_status: same rules as 0010 (deduct at start, block if short, cancel never touches stock),
-- now also deducting directly linked stock items, plus the cost snapshot taken when stock is deducted.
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
    if o.paid_at is not null then raise exception 'a paid order cannot be cancelled'; end if;
    if o.status not in ('new','preparing','ready') then raise exception 'order cannot be cancelled'; end if;
    update orders set status = 'cancelled', cancelled_at = now() where id = p_order;
  else
    prev := case p_status when 'preparing' then 'new' when 'ready' then 'preparing' else 'ready' end;
    if o.status <> prev then raise exception 'invalid status change'; end if;
    if p_status = 'preparing' and has_tenant_module(o.tenant_id, 'inventory') then
      rec := has_tenant_module(o.tenant_id, 'recipes');
      perform 1 from raw_materials where id in (select material from order_consumption(p_order, rec)) order by id for update;
      for r in select rm.id m, rm.name nm, rm.stock st, k.qty d
               from order_consumption(p_order, rec) k join raw_materials rm on rm.id = k.material order by rm.id loop
        if r.st < r.d then raise exception 'insufficient stock: %', r.nm; end if;
      end loop;
      ctot := 0; cok := true;
      for r in select k.material m, k.qty d from order_consumption(p_order, rec) k order by k.material loop
        update raw_materials set stock = stock - r.d where id = r.m;
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, order_id, created_by)
          values (o.tenant_id, r.m, -r.d, 'sale', p_order, auth.uid());
        select mc.avg_cost into c from material_costs mc where mc.raw_material_id = r.m;
        if c is null then cok := false; else ctot := ctot + c * r.d; end if;
      end loop;
      if exists (select 1 from order_items oi where oi.order_id = p_order
                 and not (rec and exists (select 1 from recipe_items ri where ri.menu_item_id = oi.menu_item_id))
                 and not exists (select 1 from raw_materials rm where rm.product_id = oi.menu_item_id)) then cok := false; end if;
      insert into order_costs(order_id, tenant_id, cost_total, complete) values (p_order, o.tenant_id, round(ctot, 2), cok)
        on conflict (order_id) do nothing;
    end if;
    update orders set status = p_status where id = p_order;
  end if;
end $$;

-- daily report: owner/manager also get cost and profit. Only orders with a complete cost count toward profit.
create or replace function public.daily_report(p_tenant uuid, p_day date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s timestamptz; e timestamptz; r jsonb; extra jsonb := '{}'::jsonb;
begin
  perform require_order_access(p_tenant);
  p_day := coalesce(p_day, (now() at time zone 'Africa/Cairo')::date);
  s := p_day::timestamp at time zone 'Africa/Cairo';
  e := (p_day + 1)::timestamp at time zone 'Africa/Cairo';
  select jsonb_build_object(
    'day', p_day,
    'paid_count', count(*) filter (where paid_at is not null and paid_at >= s and paid_at < e),
    'revenue', coalesce(sum(total) filter (where paid_at is not null and paid_at >= s and paid_at < e), 0),
    'cash', coalesce(sum(total) filter (where payment_method = 'cash' and paid_at >= s and paid_at < e), 0),
    'card', coalesce(sum(total) filter (where payment_method = 'card' and paid_at >= s and paid_at < e), 0),
    'cancelled_count', count(*) filter (where status = 'cancelled' and cancelled_at >= s and cancelled_at < e),
    'open_count', count(*) filter (where status in ('new','preparing','ready')),
    'unpaid_count', count(*) filter (where status <> 'cancelled' and paid_at is null),
    'unpaid_total', coalesce(sum(total) filter (where status <> 'cancelled' and paid_at is null), 0)
  ) into r from orders where tenant_id = p_tenant;
  if is_tenant_admin(p_tenant) then
    select jsonb_build_object(
      'costed_count', count(*) filter (where c.complete),
      'uncosted_count', count(*) filter (where c.order_id is null or not c.complete),
      'costed_revenue', coalesce(sum(o.total) filter (where c.complete), 0),
      'cost', coalesce(sum(c.cost_total) filter (where c.complete), 0)
    ) into extra
    from orders o left join order_costs c on c.order_id = o.id
    where o.tenant_id = p_tenant and o.paid_at >= s and o.paid_at < e;
  end if;
  return r || extra || jsonb_build_object('top_items', coalesce((
    select jsonb_agg(jsonb_build_object('name', x.name, 'qty', x.q) order by x.q desc, x.name)
    from (select i.name, sum(i.qty)::int q from order_items i join orders o on o.id = i.order_id
          where o.tenant_id = p_tenant and o.paid_at >= s and o.paid_at < e
          group by i.name order by sum(i.qty) desc, i.name limit 5) x), '[]'::jsonb));
end $$;

grant execute on function set_material_cost(uuid,numeric), receive_purchase(uuid,text,text,jsonb,uuid,uuid), set_order_status(uuid,text), daily_report(uuid,date) to authenticated;
revoke execute on function set_material_cost(uuid,numeric), receive_purchase(uuid,text,text,jsonb,uuid,uuid), set_order_status(uuid,text), daily_report(uuid,date) from anon, public;

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.purchases;
  end if;
end $$;

commit;
