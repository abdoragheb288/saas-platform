-- Undo for 0021_inventory_control.sql. Drops only what 0021 added.
-- Data lost: stocktake sessions, purchase orders, supplier payments, preset rows for the new codes.
-- Stock movements already posted by stocktakes/waste stay as normal history (reason 'adjust', note prefix 'stocktake:' / 'waste:').
begin;
drop function if exists public.low_stock(uuid);
drop function if exists public.record_waste(uuid, numeric, text);
drop function if exists public.waste_report(uuid, date, date);
drop function if exists public.start_stocktake(uuid, uuid);
drop function if exists public.set_stocktake_count(uuid, uuid, numeric);
drop function if exists public.post_stocktake(uuid);
drop function if exists public.create_purchase_order(uuid, uuid, text, date, jsonb, uuid);
drop function if exists public.cancel_purchase_order(uuid);
drop function if exists public.receive_purchase_order(uuid, jsonb);
drop function if exists public.pay_supplier(uuid, uuid, numeric, text, uuid);
drop function if exists public.supplier_balances(uuid);
drop table if exists public.supplier_payments;
drop table if exists public.purchase_order_items;
drop table if exists public.purchase_orders;
drop table if exists public.stocktake_lines;
drop table if exists public.stocktake_sessions;
delete from public.business_presets where code in ('stocktake','purchase_orders','supplier_ledger','wastage');
delete from public.tenant_features where code in ('stocktake','purchase_orders','supplier_ledger','wastage');
delete from public.capabilities where code in ('stocktake','purchase_orders','supplier_ledger','wastage');
commit;
