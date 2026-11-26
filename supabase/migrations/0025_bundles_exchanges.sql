-- Step 7 (part b): bundles / combos and exchanges. Additive. Rollback: 0025_bundles_exchanges_rollback.sql
-- Bundles: a menu item made of other menu items. Selling it deducts the components' stock. No bundle rows = nothing changes.
-- Exchanges: return items from a paid order (refund + optional restock) and open a new linked sale, in one step.
begin;
insert into public.capabilities(code, family, label_ar, label_en) values
  ('bundles','core','الباقات والكومبو','Bundles'),
  ('exchanges','retail','الاستبدال','Exchanges') on conflict (code) do nothing;
insert into public.business_presets(business_type, code)
select t.bt, 'bundles' from (values ('restaurant'),('cafe'),('clothing'),('perfume'),('supermarket'),('other')) t(bt) on conflict do nothing;
insert into public.business_presets(business_type, code)
select t.bt, 'exchanges' from (values ('clothing'),('perfume'),('supermarket'),('other')) t(bt) on conflict do nothing;

create table public.bundle_components (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  bundle_item_id uuid not null references public.menu_items(id) on delete cascade,
  component_item_id uuid not null references public.menu_items(id) on delete cascade,
  qty numeric(10,3) not null check (qty > 0 and qty <= 1000),
  created_at timestamptz not null default now(),
  unique (bundle_item_id, component_item_id),
  check (bundle_item_id <> component_item_id)
);
create index bundle_components_bundle on public.bundle_components (bundle_item_id);
create index bundle_components_component on public.bundle_components (component_item_id);
alter table public.bundle_components enable row level security;
create policy bundle_components_read on public.bundle_components for select using (is_member(tenant_id));
revoke all on public.bundle_components from anon, public, authenticated;
grant select on public.bundle_components to authenticated;
create trigger audit_bundle_components after insert or update or delete on public.bundle_components for each row execute function audit_trigger();

