-- Step 4 (part 4): store credit and gift cards. One ledger per account, balance = sum.
-- Credit is a payment method of its own: it is NOT cash and NOT card, so it never counts as money collected.
-- Rollback: 0019_credit_rollback.sql (refuses to run while any credit payment or refund exists).
begin;

create table public.credit_accounts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  kind text not null check (kind in ('customer','gift_card')),
  customer_id uuid references public.customers(id) on delete restrict,
  code text check (code is null or length(code) between 4 and 40),
  name text not null check (length(trim(name)) between 1 and 80),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check ((kind = 'customer') = (customer_id is not null)),
  check ((kind = 'gift_card') = (code is not null))
);
create unique index credit_accounts_customer on public.credit_accounts (customer_id) where customer_id is not null;
create unique index credit_accounts_code on public.credit_accounts (tenant_id, code) where code is not null;

create table public.credit_ledger (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  account_id uuid not null references public.credit_accounts(id) on delete cascade,
  delta numeric(12,2) not null check (delta <> 0),
  reason text not null check (reason in ('topup','payment','refund','adjust')),
  order_id uuid references public.orders(id) on delete set null,
  method text check (method is null or method in ('cash','card')),
  shift_id uuid references public.shifts(id),
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create index credit_ledger_account on public.credit_ledger (account_id);
create index credit_ledger_tenant_time on public.credit_ledger (tenant_id, created_at);

alter table public.credit_accounts enable row level security;
alter table public.credit_ledger enable row level security;
create policy credit_accounts_read on public.credit_accounts for select using (is_member(tenant_id));
create policy credit_ledger_read on public.credit_ledger for select using (is_member(tenant_id));
revoke all on public.credit_accounts, public.credit_ledger from anon, public, authenticated;
grant select on public.credit_accounts, public.credit_ledger to authenticated;
create trigger audit_credit_accounts after insert or update or delete on public.credit_accounts for each row execute function audit_trigger();

-- widen the method checks (look the constraint up by definition: 0009 created the orders one inline)
do $$
declare r record;
begin
  for r in select c.conrelid::regclass::text as tbl, c.conname from pg_constraint c
    where c.contype = 'c' and c.conrelid in ('public.orders'::regclass, 'public.payments'::regclass, 'public.refunds'::regclass)
      and pg_get_constraintdef(c.oid) like '%method%' and pg_get_constraintdef(c.oid) like '%cash%' and pg_get_constraintdef(c.oid) not like '%paid_at%' loop
    execute format('alter table %s drop constraint %I', r.tbl, r.conname);
  end loop;
end $$;
alter table public.orders add constraint orders_payment_method_check check (payment_method in ('cash','card','credit'));
alter table public.payments add constraint payments_method_check check (method in ('cash','card','credit'));
alter table public.refunds add constraint refunds_method_check check (method in ('cash','card','credit'));
alter table public.payments add column credit_account_id uuid references public.credit_accounts(id);
alter table public.payments add constraint payments_credit_account check ((method = 'credit') = (credit_account_id is not null));
alter table public.refunds add column credit_account_id uuid references public.credit_accounts(id);
alter table public.refunds add constraint refunds_credit_account check ((method = 'credit') = (credit_account_id is not null));

-- Open or top up an account. A customer account is created on first use; a gift card needs a code.
-- p_method is how the customer paid for the credit (cash or card, outside the app); cash top-ups count in the shift's expected cash.
create or replace function public.issue_credit(p_tenant uuid, p_kind text, p_customer uuid, p_code text, p_name text, p_amount numeric, p_method text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare acc credit_accounts; sh uuid; bal numeric; amt numeric;
begin
  perform require_order_access(p_tenant);
  if p_kind not in ('customer','gift_card') or p_amount is null or p_amount <= 0 or p_amount > 1000000 then raise exception 'invalid amount'; end if;
  if p_method not in ('cash','card') then raise exception 'invalid payment'; end if;
  amt := round(p_amount, 2);
  if p_kind = 'customer' then
    if not exists (select 1 from customers where id = p_customer and tenant_id = p_tenant and active) then raise exception 'customer not found'; end if;
    select * into acc from credit_accounts where customer_id = p_customer for update;
    if acc.id is null then
      insert into credit_accounts(tenant_id, kind, customer_id, name) select p_tenant, 'customer', id, name from customers where id = p_customer returning * into acc;
    end if;
  else
    if p_code is null or length(trim(p_code)) < 4 then raise exception 'invalid code'; end if;
    select * into acc from credit_accounts where tenant_id = p_tenant and code = trim(p_code) for update;
    if acc.id is null then
      insert into credit_accounts(tenant_id, kind, code, name) values (p_tenant, 'gift_card', trim(p_code), left(coalesce(nullif(trim(p_name), ''), 'Gift card'), 80)) returning * into acc;
    end if;
  end if;
  if not acc.active then raise exception 'credit account not found'; end if;
  select id into sh from shifts where tenant_id = p_tenant and closed_at is null order by opened_at desc limit 1;
  insert into credit_ledger(tenant_id, account_id, delta, reason, method, shift_id) values (p_tenant, acc.id, amt, 'topup', p_method, sh);
  select coalesce(sum(delta), 0) into bal from credit_ledger where account_id = acc.id;
  return jsonb_build_object('account', acc.id, 'balance', bal);
end $$;

-- Balance of one account (anyone in the business). A gift card is found by code.
create or replace function public.credit_balance(p_tenant uuid, p_customer uuid, p_code text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare acc credit_accounts;
begin
  perform require_order_access(p_tenant);
  if p_customer is not null then
    select * into acc from credit_accounts where tenant_id = p_tenant and customer_id = p_customer;
  else
    select * into acc from credit_accounts where tenant_id = p_tenant and code = trim(coalesce(p_code, ''));
  end if;
  if acc.id is null or not acc.active then return jsonb_build_object('account', null, 'balance', 0); end if;
  return jsonb_build_object('account', acc.id, 'name', acc.name, 'balance', (select coalesce(sum(delta), 0) from credit_ledger where account_id = acc.id));
end $$;

-- Refund part or all of a paid order as credit (owner/manager). Same limits as refund_order; never restocks.
create or replace function public.refund_to_credit(p_order uuid, p_amount numeric, p_account uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; paid numeric; acc credit_accounts; sh uuid; rid uuid := gen_random_uuid();
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not is_tenant_admin(o.tenant_id) then raise exception 'not allowed'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'invalid refund'; end if;
  if p_reason is null or length(trim(p_reason)) = 0 or length(p_reason) > 100 then raise exception 'refund reason required'; end if;
  select * into acc from credit_accounts where id = p_account and tenant_id = o.tenant_id and active for update;
  if acc.id is null then raise exception 'credit account not found'; end if;
  select coalesce(sum(amount), 0) into paid from payments where order_id = p_order;
  if paid = 0 then raise exception 'order is not paid'; end if;
  p_amount := round(p_amount, 2);
  if o.refunded_total + p_amount > paid then raise exception 'refund exceeds payment'; end if;
  select id into sh from shifts where tenant_id = o.tenant_id and closed_at is null order by opened_at desc limit 1;
  insert into refunds(id, tenant_id, order_id, method, amount, reason, restock, shift_id, credit_account_id)
    values (rid, o.tenant_id, p_order, 'credit', p_amount, trim(p_reason), false, sh, acc.id);
  update orders set refunded_total = refunded_total + p_amount where id = p_order;
  insert into credit_ledger(tenant_id, account_id, delta, reason, order_id, shift_id) values (o.tenant_id, acc.id, p_amount, 'refund', p_order, sh);
  return jsonb_build_object('id', rid, 'refunded_total', o.refunded_total + p_amount, 'balance', (select coalesce(sum(delta), 0) from credit_ledger where account_id = acc.id));
end $$;

-- Owner/manager correction (either sign, never below zero).
create or replace function public.adjust_credit(p_account uuid, p_delta numeric)
returns numeric language plpgsql security definer set search_path = public as $$
declare acc credit_accounts; bal numeric;
begin
  select * into acc from credit_accounts where id = p_account for update;
  if acc.id is null then raise exception 'credit account not found'; end if;
  perform require_order_access(acc.tenant_id);
  if not is_tenant_admin(acc.tenant_id) then raise exception 'not allowed'; end if;
  if p_delta is null or p_delta = 0 or abs(p_delta) > 1000000 then raise exception 'invalid amount'; end if;
  select coalesce(sum(delta), 0) into bal from credit_ledger where account_id = acc.id;
  if bal + p_delta < 0 then raise exception 'not enough credit'; end if;
  insert into credit_ledger(tenant_id, account_id, delta, reason) values (acc.tenant_id, acc.id, round(p_delta, 2), 'adjust');
  return bal + round(p_delta, 2);
end $$;

-- Credit report for a day (Cairo time): top-ups by how they were paid, credit spent and refunded, total owed to customers.
create or replace function public.report_credit(p_tenant uuid, p_day date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s timestamptz; e timestamptz;
begin
  perform require_order_access(p_tenant);
  p_day := coalesce(p_day, (now() at time zone 'Africa/Cairo')::date);
  s := p_day::timestamp at time zone 'Africa/Cairo';
  e := (p_day + 1)::timestamp at time zone 'Africa/Cairo';
  return jsonb_build_object('day', p_day,
    'topup_cash', (select coalesce(sum(delta), 0) from credit_ledger where tenant_id = p_tenant and reason = 'topup' and method = 'cash' and created_at >= s and created_at < e),
    'topup_card', (select coalesce(sum(delta), 0) from credit_ledger where tenant_id = p_tenant and reason = 'topup' and method = 'card' and created_at >= s and created_at < e),
    'credit_used', (select coalesce(-sum(delta), 0) from credit_ledger where tenant_id = p_tenant and reason = 'payment' and created_at >= s and created_at < e),
    'credit_refunded', (select coalesce(sum(delta), 0) from credit_ledger where tenant_id = p_tenant and reason = 'refund' and created_at >= s and created_at < e),
    'outstanding', (select coalesce(sum(b), 0) from (select sum(delta) b from credit_ledger where tenant_id = p_tenant group by account_id having sum(delta) > 0) x));
end $$;

create or replace function public.pay_order_split(p_order uuid, p_lines jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare acc credit_accounts; bal numeric; o orders; due numeric; sm numeric := 0; ln jsonb; a numeric; mth text; sh uuid; big text; bigamt numeric := -1; s tenant_settings; paid numeric;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if o.status = 'cancelled' then raise exception 'order is cancelled'; end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 4 then raise exception 'invalid payment'; end if;
  for ln in select * from jsonb_array_elements(p_lines) loop
    begin a := (ln->>'amount')::numeric; exception when others then raise exception 'invalid payment'; end;
    mth := ln->>'method';
    if mth not in ('cash','card','credit') or a is null or a <= 0 then raise exception 'invalid payment'; end if;
    if mth = 'credit' and nullif(ln->>'account_id', '') is null then raise exception 'invalid payment'; end if;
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
    if mth = 'credit' then
      select * into acc from credit_accounts where id = (ln->>'account_id')::uuid and tenant_id = o.tenant_id and active for update;
      if acc.id is null then raise exception 'credit account not found'; end if;
      select coalesce(sum(delta), 0) into bal from credit_ledger where account_id = acc.id;
      if bal < a then raise exception 'not enough credit'; end if;
      insert into payments(tenant_id, order_id, method, amount, shift_id, credit_account_id) values (o.tenant_id, p_order, mth, a, sh, acc.id);
      insert into credit_ledger(tenant_id, account_id, delta, reason, order_id, shift_id) values (o.tenant_id, acc.id, -a, 'payment', p_order, sh);
    else
      insert into payments(tenant_id, order_id, method, amount, shift_id) values (o.tenant_id, p_order, mth, a, sh);
    end if;
    if a > bigamt or (a = bigamt and mth = 'cash') then big := mth; bigamt := a; end if;
  end loop;
  update orders set payment_method = big, paid_at = now(), paid_by = auth.uid(),
    tax_amount = case when s.tax_rate = 0 then 0
                      when s.tax_inclusive then round(due * s.tax_rate / (100 + s.tax_rate), 2)
                      else round(due - (total - discount_amount), 2) end
    where id = p_order;
  return jsonb_build_object('paid', sm, 'repeat', false);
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
    - (select coalesce(sum(amount), 0) from refunds where shift_id = p_shift and method = 'cash')
    + (select coalesce(sum(delta), 0) from credit_ledger where shift_id = p_shift and method = 'cash' and delta > 0);
  update shifts set closed_at = now(), closed_by = auth.uid(), expected_cash = exp, counted_cash = round(p_counted, 2),
    note = nullif(trim(coalesce(p_note, '')), '') where id = p_shift;
  return jsonb_build_object('expected', exp, 'counted', round(p_counted, 2), 'difference', round(p_counted, 2) - exp, 'repeat', false);
end $$;


grant execute on function public.issue_credit(uuid,text,uuid,text,text,numeric,text), public.credit_balance(uuid,uuid,text),
  public.refund_to_credit(uuid,numeric,uuid,text), public.adjust_credit(uuid,numeric), public.report_credit(uuid,date) to authenticated;
revoke execute on function public.issue_credit(uuid,text,uuid,text,text,numeric,text), public.credit_balance(uuid,uuid,text),
  public.refund_to_credit(uuid,numeric,uuid,text), public.adjust_credit(uuid,numeric), public.report_credit(uuid,date) from anon, public;
commit;
