-- Rollback of 0026 staff PIN. Restores refund_order from 0015 and drops everything added.
begin;
drop function if exists public.refund_order_approved(uuid, numeric, text, text, boolean, uuid);
drop function if exists public.apply_discount_approved(uuid, text, numeric, text, uuid);
drop function if exists public.use_approval(uuid, uuid, text);
drop function if exists public.request_approval(uuid, text, uuid, text);
drop function if exists public.list_approvers(uuid);
drop function if exists public.has_my_pin(uuid);
drop function if exists public.set_my_pin(uuid, text);
drop table if exists public.pin_approvals;
drop table if exists public.staff_pins;
delete from public.business_presets where code = 'pin';
delete from public.tenant_features where code = 'pin';
delete from public.capabilities where code = 'pin';
create or replace function public.refund_order(p_order uuid, p_amount numeric, p_method text, p_reason text, p_restock boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; paid numeric; rid uuid := gen_random_uuid(); sh uuid; mv record; restocked boolean := false;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not is_tenant_admin(o.tenant_id) then raise exception 'not allowed'; end if;
  if p_method not in ('cash','card') or p_amount is null or p_amount <= 0 then raise exception 'invalid refund'; end if;
  if p_reason is null or length(trim(p_reason)) = 0 or length(p_reason) > 100 then raise exception 'refund reason required'; end if;
  select coalesce(sum(amount), 0) into paid from payments where order_id = p_order;
  if paid = 0 then raise exception 'order is not paid'; end if;
  p_amount := round(p_amount, 2);
  if o.refunded_total + p_amount > paid then raise exception 'refund exceeds payment'; end if;
  if p_restock then
    if o.refunded_total + p_amount <> paid then raise exception 'restock needs a full refund'; end if;
    if exists (select 1 from refunds where order_id = p_order and restock) then raise exception 'already restocked'; end if;
  end if;
  select id into sh from shifts where tenant_id = o.tenant_id and closed_at is null order by opened_at desc limit 1;
  insert into refunds(id, tenant_id, order_id, method, amount, reason, restock, shift_id)
    values (rid, o.tenant_id, p_order, p_method, p_amount, trim(p_reason), coalesce(p_restock, false), sh);
  update orders set refunded_total = refunded_total + p_amount where id = p_order;
  if p_restock then
    perform 1 from raw_materials where id in (select raw_material_id from stock_movements where order_id = p_order and reason = 'sale') order by id for update;
    for mv in select raw_material_id m, -sum(delta) q from stock_movements where order_id = p_order and reason = 'sale' group by raw_material_id loop
      if mv.q > 0 then
        update raw_materials set stock = stock + mv.q where id = mv.m;
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, note, order_id, created_by)
          values (o.tenant_id, mv.m, mv.q, 'adjust', 'refund:' || rid, p_order, auth.uid());
        restocked := true;
      end if;
    end loop;
    update order_costs set reversed = true where order_id = p_order;
  end if;
  return jsonb_build_object('id', rid, 'refunded_total', o.refunded_total + p_amount, 'restocked', restocked);
end $$;
commit;
