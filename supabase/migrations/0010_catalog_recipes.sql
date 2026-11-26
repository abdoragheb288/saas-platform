-- 0010: organised catalogue (categories -> products), raw materials, recipes, stock movements.
-- Raw materials and stock need the tenant module 'inventory'. Recipes (and the automatic deduction) additionally
-- need the separate 'recipes' module (plans: operations and business). Orders still need 'cashier'.
-- Stock rule (user decision, 19851982): the recipe is deducted when an order moves to 'preparing'.
-- Starting preparation is refused when a raw material is short (adjust the stock first).
-- Cancelling before preparation touches no stock (nothing was consumed). Once preparation has started,
-- cancelling never returns materials. Paid orders still cannot be cancelled (no refund feature).
-- Stock quantities change only through the functions below, never by a direct table write.

create table public.menu_categories (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 60),
  sort_order integer not null default 0 check (sort_order between 0 and 10000),
  created_at timestamptz not null default now(),
  unique (tenant_id, name)
);

alter table public.menu_items add column category_id uuid references public.menu_categories(id) on delete set null;
create index menu_items_category on public.menu_items (category_id);

-- a product can only sit in a category of its own tenant
create or replace function public.menu_item_category_same_tenant() returns trigger
language plpgsql as $$
begin
  if new.category_id is not null and not exists (
    select 1 from menu_categories c where c.id = new.category_id and c.tenant_id = new.tenant_id) then
    raise exception 'category belongs to another business';
  end if;
  return new;
end $$;
create trigger menu_items_category_guard before insert or update of category_id, tenant_id on public.menu_items
  for each row execute function public.menu_item_category_same_tenant();

-- unit is fixed per material (base units only, so recipes and stock always use the same unit)
create table public.raw_materials (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  unit text not null check (unit in ('g','ml','piece')),
  stock numeric(14,3) not null default 0,
  min_stock numeric(14,3) not null default 0 check (min_stock >= 0 and min_stock <= 100000000),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (tenant_id, name)
);

