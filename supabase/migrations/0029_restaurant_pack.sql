-- Step 7, restaurant and cafe pack. Additive. Rollback: 0029_restaurant_pack_rollback.sql
-- Course firing: each line has a course (1 = first). An order starts with course 1 fired; the kitchen shows only fired courses.
-- Reservations: table, time, party size. Queue display and menu engineering need no schema (screen and report only).
begin;
insert into public.capabilities(code, family, label_ar, label_en) values
  ('courses','food','إطلاق الأطباق بالدور','Course firing'),
  ('reservations','food','الحجوزات','Reservations'),
  ('queue_display','food','رقم الدور وشاشة الجاهز','Queue number and ready display'),
  ('menu_engineering','food','هندسة المنيو وتنبيه التكلفة','Menu engineering and food cost alerts')
  on conflict (code) do nothing;
insert into public.business_presets(business_type, code)
select t.bt, c.code from (values ('restaurant'),('cafe')) t(bt)
cross join (values ('menu_engineering')) c(code) on conflict do nothing;
insert into public.business_presets(business_type, code) values ('restaurant','courses'),('restaurant','reservations'),('cafe','queue_display') on conflict do nothing;

alter table public.order_items add column course smallint not null default 1 check (course between 1 and 5);
alter table public.orders add column fired_courses smallint not null default 1 check (fired_courses between 1 and 5);

create or replace function public.set_item_course(p_item uuid, p_course integer) returns void
language plpgsql security definer set search_path = public as $$
declare i order_items; o orders;
begin
  select * into i from order_items where id = p_item;
  if i.id is null then raise exception 'not allowed'; end if;
  perform require_order_access(i.tenant_id);
  if not feature_on(i.tenant_id, 'courses') then raise exception 'feature is off'; end if;
  select * into o from orders where id = i.order_id for update;
  if o.paid_at is not null or o.status in ('served','cancelled') then raise exception 'order is closed'; end if;
  if p_course is null or p_course not between 1 and 5 then raise exception 'invalid course'; end if;
  update order_items set course = p_course where id = i.id;
end $$;

-- fires the next course that has items; returns the course now fired
create or replace function public.fire_next_course(p_order uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare o orders; nx integer;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'not allowed'; end if;
  perform require_order_access(o.tenant_id);
  if not feature_on(o.tenant_id, 'courses') then raise exception 'feature is off'; end if;
  if o.paid_at is not null or o.status in ('served','cancelled') then raise exception 'order is closed'; end if;
  select min(course) into nx from order_items where order_id = o.id and course > o.fired_courses;
  if nx is null then return o.fired_courses; end if;
  update orders set fired_courses = nx where id = o.id;
  return nx;
end $$;

create table public.reservations (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  phone text check (phone is null or length(phone) <= 30),
  party integer not null check (party between 1 and 50),
  at timestamptz not null,
  table_label text check (table_label is null or length(table_label) <= 30),
  note text check (note is null or length(note) <= 150),
  status text not null default 'booked' check (status in ('booked','seated','done','cancelled','no_show')),
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create index reservations_tenant_time on public.reservations (tenant_id, at);
alter table public.reservations enable row level security;
create policy reservations_read on public.reservations for select using (is_active_member(tenant_id));
revoke all on public.reservations from anon, public, authenticated;
grant select on public.reservations to authenticated;
create trigger audit_reservations after insert or update or delete on public.reservations for each row execute function audit_trigger();

create or replace function public.create_reservation(p_tenant uuid, p_name text, p_phone text, p_party integer, p_at timestamptz, p_table text, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid;
begin
  perform require_order_access(p_tenant);
  if not feature_on(p_tenant, 'reservations') then raise exception 'feature is off'; end if;
  if p_at is null or p_at < now() - interval '1 day' or p_at > now() + interval '400 days' then raise exception 'invalid time'; end if;
  if p_name is null or length(trim(p_name)) not between 1 and 80 or p_party is null or p_party not between 1 and 50 then raise exception 'invalid reservation'; end if;
  insert into reservations(tenant_id, name, phone, party, at, table_label, note)
    values (p_tenant, trim(p_name), nullif(trim(p_phone), ''), p_party, p_at, nullif(trim(p_table), ''), nullif(trim(p_note), '')) returning id into rid;
  return rid;
end $$;

create or replace function public.set_reservation_status(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare r reservations;
begin
  select * into r from reservations where id = p_id for update;
  if r.id is null then raise exception 'not allowed'; end if;
  perform require_order_access(r.tenant_id);
  if not feature_on(r.tenant_id, 'reservations') then raise exception 'feature is off'; end if;
  if p_status not in ('booked','seated','done','cancelled','no_show') then raise exception 'invalid status'; end if;
  update reservations set status = p_status where id = r.id;
end $$;

-- per menu item over a period (paid, not cancelled): qty, revenue, unit cost from recipes x average cost, margin.
-- cost_known is false when any ingredient has no cost yet, so the app shows "unknown" instead of a fake margin.
create or replace function public.menu_engineering(p_tenant uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform require_inventory_admin(p_tenant);
  if not feature_on(p_tenant, 'menu_engineering') then raise exception 'feature is off'; end if;
  select coalesce(jsonb_agg(x order by x.revenue desc), '[]'::jsonb) into r from (
    select s.menu_item_id, s.name, s.qty, s.revenue,
           uc.unit_cost, coalesce(uc.known, false) as cost_known,
           case when coalesce(uc.known, false) then round(s.revenue - s.qty * uc.unit_cost, 2) end as margin
    from (
      select oi.menu_item_id, max(oi.name) as name, sum(oi.qty)::int as qty, sum(oi.qty * oi.unit_price) as revenue
      from order_items oi join orders o on o.id = oi.order_id
      where oi.tenant_id = p_tenant and o.paid_at is not null and o.status <> 'cancelled' and oi.menu_item_id is not null
        and (o.paid_at at time zone 'Africa/Cairo')::date between coalesce(p_from, date '2000-01-01') and coalesce(p_to, date '2999-01-01')
      group by oi.menu_item_id) s
    left join lateral (
      select round(sum(ri.qty * coalesce(c.avg_cost, 0)), 4) as unit_cost, bool_and(c.avg_cost is not null) as known
      from recipe_items ri left join material_costs c on c.raw_material_id = ri.raw_material_id
      where ri.menu_item_id = s.menu_item_id) uc on true) x;
  return r;
end $$;

revoke execute on function public.set_item_course(uuid, integer), public.fire_next_course(uuid),
  public.create_reservation(uuid, text, text, integer, timestamptz, text, text), public.set_reservation_status(uuid, text),
  public.menu_engineering(uuid, date, date) from anon, public;
grant execute on function public.set_item_course(uuid, integer), public.fire_next_course(uuid),
  public.create_reservation(uuid, text, text, integer, timestamptz, text, text), public.set_reservation_status(uuid, text),
  public.menu_engineering(uuid, date, date) to authenticated;
commit;
