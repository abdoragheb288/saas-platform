-- Undo for 0015_sales_core.sql. Restores the 0013 set_order_status and the 0009 pay_order,
-- drops everything 0015 added. Orders, stock and costs are untouched; refund restock movements
-- (reason 'adjust', note starting 'refund:') stay as normal stock history.
-- Payment, refund and shift rows are dropped: take a backup first if any were created after the migration.
begin;
drop function if exists public.report_v2(uuid, date);
drop function if exists public.close_shift(uuid, numeric, text);
drop function if exists public.open_shift(uuid, numeric);
drop function if exists public.refund_order(uuid, numeric, text, text, boolean);
drop function if exists public.pay_order_split(uuid, jsonb);
drop function if exists public.apply_discount(uuid, text, numeric, text);
drop function if exists public.order_payable(uuid);

create or replace function public.pay_order(p_order uuid, p_method text) returns void
language plpgsql security definer set search_path = public as $$
declare o orders;
begin
  if p_method not in ('cash','card') then raise exception 'invalid payment method'; end if;
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if o.status = 'cancelled' then raise exception 'order is cancelled'; end if;
  if o.paid_at is not null then
    if o.payment_method = p_method then return; end if;
    raise exception 'order already paid';
  end if;
  update orders set payment_method = p_method, paid_at = now(), paid_by = auth.uid() where id = p_order;
end $$;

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

drop table if exists public.refunds;
drop table if exists public.payments;
drop table if exists public.shifts;
alter table public.order_costs drop column if exists reversed;
alter table public.orders drop column if exists discount_amount, drop column if exists discount_reason,
  drop column if exists discount_by, drop column if exists tax_amount, drop column if exists refunded_total;
alter table public.tenant_settings drop column if exists cashier_discount_cap, drop column if exists tax_inclusive;
grant execute on function set_order_status(uuid,text), pay_order(uuid,text) to authenticated;
commit;
