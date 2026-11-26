-- 0034: per-user permissions for tenant members, owner-managed users, invites.
-- Additive. Rollback: 0034_tenant_users_rollback.sql
-- Existing members keep exactly today's behaviour: perms null = every permission.
begin;

alter table public.tenant_members
  add column perms text[],
  add column display_name text,
  add column active boolean not null default true;
alter table public.tenant_members add constraint tenant_members_perms_valid
  check (perms is null or perms <@ array['sell','discount','shifts','reports','customers','credit']);

create table public.tenant_invites (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  email text not null,
  perms text[],
  display_name text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  unique (tenant_id, email),
  check (perms is null or perms <@ array['sell','discount','shifts','reports','customers','credit'])
);
alter table public.tenant_invites enable row level security;
create policy tenant_invites_read on public.tenant_invites for select using (is_tenant_admin(tenant_id));
create trigger audit_tinvites after insert or update or delete on public.tenant_invites for each row execute function audit_trigger();

-- an inactive member loses all access
create or replace function public.is_member(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_approved() and exists(select 1 from tenant_members m join tenants x on x.id = m.tenant_id
    where m.tenant_id = t and m.user_id = auth.uid() and m.active);
$$;
create or replace function public.is_active_member(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_approved() and exists(select 1 from tenant_members m join tenants x on x.id = m.tenant_id
    where m.tenant_id = t and m.user_id = auth.uid() and m.active and x.status = 'active');
$$;
create or replace function public.is_tenant_admin(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_approved() and exists(select 1 from tenant_members m join tenants x on x.id = m.tenant_id
    where m.tenant_id = t and m.user_id = auth.uid() and m.active and m.role in ('owner','manager') and x.status='active');
$$;

create or replace function public.has_tenant_perm(t uuid, p text) returns boolean
language sql stable security definer set search_path = public as $$
  select is_active_member(t) and exists(select 1 from tenant_members m
    where m.tenant_id = t and m.user_id = auth.uid()
      and (m.role in ('owner','manager') or m.perms is null or p = any(m.perms)));
$$;
create or replace function public.require_perm(t uuid, p text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not has_tenant_perm(t, p) then raise exception 'not allowed'; end if;
end $$;

create or replace function public.tenant_my_perms(t uuid) returns text[]
language sql stable security definer set search_path = public as $$
  select case when not is_active_member(t) then array[]::text[]
    else (select case when m.role in ('owner','manager') or m.perms is null
            then array['sell','discount','shifts','reports','customers','credit'] else m.perms end
          from tenant_members m where m.tenant_id = t and m.user_id = auth.uid()) end;
$$;

create or replace function public.tenant_add_member(t uuid, p_email text, p_perms text[], p_name text)
returns text language plpgsql security definer set search_path = public as $$
declare e text := lower(btrim(coalesce(p_email,''))); u uuid;
begin
  if not exists (select 1 from tenant_members m where m.tenant_id = t and m.user_id = auth.uid() and m.role = 'owner' and m.active) or not is_approved() then
    raise exception 'owner only';
  end if;
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'invalid email'; end if;
  select id into u from profiles where lower(email) = e;
  if u is not null then
    if exists (select 1 from tenant_members where user_id = u and tenant_id <> t) then raise exception 'account belongs to another business'; end if;
    insert into tenant_members(tenant_id, user_id, role, perms, display_name) values (t, u, 'staff', p_perms, nullif(btrim(coalesce(p_name,'')),''))
      on conflict (tenant_id, user_id) do nothing;
    if not found then raise exception 'already a member'; end if;
    return 'added';
  end if;
  insert into tenant_invites(tenant_id, email, perms, display_name, created_by) values (t, e, p_perms, nullif(btrim(coalesce(p_name,'')),''), auth.uid())
    on conflict (tenant_id, email) do update set perms = excluded.perms, display_name = excluded.display_name, claimed_at = null;
  return 'invited';
end $$;

create or replace function public.tenant_set_member(t uuid, p_user uuid, p_perms text[], p_name text, p_active boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from tenant_members m where m.tenant_id = t and m.user_id = auth.uid() and m.role = 'owner' and m.active) or not is_approved() then
    raise exception 'owner only';
  end if;
  update tenant_members set perms = p_perms, display_name = nullif(btrim(coalesce(p_name,'')),''), active = coalesce(p_active, active)
    where tenant_id = t and user_id = p_user and role = 'staff';
  if not found then raise exception 'member not found'; end if;
end $$;

create or replace function public.tenant_remove_member(t uuid, p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from tenant_members m where m.tenant_id = t and m.user_id = auth.uid() and m.role = 'owner' and m.active) or not is_approved() then
    raise exception 'owner only';
  end if;
  delete from tenant_members where tenant_id = t and user_id = p_user and role = 'staff';
  if not found then raise exception 'member not found'; end if;
end $$;

create or replace function public.tenant_remove_invite(t uuid, p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from tenant_members m where m.tenant_id = t and m.user_id = auth.uid() and m.role = 'owner' and m.active) or not is_approved() then
    raise exception 'owner only';
  end if;
  delete from tenant_invites where id = p_id and tenant_id = t;
end $$;

create or replace function public.tenant_members_list(t uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_tenant_admin(t) then raise exception 'not allowed'; end if;
  return jsonb_build_object(
    'members', coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'email', p.email, 'role', m.role, 'perms', m.perms,
        'name', m.display_name, 'active', m.active) order by (m.role = 'owner') desc, m.created_at) from tenant_members m left join profiles p on p.id = m.user_id where m.tenant_id = t), '[]'::jsonb),
    'invites', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'email', i.email, 'perms', i.perms, 'name', i.display_name) order by i.created_at)
        from tenant_invites i where i.tenant_id = t and i.claimed_at is null), '[]'::jsonb));
