-- Step 7, clothing pack. Additive. Rollback: 0030_clothing_pack_rollback.sql
-- Season tag per product, season report with slow movers (markdown candidates), and size curve per product (units by size).
-- The report only suggests. It never changes a price.
begin;
insert into public.capabilities(code, family, label_ar, label_en) values
  ('seasons','retail','المواسم وتقرير الراكد','Seasons and slow movers'),
  ('size_curve','retail','منحنى المقاسات','Size curve')
  on conflict (code) do nothing;
insert into public.business_presets(business_type, code) values ('clothing','seasons'),('clothing','size_curve'),('perfume','seasons') on conflict do nothing;

alter table public.menu_items add column season text check (season is null or length(trim(season)) between 1 and 40);

create or replace function public.set_item_season(p_item uuid, p_season text) returns void
language plpgsql security definer set search_path = public as $$
declare mi menu_items;
begin
  select * into mi from menu_items where id = p_item;
  if mi.id is null then raise exception 'not allowed'; end if;
  perform require_inventory_admin(mi.tenant_id);
  if not feature_on(mi.tenant_id, 'seasons') then raise exception 'feature is off'; end if;
  update menu_items set season = nullif(trim(p_season), '') where id = mi.id;
end $$;

-- per item: season, units and revenue in the window, days since last sale. slow = no sale in the last 30 days of the window end.
create or replace function public.season_report(p_tenant uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform require_inventory_admin(p_tenant);
  if not feature_on(p_tenant, 'seasons') then raise exception 'feature is off'; end if;
  select coalesce(jsonb_agg(x order by x.season nulls last, x.units), '[]'::jsonb) into r from (
    select m.id as menu_item_id, m.name, m.season, m.price,
           coalesce(s.units, 0)::int as units, coalesce(s.revenue, 0) as revenue,
           s.last_sale::date as last_sale,
           (s.last_sale is null or (s.last_sale at time zone 'Africa/Cairo')::date < (now() at time zone 'Africa/Cairo')::date - 30) as slow
    from menu_items m
    left join (
      select oi.menu_item_id, sum(oi.qty) as units, sum(oi.qty * oi.unit_price) as revenue, max(o.paid_at) as last_sale
      from order_items oi join orders o on o.id = oi.order_id
      where oi.tenant_id = p_tenant and o.paid_at is not null and o.status <> 'cancelled'
        and (o.paid_at at time zone 'Africa/Cairo')::date between coalesce(p_from, date '2000-01-01') and coalesce(p_to, date '2999-01-01')
      group by oi.menu_item_id) s on s.menu_item_id = m.id
    where m.tenant_id = p_tenant) x;
  return r;
end $$;

create or replace function public.size_curve(p_tenant uuid, p_item uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform require_inventory_admin(p_tenant);
  if not feature_on(p_tenant, 'size_curve') then raise exception 'feature is off'; end if;
  if not exists (select 1 from menu_items where id = p_item and tenant_id = p_tenant) then raise exception 'not allowed'; end if;
  select coalesce(jsonb_agg(x order by x.units desc), '[]'::jsonb) into r from (
    select coalesce(v.name, '—') as size, sum(oi.qty)::int as units
    from order_items oi join orders o on o.id = oi.order_id left join product_variants v on v.id = oi.variant_id
    where oi.tenant_id = p_tenant and oi.menu_item_id = p_item and o.paid_at is not null and o.status <> 'cancelled'
      and (o.paid_at at time zone 'Africa/Cairo')::date between coalesce(p_from, date '2000-01-01') and coalesce(p_to, date '2999-01-01')
    group by 1) x;
  return r;
end $$;

revoke execute on function public.set_item_season(uuid, text), public.season_report(uuid, date, date), public.size_curve(uuid, uuid, date, date) from anon, public;
grant execute on function public.set_item_season(uuid, text), public.season_report(uuid, date, date), public.size_curve(uuid, uuid, date, date) to authenticated;
commit;
