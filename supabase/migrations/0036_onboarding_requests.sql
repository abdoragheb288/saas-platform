-- 0036: new-account onboarding data, the attar (عطارة) business type, and manual subscription requests.
-- No payment gateway exists: a request is recorded and the platform admin approves it by hand.
-- Additive except two CHECK lists that are widened by one value. Rollback: 0036_onboarding_requests_rollback.sql
begin;

-- 1. business type: add 'attar' (same feature set as supermarket: weighed goods, batches, expiry)
alter table public.tenant_settings drop constraint if exists tenant_settings_business_type_check;
alter table public.tenant_settings add constraint tenant_settings_business_type_check check (business_type in ('restaurant','cafe','clothing','perfume','supermarket','attar','other'));
alter table public.business_presets drop constraint if exists business_presets_business_type_check;
alter table public.business_presets add constraint business_presets_business_type_check check (business_type in ('restaurant','cafe','clothing','perfume','supermarket','attar','other'));
insert into public.business_presets(business_type, code)
select 'attar', code from public.business_presets where business_type = 'supermarket'
on conflict do nothing;
create or replace function public.create_tenant(p_name text, p_plan_code text, p_business_type text)
returns uuid language plpgsql security definer set search_path = public as $$
declare tid uuid;
begin
  if p_business_type not in ('restaurant','cafe','clothing','perfume','supermarket','attar','other') then
    raise exception 'unknown business type';
  end if;
  tid := public.create_tenant(p_name, p_plan_code);
  update tenant_settings set business_type = p_business_type where tenant_id = tid;
  return tid;
end $$;

-- 2. onboarding answers of a business
create table public.tenant_profile (
  tenant_id uuid primary key references public.tenants(id) on delete cascade,
  city text, phone text, tax_number text,
  branches_count integer not null default 1 check (branches_count between 1 and 200),
  branch_names text[] not null default '{}',
  onboarded_at timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.tenant_profile enable row level security;
create policy tenant_profile_read on public.tenant_profile for select using (is_member(tenant_id) or has_perm('customers.view'));
create trigger audit_tprofile after insert or update or delete on public.tenant_profile for each row execute function audit_trigger();

create or replace function public.save_onboarding(p_tenant uuid, p_city text, p_phone text, p_branches integer, p_tax text, p_branch_names text[])
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not exists (select 1 from tenant_members m where m.tenant_id = p_tenant and m.user_id = auth.uid() and m.role = 'owner' and m.active) or not is_approved() then
    raise exception 'owner only';
  end if;
  if length(coalesce(p_city,'')) > 80 or length(coalesce(p_phone,'')) > 30 or length(coalesce(p_tax,'')) > 40 then raise exception 'value too long'; end if;
  insert into tenant_profile(tenant_id, city, phone, tax_number, branches_count, branch_names, onboarded_at)
  values (p_tenant, nullif(btrim(coalesce(p_city,'')),''), nullif(btrim(coalesce(p_phone,'')),''), nullif(btrim(coalesce(p_tax,'')),''),
          greatest(1, coalesce(p_branches,1)), coalesce(p_branch_names,'{}'), now())
  on conflict (tenant_id) do update set city = excluded.city, phone = excluded.phone, tax_number = excluded.tax_number,
    branches_count = excluded.branches_count, branch_names = excluded.branch_names, onboarded_at = coalesce(tenant_profile.onboarded_at, now()), updated_at = now();
end $$;

-- 3. subscription requests (manual approval, no payment)
create table public.subscription_requests (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('upgrade','new')),
  tenant_id uuid references public.tenants(id) on delete set null,
  requested_by uuid references auth.users(id) on delete set null,
  name text, phone text, email text, business_type text,
  plan_code text not null check (length(plan_code) between 1 and 40),
  message text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  decision_note text, decided_by uuid references auth.users(id) on delete set null, decided_at timestamptz,
  created_at timestamptz not null default now()
);
create index subscription_requests_status on public.subscription_requests(status, created_at desc);
alter table public.subscription_requests enable row level security;
-- platform side reads everything; a business reads only its own requests. Nobody writes directly.
create policy subreq_read on public.subscription_requests for select using (has_perm('subscriptions.view') or (tenant_id is not null and is_tenant_admin(tenant_id)));
create trigger audit_subreq after insert or update or delete on public.subscription_requests for each row execute function audit_trigger();

