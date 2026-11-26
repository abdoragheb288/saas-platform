-- Undo for 0019_credit.sql. Restores pay_order_split and close_shift exactly as in 0015, narrows the method checks, drops the credit tables.
-- REFUSES to run while any credit payment, credit refund or credit-paid order exists, because that money history would be lost.
-- Credit balances held by customers are lost on rollback: export credit_ledger first if any exists.
begin;
do $$
begin
  if exists (select 1 from payments where method = 'credit') or exists (select 1 from refunds where method = 'credit')
     or exists (select 1 from orders where payment_method = 'credit') then
    raise exception 'rollback refused: credit payments or refunds exist';
  end if;
end $$;
drop function if exists public.report_credit(uuid, date);
drop function if exists public.adjust_credit(uuid, numeric);
drop function if exists public.refund_to_credit(uuid, numeric, uuid, text);
drop function if exists public.credit_balance(uuid, uuid, text);
drop function if exists public.issue_credit(uuid, text, uuid, text, text, numeric, text);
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

alter table public.payments drop constraint if exists payments_credit_account;
alter table public.refunds drop constraint if exists refunds_credit_account;
alter table public.payments drop column if exists credit_account_id;
alter table public.refunds drop column if exists credit_account_id;
alter table public.orders drop constraint if exists orders_payment_method_check;
alter table public.payments drop constraint if exists payments_method_check;
alter table public.refunds drop constraint if exists refunds_method_check;
alter table public.orders add constraint orders_payment_method_check check (payment_method in ('cash','card'));
alter table public.payments add constraint payments_method_check check (method in ('cash','card'));
alter table public.refunds add constraint refunds_method_check check (method in ('cash','card'));
drop table if exists public.credit_ledger;
drop table if exists public.credit_accounts;
commit;
