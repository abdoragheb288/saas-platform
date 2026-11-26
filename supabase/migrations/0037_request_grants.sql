-- 0037: 0036 forgot table privileges; RLS policies stay the gate. Additive.
begin;
grant select on public.tenant_profile, public.subscription_requests to authenticated;
commit;
