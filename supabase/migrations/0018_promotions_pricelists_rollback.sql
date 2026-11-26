-- Undo for 0018_promotions_pricelists.sql. Drops only what 0018 added.
-- Data lost on rollback: promotions, price lists and their prices, and the order links to them.
-- Discounts already applied stay on the orders (discount_amount / discount_reason are from 0015); order lines keep their prices.
begin;
drop function if exists public.apply_price_list(uuid, uuid);
drop function if exists public.apply_promotion(uuid, uuid);
alter table public.orders drop column if exists promotion_id;
alter table public.orders drop column if exists price_list_id;
drop table if exists public.price_list_items;
drop table if exists public.price_lists;
drop table if exists public.promotions;
commit;
