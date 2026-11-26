-- Step 4 (part 1): customers, loyalty points, brands, barcodes, capability registry.
-- Additive only. Old app builds keep working: every new column is nullable, every new object is new.
-- Rollback: 0016_catalog_customers_rollback.sql
begin;

-- capability registry: the fixed list of module codes the code may check (never a business type)
create table public.capabilities (
  code text primary key check (code ~ '^[a-z_]{2,40}$'),
  family text not null check (family in ('core','food','retail')),
  label_ar text not null,
  label_en text not null
);
insert into public.capabilities(code, family, label_ar, label_en) values
  ('cashier','core','الكاشير','Cashier'),
  ('inventory','core','المخزون','Inventory'),
  ('recipes','core','الوصفات','Recipes'),
  ('purchasing','core','المشتريات','Purchasing'),
  ('stocktake','core','الجرد','Stocktake'),
  ('central_warehouse','core','المخزن المركزي','Central warehouse'),
  ('payroll','core','المرتبات','Payroll'),
  ('customers','core','العملاء','Customers'),
  ('loyalty','core','نقاط الولاء','Loyalty'),
  ('variants','retail','المقاسات والألوان','Variants'),
  ('barcodes','retail','الباركود','Barcodes'),
  ('tables','food','الطاولات','Tables'),
  ('modifiers','food','الإضافات','Modifiers');
alter table public.capabilities enable row level security;
create policy cap_read on public.capabilities for select using (auth.uid() is not null);
revoke all on public.capabilities from anon, public, authenticated;
grant select on public.capabilities to authenticated;

create table public.brands (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 60),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (tenant_id, name)
);
alter table public.brands enable row level security;
create policy brands_read on public.brands for select using (is_member(tenant_id));
create policy brands_ins on public.brands for insert with check (is_tenant_admin(tenant_id));
create policy brands_upd on public.brands for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
revoke all on public.brands from anon, public, authenticated;
grant select on public.brands to authenticated;
grant insert (tenant_id, name), update (name, active) on public.brands to authenticated;
create trigger audit_brands after insert or update or delete on public.brands for each row execute function audit_trigger();

alter table public.menu_items add column brand_id uuid references public.brands(id) on delete set null;
alter table public.menu_items add column barcode text check (barcode is null or length(barcode) between 1 and 40);
create unique index menu_items_barcode_uq on public.menu_items (tenant_id, barcode) where barcode is not null;

create or replace function public.menu_item_brand_same_tenant() returns trigger
language plpgsql as $$
begin
  if new.brand_id is not null and not exists (select 1 from brands where id = new.brand_id and tenant_id = new.tenant_id) then
    raise exception 'brand belongs to another business';
  end if;
  return new;
end $$;
create trigger menu_items_brand_guard before insert or update of brand_id, tenant_id on public.menu_items
  for each row execute function public.menu_item_brand_same_tenant();

