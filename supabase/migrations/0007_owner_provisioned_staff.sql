-- Owner-provisioned staff accounts: the owner types email + password + access in the app.
-- The password is hashed inside the database (bcrypt), never stored or logged in clear,
-- and never returned. No service key is used by the client. Owner only.
create extension if not exists pgcrypto with schema extensions;

alter table public.platform_staff
  add column if not exists permissions text[],           -- per-person override; null = use role
  add column if not exists tasks text,                    -- free-text duties assigned by the owner
  add column if not exists credential_changed_at timestamptz,
  add constraint staff_perms_valid check (permissions is null or permissions <@ array[
    'customers.view','customers.edit','subscriptions.view','subscriptions.edit',
    'plans.view','plans.edit','support.view','support.edit','reports.view','audit.view']);

create or replace function public.has_perm(p text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(
    select 1 from platform_staff s left join platform_roles r on r.id = s.role_id
    where s.user_id = auth.uid() and s.active
      and (s.is_owner or p = any(coalesce(s.permissions, r.permissions))));
$$;

create or replace function public.owner_create_staff(
  p_email text, p_password text, p_name text, p_role uuid, p_perms text[], p_tasks text)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare em text := lower(trim(p_email)); uid uuid := gen_random_uuid();
begin
  if not is_owner() then raise exception 'owner only'; end if;
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'invalid email'; end if;
  if p_password is null or length(p_password) < 10 or p_password !~ '[A-Za-z]' or p_password !~ '[0-9]' then
    raise exception 'password must be at least 10 characters with letters and digits';
  end if;
  if not exists(select 1 from platform_roles where id = p_role) then raise exception 'unknown role'; end if;
  if exists(select 1 from auth.users where lower(email) = em) then raise exception 'email already registered'; end if;
  insert into auth.users(instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', em,
      crypt(p_password, gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      jsonb_build_object('full_name', nullif(trim(p_name), '')), now(), now(), '', '', '', '');
  insert into auth.identities(provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (uid::text, uid, jsonb_build_object('sub', uid::text, 'email', em, 'email_verified', true), 'email', null, now(), now());
  update profiles set status = 'approved', decided_by = auth.uid(), decided_at = now() where id = uid;
  insert into platform_staff(user_id, role_id, active, invited_email, permissions, tasks)
  values (uid, p_role, true, em, p_perms, nullif(trim(p_tasks), ''));
  delete from staff_invites where email = em;
  return uid;
end $$;

create or replace function public.owner_reset_staff_password(p_user uuid, p_password text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_owner() then raise exception 'owner only'; end if;
  if not exists(select 1 from platform_staff where user_id = p_user and not is_owner) then
    raise exception 'not a staff account';
  end if;
  if p_password is null or length(p_password) < 10 or p_password !~ '[A-Za-z]' or p_password !~ '[0-9]' then
    raise exception 'password must be at least 10 characters with letters and digits';
  end if;
  update auth.users set encrypted_password = crypt(p_password, gen_salt('bf')), updated_at = now() where id = p_user;
  delete from auth.sessions where user_id = p_user;          -- sign the person out everywhere
  update platform_staff set credential_changed_at = now() where user_id = p_user;  -- audited with the actor
end $$;

create or replace function public.owner_set_staff_access(
  p_user uuid, p_role uuid, p_perms text[], p_tasks text, p_active boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'owner only'; end if;
  if exists(select 1 from platform_staff where user_id = p_user and is_owner) then raise exception 'cannot modify the owner'; end if;
  update platform_staff set role_id = p_role, permissions = p_perms, tasks = nullif(trim(p_tasks), ''), active = p_active
  where user_id = p_user and not is_owner;
  if not found then raise exception 'not a staff account'; end if;
end $$;

revoke execute on function owner_create_staff, owner_reset_staff_password, owner_set_staff_access from anon, public;
grant execute on function owner_create_staff, owner_reset_staff_password, owner_set_staff_access to authenticated;
