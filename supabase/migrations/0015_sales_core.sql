-- 0015 sales core: split payments, order discount, tax, refunds (restock is a per-refund choice), shifts,
-- report v2. Additive: orders keep total, paid_at and payment_method (payment_method mirrors the main payment).
-- Existing paid orders get one payment row each. Undo: 0015_sales_core_rollback.sql.
begin;

alter table public.tenant_settings
  add column cashier_discount_cap numeric(5,2) not null default 10 check (cashier_discount_cap between 0 and 100),
  add column tax_inclusive boolean not null default true;

alter table public.orders
  add column discount_amount numeric(12,2) not null default 0 check (discount_amount >= 0),
  add column discount_reason text check (discount_reason is null or length(discount_reason) <= 100),
  add column discount_by uuid references auth.users(id),
  add column tax_amount numeric(12,2) not null default 0 check (tax_amount >= 0),
  add column refunded_total numeric(12,2) not null default 0 check (refunded_total >= 0);
alter table public.order_costs add column reversed boolean not null default false;

create table public.shifts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  branch_id uuid references public.branches(id),
  opened_by uuid references auth.users(id) default auth.uid(),
  opened_at timestamptz not null default now(),
  opening_cash numeric(12,2) not null check (opening_cash >= 0),
  closed_at timestamptz,
  closed_by uuid references auth.users(id),
  expected_cash numeric(12,2),
  counted_cash numeric(12,2) check (counted_cash is null or counted_cash >= 0),
  note text check (note is null or length(note) <= 200)
);
create unique index shifts_one_open on public.shifts (tenant_id, coalesce(branch_id, '00000000-0000-0000-0000-000000000000'::uuid)) where closed_at is null;

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  branch_id uuid references public.branches(id),
  order_id uuid not null references public.orders(id) on delete cascade,
  method text not null check (method in ('cash','card')),
  amount numeric(12,2) not null check (amount > 0),
  shift_id uuid references public.shifts(id),
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create index payments_tenant_time on public.payments (tenant_id, created_at);
create index payments_order on public.payments (order_id);