create or replace function public.request_plan_upgrade(p_tenant uuid, p_plan_code text, p_phone text, p_note text)
returns uuid language plpgsql security definer set search_path = public as $$
declare rid uuid;
begin
  if auth.uid() is null or not exists (select 1 from tenant_members m where m.tenant_id = p_tenant and m.user_id = auth.uid() and m.role = 'owner' and m.active) or not is_approved() then
    raise exception 'owner only';
  end if;
  if not exists (select 1 from plans where code = p_plan_code and active) then raise exception 'unknown plan'; end if;
  if exists (select 1 from subscription_requests where tenant_id = p_tenant and status = 'pending') then raise exception 'a request is already pending'; end if;
  if length(coalesce(p_note,'')) > 500 or length(coalesce(p_phone,'')) > 30 then raise exception 'value too long'; end if;
  insert into subscription_requests(kind, tenant_id, requested_by, phone, plan_code, message, name, email)
  values ('upgrade', p_tenant, auth.uid(), nullif(btrim(coalesce(p_phone,'')),''), p_plan_code, nullif(btrim(coalesce(p_note,'')),''),
          (select name from tenants where id = p_tenant), (select email from profiles where id = auth.uid()))
  returning id into rid;
  return rid;
end $$;

-- public landing site: no login. Validated, size-limited and throttled per email and phone.
create or replace function public.request_subscription(p_name text, p_phone text, p_email text, p_type text, p_plan_code text, p_message text)
returns uuid language plpgsql security definer set search_path = public as $$
declare rid uuid; e text := lower(btrim(coalesce(p_email,''))); ph text := btrim(coalesce(p_phone,''));
begin
  if length(btrim(coalesce(p_name,''))) < 2 or length(p_name) > 100 then raise exception 'invalid name'; end if;
  if ph !~ '^[0-9+ ]{8,20}$' then raise exception 'invalid phone'; end if;
  if e <> '' and (e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(e) > 120) then raise exception 'invalid email'; end if;
  if coalesce(p_type,'') not in ('restaurant','cafe','clothing','perfume','supermarket','attar','other') then raise exception 'invalid business type'; end if;
  if not exists (select 1 from plans where code = p_plan_code and active) then raise exception 'unknown plan'; end if;
  if length(coalesce(p_message,'')) > 500 then raise exception 'message too long'; end if;
  if (select count(*) from subscription_requests where kind = 'new' and created_at > now() - interval '1 day' and (phone = ph or (e <> '' and email = e))) >= 3 then
    raise exception 'too many requests';
  end if;
  if (select count(*) from subscription_requests where kind = 'new' and created_at > now() - interval '1 hour') >= 60 then
    raise exception 'busy, try later';
  end if;
  insert into subscription_requests(kind, name, phone, email, business_type, plan_code, message)
  values ('new', btrim(p_name), ph, nullif(e,''), p_type, p_plan_code, nullif(btrim(coalesce(p_message,'')),''))
  returning id into rid;
  return rid;
end $$;

-- platform admin decides. Approval of an upgrade moves the business to the plan; its status is left as it is.
create or replace function public.decide_plan_request(p_id uuid, p_approve boolean, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare r subscription_requests;
begin
  if not has_perm('subscriptions.edit') then raise exception 'not allowed'; end if;
  select * into r from subscription_requests where id = p_id for update;
  if r.id is null then raise exception 'request not found'; end if;
  if r.status <> 'pending' then raise exception 'already decided'; end if;
  if p_approve and r.kind = 'upgrade' and r.tenant_id is not null then
    update subscriptions set plan_id = (select id from plans where code = r.plan_code), updated_at = now() where tenant_id = r.tenant_id;
    if not found then raise exception 'no subscription for this business'; end if;
  end if;
  update subscription_requests set status = case when p_approve then 'approved' else 'rejected' end,
    decision_note = nullif(btrim(coalesce(p_note,'')),''), decided_by = auth.uid(), decided_at = now() where id = p_id;
end $$;

revoke execute on function public.save_onboarding(uuid, text, text, integer, text, text[]), public.request_plan_upgrade(uuid, text, text, text),
  public.decide_plan_request(uuid, boolean, text), public.request_subscription(text, text, text, text, text, text) from anon, public;
grant execute on function public.save_onboarding(uuid, text, text, integer, text, text[]), public.request_plan_upgrade(uuid, text, text, text),
  public.decide_plan_request(uuid, boolean, text) to authenticated;
grant execute on function public.request_subscription(text, text, text, text, text, text) to anon, authenticated;
commit;
