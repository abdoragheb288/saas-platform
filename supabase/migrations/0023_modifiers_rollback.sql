-- Undo for 0023_modifiers.sql. Restores create_order (0017) and apply_price_list (0018) exactly, then drops what 0023 added.
-- Data lost on rollback: the modifiers list and the per-line modifier snapshot (line names and prices on past orders stay).
begin;
create or replace function public.create_order(p_tenant uuid, p_table text, p_note text, p_lines jsonb, p_key uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare oid uuid; num integer; tot numeric(12,2) := 0; ln jsonb; mi menu_items; pv product_variants; q integer; cnt integer; ex orders; vid uuid; up numeric(10,2); nm text;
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
    vid := null; up := mi.price; nm := mi.name;
    if nullif(ln->>'variant_id', '') is not null then
      select * into pv from product_variants
        where id = (ln->>'variant_id')::uuid and menu_item_id = mi.id and tenant_id = p_tenant and active;
      if pv.id is null then raise exception 'unknown or inactive variant'; end if;
      vid := pv.id; up := pv.price; nm := mi.name || ' - ' || pv.name;
    end if;
    insert into order_items(order_id, tenant_id, menu_item_id, name, unit_price, qty, variant_id)
      values (oid, p_tenant, mi.id, nm, up, q, vid);
    tot := tot + up * q;
  end loop;
  update orders set total = tot where id = oid;
  return jsonb_build_object('id', oid, 'number', num, 'total', tot);
end $$;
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

drop table public.modifiers cascade;
alter table public.order_items drop column modifiers;
commit;
