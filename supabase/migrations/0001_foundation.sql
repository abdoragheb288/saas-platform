-- Foundation: platform owner/staff permissions, tenants, plans, subscriptions, audit.
-- All prices/limits are PROVISIONAL test values, not final offers.

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  full_name text,
  created_at timestamptz not null default now()
);

-- ---------- platform administration ----------
create table public.platform_roles (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  permissions text[] not null default '{}',
  created_at timestamptz not null default now(),
  constraint perms_valid check (permissions <@ array[
    'customers.view','customers.edit','subscriptions.view','subscriptions.edit',
    'plans.view','plans.edit','support.view','support.edit','reports.view','audit.view'])
);

create table public.platform_staff (
  user_id uuid primary key references auth.users(id) on delete cascade,
  is_owner boolean not null default false,
  role_id uuid references public.platform_roles(id),
  active boolean not null default true,
  invited_email text,
  created_at timestamptz not null default now(),
  constraint owner_or_role check (is_owner or role_id is not null)
);
create unique index one_owner on public.platform_staff ((true)) where is_owner;

-- Invitation by email: becomes staff when that user signs up/in (claimed via claim_staff_invite()).
create table public.staff_invites (
  email text primary key,
  role_id uuid not null references public.platform_roles(id),
  invited_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from platform_staff where user_id = auth.uid() and is_owner and active);
$$;

create or replace function public.has_perm(p text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(
    select 1 from platform_staff s left join platform_roles r on r.id = s.role_id
    where s.user_id = auth.uid() and s.active and (s.is_owner or p = any(r.permissions)));
$$;

create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from platform_staff where user_id = auth.uid() and active);
$$;

-- ---------- plans / tenants / subscriptions ----------
create table public.plans (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  price_egp numeric(12,2) not null check (price_egp >= 0),
  limits jsonb not null default '{}',
  modules text[] not null default '{}',
  provisional boolean not null default true,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.tenants (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) > 0),
  status text not null default 'active' check (status in ('active','suspended')),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create table public.tenant_members (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner','manager','staff')),
  created_at timestamptz not null default now(),
  primary key (tenant_id, user_id)
);

create table public.subscriptions (
  tenant_id uuid primary key references public.tenants(id) on delete cascade,
  plan_id uuid not null references public.plans(id),
  status text not null default 'trial' check (status in ('trial','active','past_due','canceled')),
  current_period_end timestamptz,
  notes text,
  updated_at timestamptz not null default now()
);

create table public.tenant_modules (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  module_code text not null,
  enabled boolean not null default true,
  primary key (tenant_id, module_code)
);

create table public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  opened_by uuid references auth.users(id) default auth.uid(),
  subject text not null,
  body text,
  status text not null default 'open' check (status in ('open','pending','closed')),
  created_at timestamptz not null default now()
);

-- Tenant business data sample: inventory items (proves isolation; first workflow module).
create table public.items (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null,
  unit text not null default 'unit',
  qty numeric(14,3) not null default 0,
  created_at timestamptz not null default now()
);

create or replace function public.is_member(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from tenant_members m join tenants x on x.id = m.tenant_id
    where m.tenant_id = t and m.user_id = auth.uid());
$$;
create or replace function public.is_active_member(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from tenant_members m join tenants x on x.id = m.tenant_id
    where m.tenant_id = t and m.user_id = auth.uid() and x.status = 'active');
$$;
create or replace function public.is_tenant_admin(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from tenant_members m join tenants x on x.id = m.tenant_id
    where m.tenant_id = t and m.user_id = auth.uid() and m.role in ('owner','manager') and x.status='active');
$$;

-- ---------- audit ----------
create table public.audit_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  actor_email text,
  action text not null,
  table_name text not null,
  row_id text,
  old_data jsonb,
  new_data jsonb
);

create or replace function public.audit_trigger() returns trigger
language plpgsql security definer set search_path = public as $$
declare rid text; o jsonb; n jsonb;
begin
  if tg_op <> 'INSERT' then o := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then n := to_jsonb(new); end if;
  rid := coalesce(n->>'id', n->>'user_id', n->>'tenant_id', n->>'email', o->>'id', o->>'user_id', o->>'tenant_id', o->>'email');
  insert into audit_log(actor, actor_email, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), (select email from profiles where id = auth.uid()), tg_op, tg_table_name, rid, o, n);
  return coalesce(new, old);
