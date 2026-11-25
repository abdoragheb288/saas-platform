import EmbeddedPostgres from 'embedded-postgres';
import fs from 'fs';
import assert from 'assert';
const pg = new EmbeddedPostgres({ databaseDir: '/tmp/pgdata', user: 'postgres', password: 'pw', port: 54329, persistent: false });
await pg.initialise(); await pg.start();
const admin = pg.getPgClient(); await admin.connect();
await admin.query(`
create schema auth;
create table auth.users(id uuid primary key default gen_random_uuid(), email text, email_confirmed_at timestamptz default now(), raw_user_meta_data jsonb default '{}');
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.uid', true),'')::uuid $$;
create role anon nologin; create role authenticated nologin;
grant usage on schema public, auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;`);
await admin.query(fs.readFileSync(new URL('../supabase/migrations/0001_foundation.sql', import.meta.url), 'utf8'));
const mk = async (e) => (await admin.query(`insert into auth.users(email) values ($1) returning id`, [e])).rows[0].id;
const [owner, mgr, viewer, ca, cb, rando] = await Promise.all(['owner@x','mgr@x','viewer@x','a@x','b@x','r@x'].map(mk));
// run as user inside a txn with role
async function as(uid, fn) {
  await admin.query('begin'); await admin.query(`set local role authenticated`); await admin.query(`select set_config('request.uid',$1,true)`, [uid]);
  try { const r = await fn((q,p)=>admin.query(q,p)); await admin.query('commit'); return r; }
  catch (e) { await admin.query('rollback'); throw e; }
}
const denied = async (name, p) => { try { const r = await p; if (r && r.rowCount === 0) { console.log('  ok (0 rows affected):', name); return; } } catch (e) { console.log('  ok (denied):', name, '->', e.message.split('\n')[0]); return; } throw new Error('SHOULD HAVE BEEN DENIED: ' + name); };
let n = 0; const ok = (name) => { n++; console.log('PASS', name); };

