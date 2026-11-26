-- Step 6 (part 1): expenses. Additive. Rollback: 0022_expenses_rollback.sql
-- Money paid out of the business (rent, wages, utilities...). Kept apart from sales and the cash drawer ledger.
begin;
insert into public.capabilities(code, family, label_ar, label_en) values ('expenses','core','المصروفات','Expenses') on conflict (code) do nothing;
insert into public.business_presets(business_type, code)
select t.bt, 'expenses' from (values ('restaurant'),('cafe'),('clothing'),('perfume'),('supermarket'),('other')) t(bt) on conflict do nothing;

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  amount numeric(14,2) not null check (amount > 0 and amount <= 1000000000),
  category text not null check (length(trim(category)) between 1 and 40),
  note text check (note is null or length(note) <= 200),
  spent_on date not null default ((now() at time zone 'Africa/Cairo')::date),
  client_key uuid,
  voided_at timestamptz,
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create unique index expenses_client_key on public.expenses (tenant_id, client_key) where client_key is not null;
create index expenses_tenant_day on public.expenses (tenant_id, spent_on desc);
alter table public.expenses enable row level security;
create policy expenses_read on public.expenses for select using (is_tenant_admin(tenant_id));
revoke all on public.expenses from anon, public, authenticated;
grant select on public.expenses to authenticated;
create trigger audit_expenses after insert or update or delete on public.expenses for each row execute function audit_trigger();

create or replace function public.record_expense(p_tenant uuid, p_amount numeric, p_category text, p_note text default null, p_day date default null, p_key uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare id uuid;
begin
  if auth.uid() is null or not is_active_member(p_tenant) or not is_tenant_admin(p_tenant) then raise exception 'not allowed'; end if;
  if not feature_on(p_tenant, 'expenses') then raise exception 'feature is off'; end if;
  if p_key is not null then select e.id into id from expenses e where e.tenant_id = p_tenant and e.client_key = p_key; if id is not null then return id; end if; end if;
  if p_amount is null or p_amount <= 0 or p_amount > 1000000000 then raise exception 'invalid amount'; end if;
  if p_category is null or length(trim(p_category)) not between 1 and 40 then raise exception 'invalid category'; end if;
  insert into expenses(tenant_id, amount, category, note, spent_on, client_key)
    values (p_tenant, round(p_amount, 2), trim(p_category), nullif(trim(p_note), ''), coalesce(p_day, (now() at time zone 'Africa/Cairo')::date), p_key) returning expenses.id into id;
  return id;
end $$;

create or replace function public.void_expense(p_expense uuid) returns void
language plpgsql security definer set search_path = public as $$
declare x expenses;
begin
  select * into x from expenses where id = p_expense for update;
  if x.id is null or auth.uid() is null or not is_active_member(x.tenant_id) or not is_tenant_admin(x.tenant_id) then raise exception 'not allowed'; end if;
  if not feature_on(x.tenant_id, 'expenses') then raise exception 'feature is off'; end if;
  update expenses set voided_at = coalesce(voided_at, now()) where id = p_expense;
end $$;

-- totals per category and overall for a date range (voided rows excluded)
create or replace function public.expense_report(p_tenant uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if auth.uid() is null or not is_active_member(p_tenant) or not is_tenant_admin(p_tenant) then raise exception 'not allowed'; end if;
  select jsonb_build_object(
    'total', coalesce(sum(amount), 0),
    'count', count(*),
    'by_category', coalesce((select jsonb_agg(jsonb_build_object('category', c.category, 'total', c.t) order by c.t desc, c.category)
       from (select category, sum(amount) t from expenses where tenant_id = p_tenant and voided_at is null
             and spent_on between coalesce(p_from, date '2000-01-01') and coalesce(p_to, date '2999-01-01') group by category) c), '[]'::jsonb))
  into r from expenses where tenant_id = p_tenant and voided_at is null
    and spent_on between coalesce(p_from, date '2000-01-01') and coalesce(p_to, date '2999-01-01');
  return r;
end $$;

grant execute on function record_expense(uuid, numeric, text, text, date, uuid), void_expense(uuid), expense_report(uuid, date, date) to authenticated;
revoke execute on function record_expense(uuid, numeric, text, text, date, uuid), void_expense(uuid), expense_report(uuid, date, date) from anon, public;
commit;
