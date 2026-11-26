-- Undo for 0012_foundation.sql. Removes only what 0012 added. Orders, stock and recipes are untouched.
begin;
drop function if exists public.create_tenant(text, text, text);
drop trigger if exists orders_branch on public.orders;
drop trigger if exists raw_materials_branch on public.raw_materials;
drop trigger if exists stock_movements_branch on public.stock_movements;
drop trigger if exists tenants_defaults on public.tenants;
drop index if exists public.orders_branch;
drop index if exists public.raw_materials_branch;
alter table public.orders drop column if exists branch_id;
alter table public.raw_materials drop column if exists branch_id;
alter table public.stock_movements drop column if exists branch_id;
drop table if exists public.branches;
drop table if exists public.tenant_settings;
drop table if exists public.units;
drop function if exists public.set_default_branch();
drop function if exists public.tenant_defaults();
commit;