end $$;

-- the invited person signs in; the app calls this once after login
create or replace function public.claim_invites() returns integer
language plpgsql security definer set search_path = public as $$
declare e text; n integer := 0; i record;
begin
  if auth.uid() is null then return 0; end if;
  select lower(email) into e from profiles where id = auth.uid();
  if e is null then return 0; end if;
  for i in select * from tenant_invites where lower(email) = e and claimed_at is null loop
    if exists (select 1 from tenant_members where user_id = auth.uid() and tenant_id <> i.tenant_id) then continue; end if;
    insert into tenant_members(tenant_id, user_id, role, perms, display_name) values (i.tenant_id, auth.uid(), 'staff', i.perms, i.display_name)
      on conflict (tenant_id, user_id) do nothing;
    update tenant_invites set claimed_at = now() where id = i.id;
    n := n + 1;
  end loop;
  return n;
end $$;

revoke execute on function public.has_tenant_perm(uuid, text), public.require_perm(uuid, text), public.tenant_my_perms(uuid),
  public.tenant_add_member(uuid, text, text[], text), public.tenant_set_member(uuid, uuid, text[], text, boolean),
  public.tenant_remove_member(uuid, uuid), public.tenant_remove_invite(uuid, uuid), public.tenant_members_list(uuid), public.claim_invites() from anon, public;
grant execute on function public.has_tenant_perm(uuid, text), public.require_perm(uuid, text), public.tenant_my_perms(uuid),
  public.tenant_add_member(uuid, text, text[], text), public.tenant_set_member(uuid, uuid, text[], text, boolean),
  public.tenant_remove_member(uuid, uuid), public.tenant_remove_invite(uuid, uuid), public.tenant_members_list(uuid), public.claim_invites() to authenticated;

-- server enforcement: add a permission check after the member check in the existing functions
do $$
declare m text[]; r record; d text; nd text; cnt int;
  map text[][] := array[
    ['create_order','sell'],['set_order_status','sell'],['pay_order','sell'],['pay_order_split','sell'],
    ['pay_table','sell'],['hold_cart','sell'],['recall_cart','sell'],['replay_offline_order','sell'],['exchange_order','sell'],
    ['record_tip','sell'],['create_reservation','sell'],['set_reservation_status','sell'],['set_item_course','sell'],['fire_next_course','sell'],
    ['apply_discount','discount'],['apply_price_list','discount'],
    ['open_shift','shifts'],['close_shift','shifts'],
    ['report_v2','reports'],['daily_report','reports'],['report_credit','reports'],
    ['upsert_customer','customers'],['set_order_customer','customers'],['customer_summary','customers'],
    ['issue_credit','credit'],['adjust_credit','credit'],['credit_balance','credit'],['refund_to_credit','credit']];
begin
  for i in 1..array_length(map,1) loop
    for r in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname='public' and p.proname = map[i][1] loop
      d := pg_get_functiondef(r.oid);
      continue when d like '%perform require_perm(%';
      nd := regexp_replace(d, '(perform require_order_access\(([A-Za-z_.]+)\);)', '\1 perform require_perm(\2, ''' || map[i][2] || ''');', 'g');
      if nd = d then raise exception 'no access check found in %', map[i][1]; end if;
      execute nd;
    end loop;
  end loop;
end $$;

commit;
