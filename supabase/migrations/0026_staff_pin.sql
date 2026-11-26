-- Step 6: staff PIN + manager approval. Additive. Rollback: 0026_staff_pin_rollback.sql
-- Each person can set their own PIN (hash only). A cashier who needs more than the discount cap, or a refund,
-- asks an owner/manager to approve with that manager's PIN. The approval is single use, tied to one order, and lasts 5 minutes.
-- Wrong PINs are rate limited: 5 misses lock that PIN for 5 minutes. Nothing changes until someone uses it.
begin;
insert into public.capabilities(code, family, label_ar, label_en) values ('pin','core','رقم سري للموظفين والموافقات','Staff PIN and approvals') on conflict (code) do nothing;
insert into public.business_presets(business_type, code)
select t.bt, 'pin' from (values ('restaurant'),('cafe'),('clothing'),('perfume'),('supermarket'),('other')) t(bt) on conflict do nothing;

create table public.staff_pins (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  pin_hash text not null,
  failed integer not null default 0,
  locked_until timestamptz,
  updated_at timestamptz not null default now(),
  primary key (tenant_id, user_id)
);
alter table public.staff_pins enable row level security;
revoke all on public.staff_pins from anon, public, authenticated;

create table public.pin_approvals (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  approver_id uuid not null references auth.users(id),
  requested_by uuid not null references auth.users(id),
  action text not null check (action in ('discount','refund')),
  order_id uuid not null references public.orders(id) on delete cascade,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now()
);
create index pin_approvals_order on public.pin_approvals (order_id);
alter table public.pin_approvals enable row level security;
create policy pin_approvals_read on public.pin_approvals for select using (is_tenant_admin(tenant_id));
revoke all on public.pin_approvals from anon, public, authenticated;
grant select on public.pin_approvals to authenticated;
create trigger audit_pin_approvals after insert or update or delete on public.pin_approvals for each row execute function audit_trigger();