end $$;

create trigger audit_roles after insert or update or delete on platform_roles for each row execute function audit_trigger();
create trigger audit_staff after insert or update or delete on platform_staff for each row execute function audit_trigger();
create trigger audit_invites after insert or update or delete on staff_invites for each row execute function audit_trigger();
create trigger audit_plans after insert or update or delete on plans for each row execute function audit_trigger();
create trigger audit_tenants after insert or update or delete on tenants for each row execute function audit_trigger();
create trigger audit_subs after insert or update or delete on subscriptions for each row execute function audit_trigger();
create trigger audit_tmods after insert or update or delete on tenant_modules for each row execute function audit_trigger();
create trigger audit_tmembers after insert or update or delete on tenant_members for each row execute function audit_trigger();

-- audit rows can never be changed or deleted, by anyone via the API
create or replace function public.audit_immutable() returns trigger language plpgsql as $$
begin raise exception 'audit_log is append-only'; end $$;
create trigger audit_log_no_update before update or delete on audit_log for each row execute function audit_immutable();

-- ---------- RPCs (privileged flows) ----------
-- Create a business account: caller becomes its owner, on a trial of the given plan.
create or replace function public.create_tenant(p_name text, p_plan_code text default 'basic')
returns uuid language plpgsql security definer set search_path = public as $$
declare tid uuid; pid uuid;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  select id into pid from plans where code = p_plan_code and active;
  if pid is null then raise exception 'unknown plan'; end if;
  insert into tenants(name, created_by) values (p_name, auth.uid()) returning id into tid;
  insert into tenant_members(tenant_id, user_id, role) values (tid, auth.uid(), 'owner');
  insert into subscriptions(tenant_id, plan_id, status, current_period_end)
    values (tid, pid, 'trial', now() + interval '14 days');
  insert into tenant_modules(tenant_id, module_code)
    select tid, unnest(modules) from plans where id = pid;
  return tid;
end $$;

-- Only the owner can manage staff/roles.
create or replace function public.owner_set_staff(p_user uuid, p_role uuid, p_active boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'owner only'; end if;
  if exists(select 1 from platform_staff where user_id = p_user and is_owner) then
    raise exception 'cannot modify the owner';
  end if;
  insert into platform_staff(user_id, role_id, active) values (p_user, p_role, p_active)
  on conflict (user_id) do update set role_id = excluded.role_id, active = excluded.active;
end $$;

create or replace function public.owner_invite_staff(p_email text, p_role uuid)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid;
begin
  if not is_owner() then raise exception 'owner only'; end if;
  select id into uid from profiles where lower(email) = lower(p_email);
  if uid is not null then
    perform owner_set_staff(uid, p_role, true);
  else
    insert into staff_invites(email, role_id, invited_by) values (lower(p_email), p_role, auth.uid())
    on conflict (email) do update set role_id = excluded.role_id;
  end if;
end $$;

create or replace function public.claim_staff_invite() returns boolean
language plpgsql security definer set search_path = public as $$
declare inv staff_invites%rowtype; em text;
begin
  select email into em from profiles where id = auth.uid();
  select * into inv from staff_invites where email = lower(em);
  if not found then return false; end if;
  insert into platform_staff(user_id, role_id, invited_email) values (auth.uid(), inv.role_id, em)
    on conflict (user_id) do nothing;
  delete from staff_invites where email = inv.email;
  return true;
end $$;

-- Owner bootstrap. Fail closed: only the account whose CONFIRMED email equals
-- platform_config.owner_email may claim, and only while no owner exists.
-- platform_config is written only by the project admin (SQL editor / service role),
-- never through the API. If owner_email is unset, nobody can claim.
create table public.platform_config (
  singleton boolean primary key default true check (singleton),
  owner_email text
);
insert into public.platform_config(singleton) values (true);
alter table public.platform_config enable row level security;
revoke all on public.platform_config from anon, authenticated;

create or replace function public.claim_platform_owner() returns boolean
language plpgsql security definer set search_path = public as $$
declare cfg text; em text; confirmed timestamptz;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if exists(select 1 from platform_staff where is_owner) then return false; end if;
  select owner_email into cfg from platform_config;
  if cfg is null or length(trim(cfg)) = 0 then return false; end if;
  select email, email_confirmed_at into em, confirmed from auth.users where id = auth.uid();
  if confirmed is null or lower(em) <> lower(cfg) then return false; end if;
  insert into platform_staff(user_id, is_owner) values (auth.uid(), true);
  return true;
end $$;

-- profile creation on signup
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles(id, email, full_name) values (new.id, new.email, new.raw_user_meta_data->>'full_name');
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

-- ---------- Row Level Security ----------
alter table profiles enable row level security;
alter table platform_roles enable row level security;
alter table platform_staff enable row level security;
alter table staff_invites enable row level security;
alter table plans enable row level security;
alter table tenants enable row level security;
alter table tenant_members enable row level security;
alter table subscriptions enable row level security;
alter table tenant_modules enable row level security;
alter table support_tickets enable row level security;
alter table items enable row level security;
alter table audit_log enable row level security;

create policy profiles_self on profiles for select using (id = auth.uid() or is_staff());
create policy profiles_update_self on profiles for update using (id = auth.uid()) with check (id = auth.uid());

create policy roles_read on platform_roles for select using (is_staff());
-- role writes: owner only
create policy roles_write on platform_roles for all using (is_owner()) with check (is_owner());

create policy staff_read on platform_staff for select using (user_id = auth.uid() or is_owner());
create policy invites_read on staff_invites for select using (is_owner());
-- no direct writes to staff/invites: only owner RPCs (no insert/update/delete policies)

create policy plans_read on plans for select using (auth.uid() is not null and (active or has_perm('plans.view')));
create policy plans_ins on plans for insert with check (has_perm('plans.edit'));
create policy plans_upd on plans for update using (has_perm('plans.edit')) with check (has_perm('plans.edit'));

create policy tenants_read on tenants for select using (is_member(id) or has_perm('customers.view'));
create policy tenants_upd_admin on tenants for update using (has_perm('customers.edit')) with check (has_perm('customers.edit'));
create policy tenants_upd_owner on tenants for update using (is_tenant_admin(id)) with check (is_tenant_admin(id) and status = 'active');

create policy members_read on tenant_members for select using (user_id = auth.uid() or is_member(tenant_id) or has_perm('customers.view'));
create policy members_write on tenant_members for all using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));

