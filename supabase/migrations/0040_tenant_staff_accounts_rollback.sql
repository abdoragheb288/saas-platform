-- Rollback for 0040_tenant_staff_accounts.sql
begin;
drop function if exists public.tenant_attach_staff_account(uuid, uuid, text[], text);
drop function if exists public.tenant_check_staff_target(uuid, uuid);
drop function if exists public.tenant_finish_staff_reset(uuid, uuid);
drop function if exists public.tenant_detach_staff_account(uuid, uuid);
alter table public.tenant_members drop column if exists credential_changed_at;
commit;