-- replace all components of one bundle (empty list = the item is a normal item again)
create or replace function public.set_bundle(p_item uuid, p_components jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare mi menu_items; ln jsonb; cid uuid; q numeric; n integer := 0; seen uuid[] := '{}';
begin
  select * into mi from menu_items where id = p_item for update;
  if mi.id is null or auth.uid() is null or not is_active_member(mi.tenant_id) or not is_tenant_admin(mi.tenant_id) then raise exception 'not allowed'; end if;
  if not feature_on(mi.tenant_id, 'bundles') then raise exception 'feature is off'; end if;
  if p_components is null or jsonb_typeof(p_components) <> 'array' or jsonb_array_length(p_components) > 20 then raise exception 'invalid components'; end if;
  if exists (select 1 from bundle_components where component_item_id = p_item) then raise exception 'this item is a part of another bundle'; end if;
  delete from bundle_components where bundle_item_id = p_item;
  for ln in select * from jsonb_array_elements(p_components) loop
    begin cid := (ln->>'item_id')::uuid; q := (ln->>'qty')::numeric; exception when others then raise exception 'invalid components'; end;
    if q is null or q <= 0 or q > 1000 or cid = p_item or cid = any(seen) then raise exception 'invalid components'; end if;
    if not exists (select 1 from menu_items where id = cid and tenant_id = mi.tenant_id) then raise exception 'invalid components'; end if;
    if exists (select 1 from bundle_components where bundle_item_id = cid) then raise exception 'a bundle cannot contain another bundle'; end if;
    seen := seen || cid;
    insert into bundle_components(tenant_id, bundle_item_id, component_item_id, qty) values (mi.tenant_id, p_item, cid, round(q, 3));
    n := n + 1;
  end loop;
  return n;
end $$;

-- stock an item uses: its own recipe / linked stock, or its components' when it is a bundle
create or replace function public.item_consumption(p_item uuid, p_qty numeric, p_recipes boolean)
returns table(material uuid, qty numeric) language sql stable security definer set search_path = public as $f$
  select x.m, sum(x.q) from (
    select ri.raw_material_id m, ri.qty * p_qty q from recipe_items ri where ri.menu_item_id = p_item and p_recipes
    union all
    select rm.id, p_qty from raw_materials rm where rm.product_id = p_item
    union all
    select ri.raw_material_id, ri.qty * bc.qty * p_qty from bundle_components bc
      join recipe_items ri on ri.menu_item_id = bc.component_item_id where bc.bundle_item_id = p_item and p_recipes
    union all
    select rm.id, bc.qty * p_qty from bundle_components bc
      join raw_materials rm on rm.product_id = bc.component_item_id where bc.bundle_item_id = p_item
  ) x group by x.m $f$;
revoke execute on function public.item_consumption(uuid, numeric, boolean) from anon, public, authenticated;

create or replace function public.order_consumption(p_order uuid, p_recipes boolean)
returns table(material uuid, qty numeric) language sql stable security definer set search_path = public as $f$
  select x.m, sum(x.q) from (
    select k.material m, k.qty q from order_items oi
      cross join lateral item_consumption(oi.menu_item_id, oi.qty::numeric, p_recipes) k where oi.order_id = p_order
  ) x group by x.m $f$;
revoke execute on function public.order_consumption(uuid, boolean) from anon, public, authenticated;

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

-- exchanges ---------------------------------------------------------------------------------------------
alter table public.orders add column exchange_of uuid references public.orders(id) on delete set null;
create table public.exchange_returns (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  order_id uuid not null references public.orders(id) on delete cascade,
  order_item_id uuid not null references public.order_items(id) on delete cascade,
  qty integer not null check (qty > 0),
  value numeric(12,2) not null check (value >= 0),
  restocked boolean not null default false,
  new_order_id uuid references public.orders(id) on delete set null,
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create index exchange_returns_order on public.exchange_returns (order_id);
alter table public.exchange_returns enable row level security;
create policy exchange_returns_read on public.exchange_returns for select using (is_tenant_admin(tenant_id));
revoke all on public.exchange_returns from anon, public, authenticated;
grant select on public.exchange_returns to authenticated;
create trigger audit_exchange_returns after insert or update or delete on public.exchange_returns for each row execute function audit_trigger();

-- Owner / manager. p_returns: [{order_item_id, qty}]. p_new_lines: same shape as create_order lines (may be empty: a plain return).
-- The returned share of what the customer paid is refunded with p_method; the new sale is a normal unpaid order linked by exchange_of.
-- p_restock puts the returned goods back in stock (only stock that was actually deducted for the sale). Same p_key twice returns the first result.
create or replace function public.exchange_order(p_order uuid, p_returns jsonb, p_new_lines jsonb, p_method text, p_restock boolean, p_key uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; ex orders; ln jsonb; oi order_items; q integer; got integer; retsum numeric := 0; paid numeric; val numeric; rem numeric;
        nw jsonb; nid uuid; rec boolean; rf jsonb; rid uuid; sold boolean; k record; done boolean := false; seen uuid[] := '{}'; ids uuid[] := '{}'; qs integer[] := '{}'; i integer;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not is_tenant_admin(o.tenant_id) then raise exception 'not allowed'; end if;
  if not feature_on(o.tenant_id, 'exchanges') then raise exception 'feature is off'; end if;
  if p_key is not null then
    select * into ex from orders where tenant_id = o.tenant_id and client_key = p_key;
    if ex.id is not null then return jsonb_build_object('new_order', ex.id, 'repeat', true); end if;
  end if;
  if o.paid_at is null or o.status = 'cancelled' then raise exception 'order is not paid'; end if;
  if p_method not in ('cash','card') then raise exception 'invalid payment method'; end if;
  if p_returns is null or jsonb_typeof(p_returns) <> 'array' or jsonb_array_length(p_returns) not between 1 and 50 then raise exception 'invalid returns'; end if;
  for ln in select * from jsonb_array_elements(p_returns) loop
    begin q := (ln->>'qty')::integer; exception when others then raise exception 'invalid returns'; end;
    select * into oi from order_items where id = nullif(ln->>'order_item_id', '')::uuid and order_id = p_order;
    if oi.id is null or q is null or q < 1 or oi.id = any(seen) then raise exception 'invalid returns'; end if;
    select coalesce(sum(qty), 0) into got from exchange_returns where order_item_id = oi.id;
    if got + q > oi.qty then raise exception 'return exceeds quantity sold'; end if;
    seen := seen || oi.id; ids := ids || oi.id; qs := qs || q;
    retsum := retsum + oi.unit_price * q;
  end loop;
  select coalesce(sum(amount), 0) into paid from payments where order_id = p_order;
  if paid <= 0 or o.total <= 0 then raise exception 'order is not paid'; end if;
  val := round(retsum * paid / o.total, 2);
  rem := paid - o.refunded_total;
  if val > rem then val := rem; end if;
  if val > 0 then
    rf := refund_order(p_order, val, p_method, 'تبديل', false);
  end if;
  nid := null;
  if p_new_lines is not null and jsonb_typeof(p_new_lines) = 'array' and jsonb_array_length(p_new_lines) > 0 then
    nw := create_order(o.tenant_id, o.table_label, 'تبديل عن طلب ' || o.number, p_new_lines, p_key);
    nid := (nw->>'id')::uuid;
    update orders set exchange_of = p_order where id = nid;
  end if;
  rec := has_tenant_module(o.tenant_id, 'recipes');
  sold := exists (select 1 from stock_movements where order_id = p_order and reason = 'sale');
  for i in 1 .. coalesce(array_length(ids, 1), 0) loop
    select * into oi from order_items where id = ids[i];
    done := false;
    if coalesce(p_restock, false) and sold then
      for k in select c.material m, c.qty d from item_consumption(oi.menu_item_id, qs[i]::numeric, rec) c order by c.material loop
        perform 1 from raw_materials where id = k.m for update;
        update raw_materials set stock = stock + k.d where id = k.m;
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, note, order_id, created_by)
          values (o.tenant_id, k.m, k.d, 'adjust', 'exchange:' || p_order, p_order, auth.uid());
        done := true;
      end loop;
    end if;
    insert into exchange_returns(tenant_id, order_id, order_item_id, qty, value, restocked, new_order_id)
      values (o.tenant_id, p_order, oi.id, qs[i], round(oi.unit_price * qs[i] * paid / o.total, 2), done, nid);
  end loop;
  return jsonb_build_object('new_order', nid, 'refunded', val, 'repeat', false);
end $$;

grant execute on function public.set_bundle(uuid, jsonb), public.exchange_order(uuid, jsonb, jsonb, text, boolean, uuid) to authenticated;
revoke execute on function public.set_bundle(uuid, jsonb), public.exchange_order(uuid, jsonb, jsonb, text, boolean, uuid) from anon, public;
commit;
