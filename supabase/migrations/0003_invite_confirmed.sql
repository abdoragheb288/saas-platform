-- Invite claim requires a CONFIRMED email on auth.users (not the profile copy).
create or replace function public.claim_staff_invite() returns boolean
language plpgsql security definer set search_path = public as $$
declare inv staff_invites%rowtype; em text; confirmed timestamptz;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  select email, email_confirmed_at into em, confirmed from auth.users where id = auth.uid();
  if confirmed is null or em is null then return false; end if;
  select * into inv from staff_invites where email = lower(em);
  if not found then return false; end if;
  insert into platform_staff(user_id, role_id, invited_email) values (auth.uid(), inv.role_id, lower(em))
    on conflict (user_id) do nothing;
  delete from staff_invites where email = inv.email;
  return true;
end $$;
