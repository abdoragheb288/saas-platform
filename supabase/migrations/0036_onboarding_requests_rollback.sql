-- Rollback for 0036. Removes onboarding data and subscription requests, restores the original business type lists.
begin;
drop function if exists public.decide_plan_request(uuid, boolean, text);
drop function if exists public.request_subscription(text, text, text, text, text, text);
drop function if exists public.request_plan_upgrade(uuid, text, text, text);
drop function if exists public.save_onboarding(uuid, text, text, integer, text, text[]);
drop table if exists public.subscription_requests;
drop table if exists public.tenant_profile;
delete from public.business_presets where business_type = 'attar';
update public.tenant_settings set business_type = 'other' where business_type = 'attar';
alter table public.tenant_settings drop constraint if exists tenant_settings_business_type_check;
alter table public.tenant_settings add constraint tenant_settings_business_type_check check (business_type in ('restaurant','cafe','clothing','perfume','supermarket','other'));
alter table public.business_presets drop constraint if exists business_presets_business_type_check;
alter table public.business_presets add constraint business_presets_business_type_check check (business_type in ('restaurant','cafe','clothing','perfume','supermarket','other'));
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
commit;
