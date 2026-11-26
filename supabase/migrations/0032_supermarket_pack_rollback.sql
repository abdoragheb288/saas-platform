-- Rollback of 0032 supermarket pack (cost history, supplier deals, held carts).
begin;
drop function if exists public.hold_cart(uuid, text, jsonb);
drop function if exists public.recall_cart(uuid);
drop function if exists public.upsert_supplier_deal(uuid, uuid, uuid, numeric, date, date, text);
drop function if exists public.remove_supplier_deal(uuid);
drop trigger if exists material_cost_history_trg on public.material_costs;
drop function if exists public.material_cost_history_fn();
drop table if exists public.held_carts;
drop table if exists public.supplier_deals;
drop table if exists public.material_cost_history;
delete from public.business_presets where code in ('hold_cart','supplier_deals','cost_history');
delete from public.tenant_features where code in ('hold_cart','supplier_deals','cost_history');
delete from public.capabilities where code in ('hold_cart','supplier_deals','cost_history');
commit;
