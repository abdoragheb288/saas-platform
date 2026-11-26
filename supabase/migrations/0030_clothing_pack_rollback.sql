-- Rollback of 0030 clothing pack.
begin;
drop function if exists public.size_curve(uuid, uuid, date, date);
drop function if exists public.season_report(uuid, date, date);
drop function if exists public.set_item_season(uuid, text);
alter table public.menu_items drop column if exists season;
delete from public.business_presets where code in ('seasons','size_curve');
delete from public.tenant_features where code in ('seasons','size_curve');
delete from public.capabilities where code in ('seasons','size_curve');
commit;
