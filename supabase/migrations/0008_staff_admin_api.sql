-- Replace direct writes to auth.users (0007) with the supported Auth Admin API (Edge Function staff-admin).
-- The function creates/updates the auth user; these owner-only RPCs run with the CALLER's JWT so the
-- audit log names the owner. No password ever reaches the database through these functions.
drop function if exists public.owner_create_staff(text, text, text, uuid, text[], text);
drop function if exists public.owner_reset_staff_password(uuid, text);

create or replace function public.owner_attach_staff(p_user uuid, p_role uuid, p_perms text[], p_tasks text)
returns void language plpgsql security definer set search_path = public as $$
declare em text;
begin
  if not is_owner() then raise exception 'owner only'; end if;
  if not exists(select 1 from platform_roles where id = p_role) then raise exception 'unknown role'; end if;
  select lower(email) into em from auth.users where id = p_user;
  if em is null then raise exception 'unknown user'; end if;
  if exists(select 1 from platform_staff where user_id = p_user) then raise exception 'already staff'; end if;
  update profiles set status = 'approved', decided_by = auth.uid(), decided_at = now() where id = p_user;
  insert into platform_staff(user_id, role_id, active, invited_email, permissions, tasks)
  values (p_user, p_role, true, em, p_perms, nullif(trim(p_tasks), ''));
  delete from staff_invites where email = em;
end $$;

create or replace function public.owner_check_staff_target(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'owner only'; end if;
  if not exists(select 1 from platform_staff where user_id = p_user and not is_owner) then
    raise exception 'not a staff account';
  end if;
end $$;

create or replace function public.owner_finish_reset(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform owner_check_staff_target(p_user);
  delete from auth.sessions where user_id = p_user;   -- revokes refresh tokens; issued access tokens live until expiry
  update platform_staff set credential_changed_at = now() where user_id = p_user;
end $$;

revoke execute on function owner_attach_staff, owner_check_staff_target, owner_finish_reset from anon, public;
grant execute on function owner_attach_staff, owner_check_staff_target, owner_finish_reset to authenticated;
