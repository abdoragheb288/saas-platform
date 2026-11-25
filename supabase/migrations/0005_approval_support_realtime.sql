-- 0005: owner approval of new accounts (replaces email activation), support unread counts,
-- sender names, realtime publication.

-- ---------- account approval ----------
alter table public.profiles
  add column status text not null default 'pending' check (status in ('pending','approved','rejected')),
  add column decided_by uuid references auth.users(id),
  add column decided_at timestamptz;
-- everyone who exists before this migration keeps working
update public.profiles set status = 'approved', decided_at = now();

-- users may edit only their display name, never their own approval status
revoke update on public.profiles from authenticated;
grant update (full_name) on public.profiles to authenticated;

create or replace function public.is_approved() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from profiles where id = auth.uid() and status = 'approved');
$$;

-- a rejected/pending account has no tenant access at all, whatever memberships it holds
create or replace function public.is_member(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_approved() and exists(select 1 from tenant_members m join tenants x on x.id = m.tenant_id
    where m.tenant_id = t and m.user_id = auth.uid());
$$;
create or replace function public.is_active_member(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_approved() and exists(select 1 from tenant_members m join tenants x on x.id = m.tenant_id
    where m.tenant_id = t and m.user_id = auth.uid() and x.status = 'active');
$$;
create or replace function public.is_tenant_admin(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_approved() and exists(select 1 from tenant_members m join tenants x on x.id = m.tenant_id
    where m.tenant_id = t and m.user_id = auth.uid() and m.role in ('owner','manager') and x.status='active');
$$;

create or replace function public.create_tenant(p_name text, p_plan_code text default 'basic')
returns uuid language plpgsql security definer set search_path = public as $$
declare tid uuid; pid uuid;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if not is_approved() then raise exception 'account not approved'; end if;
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

-- Staff invite claim: confirmed email AND owner-approved account. An address that merely
-- registered the invited email stays pending until the owner approves it.
create or replace function public.claim_staff_invite() returns boolean
language plpgsql security definer set search_path = public as $$
declare inv staff_invites%rowtype; em text; confirmed timestamptz;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if not is_approved() then return false; end if;
  select email, email_confirmed_at into em, confirmed from auth.users where id = auth.uid();
  if confirmed is null or em is null then return false; end if;
  select * into inv from staff_invites where email = lower(em);
  if not found then return false; end if;
  insert into platform_staff(user_id, role_id, invited_email) values (auth.uid(), inv.role_id, lower(em))
    on conflict (user_id) do nothing;
  delete from staff_invites where email = inv.email;
  return true;
end $$;

create or replace function public.owner_invite_staff(p_email text, p_role uuid)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid;
begin
  if not is_owner() then raise exception 'owner only'; end if;
  select u.id into uid from auth.users u join profiles p on p.id = u.id
    where lower(u.email) = lower(p_email) and u.email_confirmed_at is not null and p.status = 'approved';
  if uid is not null then
    perform owner_set_staff(uid, p_role, true);
  else
    insert into staff_invites(email, role_id, invited_by) values (lower(p_email), p_role, auth.uid())
    on conflict (email) do update set role_id = excluded.role_id;
  end if;
end $$;

-- Owner (or staff with customers.edit) approves / rejects an account.
-- An address with a pending staff invite can only be approved by the owner.
create or replace function public.decide_account(p_user uuid, p_status text)
returns void language plpgsql security definer set search_path = public as $$
declare em text;
begin
  if p_status not in ('approved','rejected','pending') then raise exception 'bad status'; end if;
  if not has_perm('customers.edit') then raise exception 'not allowed'; end if;
  if exists(select 1 from platform_staff where user_id = p_user and is_owner) then
    raise exception 'cannot modify the owner';
  end if;
  select lower(email) into em from profiles where id = p_user;
  if em is null then raise exception 'unknown account'; end if;
  if p_status = 'approved' and exists(select 1 from staff_invites where email = em) and not is_owner() then
    raise exception 'owner only: this address has a staff invitation';
  end if;
  update profiles set status = p_status, decided_by = auth.uid(), decided_at = now() where id = p_user;
end $$;

create trigger audit_profile_status after update of status on profiles
  for each row when (old.status is distinct from new.status) execute function audit_trigger();

grant execute on function decide_account, is_approved to authenticated;
revoke execute on function decide_account, is_approved from anon, public;
revoke execute on function create_tenant, owner_invite_staff, claim_staff_invite from anon, public;

-- ---------- sender names on messages ----------
alter table public.ticket_messages add column author_name text;
create or replace function public.set_author_name() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  select coalesce(nullif(trim(full_name), ''), split_part(email, '@', 1)) into new.author_name
    from profiles where id = new.author;
  return new;
end $$;
create trigger ticket_msg_author_name before insert on ticket_messages
  for each row execute function set_author_name();
update public.ticket_messages m set author_name = coalesce(nullif(trim(p.full_name), ''), split_part(p.email, '@', 1))
  from public.profiles p where p.id = m.author;
-- UPDATE on ticket_messages is revoked for the API; the backfill above ran as the migration owner.

-- ---------- unread tracking ----------
create table public.ticket_reads (
  ticket_id uuid not null references public.support_tickets(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  last_read_at timestamptz not null default now(),
  primary key (ticket_id, user_id)
);
alter table public.ticket_reads enable row level security;
create policy tr_own on ticket_reads for select using (user_id = auth.uid());
revoke all on public.ticket_reads from authenticated;
grant select on public.ticket_reads to authenticated;

create or replace function public.mark_ticket_read(t uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if not (has_perm('support.view') or is_member(ticket_tenant(t))) then raise exception 'not allowed'; end if;
  insert into ticket_reads(ticket_id, user_id, last_read_at) values (t, auth.uid(), now())
    on conflict (ticket_id, user_id) do update set last_read_at = now();
end $$;

-- security invoker: RLS decides which messages (e.g. internal notes) the caller may count
create or replace function public.ticket_unread() returns table(ticket_id uuid, n int)
language sql stable security invoker set search_path = public as $$
  select m.ticket_id, count(*)::int from ticket_messages m
  left join ticket_reads r on r.ticket_id = m.ticket_id and r.user_id = auth.uid()
  where m.author <> auth.uid() and m.created_at > coalesce(r.last_read_at, '-infinity')
  group by m.ticket_id;
$$;
grant execute on function mark_ticket_read, ticket_unread to authenticated;
revoke execute on function mark_ticket_read, ticket_unread from anon, public;

-- ---------- realtime (RLS still applies to what each client receives) ----------
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.ticket_messages, public.support_tickets, public.profiles;
  end if;
end $$;