create table public.recipe_items (
  menu_item_id uuid not null references public.menu_items(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete restrict,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  qty numeric(14,3) not null check (qty > 0 and qty <= 1000000),
  primary key (menu_item_id, raw_material_id)
);
create index recipe_items_material on public.recipe_items (raw_material_id);

create table public.stock_movements (
  id bigint generated always as identity primary key,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete cascade,
  delta numeric(14,3) not null check (delta <> 0),
  reason text not null check (reason in ('initial','purchase','adjust','sale')),
  order_id uuid references public.orders(id) on delete set null,
  note text check (note is null or length(note) <= 200),
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now()
);
create index stock_movements_material on public.stock_movements (raw_material_id, id desc);
create index stock_movements_order on public.stock_movements (order_id) where order_id is not null;

alter table public.menu_categories enable row level security;
alter table public.raw_materials enable row level security;
alter table public.recipe_items enable row level security;
alter table public.stock_movements enable row level security;

create policy cat_read on menu_categories for select using (is_active_member(tenant_id));
create policy cat_ins on menu_categories for insert with check (is_tenant_admin(tenant_id));
create policy cat_upd on menu_categories for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy cat_del on menu_categories for delete using (is_tenant_admin(tenant_id));
create policy mat_read on raw_materials for select using (is_active_member(tenant_id));
create policy mat_ins on raw_materials for insert with check (is_tenant_admin(tenant_id));
create policy mat_upd on raw_materials for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy rec_read on recipe_items for select using (is_active_member(tenant_id));
create policy mov_read on stock_movements for select using (is_active_member(tenant_id));

revoke all on menu_categories, raw_materials, recipe_items, stock_movements from anon, public;
revoke all on menu_categories, raw_materials, recipe_items, stock_movements from authenticated;
grant select on menu_categories, raw_materials, recipe_items, stock_movements to authenticated;
grant insert (tenant_id, name, sort_order), update (name, sort_order), delete on menu_categories to authenticated;
-- stock and unit are NOT writable directly: creation starts at 0, quantities move through adjust_stock / orders
grant insert (tenant_id, name, unit, min_stock, active), update (name, min_stock, active) on raw_materials to authenticated;

create trigger audit_menu_categories after insert or update or delete on menu_categories for each row execute function audit_trigger();
create trigger audit_raw_materials after insert or update or delete on raw_materials for each row execute function audit_trigger();

create or replace function public.has_tenant_module(t uuid, m text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from tenant_modules where tenant_id = t and module_code = m and enabled) $$;
revoke execute on function public.has_tenant_module(uuid, text) from anon, public, authenticated;

-- raw materials / recipes need an active tenant with the inventory module and an owner/manager caller
create or replace function public.require_inventory_admin(t uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not is_active_member(t) or not is_tenant_admin(t) then raise exception 'not allowed'; end if;
  if not has_tenant_module(t, 'inventory') then raise exception 'inventory module is not enabled'; end if;
end $$;
revoke execute on function public.require_inventory_admin(uuid) from anon, public, authenticated;

-- Receive stock (purchase), correct it (adjust) or set the opening balance (initial). Owner/manager only.
-- delta is signed. 'purchase' and 'initial' must be positive; 'adjust' may be either sign.
create or replace function public.adjust_stock(p_material uuid, p_delta numeric, p_reason text, p_note text default null)
returns numeric language plpgsql security definer set search_path = public as $$
declare m raw_materials; newstock numeric;
begin
  select * into m from raw_materials where id = p_material for update;
  if m.id is null then raise exception 'not allowed'; end if;
  perform require_inventory_admin(m.tenant_id);
  if p_reason not in ('initial','purchase','adjust') then raise exception 'invalid reason'; end if;
  if p_delta is null or p_delta = 0 or abs(p_delta) > 100000000 then raise exception 'invalid quantity'; end if;
  if p_reason in ('initial','purchase') and p_delta < 0 then raise exception 'invalid quantity'; end if;
  update raw_materials set stock = stock + p_delta where id = p_material returning stock into newstock;
  insert into stock_movements(tenant_id, raw_material_id, delta, reason, note)
    values (m.tenant_id, p_material, p_delta, p_reason, nullif(trim(p_note), ''));
  return newstock;
end $$;

create or replace function public.require_recipes_admin(t uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_inventory_admin(t);
  if not has_tenant_module(t, 'recipes') then raise exception 'recipes module is not enabled'; end if;
end $$;
revoke execute on function public.require_recipes_admin(uuid) from anon, public, authenticated;

-- Replace a product's recipe in one step. p_lines: [{"raw_material_id": "...", "qty": 18}, ...] (empty array clears it).
create or replace function public.set_recipe(p_item uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare mi menu_items; ln jsonb; q numeric; rid uuid; seen uuid[] := '{}';
begin
  select * into mi from menu_items where id = p_item for update;
  if mi.id is null then raise exception 'not allowed'; end if;
  perform require_recipes_admin(mi.tenant_id);
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) > 40 then raise exception 'invalid recipe'; end if;
  delete from recipe_items where menu_item_id = p_item;
  for ln in select * from jsonb_array_elements(p_lines) loop
    begin q := (ln->>'qty')::numeric; rid := (ln->>'raw_material_id')::uuid; exception when others then raise exception 'invalid recipe'; end;
    if q is null or rid is null or q <= 0 or q > 1000000 then raise exception 'invalid recipe'; end if;
    if rid = any(seen) then raise exception 'duplicate ingredient'; end if;
    if not exists (select 1 from raw_materials where id = rid and tenant_id = mi.tenant_id) then raise exception 'unknown raw material'; end if;
    seen := seen || rid;
    insert into recipe_items(menu_item_id, raw_material_id, tenant_id, qty) values (p_item, rid, mi.tenant_id, q);
  end loop;
  insert into audit_log(actor, actor_email, action, table_name, row_id, new_data)
    select auth.uid(), (select email from auth.users where id = auth.uid()), 'recipe_set', 'recipe_items', p_item::text,
           jsonb_build_object('menu_item', mi.name, 'lines', p_lines);
end $$;

-- create_order: identical to 0009 (stock is not touched when an order is created)
create or replace function public.create_order(p_tenant uuid, p_table text, p_note text, p_lines jsonb, p_key uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare oid uuid; num integer; tot numeric(12,2) := 0; ln jsonb; mi menu_items; q integer; cnt integer; ex orders;
begin
  perform require_order_access(p_tenant);
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' then raise exception 'invalid lines'; end if;
  cnt := jsonb_array_length(p_lines);
  if cnt < 1 or cnt > 50 then raise exception 'an order needs 1 to 50 lines'; end if;
  perform 1 from tenants where id = p_tenant for update;
  if p_key is not null then
    select * into ex from orders where tenant_id = p_tenant and client_key = p_key;
    if ex.id is not null then
      return jsonb_build_object('id', ex.id, 'number', ex.number, 'total', ex.total);
    end if;
  end if;
  select coalesce(max(number), 0) + 1 into num from orders where tenant_id = p_tenant;
  insert into orders(tenant_id, number, table_label, note, total, client_key)
    values (p_tenant, num, nullif(trim(p_table), ''), nullif(trim(p_note), ''), 0, p_key) returning id into oid;
  for ln in select * from jsonb_array_elements(p_lines) loop
    begin q := (ln->>'qty')::integer; exception when others then raise exception 'invalid quantity'; end;
    if q is null or q < 1 or q > 99 then raise exception 'invalid quantity'; end if;
    select * into mi from menu_items
      where id = nullif(ln->>'menu_item_id', '')::uuid and tenant_id = p_tenant and active;
    if mi.id is null then raise exception 'unknown or inactive menu item'; end if;
    insert into order_items(order_id, tenant_id, menu_item_id, name, unit_price, qty)
      values (oid, p_tenant, mi.id, mi.name, mi.price, q);
    tot := tot + mi.price * q;
  end loop;
  update orders set total = tot where id = oid;
  return jsonb_build_object('id', oid, 'number', num, 'total', tot);
end $$;

-- set_order_status: same rules as 0009; starting preparation deducts the recipe (inventory + recipes modules)
create or replace function public.set_order_status(p_order uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare o orders; prev text; r record;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if p_status not in ('preparing','ready','served','cancelled') then raise exception 'invalid status'; end if;
  if o.status = p_status then return; end if;
  if p_status = 'cancelled' then
    if o.paid_at is not null then raise exception 'a paid order cannot be cancelled'; end if;
    if o.status not in ('new','preparing','ready') then raise exception 'order cannot be cancelled'; end if;
    update orders set status = 'cancelled', cancelled_at = now() where id = p_order;
  else
    prev := case p_status when 'preparing' then 'new' when 'ready' then 'preparing' else 'ready' end;
    if o.status <> prev then raise exception 'invalid status change'; end if;
    if p_status = 'preparing' and has_tenant_module(o.tenant_id, 'inventory') and has_tenant_module(o.tenant_id, 'recipes') then
      perform 1 from raw_materials where id in (select ri.raw_material_id from order_items oi
              join recipe_items ri on ri.menu_item_id = oi.menu_item_id where oi.order_id = p_order) order by id for update;
      for r in select rm.id m, rm.name nm, rm.stock st, sum(ri.qty * oi.qty) d
               from order_items oi join recipe_items ri on ri.menu_item_id = oi.menu_item_id
               join raw_materials rm on rm.id = ri.raw_material_id
               where oi.order_id = p_order group by rm.id, rm.name, rm.stock order by rm.id loop
        if r.st < r.d then raise exception 'insufficient stock: %', r.nm; end if;
      end loop;
      for r in select ri.raw_material_id m, sum(ri.qty * oi.qty) d
               from order_items oi join recipe_items ri on ri.menu_item_id = oi.menu_item_id
               where oi.order_id = p_order group by ri.raw_material_id order by ri.raw_material_id loop
        update raw_materials set stock = stock - r.d where id = r.m;
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, order_id, created_by)
          values (o.tenant_id, r.m, -r.d, 'sale', p_order, auth.uid());
      end loop;
    end if;
    update orders set status = p_status where id = p_order;
  end if;
end $$;

grant execute on function adjust_stock(uuid,numeric,text,text), set_recipe(uuid,jsonb) to authenticated;
revoke execute on function adjust_stock(uuid,numeric,text,text), set_recipe(uuid,jsonb) from anon, public;
grant execute on function create_order(uuid,text,text,jsonb,uuid), set_order_status(uuid,text) to authenticated;
revoke execute on function create_order(uuid,text,text,jsonb,uuid), set_order_status(uuid,text) from anon, public;

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.raw_materials;
  end if;
end $$;
