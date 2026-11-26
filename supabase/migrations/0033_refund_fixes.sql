-- 0033 fixes to approved work: (1) a restocked exchange reverses its share of the profit cost snapshot, a full refund
-- keeps reversing all of it, and the profit view counts revenue net of refunds; (2) restocks go back into the same
-- batches the sale took from. Additive. Rollback: 0033_refund_fixes_rollback.sql
begin;
alter table public.order_costs add column cost_reversed numeric(14,2) not null default 0;
update public.order_costs set cost_reversed = cost_total where reversed and cost_reversed = 0;

-- what each sale took from which batch
create table public.batch_draws (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  order_id uuid not null references public.orders(id) on delete cascade,
  batch_id uuid not null references public.stock_batches(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete cascade,
  qty numeric(14,3) not null check (qty > 0),
  returned numeric(14,3) not null default 0 check (returned >= 0 and returned <= qty),
  created_at timestamptz not null default now()
);
create index batch_draws_order on public.batch_draws (order_id, raw_material_id);
alter table public.batch_draws enable row level security;
create policy batch_draws_read on public.batch_draws for select using (is_tenant_admin(tenant_id));
revoke all on public.batch_draws from anon, public, authenticated;
grant select on public.batch_draws to authenticated;

-- unit cost of each material as it was when the sale started preparing
create table public.order_cost_lines (
  order_id uuid not null references public.orders(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete cascade,
  qty numeric(14,3) not null,
  unit_cost numeric(14,4),
  primary key (order_id, raw_material_id)
);
alter table public.order_cost_lines enable row level security;
create policy order_cost_lines_read on public.order_cost_lines for select using (is_tenant_admin(tenant_id));
revoke all on public.order_cost_lines from anon, public, authenticated;
grant select on public.order_cost_lines to authenticated;

drop function public.consume_batches(uuid, numeric);
create or replace function public.consume_batches(p_material uuid, p_qty numeric, p_order uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare left_q numeric := p_qty; r record; take numeric;
begin
  for r in select id, tenant_id, qty_remaining from stock_batches where raw_material_id = p_material and qty_remaining > 0
           order by expires_on nulls last, received_at, id for update loop
    exit when left_q <= 0;
    take := least(r.qty_remaining, left_q);
    update stock_batches set qty_remaining = qty_remaining - take where id = r.id;
    if p_order is not null then
      insert into batch_draws(tenant_id, order_id, batch_id, raw_material_id, qty) values (r.tenant_id, p_order, r.id, p_material, take);
    end if;
    left_q := left_q - take;
  end loop;
end $$;
revoke execute on function public.consume_batches(uuid, numeric, uuid) from anon, public, authenticated;

-- puts qty back into the batches this order took from (earliest-expiry batch first, the order first-expired-first-out took them). Skips batches already past their date.
create or replace function public.return_batches(p_order uuid, p_material uuid, p_qty numeric) returns void
language plpgsql security definer set search_path = public as $$
declare left_q numeric := p_qty; d record; give numeric;
begin
  for d in select dr.id, dr.batch_id, dr.qty - dr.returned as open_q from batch_draws dr join stock_batches b on b.id = dr.batch_id
           where dr.order_id = p_order and dr.raw_material_id = p_material and dr.qty > dr.returned
             and (b.expires_on is null or b.expires_on >= current_date)
           order by b.expires_on nulls last, b.received_at, dr.id for update of dr loop
    exit when left_q <= 0;
    give := least(d.open_q, left_q);
    update batch_draws set returned = returned + give where id = d.id;
    update stock_batches set qty_remaining = qty_remaining + give where id = d.batch_id;
    left_q := left_q - give;
  end loop;
end $$;
revoke execute on function public.return_batches(uuid, uuid, numeric) from anon, public, authenticated;

-- an exchange restock: batches back, and the cost snapshot shrinks by that material's share (snapshot unit cost, else current average)
create or replace function public.restock_order_material(p_order uuid, p_material uuid, p_qty numeric) returns void
language plpgsql security definer set search_path = public as $$
declare uc numeric;
begin
  perform return_batches(p_order, p_material, p_qty);
  select l.unit_cost into uc from order_cost_lines l where l.order_id = p_order and l.raw_material_id = p_material;
  if uc is null then select mc.avg_cost into uc from material_costs mc where mc.raw_material_id = p_material; end if;
  update order_costs set cost_reversed = least(cost_total, cost_reversed + round(p_qty * coalesce(uc, 0), 2))
    where order_id = p_order;
end $$;
revoke execute on function public.restock_order_material(uuid, uuid, numeric) from anon, public, authenticated;

create or replace function public.set_order_status(p_order uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare o orders; prev text; r record; ctot numeric; cok boolean; c numeric; rec boolean;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if p_status not in ('preparing','ready','served','cancelled') then raise exception 'invalid status'; end if;
  if o.status = p_status then return; end if;
  if p_status = 'cancelled' then
    if o.status not in ('new','preparing','ready') then raise exception 'order cannot be cancelled'; end if;
    if o.paid_at is not null then
      -- a paid order can be cancelled only after it was fully refunded; the payment and refund rows stay as history
      if o.refunded_total < (select coalesce(sum(amount), 0) from payments where order_id = p_order) then
        raise exception 'a paid order cannot be cancelled'; end if;
      update orders set status = 'cancelled', cancelled_at = now(), paid_at = null, payment_method = null, paid_by = null where id = p_order;
    else
      update orders set status = 'cancelled', cancelled_at = now() where id = p_order;
    end if;
  else
    prev := case p_status when 'preparing' then 'new' when 'ready' then 'preparing' else 'ready' end;
    if o.status <> prev then raise exception 'invalid status change'; end if;
    if p_status = 'preparing' and has_tenant_module(o.tenant_id, 'inventory') then
      rec := has_tenant_module(o.tenant_id, 'recipes');
      perform 1 from raw_materials where id in (select material from order_consumption(p_order, rec)) order by id for update;
      for r in select rm.id m, rm.name nm, rm.stock st, k.qty d
               from order_consumption(p_order, rec) k join raw_materials rm on rm.id = k.material order by rm.id loop
        if r.st < r.d then
          if coalesce(current_setting('app.offline_replay', true), '') = '1' then
            insert into stock_shortfalls(tenant_id, order_id, raw_material_id, needed, had) values (o.tenant_id, p_order, r.m, r.d, r.st);
          else
            raise exception 'insufficient stock: %', r.nm;
          end if;
        end if;
      end loop;
      ctot := 0; cok := true;
      for r in select k.material m, k.qty d from order_consumption(p_order, rec) k order by k.material loop
        update raw_materials set stock = stock - r.d where id = r.m;
        if feature_on(o.tenant_id, 'batches') then perform consume_batches(r.m, r.d, p_order); end if;
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, order_id, created_by)
          values (o.tenant_id, r.m, -r.d, 'sale', p_order, auth.uid());
        select mc.avg_cost into c from material_costs mc where mc.raw_material_id = r.m;
        if c is null then cok := false; else ctot := ctot + c * r.d; end if;
        insert into order_cost_lines(order_id, tenant_id, raw_material_id, qty, unit_cost) values (p_order, o.tenant_id, r.m, r.d, c) on conflict do nothing;
      end loop;
      if exists (select 1 from order_items oi where oi.order_id = p_order
                 and not (rec and exists (select 1 from recipe_items ri where ri.menu_item_id = oi.menu_item_id))
                 and not exists (select 1 from raw_materials rm where rm.product_id = oi.menu_item_id)
                 and not (exists (select 1 from bundle_components b0 where b0.bundle_item_id = oi.menu_item_id)
                          and not exists (select 1 from bundle_components b1 where b1.bundle_item_id = oi.menu_item_id
                                and not (rec and exists (select 1 from recipe_items r1 where r1.menu_item_id = b1.component_item_id))
                                and not exists (select 1 from raw_materials m1 where m1.product_id = b1.component_item_id)))) then cok := false; end if;
      insert into order_costs(order_id, tenant_id, cost_total, complete) values (p_order, o.tenant_id, round(ctot, 2), cok)
        on conflict (order_id) do nothing;
    end if;
    update orders set status = p_status where id = p_order;
  end if;
end $$;

create or replace function public.refund_order(p_order uuid, p_amount numeric, p_method text, p_reason text, p_restock boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; paid numeric; rid uuid := gen_random_uuid(); sh uuid; mv record; restocked boolean := false;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not is_tenant_admin(o.tenant_id) and coalesce(current_setting('app.approved_refund', true), '') <> p_order::text then raise exception 'not allowed'; end if;
  if p_method not in ('cash','card') or p_amount is null or p_amount <= 0 then raise exception 'invalid refund'; end if;
  if p_reason is null or length(trim(p_reason)) = 0 or length(p_reason) > 100 then raise exception 'refund reason required'; end if;
  select coalesce(sum(amount), 0) into paid from payments where order_id = p_order;
  if paid = 0 then raise exception 'order is not paid'; end if;
  p_amount := round(p_amount, 2);
  if o.refunded_total + p_amount > paid then raise exception 'refund exceeds payment'; end if;
  if p_restock then
    if o.refunded_total + p_amount <> paid then raise exception 'restock needs a full refund'; end if;
    if exists (select 1 from refunds where order_id = p_order and restock) then raise exception 'already restocked'; end if;
  end if;
  select id into sh from shifts where tenant_id = o.tenant_id and closed_at is null order by opened_at desc limit 1;
  insert into refunds(id, tenant_id, order_id, method, amount, reason, restock, shift_id)
    values (rid, o.tenant_id, p_order, p_method, p_amount, trim(p_reason), coalesce(p_restock, false), sh);
  update orders set refunded_total = refunded_total + p_amount where id = p_order;
  if p_restock then
    perform 1 from raw_materials where id in (select raw_material_id from stock_movements where order_id = p_order and (reason = 'sale' or note like 'exchange:%')) order by id for update;
    for mv in select raw_material_id m, -sum(delta) q from stock_movements where order_id = p_order and (reason = 'sale' or note like 'exchange:%') group by raw_material_id order by raw_material_id loop
      if mv.q > 0 then
        update raw_materials set stock = stock + mv.q where id = mv.m;
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, note, order_id, created_by)
          values (o.tenant_id, mv.m, mv.q, 'adjust', 'refund:' || rid, p_order, auth.uid());
        perform return_batches(p_order, mv.m, mv.q);
        restocked := true;
      end if;
    end loop;
    update order_costs set reversed = true, cost_reversed = cost_total where order_id = p_order;
  end if;
  return jsonb_build_object('id', rid, 'refunded_total', o.refunded_total + p_amount, 'restocked', restocked);
end $$;

create or replace function public.exchange_order(p_order uuid, p_returns jsonb, p_new_lines jsonb, p_method text, p_restock boolean, p_key uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders; ex orders; ln jsonb; oi order_items; q integer; got integer; retsum numeric := 0; paid numeric; val numeric; rem numeric;
        nw jsonb; nid uuid; rec boolean; rf jsonb; rid uuid; sold boolean; k record; done boolean := false; seen uuid[] := '{}'; ids uuid[] := '{}'; qs integer[] := '{}'; i integer;
begin
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'order not found'; end if;
  perform require_order_access(o.tenant_id);
  if not is_tenant_admin(o.tenant_id) then raise exception 'not allowed'; end if;
  if not feature_on(o.tenant_id, 'exchanges') then raise exception 'feature is off'; end if;
  if p_key is not null then
    select * into ex from orders where tenant_id = o.tenant_id and client_key = p_key;
    if ex.id is not null then return jsonb_build_object('new_order', ex.id, 'repeat', true); end if;
  end if;
  if o.paid_at is null or o.status = 'cancelled' then raise exception 'order is not paid'; end if;
  if p_method not in ('cash','card') then raise exception 'invalid payment method'; end if;
  if p_returns is null or jsonb_typeof(p_returns) <> 'array' or jsonb_array_length(p_returns) not between 1 and 50 then raise exception 'invalid returns'; end if;
  for ln in select * from jsonb_array_elements(p_returns) loop
    begin q := (ln->>'qty')::integer; exception when others then raise exception 'invalid returns'; end;
    select * into oi from order_items where id = nullif(ln->>'order_item_id', '')::uuid and order_id = p_order;
    if oi.id is null or q is null or q < 1 or oi.id = any(seen) then raise exception 'invalid returns'; end if;
    select coalesce(sum(qty), 0) into got from exchange_returns where order_item_id = oi.id;
    if got + q > oi.qty then raise exception 'return exceeds quantity sold'; end if;
    seen := seen || oi.id; ids := ids || oi.id; qs := qs || q;
    retsum := retsum + oi.unit_price * q;
  end loop;
  select coalesce(sum(amount), 0) into paid from payments where order_id = p_order;
  if paid <= 0 or o.total <= 0 then raise exception 'order is not paid'; end if;
  val := round(retsum * paid / o.total, 2);
  rem := paid - o.refunded_total;
  if val > rem then val := rem; end if;
  if val > 0 then
    rf := refund_order(p_order, val, p_method, 'تبديل', false);
  end if;
  nid := null;
  if p_new_lines is not null and jsonb_typeof(p_new_lines) = 'array' and jsonb_array_length(p_new_lines) > 0 then
    nw := create_order(o.tenant_id, o.table_label, 'تبديل عن طلب ' || o.number, p_new_lines, p_key);
    nid := (nw->>'id')::uuid;
    update orders set exchange_of = p_order where id = nid;
  end if;
  rec := has_tenant_module(o.tenant_id, 'recipes');
  sold := exists (select 1 from stock_movements where order_id = p_order and reason = 'sale');
  for i in 1 .. coalesce(array_length(ids, 1), 0) loop
    select * into oi from order_items where id = ids[i];
    done := false;
    if coalesce(p_restock, false) and sold then
      for k in select c.material m, c.qty d from item_consumption(oi.menu_item_id, qs[i]::numeric, rec) c order by c.material loop
        perform 1 from raw_materials where id = k.m for update;
        update raw_materials set stock = stock + k.d where id = k.m;
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, note, order_id, created_by)
          values (o.tenant_id, k.m, k.d, 'adjust', 'exchange:' || p_order, p_order, auth.uid());
        perform restock_order_material(p_order, k.m, k.d);
        done := true;
      end loop;
    end if;
    insert into exchange_returns(tenant_id, order_id, order_item_id, qty, value, restocked, new_order_id)
      values (o.tenant_id, p_order, oi.id, qs[i], round(oi.unit_price * qs[i] * paid / o.total, 2), done, nid);
  end loop;
  return jsonb_build_object('new_order', nid, 'refunded', val, 'repeat', false);
end $$;

create or replace function public.daily_report(p_tenant uuid, p_day date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s timestamptz; e timestamptz; r jsonb; extra jsonb := '{}'::jsonb;
begin
  perform require_order_access(p_tenant);
  p_day := coalesce(p_day, (now() at time zone 'Africa/Cairo')::date);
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
  if is_tenant_admin(p_tenant) then
    select jsonb_build_object(
      'costed_count', count(*) filter (where c.complete),
      'uncosted_count', count(*) filter (where c.order_id is null or not c.complete),
      'costed_revenue', coalesce(sum(o.total - o.refunded_total) filter (where c.complete), 0),
      'cost', coalesce(sum(c.cost_total - c.cost_reversed) filter (where c.complete), 0)
    ) into extra
    from orders o left join order_costs c on c.order_id = o.id
    where o.tenant_id = p_tenant and o.paid_at >= s and o.paid_at < e;
  end if;
  return r || extra || jsonb_build_object('top_items', coalesce((
    select jsonb_agg(jsonb_build_object('name', x.name, 'qty', x.q) order by x.q desc, x.name)
    from (select i.name, sum(i.qty)::int q from order_items i join orders o on o.id = i.order_id
          where o.tenant_id = p_tenant and o.paid_at >= s and o.paid_at < e
          group by i.name order by sum(i.qty) desc, i.name limit 5) x), '[]'::jsonb));
end $$;
commit;
