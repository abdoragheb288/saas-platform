-- An existing account is added as staff immediately ONLY if its email is confirmed.
-- An unconfirmed account that merely registered the invited address gets nothing;
-- the invite stays pending until a confirmed account with that email claims it.
create or replace function public.owner_invite_staff(p_email text, p_role uuid)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid;
begin
  if not is_owner() then raise exception 'owner only'; end if;
  select u.id into uid from auth.users u where lower(u.email) = lower(p_email) and u.email_confirmed_at is not null;
  if uid is not null then
    perform owner_set_staff(uid, p_role, true);
  else
    insert into staff_invites(email, role_id, invited_by) values (lower(p_email), p_role, auth.uid())
    on conflict (email) do update set role_id = excluded.role_id;
  end if;
end $$;