create table public.refunds (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  branch_id uuid references public.branches(id),
  order_id uuid not null references public.orders(id) on delete cascade,
  method text not null check (method in ('cash','card')),
  amount numeric(12,2) not null check (amount > 0),
  reason text not null check (length(reason) between 1 and 100),
  restock boolean not null default false,
  shift_id uuid references public.shifts(id),
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create index refunds_tenant_time on public.refunds (tenant_id, created_at);

create trigger payments_branch before insert on public.payments for each row execute function public.set_default_branch();
create trigger refunds_branch before insert on public.refunds for each row execute function public.set_default_branch();
create trigger shifts_branch before insert on public.shifts for each row execute function public.set_default_branch();

-- existing paid orders: one payment row each (amount = total; no discount or tax existed before)
insert into public.payments(tenant_id, branch_id, order_id, method, amount, created_by, created_at)
  select tenant_id, branch_id, id, payment_method, total, paid_by, paid_at from public.orders
  where paid_at is not null and total > 0;

alter table public.payments enable row level security;
alter table public.refunds enable row level security;
alter table public.shifts enable row level security;
create policy pay_read on payments for select using (is_active_member(tenant_id));
create policy ref_read on refunds for select using (is_tenant_admin(tenant_id));
create policy shift_read on shifts for select using (is_active_member(tenant_id));
revoke all on payments, refunds, shifts from anon, public, authenticated;
grant select on payments, refunds, shifts to authenticated;
create trigger audit_payments after insert or update or delete on payments for each row execute function audit_trigger();
create trigger audit_refunds after insert or update or delete on refunds for each row execute function audit_trigger();
create trigger audit_shifts after insert or update or delete on shifts for each row execute function audit_trigger();

-- what the customer owes: subtotal - discount, plus tax when the shop adds tax on top (tax_inclusive = false)
create or replace function public.order_payable(p_order uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select round((o.total - o.discount_amount) *
    case when s.tax_inclusive or s.tax_rate = 0 then 1 else 1 + s.tax_rate / 100 end, 2)
  from orders o join tenant_settings s on s.tenant_id = o.tenant_id where o.id = p_order $$;
revoke execute on function public.order_payable(uuid) from anon, public, authenticated;

-- discount on an unpaid order: 'percent' or 'amount', reason required. Cashiers are capped by the owner's setting.
create or replace function public.apply_discount(p_order uuid, p_kind text, p_value numeric, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; amt numeric; cap numeric;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if o.status = 'cancelled' then raise exception 'order is cancelled'; end if;
  if o.paid_at is not null then raise exception 'order already paid'; end if;
  if p_kind not in ('percent','amount') or p_value is null or p_value < 0 then raise exception 'invalid discount'; end if;
  if p_value > 0 and (p_reason is null or length(trim(p_reason)) = 0 or length(p_reason) > 100) then raise exception 'discount reason required'; end if;
  amt := case p_kind when 'percent' then round(o.total * least(p_value, 100) / 100, 2) else p_value end;
  if p_kind = 'percent' and p_value > 100 then raise exception 'invalid discount'; end if;
  if amt > o.total then raise exception 'invalid discount'; end if;
  if not is_tenant_admin(o.tenant_id) then
    select cashier_discount_cap into cap from tenant_settings where tenant_id = o.tenant_id;
    if o.total > 0 and amt * 100 > cap * o.total then raise exception 'discount above your limit'; end if;
  end if;
  update orders set discount_amount = amt, discount_reason = case when amt = 0 then null else trim(p_reason) end,
    discount_by = case when amt = 0 then null else auth.uid() end where id = p_order;
  return jsonb_build_object('discount', amt, 'payable', order_payable(p_order));
end $$;

-- split payment: lines [{method, amount}] must add up exactly to what is owed. Retry-safe once paid.
create or replace function public.pay_order_split(p_order uuid, p_lines jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o orders; due numeric; sm numeric := 0; ln jsonb; a numeric; mth text; sh uuid; big text; bigamt numeric := -1; s tenant_settings; paid numeric;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if o.status = 'cancelled' then raise exception 'order is cancelled'; end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 4 then raise exception 'invalid payment'; end if;
  for ln in select * from jsonb_array_elements(p_lines) loop
    begin a := (ln->>'amount')::numeric; exception when others then raise exception 'invalid payment'; end;
    mth := ln->>'method';
    if mth not in ('cash','card') or a is null or a <= 0 then raise exception 'invalid payment'; end if;
    sm := sm + round(a, 2);
  end loop;
  if o.paid_at is not null then
    select coalesce(sum(amount), 0) into paid from payments where order_id = p_order;
    if paid = sm then return jsonb_build_object('paid', paid, 'repeat', true); end if;
    raise exception 'order already paid';
  end if;
  due := order_payable(p_order);
  if due <= 0 then raise exception 'nothing to pay'; end if;
  if sm <> due then raise exception 'payment does not match the amount due'; end if;
  select * into s from tenant_settings where tenant_id = o.tenant_id;
  select id into sh from shifts where tenant_id = o.tenant_id and closed_at is null order by opened_at desc limit 1;
  for ln in select * from jsonb_array_elements(p_lines) loop
    a := round((ln->>'amount')::numeric, 2); mth := ln->>'method';
    insert into payments(tenant_id, order_id, method, amount, shift_id) values (o.tenant_id, p_order, mth, a, sh);
    if a > bigamt or (a = bigamt and mth = 'cash') then big := mth; bigamt := a; end if;
  end loop;
  update orders set payment_method = big, paid_at = now(), paid_by = auth.uid(),
    tax_amount = case when s.tax_rate = 0 then 0
                      when s.tax_inclusive then round(due * s.tax_rate / (100 + s.tax_rate), 2)
                      else round(due - (total - discount_amount), 2) end
    where id = p_order;
  return jsonb_build_object('paid', sm, 'repeat', false);
end $$;

-- old one-method call keeps working: pays the full amount due with that method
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
  perform pay_order_split(p_order, jsonb_build_array(jsonb_build_object('method', p_method, 'amount', order_payable(p_order))));
end $$;

-- refund money back (owner/manager). restock = put the sold stock back; allowed only when the order is refunded in full
-- and only once. A restocked order's cost snapshot stops counting toward profit.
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

-- cash drawer shifts. One open shift per branch. Expected cash = opening + cash payments - cash refunds in the shift.
create or replace function public.open_shift(p_tenant uuid, p_opening numeric) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid;
begin
  perform require_order_access(p_tenant);
  if p_opening is null or p_opening < 0 then raise exception 'invalid amount'; end if;
  select id into sid from shifts where tenant_id = p_tenant and closed_at is null limit 1;
  if sid is not null then return sid; end if;
  insert into shifts(tenant_id, opening_cash) values (p_tenant, round(p_opening, 2)) returning id into sid;
  return sid;
end $$;

create or replace function public.close_shift(p_shift uuid, p_counted numeric, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare sh shifts; exp numeric;
begin
  select * into sh from shifts where id = p_shift for update;
  if sh.id is null then raise exception 'not allowed'; end if;
  perform require_order_access(sh.tenant_id);
  if sh.opened_by is distinct from auth.uid() and not is_tenant_admin(sh.tenant_id) then raise exception 'not allowed'; end if;
  if p_counted is null or p_counted < 0 then raise exception 'invalid amount'; end if;
  if sh.closed_at is not null then
    return jsonb_build_object('expected', sh.expected_cash, 'counted', sh.counted_cash, 'difference', sh.counted_cash - sh.expected_cash, 'repeat', true);
  end if;
  exp := sh.opening_cash
    + (select coalesce(sum(amount), 0) from payments where shift_id = p_shift and method = 'cash')
    - (select coalesce(sum(amount), 0) from refunds where shift_id = p_shift and method = 'cash');
  update shifts set closed_at = now(), closed_by = auth.uid(), expected_cash = exp, counted_cash = round(p_counted, 2),
    note = nullif(trim(coalesce(p_note, '')), '') where id = p_shift;
  return jsonb_build_object('expected', exp, 'counted', round(p_counted, 2), 'difference', round(p_counted, 2) - exp, 'repeat', false);
end $$;

-- report v2: money actually collected and returned on the day (Cairo time), from payments and refunds
create or replace function public.report_v2(p_tenant uuid, p_day date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s timestamptz; e timestamptz; r jsonb;
begin
  perform require_order_access(p_tenant);
  p_day := coalesce(p_day, (now() at time zone 'Africa/Cairo')::date);
  s := p_day::timestamp at time zone 'Africa/Cairo';
  e := (p_day + 1)::timestamp at time zone 'Africa/Cairo';
  select jsonb_build_object(
    'day', p_day,
    'cash_in', coalesce(sum(amount) filter (where method = 'cash'), 0),
    'card_in', coalesce(sum(amount) filter (where method = 'card'), 0)
  ) into r from payments where tenant_id = p_tenant and created_at >= s and created_at < e;
  r := r || (select jsonb_build_object(
    'cash_out', coalesce(sum(amount) filter (where method = 'cash'), 0),
    'card_out', coalesce(sum(amount) filter (where method = 'card'), 0),
    'refund_count', count(*)) from refunds where tenant_id = p_tenant and created_at >= s and created_at < e and is_tenant_admin(p_tenant));
  r := r || (select jsonb_build_object(
    'discounts', coalesce(sum(discount_amount), 0), 'tax', coalesce(sum(tax_amount), 0))
    from orders where tenant_id = p_tenant and paid_at >= s and paid_at < e);
  r := r || jsonb_build_object('open_shift', (select jsonb_build_object('id', id, 'opened_at', opened_at, 'opening_cash', opening_cash)
    from shifts where tenant_id = p_tenant and closed_at is null limit 1));
  return r;
end $$;

-- cancelling a paid order is allowed once it is fully refunded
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

grant execute on function apply_discount(uuid,text,numeric,text), pay_order_split(uuid,jsonb), pay_order(uuid,text),
  refund_order(uuid,numeric,text,text,boolean), open_shift(uuid,numeric), close_shift(uuid,numeric,text),
  report_v2(uuid,date), set_order_status(uuid,text) to authenticated;
revoke execute on function apply_discount(uuid,text,numeric,text), pay_order_split(uuid,jsonb), pay_order(uuid,text),
  refund_order(uuid,numeric,text,text,boolean), open_shift(uuid,numeric), close_shift(uuid,numeric,text),
  report_v2(uuid,date), set_order_status(uuid,text) from anon, public;

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.payments, public.shifts;
  end if;
end $$;

commit;
