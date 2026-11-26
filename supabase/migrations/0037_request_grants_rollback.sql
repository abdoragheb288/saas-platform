begin;
revoke select on public.tenant_profile, public.subscription_requests from authenticated;
commit;
