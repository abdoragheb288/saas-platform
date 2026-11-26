# Shared core: architecture and sequencing (steps 4 to 8)

Status: written before step 4. Source of the feature list: the approved feature matrix (66 features: 37 shared core, 16 family packs, 13 type-specific).

## Rules that never change
1. Code checks "module on" (a capability), never the business type. A business type is only a preset that turns modules on and fills defaults.
2. Every migration is additive: new tables, new nullable or defaulted columns, new functions. No drops, no renames, no type changes for at least two releases. Old app builds keep working against the new database.
3. Rollback script written first, rehearsed on pglite (apply, test, roll back, check data, re-apply).
4. Real tenants (molana, dalagona) are only ever read for before/after counts. Fixtures use their own IDs and are removed by exact ID.
5. One writer per fact. Stock changes only through stock_movements, money only through payments and refunds. Reports read these, they never hold their own copy.
6. Stored numbers on orders. Anything that affects price (discount, tax, promotion, price list) is written onto the order at the time, so old orders never change when settings change.
7. Deploys are batched. Each deploy leaves the live app working; the database goes first and stays compatible with the previous app build.
8. Items that need an outside party (ETA e-receipt, delivery-app integrations, payment gateways, hardware, anything an accountant must sign off) are deferred and listed with what is needed.

## Data model plan

### Step 4: catalog, customers, capability registry
- capabilities: a fixed list of module codes (extends the existing tenant_modules). presets: a business type maps to a default module list and default settings. Applying a preset only inserts missing module rows; it never turns off what the owner enabled.
- Catalog: menu_items stays the sellable product. New product_variants (menu_item_id, name, sku, barcode, price, attributes jsonb). A product without variants behaves exactly as today. order_items gets a nullable variant_id; unit_price and name are still copied onto the line.
- Categories and brands: categories exist; add brands. Barcodes: unique per tenant on variants and on menu_items.
- customers (tenant, name, phone unique per tenant, notes). orders.customer_id nullable. Loyalty: loyalty_ledger (customer, delta points, reason, order_id), balance = sum. Gift cards and store credit: one credit_ledger per customer or card (delta, reason), balance = sum. Credit as a payment method widens payments.method in its own migration.
- Promotions and price lists: rules tables; the result is stored on the order as discount lines (never recomputed for old orders).

### Step 5: inventory control
- Same ledger. stocktake (session, counted qty per material, difference posted as one adjust movement). reorder_point on raw_materials. purchase_orders and purchase_order_items (receiving a PO calls the existing receive_purchase). supplier balances = purchases minus supplier payments. Transfers between branches = two movements linked by transfer_id. Wastage = movement with reason waste. Batch and expiry: stock_batches per material with FEFO consumption, used only where the batch module is on. Weighed items: quantity is already numeric, so a unit and a scale flag are enough.

### Step 6: non-external parts of channels and compliance
- Receipts (print/share layout from stored order numbers), offline queue (client-side, uses the existing idempotency keys), staff roles and PIN (extends tenant_members; the server still checks the role on every function), expenses (expenses table, shown in the report). Deferred: ETA e-receipt, delivery apps, payment gateways, hardware.

### Step 7: type packs
- Food: modifiers, tables and tabs, split bill, kitchen tickets, tips (separate from tax and revenue), combos. Retail: exchanges (return plus new sale), layaway, commission, bundles. Type-only items last. Each is a module, not a branch in the core.

### Step 8: presets
- Pure data: a preset row per business type listing modules, units, categories, tax default and terms. No code paths.

## Migration safety checklist (per step)
1. Read the live schema for every object touched (not only the migration files).
2. Write the rollback; list which data would be lost on rollback (new tables only).
3. Rehearse on pglite: apply on top of the real history, run behaviour tests, roll back, compare counts, re-apply.
4. Before: read-only counts and totals for molana and dalagona. After: identical (except new additive rows). Stop and roll back on any difference.
5. Apply through the SQL editor in one transaction. Verify functions, grants and RLS exist.
6. Deploy the app, then fixture check live (sign up fixture, exercise the new calls, delete by exact ID, re-check counts).

## Compatibility with live tenants
- New columns default so that existing behaviour is unchanged (tax 0, discount 0, no variants, no customer).
- Old RPC signatures stay (pay_order keeps working; new capabilities are new functions).
- RLS: every new table has tenant-scoped policies and revoked default grants; writes go through security definer functions that check the role and the module.

## Test strategy
- Unit tests for pure logic (money math, split, drawer difference, costing).
- pglite rehearsal modules per step with explicit assertions (rules, retry safety, role limits, rollback).
- Widget tests at 320 and 390 px for each new screen, Arabic RTL, no overflow.
- Live fixture check after each deploy, then exact-ID cleanup and before/after counts on the real tenants.
