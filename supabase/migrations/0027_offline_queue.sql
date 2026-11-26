-- Step 6: offline cashier queue. Additive. Rollback: 0027_offline_queue_rollback.sql
-- An order taken offline is sent later with the same key it was created with, so a replay never makes a second order.
-- Offline orders are accepted even when stock turns out short: the stock goes negative and the shortfall is listed for review.
-- Normal orders still block when stock is short. Nothing changes until the offline feature is used.
begin;
insert into public.capabilities(code, family, label_ar, label_en) values ('offline','core','الكاشير بدون إنترنت','Offline cashier queue') on conflict (code) do nothing;
insert into public.business_presets(business_type, code)
select t.bt, 'offline' from (values ('restaurant'),('cafe'),('clothing'),('perfume'),('supermarket'),('other')) t(bt) on conflict do nothing;

alter table public.orders add column offline_at timestamptz;

create table public.stock_shortfalls (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  order_id uuid not null references public.orders(id) on delete cascade,
  raw_material_id uuid not null references public.raw_materials(id) on delete cascade,
  needed numeric(14,3) not null,
  had numeric(14,3) not null,
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references auth.users(id)
);
create index stock_shortfalls_open on public.stock_shortfalls (tenant_id) where resolved_at is null;
alter table public.stock_shortfalls enable row level security;
create policy stock_shortfalls_read on public.stock_shortfalls for select using (is_tenant_admin(tenant_id));
revoke all on public.stock_shortfalls from anon, public, authenticated;
grant select on public.stock_shortfalls to authenticated;
create trigger audit_stock_shortfalls after insert or update or delete on public.stock_shortfalls for each row execute function audit_trigger();

-- set_order_status: same as 0025, except an offline replay records a shortfall instead of refusing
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
        insert into stock_movements(tenant_id, raw_material_id, delta, reason, order_id, created_by)
          values (o.tenant_id, r.m, -r.d, 'sale', p_order, auth.uid());
        select mc.avg_cost into c from material_costs mc where mc.raw_material_id = r.m;
        if c is null then cok := false; else ctot := ctot + c * r.d; end if;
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

create or replace function public.replay_offline_order(p_tenant uuid, p_table text, p_note text, p_lines jsonb, p_key uuid, p_taken_at timestamptz, p_pay text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare ex orders; nw jsonb; oid uuid; o orders; short integer;
begin
  perform require_order_access(p_tenant);
  if not feature_on(p_tenant, 'offline') then raise exception 'feature is off'; end if;
  if p_key is null then raise exception 'invalid key'; end if;
  if p_pay is not null and p_pay not in ('cash','card') then raise exception 'invalid payment method'; end if;
  select * into ex from orders where tenant_id = p_tenant and client_key = p_key;
  if ex.id is not null then
    return jsonb_build_object('id', ex.id, 'number', ex.number, 'repeat', true, 'shortfalls', (select count(*) from stock_shortfalls where order_id = ex.id));
  end if;
  nw := create_order(p_tenant, p_table, p_note, p_lines, p_key);
  oid := (nw->>'id')::uuid;
  select * into o from orders where id = oid for update;
  if o.status <> 'new' or o.paid_at is not null then
    return jsonb_build_object('id', o.id, 'number', o.number, 'repeat', true, 'shortfalls', (select count(*) from stock_shortfalls where order_id = o.id));
  end if;
  update orders set offline_at = case when p_taken_at is not null and p_taken_at <= now() and p_taken_at > now() - interval '14 days' then p_taken_at else now() end where id = oid;
  perform set_config('app.offline_replay', '1', true);
  perform set_order_status(oid, 'preparing');
  perform set_config('app.offline_replay', '', true);
  if p_pay is not null then perform pay_order(oid, p_pay); end if;
  select count(*) into short from stock_shortfalls where order_id = oid;
  return jsonb_build_object('id', oid, 'number', o.number, 'repeat', false, 'shortfalls', short);
end $$;

create or replace function public.resolve_shortfall(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s stock_shortfalls;
begin
  select * into s from stock_shortfalls where id = p_id for update;
  if s.id is null or auth.uid() is null or not is_tenant_admin(s.tenant_id) then raise exception 'not allowed'; end if;
  update stock_shortfalls set resolved_at = now(), resolved_by = auth.uid() where id = p_id and resolved_at is null;
end $$;

create or replace function public.open_shortfalls(p_tenant uuid) returns table(id uuid, order_number integer, material text, unit text, needed numeric, had numeric, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not is_tenant_admin(p_tenant) then raise exception 'not allowed'; end if;
  return query select s.id, o.number, m.name, m.unit, s.needed, s.had, s.created_at
    from stock_shortfalls s join orders o on o.id = s.order_id join raw_materials m on m.id = s.raw_material_id
    where s.tenant_id = p_tenant and s.resolved_at is null order by s.created_at;
end $$;

revoke execute on function public.replay_offline_order(uuid, text, text, jsonb, uuid, timestamptz, text), public.resolve_shortfall(uuid), public.open_shortfalls(uuid) from anon, public;
grant execute on function public.replay_offline_order(uuid, text, text, jsonb, uuid, timestamptz, text), public.resolve_shortfall(uuid), public.open_shortfalls(uuid) to authenticated;
commit;
