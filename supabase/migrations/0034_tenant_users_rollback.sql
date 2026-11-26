-- Rollback for 0034. Removes per-user permissions, restores the 0005 membership helpers.
begin;
do $$
declare r record; d text;
begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prokind = 'f' and p.prosrc like '%perform require_perm(%' loop
    d := pg_get_functiondef(r.oid);
    d := regexp_replace(d, '\s*perform require_perm\([^;]*\);', '', 'g');
    execute d;
  end loop;
end $$;
drop function if exists public.claim_invites();
drop function if exists public.tenant_members_list(uuid);
drop function if exists public.tenant_remove_member(uuid, uuid);
drop function if exists public.tenant_set_member(uuid, uuid, text[], text, boolean);
drop function if exists public.tenant_add_member(uuid, text, text[], text);
drop function if exists public.tenant_my_perms(uuid);
drop function if exists public.require_perm(uuid, text);
drop function if exists public.has_tenant_perm(uuid, text);
drop table if exists public.tenant_invites;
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
alter table public.tenant_members drop column if exists perms, drop column if exists display_name, drop column if exists active;
commit;