create or replace function public.set_my_pin(p_tenant uuid, p_pin text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if auth.uid() is null or not is_active_member(p_tenant) then raise exception 'not allowed'; end if;
  if not feature_on(p_tenant, 'pin') then raise exception 'feature is off'; end if;
  if p_pin is null or p_pin !~ '^[0-9]{4,6}$' then raise exception 'invalid pin'; end if;
  insert into staff_pins(tenant_id, user_id, pin_hash) values (p_tenant, auth.uid(), crypt(p_pin, gen_salt('bf')))
    on conflict (tenant_id, user_id) do update set pin_hash = excluded.pin_hash, failed = 0, locked_until = null, updated_at = now();
  return true;
end $$;

create or replace function public.has_my_pin(p_tenant uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from staff_pins where tenant_id = p_tenant and user_id = auth.uid());
$$;

-- owners / managers who have a PIN, so the cashier can pick who approves
create or replace function public.list_approvers(p_tenant uuid) returns table(user_id uuid, label text, role text)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not is_active_member(p_tenant) then raise exception 'not allowed'; end if;
  return query select m.user_id, split_part(u.email, '@', 1), m.role
    from tenant_members m join staff_pins p on p.tenant_id = m.tenant_id and p.user_id = m.user_id join auth.users u on u.id = m.user_id
    where m.tenant_id = p_tenant and m.role in ('owner','manager') order by m.role, 2;
end $$;

-- returns {ok:true, approval} or {ok:false, reason: 'wrong_pin' | 'locked' | 'no_pin'}; a miss is counted (so it returns, it does not raise)
create or replace function public.request_approval(p_order uuid, p_action text, p_approver uuid, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare o orders; sp staff_pins; aid uuid;
begin
  select * into o from orders where id = p_order;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not feature_on(o.tenant_id, 'pin') then raise exception 'feature is off'; end if;
  if p_action not in ('discount','refund') then raise exception 'invalid action'; end if;
  if not exists (select 1 from tenant_members where tenant_id = o.tenant_id and user_id = p_approver and role in ('owner','manager')) then raise exception 'not allowed'; end if;
  select * into sp from staff_pins where tenant_id = o.tenant_id and user_id = p_approver for update;
  if sp.user_id is null then return jsonb_build_object('ok', false, 'reason', 'no_pin'); end if;
  if sp.locked_until is not null and sp.locked_until > now() then return jsonb_build_object('ok', false, 'reason', 'locked'); end if;
  if p_pin is null or crypt(p_pin, sp.pin_hash) <> sp.pin_hash then
    update staff_pins set locked_until = case when failed + 1 >= 5 then now() + interval '5 minutes' else null end,
      failed = case when failed + 1 >= 5 then 0 else failed + 1 end
      where tenant_id = o.tenant_id and user_id = p_approver;
    return jsonb_build_object('ok', false, 'reason', case when sp.failed + 1 >= 5 then 'locked' else 'wrong_pin' end);
  end if;
  update staff_pins set failed = 0, locked_until = null where tenant_id = o.tenant_id and user_id = p_approver;
  insert into pin_approvals(tenant_id, approver_id, requested_by, action, order_id, expires_at)
    values (o.tenant_id, p_approver, auth.uid(), p_action, p_order, now() + interval '5 minutes') returning id into aid;
  return jsonb_build_object('ok', true, 'approval', aid);
end $$;

create or replace function public.use_approval(p_approval uuid, p_order uuid, p_action text) returns uuid
language plpgsql security definer set search_path = public as $$
declare a pin_approvals;
begin
  select * into a from pin_approvals where id = p_approval for update;
  if a.id is null or a.order_id <> p_order or a.action <> p_action or a.requested_by <> auth.uid() or a.used_at is not null or a.expires_at < now() then
    raise exception 'approval is not valid';
  end if;
  update pin_approvals set used_at = now() where id = a.id;
  return a.approver_id;
end $$;

-- discount above the cashier cap, with a manager's approval
create or replace function public.apply_discount_approved(p_order uuid, p_kind text, p_value numeric, p_reason text, p_approval uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; amt numeric; ap uuid;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not feature_on(o.tenant_id, 'pin') then raise exception 'feature is off'; end if;
  if o.status = 'cancelled' then raise exception 'order is cancelled'; end if;
  if o.paid_at is not null then raise exception 'order already paid'; end if;
  if p_kind not in ('percent','amount') or p_value is null or p_value <= 0 then raise exception 'invalid discount'; end if;
  if p_reason is null or length(trim(p_reason)) = 0 or length(p_reason) > 100 then raise exception 'discount reason required'; end if;
  if p_kind = 'percent' and p_value > 100 then raise exception 'invalid discount'; end if;
  amt := case when p_kind = 'percent' then round(o.total * p_value / 100, 2) else round(p_value, 2) end;
  if amt > o.total then raise exception 'invalid discount'; end if;
  ap := use_approval(p_approval, p_order, 'discount');
  update orders set discount_amount = amt, discount_reason = trim(p_reason), discount_by = ap where id = p_order;
  return jsonb_build_object('discount', amt, 'payable', order_payable(p_order));
end $$;

-- a refund started by any cashier, approved by a manager's PIN
create or replace function public.refund_order_approved(p_order uuid, p_amount numeric, p_method text, p_reason text, p_restock boolean, p_approval uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; ap uuid; r jsonb;
begin
  select * into o from orders where id = p_order;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not feature_on(o.tenant_id, 'pin') then raise exception 'feature is off'; end if;
  ap := use_approval(p_approval, p_order, 'refund');
  perform set_config('app.approved_refund', p_order::text, true);
  r := refund_order(p_order, p_amount, p_method, p_reason, coalesce(p_restock, false));
  perform set_config('app.approved_refund', '', true);
  return r;
end $$;

-- refund_order: same as 0015, plus the approved path set by refund_order_approved above
create or replace function public.refund_order(p_order uuid, p_amount numeric, p_method text, p_reason text, p_restock boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; paid numeric; rid uuid := gen_random_uuid(); sh uuid; mv record; restocked boolean := false;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not is_tenant_admin(o.tenant_id) and coalesce(current_setting('app.approved_refund', true), '') <> p_order::text then raise exception 'not allowed'; end if;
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

revoke execute on function public.set_my_pin(uuid, text), public.has_my_pin(uuid), public.list_approvers(uuid), public.request_approval(uuid, text, uuid, text),
  public.use_approval(uuid, uuid, text), public.apply_discount_approved(uuid, text, numeric, text, uuid), public.refund_order_approved(uuid, numeric, text, text, boolean, uuid) from anon, public;
grant execute on function public.set_my_pin(uuid, text), public.has_my_pin(uuid), public.list_approvers(uuid), public.request_approval(uuid, text, uuid, text),
  public.apply_discount_approved(uuid, text, numeric, text, uuid), public.refund_order_approved(uuid, numeric, text, text, boolean, uuid) to authenticated;
revoke execute on function public.use_approval(uuid, uuid, text) from authenticated;
commit;
