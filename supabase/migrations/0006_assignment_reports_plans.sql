-- 0006: ticket assignment, reports summary, plan validation.

-- ---------- ticket assignment ----------
alter table public.support_tickets add column assigned_to uuid references auth.users(id) on delete set null;

-- Active staff who can work on tickets (names for the assignee picker). Support staff only.
create or replace function public.support_agents() returns table(user_id uuid, name text)
language sql stable security definer set search_path = public as $$
  select s.user_id, coalesce(nullif(trim(p.full_name), ''), split_part(p.email, '@', 1))
  from platform_staff s
  join profiles p on p.id = s.user_id
  left join platform_roles r on r.id = s.role_id
  where has_perm('support.view') and s.active and (s.is_owner or 'support.view' = any(r.permissions));
$$;

-- assigned_to may only point at an active staff member who has support.view
create or replace function public.check_ticket_assignee() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.assigned_to is distinct from old.assigned_to and new.assigned_to is not null then
    if not exists (
      select 1 from platform_staff s left join platform_roles r on r.id = s.role_id
      where s.user_id = new.assigned_to and s.active and (s.is_owner or 'support.view' = any(r.permissions))
    ) then raise exception 'assignee must be active support staff'; end if;
  end if;
  return new;
end $$;
create trigger ticket_assignee_check before update on support_tickets
  for each row execute function check_ticket_assignee();

-- ---------- plan validation ----------
alter table public.plans
  add constraint plan_code_format check (code ~ '^[a-z][a-z0-9_]{2,30}$'),
  add constraint plan_modules_known check (modules <@ array['cashier','inventory','recipes','purchasing','stocktake','central_warehouse','payroll']),
  add constraint plan_name_present check (length(trim(name)) > 0);
create or replace function public.plan_code_immutable() returns trigger
language plpgsql as $$
begin
  if new.code is distinct from old.code then raise exception 'plan code cannot change'; end if;
  return new;
end $$;
create trigger plans_code_immutable before update on plans for each row execute function plan_code_immutable();

-- ---------- reports ----------
create or replace function public.report_summary() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not has_perm('reports.view') then raise exception 'not allowed'; end if;
  select jsonb_build_object(
    'tenants_by_status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from tenants group by 1) x), '{}'),
    'subs_by_status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from subscriptions group by 1) x), '{}'),
    'tenants_by_plan', coalesce((select jsonb_object_agg(name, n) from (select p.name, count(*) n from subscriptions s join plans p on p.id = s.plan_id group by 1) x), '{}'),
    'mrr_provisional_egp', coalesce((select sum(p.price_egp) from subscriptions s join plans p on p.id = s.plan_id where s.status = 'active'), 0),
    'tickets_by_status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from support_tickets group by 1) x), '{}'),
    'open_unassigned_tickets', (select count(*) from support_tickets where status <> 'closed' and assigned_to is null),
    'accounts_by_status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from profiles group by 1) x), '{}'),
    'signups_by_month', coalesce((select jsonb_object_agg(m, n) from (select to_char(date_trunc('month', created_at), 'YYYY-MM') m, count(*) n from profiles where created_at > now() - interval '6 months' group by 1) x), '{}')
  ) into r;
  return r;
end $$;

grant execute on function support_agents, report_summary to authenticated;
revoke execute on function support_agents, report_summary from anon, public;
