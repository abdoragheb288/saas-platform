-- Step 4 (part 3): promotions (ready-made discounts) and price lists (wholesale, delivery...). Additive.
-- Nothing changes for existing orders. Rollback: 0018_promotions_pricelists_rollback.sql
begin;

create table public.promotions (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 60),
  kind text not null check (kind in ('percent','amount')),
  value numeric(10,2) not null check (value > 0),
  min_total numeric(12,2) not null default 0 check (min_total >= 0),
  starts_at timestamptz,
  ends_at timestamptz,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check (kind <> 'percent' or value <= 100),
  check (ends_at is null or starts_at is null or ends_at > starts_at),
  unique (tenant_id, name)
);
create table public.price_lists (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 60),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (tenant_id, name)
);
create table public.price_list_items (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  price_list_id uuid not null references public.price_lists(id) on delete cascade,
  menu_item_id uuid not null references public.menu_items(id) on delete cascade,
  variant_id uuid references public.product_variants(id) on delete cascade,
  price numeric(10,2) not null check (price >= 0)
);
create unique index price_list_items_uq on public.price_list_items (price_list_id, menu_item_id, coalesce(variant_id, '00000000-0000-0000-0000-000000000000'::uuid));

create or replace function public.price_list_item_guard() returns trigger language plpgsql as $$
begin
  if not exists (select 1 from price_lists where id = new.price_list_id and tenant_id = new.tenant_id)
     or not exists (select 1 from menu_items where id = new.menu_item_id and tenant_id = new.tenant_id)
     or (new.variant_id is not null and not exists (select 1 from product_variants where id = new.variant_id and menu_item_id = new.menu_item_id and tenant_id = new.tenant_id)) then
    raise exception 'row not in this tenant';
  end if;
  return new;
end $$;
create trigger price_list_items_guard before insert or update on public.price_list_items for each row execute function price_list_item_guard();

alter table public.promotions enable row level security;
alter table public.price_lists enable row level security;
alter table public.price_list_items enable row level security;
create policy promotions_read on public.promotions for select using (is_member(tenant_id));
create policy promotions_ins on public.promotions for insert with check (is_tenant_admin(tenant_id));
create policy promotions_upd on public.promotions for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy promotions_del on public.promotions for delete using (is_tenant_admin(tenant_id));
create policy price_lists_read on public.price_lists for select using (is_member(tenant_id));
create policy price_lists_ins on public.price_lists for insert with check (is_tenant_admin(tenant_id));
create policy price_lists_upd on public.price_lists for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy price_lists_del on public.price_lists for delete using (is_tenant_admin(tenant_id));
create policy price_list_items_read on public.price_list_items for select using (is_member(tenant_id));
create policy price_list_items_ins on public.price_list_items for insert with check (is_tenant_admin(tenant_id));
create policy price_list_items_upd on public.price_list_items for update using (is_tenant_admin(tenant_id)) with check (is_tenant_admin(tenant_id));
create policy price_list_items_del on public.price_list_items for delete using (is_tenant_admin(tenant_id));
revoke all on public.promotions, public.price_lists, public.price_list_items from anon, public, authenticated;
grant select, delete on public.promotions, public.price_lists, public.price_list_items to authenticated;
grant insert (tenant_id, name, kind, value, min_total, starts_at, ends_at), update (name, kind, value, min_total, starts_at, ends_at, active) on public.promotions to authenticated;
grant insert (tenant_id, name), update (name, active) on public.price_lists to authenticated;
grant insert (tenant_id, price_list_id, menu_item_id, variant_id, price), update (price) on public.price_list_items to authenticated;
create trigger audit_promotions after insert or update or delete on public.promotions for each row execute function audit_trigger();
create trigger audit_price_lists after insert or update or delete on public.price_lists for each row execute function audit_trigger();
create trigger audit_price_list_items after insert or update or delete on public.price_list_items for each row execute function audit_trigger();

alter table public.orders
  add column promotion_id uuid references public.promotions(id) on delete set null,
  add column price_list_id uuid references public.price_lists(id) on delete set null;

-- Apply a ready-made promotion to an unpaid order. It replaces any discount already on the order.
-- Promotions are set by the owner, so the cashier discount cap does not apply to them.
create or replace function public.apply_promotion(p_order uuid, p_promo uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; pr promotions; amt numeric;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if o.status = 'cancelled' then raise exception 'order is cancelled'; end if;
  if o.paid_at is not null then raise exception 'order already paid'; end if;
  if p_promo is null then
    update orders set discount_amount = 0, discount_reason = null, discount_by = null, promotion_id = null where id = p_order;
    return jsonb_build_object('discount', 0, 'payable', order_payable(p_order));
  end if;
  select * into pr from promotions where id = p_promo and tenant_id = o.tenant_id and active;
  if pr.id is null then raise exception 'promotion not available'; end if;
  if (pr.starts_at is not null and now() < pr.starts_at) or (pr.ends_at is not null and now() > pr.ends_at) then raise exception 'promotion not available'; end if;
  if o.total < pr.min_total then raise exception 'order below the promotion minimum'; end if;
  amt := least(o.total, case pr.kind when 'percent' then round(o.total * pr.value / 100, 2) else pr.value end);
  update orders set discount_amount = amt, discount_reason = left('عرض: ' || pr.name, 100), discount_by = auth.uid(), promotion_id = pr.id where id = p_order;
  return jsonb_build_object('discount', amt, 'payable', order_payable(p_order));
end $$;

-- Reprice the lines of an unpaid order from a price list (items not in the list keep their price).
-- A null list puts every line back to the current menu price. Refused while the order carries a discount.
create or replace function public.apply_price_list(p_order uuid, p_list uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; l price_lists; tot numeric(12,2);
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if o.status = 'cancelled' then raise exception 'order is cancelled'; end if;
  if o.paid_at is not null then raise exception 'order already paid'; end if;
  if o.discount_amount > 0 then raise exception 'remove the discount first'; end if;
  if p_list is not null then
    select * into l from price_lists where id = p_list and tenant_id = o.tenant_id and active;
    if l.id is null then raise exception 'price list not available'; end if;
  end if;
  update order_items oi set unit_price = coalesce(
      (select pli.price from price_list_items pli where pli.price_list_id = p_list and pli.menu_item_id = oi.menu_item_id
         and pli.variant_id is not distinct from oi.variant_id),
      (select pv.price from product_variants pv where pv.id = oi.variant_id),
      (select mi.price from menu_items mi where mi.id = oi.menu_item_id),
      oi.unit_price)
    where oi.order_id = p_order;
  select coalesce(sum(unit_price * qty), 0) into tot from order_items where order_id = p_order;
  update orders set total = tot, price_list_id = p_list where id = p_order;
  return jsonb_build_object('total', tot, 'payable', order_payable(p_order));
end $$;

grant execute on function public.apply_promotion(uuid, uuid) to authenticated;
grant execute on function public.apply_price_list(uuid, uuid) to authenticated;
revoke execute on function public.apply_promotion(uuid, uuid), public.apply_price_list(uuid, uuid) from anon, public;
commit;