create table public.customers (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  phone text check (phone is null or phone ~ '^[0-9+]{6,20}$'),
  note text check (note is null or length(note) <= 200),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index customers_phone_uq on public.customers (tenant_id, phone) where phone is not null;
alter table public.customers enable row level security;
create policy cust_read on public.customers for select using (is_member(tenant_id));
revoke all on public.customers from anon, public, authenticated;
grant select on public.customers to authenticated;
create trigger audit_customers after insert or update or delete on public.customers for each row execute function audit_trigger();

create table public.loyalty_ledger (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  customer_id uuid not null references public.customers(id) on delete cascade,
  delta integer not null check (delta <> 0 and abs(delta) <= 100000),
  reason text not null check (length(trim(reason)) between 1 and 100),
  order_id uuid references public.orders(id) on delete set null,
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create index loyalty_ledger_customer on public.loyalty_ledger (customer_id);
alter table public.loyalty_ledger enable row level security;
create policy loy_read on public.loyalty_ledger for select using (is_tenant_admin(tenant_id));
revoke all on public.loyalty_ledger from anon, public, authenticated;
grant select on public.loyalty_ledger to authenticated;

alter table public.orders add column customer_id uuid references public.customers(id) on delete set null;

-- create or update a customer (cashier module). p_id null = create. Phone is unique per business.
create or replace function public.upsert_customer(p_tenant uuid, p_name text, p_phone text, p_note text, p_id uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare rid uuid; ph text := nullif(trim(coalesce(p_phone,'')), '');
begin
  perform require_order_access(p_tenant);
  if p_name is null or length(trim(p_name)) = 0 then raise exception 'name required'; end if;
  if p_id is null then
    begin
      insert into customers(tenant_id, name, phone, note) values (p_tenant, trim(p_name), ph, nullif(trim(coalesce(p_note,'')),'')) returning id into rid;
    exception when unique_violation then raise exception 'phone already used by another customer';
    end;
  else
    begin
      update customers set name = trim(p_name), phone = ph, note = nullif(trim(coalesce(p_note,'')),'')
        where id = p_id and tenant_id = p_tenant returning id into rid;
    exception when unique_violation then raise exception 'phone already used by another customer';
    end;
    if rid is null then raise exception 'customer not found'; end if;
  end if;
  return rid;
end $$;

-- attach (or clear with null) a customer on an order of the same business
create or replace function public.set_order_customer(p_order uuid, p_customer uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o orders;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if p_customer is not null and not exists (select 1 from customers where id = p_customer and tenant_id = o.tenant_id) then
    raise exception 'customer not found';
  end if;
  update orders set customer_id = p_customer where id = p_order;
end $$;

-- owner/manager adjusts points; the balance can never go below zero
create or replace function public.adjust_loyalty(p_customer uuid, p_delta integer, p_reason text) returns integer
language plpgsql security definer set search_path = public as $$
declare c customers; bal integer;
begin
  select * into c from customers where id = p_customer for update;
  if c.id is null then raise exception 'customer not found'; end if;
  if auth.uid() is null or not is_tenant_admin(c.tenant_id) then raise exception 'not allowed'; end if;
  if p_delta is null or p_delta = 0 then raise exception 'invalid points'; end if;
  select coalesce(sum(delta),0) into bal from loyalty_ledger where customer_id = p_customer;
  if bal + p_delta < 0 then raise exception 'not enough points'; end if;
  insert into loyalty_ledger(tenant_id, customer_id, delta, reason) values (c.tenant_id, p_customer, p_delta, p_reason);
  return bal + p_delta;
end $$;

-- orders count, money paid net of refunds, and points balance
create or replace function public.customer_summary(p_customer uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c customers; res jsonb;
begin
  select * into c from customers where id = p_customer;
  if c.id is null then raise exception 'customer not found'; end if;
  perform require_order_access(c.tenant_id);
  select jsonb_build_object(
    'orders', (select count(*) from orders where customer_id = p_customer and status <> 'cancelled'),
    'spent', (select coalesce(sum(p.amount),0) from payments p join orders o on o.id = p.order_id where o.customer_id = p_customer)
           - (select coalesce(sum(r.amount),0) from refunds r join orders o on o.id = r.order_id where o.customer_id = p_customer),
    'points', (select coalesce(sum(delta),0) from loyalty_ledger where customer_id = p_customer)) into res;
  return res;
end $$;

revoke execute on function public.upsert_customer(uuid, text, text, text, uuid) from anon, public;
revoke execute on function public.set_order_customer(uuid, uuid) from anon, public;
revoke execute on function public.adjust_loyalty(uuid, integer, text) from anon, public;
revoke execute on function public.customer_summary(uuid) from anon, public;
grant execute on function public.upsert_customer(uuid, text, text, text, uuid) to authenticated;
grant execute on function public.set_order_customer(uuid, uuid) to authenticated;
grant execute on function public.adjust_loyalty(uuid, integer, text) to authenticated;
grant execute on function public.customer_summary(uuid) to authenticated;
commit;
