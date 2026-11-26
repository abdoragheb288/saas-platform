-- Rollback of 0031 perfume pack. Stock movements already written stay (they are history).
begin;
drop function if exists public.decant_bottles(uuid, uuid, numeric, numeric, uuid);
drop function if exists public.set_item_attribute(uuid, text, text);
drop table if exists public.item_attributes;
drop table if exists public.decants;
delete from public.business_presets where code in ('decanting','attributes');
delete from public.tenant_features where code in ('decanting','attributes');
delete from public.capabilities where code in ('decanting','attributes');
commit;
