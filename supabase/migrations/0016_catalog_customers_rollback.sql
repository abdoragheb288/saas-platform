-- Undo for 0016_catalog_customers.sql. Drops only what 0016 added.
-- Data lost on rollback: customers, loyalty points, brands, product barcodes, order-to-customer links.
-- Orders, payments, stock and costs are untouched. Take a backup of those new tables first if they hold real data.
begin;
drop function if exists public.customer_summary(uuid);
drop function if exists public.adjust_loyalty(uuid, integer, text);
drop function if exists public.set_order_customer(uuid, uuid);
drop function if exists public.upsert_customer(uuid, text, text, text, uuid);
drop trigger if exists menu_items_brand_guard on public.menu_items;
drop function if exists public.menu_item_brand_same_tenant();
drop index if exists public.menu_items_barcode_uq;
alter table public.menu_items drop column if exists barcode;
alter table public.menu_items drop column if exists brand_id;
alter table public.orders drop column if exists customer_id;
drop table if exists public.loyalty_ledger;
drop table if exists public.customers;
drop table if exists public.brands;
drop table if exists public.capabilities;
commit;
