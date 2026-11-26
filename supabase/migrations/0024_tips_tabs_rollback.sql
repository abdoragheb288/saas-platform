-- Undo for 0024_tips_tabs.sql. Drops only what 0024 added.
-- Data lost: recorded tips and the preset rows for the 'tips' code. Paid orders are untouched.
begin;
drop function if exists public.record_tip(uuid, text, numeric);
drop function if exists public.tip_report(uuid, date, date);
drop function if exists public.pay_table(uuid, text, text);
drop table if exists public.tips;
delete from public.business_presets where code = 'tips';
delete from public.tenant_features where code = 'tips';
delete from public.capabilities where code = 'tips';
commit;
