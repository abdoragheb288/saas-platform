-- Undo for 0013_inventory_core.sql: restores the 0010 set_order_status and the 0009 daily_report, drops what 0013 added.
-- Stock, recipes, orders and movements are untouched (only the new columns and tables go).
begin;
create or replace function public.set_order_status(p_order uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare o orders; prev text; r record;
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
    if p_status = 'preparing' and has_tenant_module(o.tenant_id, 'inventory') and has_tenant_module(o.tenant_id, 'recipes') then
      perform 1 from raw_materials where id in (select ri.raw_material_id from order_items oi
              join recipe_items ri on ri.menu_item_id = oi.menu_item_id where oi.order_id = p_order) order by id for update;
      for r in select rm.id m, rm.name nm, rm.stock st, sum(ri.qty * oi.qty) d
               from order_items oi join recipe_items ri on ri.menu_item_id = oi.menu_item_id
               join raw_materials rm on rm.id = ri.raw_material_id
               where oi.order_id = p_order group by rm.id, rm.name, rm.stock order by rm.id loop
        if r.st < r.d then raise exception 'insufficient stock: %', r.nm; end if;
      end loop;
      for r in select ri.raw_material_id m, sum(ri.qty * oi.qty) d
               from order_items oi join recipe_items ri on ri.menu_item_id = oi.menu_item_id
               where oi.order_id = p_order group by ri.raw_material_id order by ri.raw_material_id loop
        update raw_materials set stock = stock - r.d where id = r.m;
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, order_id, created_by)
          values (o.tenant_id, r.m, -r.d, 'sale', p_order, auth.uid());
      end loop;
    end if;
    update orders set status = p_status where id = p_order;
  end if;
end $$;

create or replace function public.daily_report(p_tenant uuid, p_day date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s timestamptz; e timestamptz; r jsonb;
begin
  perform require_order_access(p_tenant);
  p_day := coalesce(p_day, (now() at time zone 'Africa/Cairo')::date); -- null means today in Cairo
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
  return r || jsonb_build_object('top_items', coalesce((
    select jsonb_agg(jsonb_build_object('name', x.name, 'qty', x.q) order by x.q desc, x.name)
    from (select i.name, sum(i.qty)::int q from order_items i join orders o on o.id = i.order_id
          where o.tenant_id = p_tenant and o.paid_at >= s and o.paid_at < e
          group by i.name order by sum(i.qty) desc, i.name limit 5) x), '[]'::jsonb));
end $$;

grant execute on function set_order_status(uuid,text), daily_report(uuid,date) to authenticated;
revoke execute on function set_order_status(uuid,text), daily_report(uuid,date) from anon, public;
drop function if exists public.set_material_cost(uuid, numeric);
drop function if exists public.receive_purchase(uuid, text, text, jsonb, uuid, uuid);
drop function if exists public.order_consumption(uuid, boolean);
drop table if exists public.order_costs, public.purchase_items, public.purchases, public.material_costs, public.suppliers;
drop trigger if exists raw_materials_product_guard on public.raw_materials;
drop function if exists public.raw_material_product_same_tenant();
drop index if exists public.raw_materials_product;
alter table public.raw_materials drop column if exists product_id, drop column if exists kind;
commit;
