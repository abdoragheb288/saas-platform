-- Undo for 0025_bundles_exchanges.sql. Restores order_consumption (0013) and set_order_status (0015) exactly, then drops what 0025 added.
-- Data lost: bundle definitions, exchange records, the exchange link on orders. Stock, refunds and paid orders stay as they are.
begin;
create or replace function public.order_consumption(p_order uuid, p_recipes boolean)
returns table(material uuid, qty numeric) language sql stable security definer set search_path = public as $f$
  select x.m, sum(x.q) from (
    select ri.raw_material_id m, ri.qty * oi.qty q from order_items oi
      join recipe_items ri on ri.menu_item_id = oi.menu_item_id where oi.order_id = p_order and p_recipes
    union all
    select rm.id, oi.qty::numeric from order_items oi
      join raw_materials rm on rm.product_id = oi.menu_item_id where oi.order_id = p_order
  ) x group by x.m $f$;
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
                 and not exists (select 1 from raw_materials rm where rm.product_id = oi.menu_item_id)) then cok := false; end if;
      insert into order_costs(order_id, tenant_id, cost_total, complete) values (p_order, o.tenant_id, round(ctot, 2), cok)
        on conflict (order_id) do nothing;
    end if;
    update orders set status = p_status where id = p_order;
  end if;
end $$;
drop function if exists public.exchange_order(uuid, jsonb, jsonb, text, boolean, uuid);
drop function if exists public.set_bundle(uuid, jsonb);
drop function if exists public.item_consumption(uuid, numeric, boolean);
drop table if exists public.exchange_returns;
alter table public.orders drop column exchange_of;
drop table if exists public.bundle_components;
delete from public.business_presets where code in ('bundles','exchanges');
delete from public.tenant_features where code in ('bundles','exchanges');
delete from public.capabilities where code in ('bundles','exchanges');
commit;
