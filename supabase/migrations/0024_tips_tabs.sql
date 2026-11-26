-- Step 7 (food pack, part 2): tips and table tabs. Additive. Rollback: 0024_tips_tabs_rollback.sql
-- Tips live in their own table: never in payments, orders.total, tax or revenue, and not in the cash drawer expectation.
-- A table tab is the unpaid orders that share a table label; pay_table settles them in one go with the existing pay_order.
begin;
insert into public.capabilities(code, family, label_ar, label_en) values ('tips','food','البقشيش','Tips') on conflict (code) do nothing;
insert into public.business_presets(business_type, code)
select t.bt, 'tips' from (values ('restaurant'),('cafe')) t(bt) on conflict do nothing;

create table public.tips (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  order_id uuid not null references public.orders(id) on delete cascade,
  method text not null check (method in ('cash','card')),
  amount numeric(12,2) not null check (amount > 0 and amount <= 1000000),
  shift_id uuid references public.shifts(id),
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now(),
  unique (order_id)
);
create index tips_tenant_time on public.tips (tenant_id, created_at);
alter table public.tips enable row level security;
create policy tips_read on public.tips for select using (is_tenant_admin(tenant_id));
revoke all on public.tips from anon, public, authenticated;
grant select on public.tips to authenticated;
create trigger audit_tips after insert or update or delete on public.tips for each row execute function audit_trigger();

-- one tip per paid order; the same call again with the same amount is a no-op
create or replace function public.record_tip(p_order uuid, p_method text, p_amount numeric) returns void
language plpgsql security definer set search_path = public as $$
declare o orders; ex tips; sh uuid;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not feature_on(o.tenant_id, 'tips') then raise exception 'feature is off'; end if;
  if p_method not in ('cash','card') then raise exception 'invalid payment method'; end if;
  if p_amount is null or p_amount <= 0 or p_amount > 1000000 then raise exception 'invalid amount'; end if;
  if o.paid_at is null then raise exception 'order is not paid yet'; end if;
  select * into ex from tips where order_id = p_order;
  if ex.id is not null then
    if ex.amount = round(p_amount, 2) and ex.method = p_method then return; end if;
    raise exception 'tip already recorded';
  end if;
  select id into sh from shifts where tenant_id = o.tenant_id and closed_at is null order by opened_at desc limit 1;
  insert into tips(tenant_id, order_id, method, amount, shift_id) values (o.tenant_id, p_order, p_method, round(p_amount, 2), sh);
end $$;

create or replace function public.tip_report(p_tenant uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s timestamptz; e timestamptz;
begin
  if auth.uid() is null or not is_active_member(p_tenant) or not is_tenant_admin(p_tenant) then raise exception 'not allowed'; end if;
  s := coalesce(p_from, date '2000-01-01')::timestamp at time zone 'Africa/Cairo';
  e := (coalesce(p_to, date '2999-01-01') + 1)::timestamp at time zone 'Africa/Cairo';
  return jsonb_build_object(
    'total', (select coalesce(sum(amount), 0) from tips where tenant_id = p_tenant and created_at >= s and created_at < e),
    'cash', (select coalesce(sum(amount), 0) from tips where tenant_id = p_tenant and method = 'cash' and created_at >= s and created_at < e),
    'card', (select coalesce(sum(amount), 0) from tips where tenant_id = p_tenant and method = 'card' and created_at >= s and created_at < e),
    'count', (select count(*) from tips where tenant_id = p_tenant and created_at >= s and created_at < e));
end $$;

-- pay every unpaid, not cancelled order of one table with one method (all or nothing)
create or replace function public.pay_table(p_tenant uuid, p_table text, p_method text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0; sm numeric := 0; lbl text := nullif(trim(coalesce(p_table, '')), '');
begin
  perform require_order_access(p_tenant);
  if not feature_on(p_tenant, 'tables') then raise exception 'feature is off'; end if;
  if lbl is null then raise exception 'table is required'; end if;
  if p_method not in ('cash','card') then raise exception 'invalid payment method'; end if;
  for r in select id from orders where tenant_id = p_tenant and table_label = lbl and paid_at is null and status <> 'cancelled' order by number for update loop
    sm := sm + order_payable(r.id);
    perform pay_order(r.id, p_method);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'no open orders for this table'; end if;
  return jsonb_build_object('orders', n, 'paid', sm);
end $$;

grant execute on function public.record_tip(uuid, text, numeric), public.tip_report(uuid, date, date), public.pay_table(uuid, text, text) to authenticated;
revoke execute on function public.record_tip(uuid, text, numeric), public.tip_report(uuid, date, date), public.pay_table(uuid, text, text) from anon, public;
commit;
