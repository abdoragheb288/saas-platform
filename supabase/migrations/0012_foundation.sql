-- 0012: invisible foundation for every business type (additive only, nothing dropped or renamed).
-- Adds: tenant_settings (business type, currency, tax, receipt text, timezone), branches (one default
-- branch per tenant), units (conversion to a base unit), and a branch_id on orders, raw_materials and
-- stock_movements. Nothing in the app reads these yet, so existing tenants see no change.
-- The matching undo script is 0012_foundation_rollback.sql (written and rehearsed first).
begin;

create table public.tenant_settings (
  tenant_id uuid primary key references public.tenants(id) on delete cascade,
  business_type text not null default 'restaurant'
    check (business_type in ('restaurant','cafe','clothing','perfume','supermarket','other')),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  tax_rate numeric(5,2) not null default 0 check (tax_rate >= 0 and tax_rate <= 100),
  receipt_text text check (receipt_text is null or length(receipt_text) <= 300),
  timezone text not null default 'Africa/Cairo' check (length(timezone) between 3 and 64),
  updated_at timestamptz not null default now()
);

create table public.branches (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 60),
  is_default boolean not null default false,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (tenant_id, name)
);
create unique index branches_one_default on public.branches (tenant_id) where is_default;

create table public.units (
  code text primary key check (code ~ '^[a-z]{1,10}$'),
  name_ar text not null,
  base_code text not null references public.units(code),
  factor numeric(14,6) not null check (factor > 0),
  sold_by_weight boolean not null default false,
  check ((code = base_code) = (factor = 1))
);
insert into public.units(code, name_ar, base_code, factor, sold_by_weight) values
  ('g','جرام','g',1,false), ('kg','كيلوجرام','g',1000,true),
  ('ml','مللي','ml',1,false), ('l','لتر','ml',1000,true),
  ('piece','قطعة','piece',1,false);

-- every new tenant gets its settings row and its default branch
create or replace function public.tenant_defaults() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into tenant_settings(tenant_id) values (new.id) on conflict do nothing;
  insert into branches(tenant_id, name, is_default) values (new.id, 'الفرع الرئيسي', true) on conflict do nothing;
  return new;
end $$;
create trigger tenants_defaults after insert on public.tenants
  for each row execute function public.tenant_defaults();

-- backfill existing tenants (settings + default branch)
insert into public.tenant_settings(tenant_id) select id from public.tenants on conflict do nothing;
insert into public.branches(tenant_id, name, is_default)
  select id, 'الفرع الرئيسي', true from public.tenants on conflict do nothing;

alter table public.orders          add column branch_id uuid references public.branches(id);
alter table public.raw_materials   add column branch_id uuid references public.branches(id);
alter table public.stock_movements add column branch_id uuid references public.branches(id);

-- rows written later get the tenant's default branch automatically
create or replace function public.set_default_branch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.branch_id is null then
    select id into new.branch_id from branches where tenant_id = new.tenant_id and is_default;
  end if;
  return new;
end $$;
create trigger orders_branch before insert on public.orders for each row execute function public.set_default_branch();
create trigger raw_materials_branch before insert on public.raw_materials for each row execute function public.set_default_branch();
create trigger stock_movements_branch before insert on public.stock_movements for each row execute function public.set_default_branch();

-- backfill; audit triggers are paused so history gets no noise rows (restored in the same transaction)
alter table public.orders disable trigger audit_orders;
alter table public.raw_materials disable trigger audit_raw_materials;
update public.orders o set branch_id = b.id from public.branches b where b.tenant_id = o.tenant_id and b.is_default and o.branch_id is null;
update public.raw_materials o set branch_id = b.id from public.branches b where b.tenant_id = o.tenant_id and b.is_default and o.branch_id is null;
update public.stock_movements o set branch_id = b.id from public.branches b where b.tenant_id = o.tenant_id and b.is_default and o.branch_id is null;
alter table public.orders enable trigger audit_orders;
alter table public.raw_materials enable trigger audit_raw_materials;

create index orders_branch on public.orders (branch_id);
create index raw_materials_branch on public.raw_materials (branch_id);

-- security: members read, admins write settings and branches; units are read-only reference data
alter table public.tenant_settings enable row level security;
alter table public.branches enable row level security;
alter table public.units enable row level security;
create policy ts_read on public.tenant_settings for select using (is_active_member(tenant_id));
create policy ts_upd on public.tenant_settings for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy br_read on public.branches for select using (is_active_member(tenant_id));
create policy br_upd on public.branches for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy un_read on public.units for select using (true);
revoke all on public.tenant_settings, public.branches, public.units from anon, public, authenticated;
grant select on public.tenant_settings, public.branches, public.units to authenticated;
grant update (business_type, currency, tax_rate, receipt_text, timezone) on public.tenant_settings to authenticated;
grant update (name, active) on public.branches to authenticated;

create trigger audit_tenant_settings after insert or update or delete on public.tenant_settings for each row execute function audit_trigger();
create trigger audit_branches after insert or update or delete on public.branches for each row execute function audit_trigger();

-- create_tenant keeps its old signature (an optional business type is added as a new overload)
create or replace function public.create_tenant(p_name text, p_plan_code text, p_business_type text)
returns uuid language plpgsql security definer set search_path = public as $$
declare tid uuid;
begin
  if p_business_type not in ('restaurant','cafe','clothing','perfume','supermarket','other') then
    raise exception 'unknown business type';
  end if;
  tid := public.create_tenant(p_name, p_plan_code);
  update tenant_settings set business_type = p_business_type where tenant_id = tid;
  return tid;
end $$;
revoke execute on function public.create_tenant(text, text, text) from anon, public;
grant execute on function public.create_tenant(text, text, text) to authenticated;

commit;