create policy subs_read on subscriptions for select using (is_member(tenant_id) or has_perm('subscriptions.view') or has_perm('customers.view'));
create policy subs_write on subscriptions for update using (has_perm('subscriptions.edit')) with check (has_perm('subscriptions.edit'));

create policy tmods_read on tenant_modules for select using (is_member(tenant_id) or has_perm('customers.view'));
create policy tmods_write on tenant_modules for all using (has_perm('subscriptions.edit')) with check (has_perm('subscriptions.edit'));

create policy tickets_read on support_tickets for select using (is_member(tenant_id) or has_perm('support.view'));
create policy tickets_ins on support_tickets for insert with check (is_active_member(tenant_id));
create policy tickets_upd on support_tickets for update using (has_perm('support.edit')) with check (has_perm('support.edit'));

create policy items_all on items for all using (is_active_member(tenant_id)) with check (is_active_member(tenant_id));

create policy audit_read on audit_log for select using (has_perm('audit.view'));
-- audit_view permission: owner implicit; staff only if granted 'audit.view'.

-- Tighten API surface: authenticated only, no anon.
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
revoke insert, update, delete on platform_staff, staff_invites, audit_log from authenticated;
grant execute on function create_tenant, owner_set_staff, owner_invite_staff, claim_staff_invite, claim_platform_owner to authenticated;
revoke execute on function create_tenant, owner_set_staff, owner_invite_staff, claim_staff_invite, claim_platform_owner from anon, public;

-- Provisional seed plans (values from research draft; NOT final prices).
insert into plans(code,name,price_egp,limits,modules) values
 ('basic','أساسي',399,'{"branches":1,"users":3,"prep_screens":2}','{cashier,inventory}'),
 ('operations','تشغيل',799,'{"branches":1,"users":10,"items":5000}','{cashier,inventory,recipes,purchasing,stocktake}'),
 ('business','أعمال',1299,'{"branches":3,"employees":25}','{cashier,inventory,recipes,purchasing,stocktake,central_warehouse,payroll}');

revoke all on public.platform_config from anon, authenticated;