// bootstrap owner: fail closed
assert.equal((await as(rando, q=>q('select claim_platform_owner() r'))).rows[0].r, false); ok('claim refused while owner_email unset (fail closed)');
await denied('API cannot touch platform_config', as(rando, q=>q('select * from platform_config')));
await admin.query(`update platform_config set owner_email='Owner@X'`);  // provisioning step by project admin
assert.equal((await as(rando, q=>q('select claim_platform_owner() r'))).rows[0].r, false); ok('hostile first claimant denied');
const fake = await mk('owner@x'); await admin.query(`update auth.users set email_confirmed_at=null where id=$1`, [fake]);
assert.equal((await as(fake, q=>q('select claim_platform_owner() r'))).rows[0].r, false); ok('unconfirmed email with owner address denied');
await admin.query(`delete from auth.users where id=$1`, [fake]);
assert.equal((await as(owner, q=>q('select claim_platform_owner() r'))).rows[0].r, true); ok('configured+confirmed owner claims');
assert.equal((await as(rando, q=>q('select claim_platform_owner() r'))).rows[0].r, false); ok('second claim refused');
// roles
const roleV = (await as(owner, q=>q(`insert into platform_roles(name,permissions) values('Viewer','{customers.view,subscriptions.view,reports.view}') returning id`))).rows[0].id;
const roleM = (await as(owner, q=>q(`insert into platform_roles(name,permissions) values('Billing','{customers.view,subscriptions.view,subscriptions.edit,plans.view,audit.view}') returning id`))).rows[0].id;
await denied('invalid permission string', as(owner, q=>q(`insert into platform_roles(name,permissions) values('Bad','{root}')`)));
await as(owner, q=>q('select owner_set_staff($1,$2,true)', [viewer, roleV]));
await as(owner, q=>q('select owner_invite_staff($1,$2)', ['mgr@x', roleM])); ok('owner adds staff with scoped roles');
await denied('staff cannot add staff', as(mgr, q=>q('select owner_set_staff($1,$2,true)', [rando, roleM])));
await denied('staff cannot write roles', as(mgr, q=>q(`update platform_roles set permissions='{customers.edit}' where id=$1`, [roleM])));
await denied('staff cannot directly insert staff', as(mgr, q=>q(`insert into platform_staff(user_id,is_owner,role_id) values($1,true,null)`, [mgr])));
await denied('cannot demote owner', as(owner, q=>q('select owner_set_staff($1,$2,true)', [owner, roleV])));
ok('staff cannot escalate');
// tenants
const ta = (await as(ca, q=>q(`select create_tenant('Cafe A','basic') id`))).rows[0].id;
const tb = (await as(cb, q=>q(`select create_tenant('Shop B','operations') id`))).rows[0].id;
await as(ca, q=>q(`insert into items(tenant_id,name,qty) values($1,'Milk',10)`, [ta]));
await as(cb, q=>q(`insert into items(tenant_id,name,qty) values($1,'Sugar',5)`, [tb]));
assert.equal((await as(ca, q=>q('select * from items'))).rowCount, 1);
assert.equal((await as(ca, q=>q('select * from tenants'))).rowCount, 1);
assert.equal((await as(ca, q=>q('select * from subscriptions'))).rowCount, 1);
assert.equal((await as(rando, q=>q('select * from tenants'))).rowCount, 0);
assert.equal((await as(rando, q=>q('select * from items'))).rowCount, 0); ok('tenant isolation on read');
await denied('cross-tenant insert', as(ca, q=>q(`insert into items(tenant_id,name) values($1,'Hack')`, [tb])));
assert.equal((await as(ca, q=>q(`update items set qty=0 where tenant_id=$1`, [tb]))).rowCount, 0);
assert.equal((await as(ca, q=>q(`delete from tenant_members where tenant_id=$1`, [tb]))).rowCount, 0); ok('tenant isolation on write');
await denied('tenant cannot change own plan', as(ca, q=>q(`update subscriptions set status='active' where tenant_id=$1`, [ta])));
await denied('tenant cannot change own plan (explicit)', as(ca, async q=>{const r=await q(`update subscriptions set plan_id=(select id from plans where code='business') where tenant_id=$1`, [ta]); if(!r.rowCount) throw new Error('0 rows updated');}));
// staff permissions
assert.equal((await as(viewer, q=>q('select * from tenants'))).rowCount, 2);
assert.equal((await as(viewer, q=>q('select * from items'))).rowCount, 0); ok('staff sees customers but never tenant business data');
await denied('view-only cannot edit subs', as(viewer, async q=>{const r=await q(`update subscriptions set status='active'`); if(!r.rowCount) throw new Error('0 rows updated');}));
await denied('view-only cannot read audit', as(viewer, async q=>{const r=await q('select * from audit_log'); if(!r.rowCount) throw new Error('0 rows visible');}));
await as(mgr, q=>q('select claim_staff_invite()')); // invite claim (mgr profile exists, so direct add already happened)
const r1 = await as(mgr, q=>q(`update subscriptions set status='active' where tenant_id=$1 returning status`, [ta]));
assert.equal(r1.rowCount, 1); ok('billing staff can edit subscriptions');
await denied('billing staff cannot suspend tenant', as(mgr, async q=>{const r=await q(`update tenants set status='suspended' where id=$1`, [ta]); if(!r.rowCount) throw new Error('0 rows updated');}));
await as(owner, q=>q(`update tenants set status='suspended' where id=$1`, [ta])); 
assert.equal((await as(ca, q=>q('select * from items'))).rowCount, 0); ok('suspended tenant loses data access');
await denied('suspended tenant cannot insert', as(ca, q=>q(`insert into items(tenant_id,name) values($1,'x')`, [ta])));
// deactivate staff
await as(owner, q=>q('select owner_set_staff($1,$2,false)', [mgr, roleM]));
await denied('deactivated staff loses access', as(mgr, async q=>{const r=await q(`update subscriptions set status='canceled'`); if(!r.rowCount) throw new Error('0 rows updated');}));
// audit
const a = (await as(owner, q=>q('select actor_email, action, table_name from audit_log order by id'))).rows;
assert(a.some(x=>x.table_name==='subscriptions' && x.actor_email==='mgr@x')); assert(a.some(x=>x.table_name==='tenants' && x.actor_email==='owner@x'));
assert(a.some(x=>x.table_name==='platform_staff')); ok('audit attributes admin changes to actor ('+a.length+' rows)');
await denied('audit immutable', admin.query('delete from audit_log'));
await denied('anon blocked', (async()=>{await admin.query('begin'); try{ await admin.query('set local role anon'); await admin.query('select * from tenants'); } finally { await admin.query('rollback'); }})());
console.log(`\n${n} test groups passed`);
await admin.end(); await pg.stop();
