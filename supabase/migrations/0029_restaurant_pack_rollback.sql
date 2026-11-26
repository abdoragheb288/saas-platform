-- Rollback of 0029 restaurant pack. Reservations and course settings are dropped with it.
begin;
drop function if exists public.menu_engineering(uuid, date, date);
drop function if exists public.set_reservation_status(uuid, text);
drop function if exists public.create_reservation(uuid, text, text, integer, timestamptz, text, text);
drop function if exists public.fire_next_course(uuid);
drop function if exists public.set_item_course(uuid, integer);
drop table if exists public.reservations;
alter table public.order_items drop column if exists course;
alter table public.orders drop column if exists fired_courses;
delete from public.business_presets where code in ('courses','reservations','queue_display','menu_engineering');
delete from public.tenant_features where code in ('courses','reservations','queue_display','menu_engineering');
delete from public.capabilities where code in ('courses','reservations','queue_display','menu_engineering');
commit;
