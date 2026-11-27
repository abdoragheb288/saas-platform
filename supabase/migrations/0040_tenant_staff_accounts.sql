-- 0040: owner-created tenant staff accounts (email + permanent password).
-- The Edge Function tenant-staff-admin creates, resets and deletes the auth user through the
-- Auth Admin API; these RPCs run with the CALLER's JWT so the audit log names the owner.
-- Strictly scoped: every check proves the caller is the owner of THIS tenant and the target is
-- a staff member of THIS tenant. No password ever reaches the database through these functions.
-- Additive. Rollback: 0040_tenant_staff_accounts_rollback.sql
begin;

alter table public.tenant_members add column credential_changed_at timestamptz;

-- after the Edge Function creates the auth user, attach it to the caller's own tenant
create or replace function public.tenant_attach_staff_account(t uuid, p_user uuid, p_perms text[], p_name text)
returns void language plpgsql security definer set search_path = public as $$
declare e text;
begin
  if not exists (select 1 from tenant_members m where m.tenant_id = t and m.user_id = auth.uid() and m.role = 'owner' and m.active) or not is_approved() then
    raise exception 'owner only';
  end if;
  select lower(email) into e from auth.users where id = p_user;
  if e is null then raise exception 'unknown user'; end if;
  if exists (select 1 from platform_staff where user_id = p_user) then raise exception 'not a staff account'; end if;
  if exists (select 1 from tenant_members where user_id = p_user and tenant_id <> t) then raise exception 'account belongs to another business'; end if;
  if exists (select 1 from tenant_members where tenant_id = t and user_id = p_user) then raise exception 'already a member'; end if;
  -- owner-created staff skip platform approval; the account only ever belongs to this tenant
  update profiles set status = 'approved', decided_by = auth.uid(), decided_at = now() where id = p_user;
  insert into tenant_members(tenant_id, user_id, role, perms, display_name, credential_changed_at)
  values (t, p_user, 'staff', p_perms, nullif(btrim(coalesce(p_name, '')), ''), now());
  delete from tenant_invites where tenant_id = t and lower(email) = e;
end $$;

-- proves the target is a staff member of the caller's own tenant; used before reset and delete
create or replace function public.tenant_check_staff_target(t uuid, p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from tenant_members m where m.tenant_id = t and m.user_id = auth.uid() and m.role = 'owner' and m.active) or not is_approved() then
    raise exception 'owner only';
  end if;
  if not exists (select 1 from tenant_members where tenant_id = t and user_id = p_user and role = 'staff') then
    raise exception 'not a staff account';
  end if;
end $$;

-- after the Edge Function sets the new password: revoke sessions, stamp the change (audited)
create or replace function public.tenant_finish_staff_reset(t uuid, p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform tenant_check_staff_target(t, p_user);
  delete from auth.sessions where user_id = p_user;
  update tenant_members set credential_changed_at = now() where tenant_id = t and user_id = p_user;
end $$;

-- remove the staff member row; the Edge Function then deletes the auth user
create or replace function public.tenant_detach_staff_account(t uuid, p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform tenant_check_staff_target(t, p_user);
  delete from tenant_members where tenant_id = t and user_id = p_user and role = 'staff';
end $$;

revoke execute on function public.tenant_attach_staff_account(uuid, uuid, text[], text),
  public.tenant_check_staff_target(uuid, uuid), public.tenant_finish_staff_reset(uuid, uuid),
  public.tenant_detach_staff_account(uuid, uuid) from anon, public;
grant execute on function public.tenant_attach_staff_account(uuid, uuid, text[], text),
  public.tenant_check_staff_target(uuid, uuid), public.tenant_finish_staff_reset(uuid, uuid),
  public.tenant_detach_staff_account(uuid, uuid) to authenticated;

commit;
