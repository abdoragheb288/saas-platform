-- Undo for 0022_expenses.sql. Drops only what 0022 added.
-- Data lost: recorded expenses and the preset rows for the 'expenses' code.
begin;
drop function if exists public.record_expense(uuid, numeric, text, text, date, uuid);
drop function if exists public.void_expense(uuid);
drop function if exists public.expense_report(uuid, date, date);
drop table if exists public.expenses;
delete from public.business_presets where code = 'expenses';
delete from public.tenant_features where code = 'expenses';
delete from public.capabilities where code = 'expenses';
commit;
