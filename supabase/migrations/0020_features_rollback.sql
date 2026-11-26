-- Undo for 0020_features.sql. Drops only what 0020 added.
-- Data lost: per-tenant feature switches (everything returns to visible), preset lists.
begin;
drop function if exists public.set_feature(uuid, text, boolean);
drop function if exists public.apply_preset(uuid);
drop function if exists public.feature_on(uuid, text);
drop table if exists public.tenant_features;
drop table if exists public.business_presets;
delete from public.capabilities where code in ('promotions','price_lists','credit');
commit;
