-- 0009: restaurant/cafe daily flow: menu -> order -> preparation -> cashier -> daily report.
-- Every write goes through a SECURITY DEFINER function that re-checks membership, tenant status
-- and the 'cashier' module. Prices and totals are computed here, never taken from the client.

create table public.menu_items (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  price numeric(10,2) not null check (price >= 0 and price <= 100000),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (tenant_id, name)
);

-- Fulfilment (status) and payment (paid_at/payment_method) are independent, so an order can be
-- paid before it is prepared (counter service) or after it is served (table service).
-- Payment here only RECORDS money collected outside the system (cash drawer, card terminal).
create table public.orders (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  number integer not null,
  status text not null default 'new' check (status in ('new','preparing','ready','served','cancelled')),
  table_label text check (table_label is null or length(table_label) <= 40),
  note text check (note is null or length(note) <= 200),
  total numeric(12,2) not null check (total >= 0),
  payment_method text check (payment_method in ('cash','card')),
  client_key uuid,
  created_by uuid references auth.users(id) default auth.uid(),
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  paid_by uuid references auth.users(id),
  cancelled_at timestamptz,
  unique (tenant_id, number),
  check ((paid_at is null) = (payment_method is null)),
  check ((status = 'cancelled') = (cancelled_at is not null)),
  check (status <> 'cancelled' or paid_at is null)
);
create unique index orders_client_key on public.orders (tenant_id, client_key) where client_key is not null;
create index orders_tenant_status on public.orders (tenant_id, status, created_at);
create index orders_tenant_paid on public.orders (tenant_id, paid_at);

create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  menu_item_id uuid references public.menu_items(id) on delete set null,
  name text not null,
  unit_price numeric(10,2) not null check (unit_price >= 0),
  qty integer not null check (qty between 1 and 99)
);
create index order_items_order on public.order_items (order_id);

alter table public.menu_items enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;

create policy menu_read on menu_items for select using (is_active_member(tenant_id));
create policy menu_admin_ins on menu_items for insert with check (is_tenant_admin(tenant_id));
create policy menu_admin_upd on menu_items for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy menu_admin_del on menu_items for delete using (is_tenant_admin(tenant_id));
create policy orders_read on orders for select using (is_active_member(tenant_id));
create policy order_items_read on order_items for select using (is_active_member(tenant_id));

revoke all on menu_items, orders, order_items from anon, public;
revoke insert, update, delete on orders, order_items from authenticated;
grant select on orders, order_items to authenticated;
grant select, insert, update, delete on menu_items to authenticated;

create trigger audit_menu after insert or update or delete on menu_items for each row execute function audit_trigger();
create trigger audit_orders after insert or update or delete on orders for each row execute function audit_trigger();

-- common guard: caller is an approved member of an active tenant that has the cashier module
create or replace function public.require_order_access(t uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not is_active_member(t) then raise exception 'not allowed'; end if;
  if not exists (select 1 from tenant_modules where tenant_id = t and module_code = 'cashier' and enabled) then
    raise exception 'cashier module is not enabled';
  end if;
end $$;

-- p_lines: [{"menu_item_id": "...", "qty": 2}, ...]
-- p_key makes the call idempotent: a retry or double tap with the same key returns the first order.
create or replace function public.create_order(p_tenant uuid, p_table text, p_note text, p_lines jsonb, p_key uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare oid uuid; num integer; tot numeric(12,2) := 0; ln jsonb; mi menu_items; q integer; cnt integer; ex orders;
begin
  perform require_order_access(p_tenant);
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' then raise exception 'invalid lines'; end if;
  cnt := jsonb_array_length(p_lines);
  if cnt < 1 or cnt > 50 then raise exception 'an order needs 1 to 50 lines'; end if;
  -- serialise numbering per tenant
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

-- new -> preparing -> ready -> served. Cancel only while unpaid and not served.
-- Repeating the change that is already in effect is a no-op, so a retry or double tap is safe.
create or replace function public.set_order_status(p_order uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare o orders; prev text;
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
    update orders set status = p_status where id = p_order;
  end if;
end $$;

-- Records a payment collected outside the system. Allowed at any stage of an open order.
-- Same method again is a no-op (retry safe); a different method on a paid order is refused.
create or replace function public.pay_order(p_order uuid, p_method text) returns void
language plpgsql security definer set search_path = public as $$
declare o orders;
begin
  if p_method not in ('cash','card') then raise exception 'invalid payment method'; end if;
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if o.status = 'cancelled' then raise exception 'order is cancelled'; end if;
  if o.paid_at is not null then
    if o.payment_method = p_method then return; end if;
    raise exception 'order already paid';
  end if;
  update orders set payment_method = p_method, paid_at = now(), paid_by = auth.uid() where id = p_order;
end $$;

-- Daily report for one calendar day in Cairo time. Revenue counts paid orders by payment time.
create or replace function public.daily_report(p_tenant uuid, p_day date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s timestamptz; e timestamptz; r jsonb;
begin
  perform require_order_access(p_tenant);
  p_day := coalesce(p_day, (now() at time zone 'Africa/Cairo')::date); -- null means today in Cairo
  s := p_day::timestamp at time zone 'Africa/Cairo';
  e := (p_day + 1)::timestamp at time zone 'Africa/Cairo';
  select jsonb_build_object(
    'day', p_day,
    'paid_count', count(*) filter (where paid_at is not null and paid_at >= s and paid_at < e),
    'revenue', coalesce(sum(total) filter (where paid_at is not null and paid_at >= s and paid_at < e), 0),
    'cash', coalesce(sum(total) filter (where payment_method = 'cash' and paid_at >= s and paid_at < e), 0),
    'card', coalesce(sum(total) filter (where payment_method = 'card' and paid_at >= s and paid_at < e), 0),
    'cancelled_count', count(*) filter (where status = 'cancelled' and cancelled_at >= s and cancelled_at < e),
    'open_count', count(*) filter (where status in ('new','preparing','ready')),
    'unpaid_count', count(*) filter (where status <> 'cancelled' and paid_at is null),
    'unpaid_total', coalesce(sum(total) filter (where status <> 'cancelled' and paid_at is null), 0)
  ) into r from orders where tenant_id = p_tenant;
  return r || jsonb_build_object('top_items', coalesce((
    select jsonb_agg(jsonb_build_object('name', x.name, 'qty', x.q) order by x.q desc, x.name)
    from (select i.name, sum(i.qty)::int q from order_items i join orders o on o.id = i.order_id
          where o.tenant_id = p_tenant and o.paid_at >= s and o.paid_at < e
          group by i.name order by sum(i.qty) desc, i.name limit 5) x), '[]'::jsonb));
end $$;

grant execute on function create_order(uuid,text,text,jsonb,uuid), set_order_status(uuid,text), pay_order(uuid,text), daily_report(uuid,date) to authenticated;
revoke execute on function create_order(uuid,text,text,jsonb,uuid), set_order_status(uuid,text), pay_order(uuid,text), daily_report(uuid,date), require_order_access(uuid) from anon, public;
revoke execute on function require_order_access(uuid) from authenticated;

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.orders;
  end if;
end $$;
