-- 0038: public landing site reads plan name, price and currency only. Additive.
begin;
create or replace function public.public_plans()
returns table(code text, name text, price_egp numeric, currency text)
language sql stable security definer set search_path = public as $$
  select p.code, p.name, p.price_egp, 'EGP'::text from plans p where p.active order by p.price_egp;
$$;
revoke all on function public.public_plans() from public;
grant execute on function public.public_plans() to anon, authenticated;
commit;
