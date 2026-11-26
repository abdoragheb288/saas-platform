-- 0014: fix for receive_purchase when an idempotency key is sent and no earlier purchase exists
-- (the lookup left the running total NULL). Found by the live fixture check. Replaces the function only; no schema change.
begin;
create or replace function public.receive_purchase(p_tenant uuid, p_supplier text, p_note text, p_lines jsonb, p_key uuid default null, p_supplier_id uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare pid uuid; tot numeric := 0; sname text; l jsonb; m raw_materials; q numeric; lt numeric; oldavg numeric; newavg numeric; n int;
begin
  perform require_inventory_admin(p_tenant);
  if p_key is not null then
    select id, total into pid, tot from purchases where tenant_id = p_tenant and client_key = p_key;
    if pid is not null then return jsonb_build_object('id', pid, 'total', tot, 'repeat', true); end if;
    tot := 0;
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' then raise exception 'invalid lines'; end if;
  n := jsonb_array_length(p_lines);
  if n < 1 or n > 100 then raise exception 'invalid lines'; end if;
  -- lock every material involved in a fixed order before touching stock
  perform 1 from raw_materials where id in (select (x->>'raw_material_id')::uuid from jsonb_array_elements(p_lines) x) order by id for update;
  if p_supplier_id is not null then
    select name into sname from suppliers where id = p_supplier_id and tenant_id = p_tenant;
    if sname is null then raise exception 'unknown supplier'; end if;
  else sname := nullif(trim(p_supplier), ''); end if;
  insert into purchases(tenant_id, supplier, supplier_id, note, total, client_key)
    values (p_tenant, sname, p_supplier_id, nullif(trim(p_note), ''), 0, p_key) returning id into pid;
  for l in select * from jsonb_array_elements(p_lines) loop
    q := (l->>'qty')::numeric; lt := (l->>'line_total')::numeric;
    if q is null or q <= 0 or q > 100000000 or lt is null or lt < 0 or lt > 1000000000 then raise exception 'invalid quantity'; end if;
    select * into m from raw_materials where id = (l->>'raw_material_id')::uuid and tenant_id = p_tenant;
    if m.id is null then raise exception 'not allowed'; end if;
    select avg_cost into oldavg from material_costs where raw_material_id = m.id;
    if oldavg is null or m.stock <= 0 then newavg := lt / q;
    else newavg := (m.stock * oldavg + lt) / (m.stock + q); end if;
    update raw_materials set stock = stock + q where id = m.id;
    insert into stock_movements(tenant_id, raw_material_id, delta, reason, note)
      values (p_tenant, m.id, q, 'purchase', sname);
    insert into material_costs(raw_material_id, tenant_id, avg_cost) values (m.id, p_tenant, round(newavg, 6))
      on conflict (raw_material_id) do update set avg_cost = excluded.avg_cost, updated_at = now();
    insert into purchase_items(purchase_id, tenant_id, raw_material_id, qty, line_total) values (pid, p_tenant, m.id, q, lt);
    tot := tot + lt;
  end loop;
  update purchases set total = tot where id = pid;
  return jsonb_build_object('id', pid, 'total', tot, 'repeat', false);
end $$;
grant execute on function receive_purchase(uuid,text,text,jsonb,uuid,uuid) to authenticated;
revoke execute on function receive_purchase(uuid,text,text,jsonb,uuid,uuid) from anon, public;
commit;
