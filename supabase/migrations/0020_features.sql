-- Step 4 (part 5): per-tenant feature switches and business-type presets.
-- Additive. A missing tenant_features row means ON, so existing tenants keep everything.
-- Rollback: 0020_features_rollback.sql
begin;
insert into public.capabilities(code, family, label_ar, label_en) values
  ('promotions','core','العروض','Promotions'),
  ('price_lists','core','قوائم الأسعار','Price lists'),
  ('credit','core','الرصيد وكروت الهدايا','Store credit')
on conflict (code) do nothing;

create table public.tenant_features (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  code text not null references public.capabilities(code),
  enabled boolean not null,
  updated_at timestamptz not null default now(),
  primary key (tenant_id, code)
);
alter table public.tenant_features enable row level security;
create policy tf_read on public.tenant_features for select using (is_member(tenant_id));
revoke all on public.tenant_features from anon, public, authenticated;
grant select on public.tenant_features to authenticated;

create table public.business_presets (
  business_type text not null check (business_type in ('restaurant','cafe','clothing','perfume','supermarket','other')),
  code text not null references public.capabilities(code),
  primary key (business_type, code)
);
alter table public.business_presets enable row level security;
create policy bp_read on public.business_presets for select using (auth.uid() is not null);
revoke all on public.business_presets from anon, public, authenticated;
grant select on public.business_presets to authenticated;

-- ON lists per type
insert into public.business_presets(business_type, code)
select t.bt, c.code from (values ('restaurant'),('cafe')) t(bt)
cross join public.capabilities c
where c.code not in ('variants','barcodes');
insert into public.business_presets(business_type, code)
select t.bt, c.code from (values ('clothing'),('perfume')) t(bt)
cross join public.capabilities c
where c.code not in ('recipes','tables','modifiers');
insert into public.business_presets(business_type, code)
select 'supermarket', c.code from public.capabilities c
where c.code not in ('recipes','tables','modifiers','variants');
insert into public.business_presets(business_type, code)
select 'other', c.code from public.capabilities c;

create or replace function public.feature_on(p_tenant uuid, p_code text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select enabled from tenant_features where tenant_id = p_tenant and code = p_code), true);
$$;

create or replace function public.set_feature(p_tenant uuid, p_code text, p_on boolean) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not is_tenant_admin(p_tenant) then raise exception 'not allowed'; end if;
  if p_on is null or not exists(select 1 from capabilities where code = p_code) then raise exception 'invalid feature'; end if;
  insert into tenant_features(tenant_id, code, enabled) values (p_tenant, p_code, p_on)
    on conflict (tenant_id, code) do update set enabled = excluded.enabled, updated_at = now();
  return p_on;
end $$;

-- new tenants only: refuses once the tenant has any order. Never overwrites a choice already made.
create or replace function public.apply_preset(p_tenant uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare bt text; n integer;
begin
  if auth.uid() is null or not is_tenant_admin(p_tenant) then raise exception 'not allowed'; end if;
  if exists(select 1 from orders where tenant_id = p_tenant) then raise exception 'preset only for a new tenant'; end if;
  select business_type into bt from tenant_settings where tenant_id = p_tenant;
  if bt is null then raise exception 'tenant not found'; end if;
  insert into tenant_features(tenant_id, code, enabled)
    select p_tenant, c.code, false from capabilities c
    where not exists(select 1 from business_presets p where p.business_type = bt and p.code = c.code)
    on conflict (tenant_id, code) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

revoke execute on function public.feature_on(uuid, text) from anon, public;
revoke execute on function public.set_feature(uuid, text, boolean) from anon, public;
revoke execute on function public.apply_preset(uuid) from anon, public;
grant execute on function public.feature_on(uuid, text) to authenticated;
grant execute on function public.set_feature(uuid, text, boolean) to authenticated;
grant execute on function public.apply_preset(uuid) to authenticated;
commit;
