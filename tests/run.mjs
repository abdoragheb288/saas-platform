import EmbeddedPostgres from 'embedded-postgres';
import fs from 'fs';
import assert from 'assert';
const pg = new EmbeddedPostgres({ databaseDir: '/tmp/pgdata', user: 'postgres', password: 'pw', port: 54329, persistent: false });
await pg.initialise(); await pg.start();
const admin = pg.getPgClient(); await admin.connect();
await admin.query(`
create schema auth;
create table auth.users(id uuid primary key default gen_random_uuid(), email text, email_confirmed_at timestamptz default now(), raw_user_meta_data jsonb default '{}', instance_id uuid, aud text, role text, encrypted_password text, raw_app_meta_data jsonb, created_at timestamptz, updated_at timestamptz, confirmation_token text, recovery_token text, email_change_token_new text, email_change text);
create table auth.identities(provider_id text, user_id uuid, identity_data jsonb, provider text, last_sign_in_at timestamptz, created_at timestamptz, updated_at timestamptz);
create table auth.sessions(id uuid primary key default gen_random_uuid(), user_id uuid);
create schema extensions;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.uid', true),'')::uuid $$;
create role anon nologin; create role authenticated nologin;
grant usage on schema public, auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;`);
for (const f of fs.readdirSync(new URL('../supabase/migrations/', import.meta.url)).sort()) await admin.query(fs.readFileSync(new URL('../supabase/migrations/' + f, import.meta.url), 'utf8'));
const mk = async (e, pending = false) => { const id = (await admin.query(`insert into auth.users(email) values ($1) returning id`, [e])).rows[0].id; if (!pending) await admin.query(`update profiles set status='approved' where id=$1`, [id]); return id; };
const [owner, mgr, viewer, ca, cb, rando] = await Promise.all(['owner@x','mgr@x','viewer@x','a@x','b@x','r@x'].map(e=>mk(e)));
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
// support flow
const tk = (await as(ca, q=>q(`insert into support_tickets(tenant_id,subject,body) values($1,'Help','cannot add item') returning id`, [tb]).catch(e=>({err:e})))).err; assert(tk, 'cross-tenant ticket must fail');
await as(cb, q=>q(`update tenants set status='active' where id=$1`, [tb]));
const tid = (await as(cb, q=>q(`insert into support_tickets(tenant_id,subject,body) values($1,'Help','cannot add item') returning id`, [tb]))).rows[0].id;
await as(cb, q=>q(`insert into ticket_messages(ticket_id,from_staff,body) values($1,false,'any news?')`, [tid]));
await denied('tenant cannot post as staff', as(cb, q=>q(`insert into ticket_messages(ticket_id,from_staff,body) values($1,true,'fake staff reply')`, [tid])));
await denied('tenant cannot post internal note', as(cb, q=>q(`insert into ticket_messages(ticket_id,from_staff,internal,body) values($1,false,true,'x')`, [tid])));
await denied('other tenant cannot post on ticket', as(ca, q=>q(`insert into ticket_messages(ticket_id,from_staff,body) values($1,false,'intruder')`, [tid])));
assert.equal((await as(ca, q=>q('select * from ticket_messages'))).rowCount, 0); assert.equal((await as(ca, q=>q('select * from support_tickets where id=$1',[tid]))).rowCount, 0);
const supportRole = (await as(owner, q=>q(`insert into platform_roles(name,permissions) values('Support','{customers.view,support.view,support.edit}') returning id`))).rows[0].id;
const sup = await mk('sup@x'); await as(owner, q=>q('select owner_set_staff($1,$2,true)', [sup, supportRole]));
await denied('view-only staff cannot reply', as(viewer, q=>q(`insert into ticket_messages(ticket_id,from_staff,body) values($1,true,'hi')`, [tid])));
await as(sup, q=>q(`insert into ticket_messages(ticket_id,from_staff,body) values($1,true,'looking into it')`, [tid]));
await as(sup, q=>q(`insert into ticket_messages(ticket_id,from_staff,internal,body) values($1,true,true,'check plan limits')`, [tid]));
await as(sup, q=>q(`update support_tickets set status='pending' where id=$1`, [tid]));
const seenByTenant = (await as(cb, q=>q('select body from ticket_messages where ticket_id=$1 order by created_at',[tid]))).rows.map(r=>r.body);
assert.deepEqual(seenByTenant, ['any news?','looking into it']); ok('tenant sees public thread only, never internal notes');
assert.equal((await as(sup, q=>q('select * from ticket_messages where ticket_id=$1',[tid]))).rowCount, 3);
await denied('messages cannot be edited', as(sup, q=>q(`update ticket_messages set body='edited'`)));
await denied('tenant cannot close or edit ticket status', as(cb, q=>q(`update support_tickets set status='closed' where id=$1`, [tid])));
const au = (await as(owner, q=>q(`select actor_email, action, table_name, new_data->>'status' st from audit_log where table_name in ('support_tickets','ticket_messages') order by id`))).rows;
assert(au.some(x=>x.table_name==='support_tickets' && x.action==='UPDATE' && x.actor_email==='sup@x' && x.st==='pending')); assert(au.filter(x=>x.table_name==='ticket_messages').length===3); ok('support flow audited with actor');
// hostile unconfirmed signup with an invited address
await as(owner, q=>q('select owner_invite_staff($1,$2)', ['invitee@x', roleM]));
const inv = await mk('invitee@x'); await admin.query(`update auth.users set email_confirmed_at=null where id=$1`, [inv]);
assert.equal((await as(inv, q=>q('select claim_staff_invite() r'))).rows[0].r, false);
assert.equal((await admin.query(`select 1 from platform_staff where user_id=$1`, [inv])).rowCount, 0);
assert.equal((await admin.query(`select 1 from staff_invites where email='invitee@x'`)).rowCount, 1); ok('unconfirmed invited address cannot gain staff; invite stays pending');
await admin.query(`update auth.users set email_confirmed_at=now() where id=$1`, [inv]);
assert.equal((await as(inv, q=>q('select claim_staff_invite() r'))).rows[0].r, true); ok('confirmed invited address becomes staff');
// owner invites an address that already has an UNCONFIRMED account: no staff, invite stays pending
const pre = await mk('pre@x'); await admin.query(`update auth.users set email_confirmed_at=null where id=$1`, [pre]);
await as(owner, q=>q('select owner_invite_staff($1,$2)', ['pre@x', roleM]));
assert.equal((await admin.query(`select 1 from platform_staff where user_id=$1`, [pre])).rowCount, 0);
assert.equal((await admin.query(`select 1 from staff_invites where email='pre@x'`)).rowCount, 1); ok('invite of existing unconfirmed account does not grant staff');
await admin.query(`update auth.users set email_confirmed_at=now() where id=$1`, [pre]);
assert.equal((await as(pre, q=>q('select claim_staff_invite() r'))).rows[0].r, true); ok('same account after confirmation claims the invite');

// ---------- 0005: owner approval, unread counts, sender names ----------
const newbie = await mk('new@x', true);
assert.equal((await admin.query(`select status from profiles where id=$1`, [newbie])).rows[0].status, 'pending'); ok('new signup starts pending (no email activation needed)');
await denied('pending account cannot create a business', as(newbie, q=>q(`select create_tenant('Nope','basic')`)));
await denied('user cannot approve themselves', as(newbie, async q=>{const r=await q(`update profiles set status='approved' where id=$1`, [newbie]); if(!r.rowCount) throw new Error('0 rows');}));
await denied('user cannot approve others', as(newbie, q=>q(`select decide_account($1,'approved')`, [rando])));
await denied('view-only staff cannot approve', as(viewer, q=>q(`select decide_account($1,'approved')`, [newbie])));
await as(owner, q=>q(`select decide_account($1,'approved')`, [newbie]));
assert.equal((await as(newbie, q=>q(`select create_tenant('Fresh','basic') id`))).rowCount, 1); ok('owner approval activates the account');
await as(owner, q=>q(`select decide_account($1,'rejected')`, [newbie]));
assert.equal((await as(newbie, q=>q('select * from tenants'))).rowCount, 0);
await denied('rejected account cannot create business', as(newbie, q=>q(`select create_tenant('Again','basic')`))); ok('owner can block an account and its tenant access stops');
await as(owner, q=>q(`select decide_account($1,'approved')`, [newbie]));
assert.equal((await as(newbie, q=>q('select * from tenants'))).rowCount, 1); ok('blocked account can be re-approved');
await denied('owner account cannot be modified', as(owner, q=>q(`select decide_account($1,'rejected')`, [owner])));
const decider = await mk('decider@x');
const roleD = (await as(owner, q=>q(`insert into platform_roles(name,permissions) values('Customers','{customers.view,customers.edit}') returning id`))).rows[0].id;
await as(owner, q=>q('select owner_set_staff($1,$2,true)', [decider, roleD]));
const pend2 = await mk('pend2@x', true);
await as(decider, q=>q(`select decide_account($1,'approved')`, [pend2])); ok('staff with customers.edit can approve a normal account');
const squat = await mk('squat@x', true);
await as(owner, q=>q('select owner_invite_staff($1,$2)', ['squat@x', roleM]));
assert.equal((await as(squat, q=>q('select claim_staff_invite() r'))).rows[0].r, false); ok('unapproved account registered with an invited address gets nothing');
await denied('non-owner cannot approve an invited address', as(decider, q=>q(`select decide_account($1,'approved')`, [squat])));
await as(owner, q=>q(`select decide_account($1,'approved')`, [squat]));
assert.equal((await as(squat, q=>q('select claim_staff_invite() r'))).rows[0].r, true); ok('owner approval of an invited address completes the staff invite');
assert((await admin.query(`select 1 from audit_log where table_name='profiles' and actor_email='owner@x'`)).rowCount > 0); ok('approval decisions are audited with the deciding actor');

// support: names, unread, realtime-ready
const agA = await mk('support@x', false);
const roleSup = (await as(owner, q=>q(`insert into platform_roles(name,permissions) values('Agents','{customers.view,support.view,support.edit}') returning id`))).rows[0].id;
const agB = await mk('support2@x', false);
await as(owner, q=>q('select owner_set_staff($1,$2,true)', [agA, roleSup]));
await as(owner, q=>q('select owner_set_staff($1,$2,true)', [agB, roleSup]));
await admin.query(`update profiles set full_name='Sara' where id=$1`, [agA]);
await admin.query(`update profiles set full_name='Omar' where id=$1`, [agB]);
const tkU = (await as(cb, q=>q(`insert into support_tickets(tenant_id,subject,body) values($1,'Unread test','x') returning id`, [tb]))).rows[0].id;
await as(cb, q=>q(`insert into ticket_messages(ticket_id,from_staff,body) values($1,false,'m1')`, [tkU]));
await as(cb, q=>q(`insert into ticket_messages(ticket_id,from_staff,body) values($1,false,'m2')`, [tkU]));
const unread = async (u) => (await as(u, q=>q('select * from ticket_unread() where ticket_id=$1', [tkU]))).rows[0]?.n ?? 0;
assert.equal(await unread(agA), 2); assert.equal(await unread(agB), 2); ok('each staff member sees the new-message count');
await as(agA, q=>q('select mark_ticket_read($1)', [tkU]));
assert.equal(await unread(agA), 0); assert.equal(await unread(agB), 2); ok('opening a ticket clears only that person\'s count');
await as(agA, q=>q(`insert into ticket_messages(ticket_id,from_staff,body) values($1,true,'reply from sara')`, [tkU]));
assert.equal(await unread(agA), 0); assert.equal(await unread(agB), 3); assert.equal(await unread(cb), 1); ok('colleague and tenant see the new reply as unread, sender does not');
await as(agA, q=>q(`insert into ticket_messages(ticket_id,from_staff,internal,body) values($1,true,true,'private note')`, [tkU]));
assert.equal(await unread(cb), 1); assert.equal(await unread(agB), 4); ok('internal notes never count for the tenant');
const names = (await as(agB, q=>q('select author_name, body from ticket_messages where ticket_id=$1 order by created_at', [tkU]))).rows;
assert(names.some(x=>x.body==='reply from sara' && x.author_name==='Sara')); ok('each message carries the sender name');
await denied('cannot forge the sender name', as(agA, q=>q(`update ticket_messages set author_name='Owner'`)));
await denied('tenant cannot mark someone else\'s ticket read', as(ca, q=>q('select mark_ticket_read($1)', [tkU])));
await denied('mark-read ignores ticket access', as(rando, q=>q('select mark_ticket_read($1)', [tkU])));

// ---------- 0006: assignment, plans, reports ----------
await as(agA, q=>q(`update support_tickets set assigned_to=$1 where id=$2`, [agB, tkU])); ok('support staff can assign a ticket to a colleague');
await as(agA, q=>q(`update support_tickets set assigned_to=null where id=$1`, [tkU]));
await denied('cannot assign to non-support staff', as(agA, q=>q(`update support_tickets set assigned_to=$1 where id=$2`, [viewer, tkU])));
await denied('cannot assign to a customer account', as(agA, q=>q(`update support_tickets set assigned_to=$1 where id=$2`, [ca, tkU])));
await denied('view-only staff cannot assign', as(viewer, async q=>{const r=await q(`update support_tickets set assigned_to=$1 where id=$2`, [agB, tkU]); if(!r.rowCount) throw new Error('0 rows');}));
assert.equal((await as(agA, q=>q('select * from support_agents()'))).rowCount >= 3, true); ok('assignee picker lists support-capable staff');
await denied('customers cannot list support agents', as(ca, async q=>{const r=await q('select * from support_agents()'); if(!r.rowCount) throw new Error('empty');}));
await denied('plan code cannot change', as(owner, q=>q(`update plans set code='hacked' where code='basic'`)));
await denied('plan with unknown module rejected', as(owner, q=>q(`insert into plans(code,name,price_egp,modules) values('bad1','X',1,'{nuclear}')`)));
await denied('plan with bad code rejected', as(owner, q=>q(`insert into plans(code,name,price_egp) values('Bad Code','X',1)`)));
await denied('negative price rejected', as(owner, q=>q(`insert into plans(code,name,price_egp) values('neg','X',-1)`)));
await as(owner, q=>q(`insert into plans(code,name,price_egp,modules,limits) values('starter2','Starter',99,'{cashier}','{"users":2}')`)); ok('owner creates a valid plan');
await denied('customer cannot create a plan', as(ca, q=>q(`insert into plans(code,name,price_egp) values('free1','X',0)`)));
const roleR = (await as(owner, q=>q(`insert into platform_roles(name,permissions) values('Reporter','{reports.view}') returning id`))).rows[0].id;
const rep = await mk('rep@x'); await as(owner, q=>q('select owner_set_staff($1,$2,true)', [rep, roleR]));
const rs = (await as(rep, q=>q('select report_summary() r'))).rows[0].r; assert(rs.tenants_by_status); ok('reports.view staff gets the summary without customer-level access');
assert.equal((await as(rep, q=>q('select * from tenants'))).rowCount, 0);
await denied('staff without reports.view denied', as(agA, q=>q('select report_summary()')));
await denied('customer denied report', as(ca, q=>q('select report_summary()')));
// deactivate staff
await as(owner, q=>q('select owner_set_staff($1,$2,false)', [mgr, roleM]));
await denied('deactivated staff loses access', as(mgr, async q=>{const r=await q(`update subscriptions set status='canceled'`); if(!r.rowCount) throw new Error('0 rows updated');}));
// audit
const a = (await as(owner, q=>q('select actor_email, action, table_name from audit_log order by id'))).rows;
assert(a.some(x=>x.table_name==='subscriptions' && x.actor_email==='mgr@x')); assert(a.some(x=>x.table_name==='tenants' && x.actor_email==='owner@x'));
assert(a.some(x=>x.table_name==='platform_staff')); ok('audit attributes admin changes to actor ('+a.length+' rows)');
await denied('audit immutable', admin.query('delete from audit_log'));
await denied('anon blocked', (async()=>{await admin.query('begin'); try{ await admin.query('set local role anon'); await admin.query('select * from tenants'); } finally { await admin.query('rollback'); }})());

// ---- owner-provisioned staff (0007/0008): the Edge Function creates the auth user, these RPCs attach it
await denied('0007 direct-password functions are gone', admin.query(`select owner_create_staff('x@x.test','Str0ngPass99','X',null,null,null)`));
const nu = await mk('new.staff@x.test', true);   // what the Admin API creates: auth user + pending profile
await denied('non-owner staff cannot attach staff', as(mgr, q=>q(`select owner_attach_staff($1,$2,null,null)`, [nu, roleV])));
await denied('unknown role rejected', as(owner, q=>q(`select owner_attach_staff($1,gen_random_uuid(),null,null)`, [nu])));
await as(owner, q=>q(`select owner_attach_staff($1,$2,'{customers.view,support.view}','answer tickets')`, [nu, roleV]));
const nr = (await admin.query(`select p.status, s.permissions, s.tasks, s.active from profiles p join platform_staff s on s.user_id=p.id where p.id=$1`, [nu])).rows[0];
assert.equal(nr.status, 'approved'); assert.equal(nr.tasks, 'answer tickets'); assert(nr.active);
await denied('cannot attach twice', as(owner, q=>q(`select owner_attach_staff($1,$2,null,null)`, [nu, roleV])));
ok('owner attaches an Admin-API-created user as approved staff with per-person permissions and tasks');
const hp = (await as(nu, q=>q(`select has_perm('customers.view') a, has_perm('support.view') c, has_perm('subscriptions.view') d`))).rows[0]; assert(hp.a && hp.c && !hp.d); ok('per-person permissions override the role (pages hidden from the rest)');
await denied('staff cannot edit own permissions', as(nu, q=>q(`update platform_staff set permissions='{audit.view}' where user_id=$1`, [nu])));
await as(owner, q=>q(`select owner_set_staff_access($1,$2,'{reports.view}','new duties',true)`, [nu, roleV]));
assert((await as(nu, q=>q(`select has_perm('reports.view') r, has_perm('support.view') s`))).rows[0].r === true); ok('owner changes access/tasks');
await as(owner, q=>q(`select owner_set_staff_access($1,$2,'{reports.view}','new duties',false)`, [nu, roleV]));
assert((await as(nu, q=>q(`select has_perm('reports.view') r, is_staff() s`))).rows[0].r === false); ok('deactivated staff loses data permission on the very next call');
await admin.query('insert into auth.sessions(user_id) values ($1)', [nu]);
await denied('staff cannot finish a reset', as(mgr, q=>q(`select owner_finish_reset($1)`, [nu])));
await denied('owner cannot target the owner', as(owner, q=>q(`select owner_check_staff_target($1)`, [owner])));
await as(owner, q=>q(`select owner_finish_reset($1)`, [nu]));
assert.equal((await admin.query('select count(*)::int c from auth.sessions where user_id=$1',[nu])).rows[0].c, 0); ok('reset revokes the person sessions');
const aud7 = (await admin.query(`select actor_email, new_data::text t from audit_log where table_name='platform_staff' order by id desc limit 4`)).rows;
assert(aud7.every(x=>x.actor_email==='owner@x')); ok('provisioning/reset audited with the owner as actor');

// ---- restaurant/cafe daily flow (0009)
const money = x => Number(x);
await admin.query(`update tenants set status='active' where id=$1`, [ta]);
const emp = await mk('emp@x'); await admin.query(`insert into tenant_members(tenant_id,user_id,role) values($1,$2,'staff')`, [ta, emp]);
const mA = await as(ca, q=>q(`insert into menu_items(tenant_id,name,price) values($1,'Latte',45.50),($1,'Croissant',30) returning id,name`, [ta]));
const latte = mA.rows.find(r=>r.name==='Latte').id, crois = mA.rows.find(r=>r.name==='Croissant').id;
const sugarB = (await as(cb, q=>q(`insert into menu_items(tenant_id,name,price) values($1,'Tea',10) returning id`, [tb]))).rows[0].id;
await denied('plain staff cannot edit the menu', as(emp, q=>q(`insert into menu_items(tenant_id,name,price) values($1,'Free',0)`, [ta])));
await denied('negative price rejected', as(ca, q=>q(`insert into menu_items(tenant_id,name,price) values($1,'Neg',-1)`, [ta])));
await denied('duplicate menu name rejected', as(ca, q=>q(`insert into menu_items(tenant_id,name,price) values($1,'Latte',1)`, [ta])));
assert.equal((await as(emp, q=>q('select * from menu_items'))).rowCount, 2);
assert.equal((await as(cb, q=>q('select * from menu_items'))).rowCount, 1);
assert.equal((await as(rando, q=>q('select * from menu_items'))).rowCount, 0); ok('menu: admin-only writes, tenant-isolated reads');
const lines = (a, b) => JSON.stringify([{ menu_item_id: latte, qty: a }, { menu_item_id: crois, qty: b }]);
const o1 = (await as(emp, q=>q(`select create_order($1,'T4','no sugar',$2::jsonb) r`, [ta, lines(2, 1)]))).rows[0].r;
assert.equal(o1.number, 1); assert.equal(money(o1.total), 121); ok('order total is computed on the server (2x45.50 + 30 = 121)');
const o2 = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, lines(1, 0 + 1)]))).rows[0].r;
assert.equal(o2.number, 2); ok('order numbers increase per tenant');
assert.equal((await as(cb, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [tb, JSON.stringify([{menu_item_id: sugarB, qty: 1}])]))).rows[0].r.number, 1); ok('numbering is per tenant');
await denied('client cannot pass a price', as(emp, q=>q(`insert into orders(tenant_id,number,total) values($1,99,0)`, [ta])));
await denied('client cannot edit orders directly', as(emp, q=>q(`update orders set total=1 where id=$1`, [o1.id])));
await denied('client cannot edit order lines directly', as(emp, q=>q(`update order_items set unit_price=0 where order_id=$1`, [o1.id])));
await denied('client cannot delete orders', as(emp, q=>q(`delete from orders where id=$1`, [o1.id])));
await denied('order for another tenant denied', as(emp, q=>q(`select create_order($1,null,null,$2::jsonb)`, [tb, JSON.stringify([{menu_item_id: sugarB, qty: 1}])])));
await denied('menu item of another tenant denied', as(emp, q=>q(`select create_order($1,null,null,$2::jsonb)`, [ta, JSON.stringify([{menu_item_id: sugarB, qty: 1}])])));
await denied('quantity 0 denied', as(emp, q=>q(`select create_order($1,null,null,$2::jsonb)`, [ta, lines(0, 1)])));
await denied('quantity 100 denied', as(emp, q=>q(`select create_order($1,null,null,$2::jsonb)`, [ta, lines(100, 1)])));
await denied('empty order denied', as(emp, q=>q(`select create_order($1,null,null,'[]'::jsonb)`, [ta])));
await denied('non-array lines denied', as(emp, q=>q(`select create_order($1,null,null,'{}'::jsonb)`, [ta])));
await denied('rando cannot order', as(rando, q=>q(`select create_order($1,null,null,$2::jsonb)`, [ta, lines(1, 1)])));
assert.equal((await admin.query(`select count(*)::int c from orders where tenant_id=$1`, [ta])).rows[0].c, 2); ok('rejected orders leave no partial rows');
assert.equal((await as(cb, q=>q('select * from orders where tenant_id=$1', [ta]))).rowCount, 0);
assert.equal((await as(cb, q=>q('select * from order_items where tenant_id=$1', [ta]))).rowCount, 0);
assert.equal((await as(owner, q=>q('select * from orders'))).rowCount, 0); ok('orders are isolated, even from platform staff');
// price changes do not rewrite history
await as(ca, q=>q(`update menu_items set price=99 where id=$1`, [latte]));
assert.equal(money((await as(emp, q=>q(`select total from orders where id=$1`, [o1.id]))).rows[0].total), 121);
assert.equal(money((await as(emp, q=>q(`select sum(unit_price*qty) t from order_items where order_id=$1`, [o1.id]))).rows[0].t), 121); ok('later price edits do not change past orders');
await as(ca, q=>q(`update menu_items set price=45.50, active=false where id=$1`, [crois]));
await denied('inactive item cannot be ordered', as(emp, q=>q(`select create_order($1,null,null,$2::jsonb)`, [ta, lines(1, 1)])));
await as(ca, q=>q(`update menu_items set active=true where id=$1`, [crois]));
await as(ca, q=>q(`update menu_items set price=45.50 where id=$1`, [latte]));
// preparation
await denied('cannot skip to ready', as(emp, q=>q(`select set_order_status($1,'ready')`, [o1.id])));
await denied('cannot serve before ready', as(emp, q=>q(`select set_order_status($1,'served')`, [o1.id])));
await denied('unknown status denied', as(emp, q=>q(`select set_order_status($1,'paid')`, [o1.id])));
await denied('other tenant cannot move the order', as(cb, q=>q(`select set_order_status($1,'preparing')`, [o1.id])));
await as(emp, q=>q(`select set_order_status($1,'preparing')`, [o1.id]));
await as(emp, q=>q(`select set_order_status($1,'preparing')`, [o1.id])); // double tap: no-op
await denied('cannot go back to new', as(emp, q=>q(`select set_order_status($1,'new')`, [o1.id])));
await as(emp, q=>q(`select set_order_status($1,'ready')`, [o1.id]));
assert.equal((await as(emp, q=>q(`select status from orders where id=$1`, [o1.id]))).rows[0].status, 'ready'); ok('preparation: new -> preparing -> ready, no skipping, repeats are harmless');
// cashier, pay-after-prep: payment only records money collected outside the system
await denied('invalid payment method', as(emp, q=>q(`select pay_order($1,'crypto')`, [o1.id])));
await denied('other tenant cannot pay', as(cb, q=>q(`select pay_order($1,'cash')`, [o1.id])));
await as(emp, q=>q(`select pay_order($1,'cash')`, [o1.id]));
await as(emp, q=>q(`select pay_order($1,'cash')`, [o1.id])); // retry with the same method: no-op
await denied('paid order cannot switch method', as(emp, q=>q(`select pay_order($1,'card')`, [o1.id])));
await denied('paid order cannot be cancelled', as(emp, q=>q(`select set_order_status($1,'cancelled')`, [o1.id])));
await as(emp, q=>q(`select set_order_status($1,'served')`, [o1.id]));
await denied('served order cannot be cancelled', as(emp, q=>q(`select set_order_status($1,'cancelled')`, [o1.id])));
const po = (await as(emp, q=>q(`select status, payment_method, paid_by from orders where id=$1`, [o1.id]))).rows[0];
assert.equal(po.status, 'served'); assert.equal(po.payment_method, 'cash'); assert.equal(po.paid_by, emp); ok('pay-after-prep: paid once (retry safe), payer recorded, then served');
// second order: cancel; cancelled cannot be paid or restarted
await as(emp, q=>q(`select set_order_status($1,'cancelled')`, [o2.id]));
await as(emp, q=>q(`select set_order_status($1,'cancelled')`, [o2.id])); // repeat: no-op
await denied('cancelled order cannot restart', as(emp, q=>q(`select set_order_status($1,'preparing')`, [o2.id])));
await denied('cancelled order cannot be paid', as(emp, q=>q(`select pay_order($1,'cash')`, [o2.id])));
// third: pay-before-prep (counter service)
const o3 = (await as(emp, q=>q(`select create_order($1,'T7',null,$2::jsonb) r`, [ta, JSON.stringify([{menu_item_id: latte, qty: 3}])]))).rows[0].r;
await as(emp, q=>q(`select pay_order($1,'card')`, [o3.id]));
await denied('paid-first order cannot be cancelled', as(emp, q=>q(`select set_order_status($1,'cancelled')`, [o3.id])));
for (const st of ['preparing','ready','served']) await as(emp, q=>q(`select set_order_status($1,$2)`, [o3.id, st]));
ok('pay-before-prep: paid while new, then prepared and served');
const o4 = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, JSON.stringify([{menu_item_id: crois, qty: 1}])]))).rows[0].r;
// daily report
const today = (await admin.query(`select to_char(now() at time zone 'Africa/Cairo','YYYY-MM-DD') d`)).rows[0].d;
const rep0 = (await as(emp, q=>q(`select daily_report($1,$2::date) r`, [ta, today]))).rows[0].r;
assert.equal(rep0.paid_count, 2); assert.equal(money(rep0.revenue), 121 + 136.5); assert.equal(money(rep0.cash), 121); assert.equal(money(rep0.card), 136.5);
assert.equal(rep0.cancelled_count, 1); assert.equal(rep0.open_count, 1);
assert.equal(rep0.unpaid_count, 1); assert.equal(money(rep0.unpaid_total), 45.5);
const repNull = (await as(emp, q=>q(`select daily_report($1) r`, [ta]))).rows[0].r;
assert.equal(repNull.day, today); assert.equal(repNull.paid_count, 2); // no date means today in Cairo
assert.equal(rep0.top_items[0].name, 'Latte'); assert.equal(rep0.top_items[0].qty, 5);
ok('daily report: revenue, cash/card split, cancelled, still-open and top items match the orders');
const rep1 = (await as(emp, q=>q(`select daily_report($1,'2001-01-01') r`, [ta]))).rows[0].r;
assert.equal(rep1.paid_count, 0); assert.equal(money(rep1.revenue), 0); assert.deepEqual(rep1.top_items, []); ok('an empty day reports zeros');
assert.equal((await as(cb, q=>q(`select daily_report($1,$2::date) r`, [tb, today]))).rows[0].r.paid_count, 0); ok('other tenant report is separate');
await denied('report for another tenant denied', as(cb, q=>q(`select daily_report($1,$2::date)`, [ta, today])));
// Cairo day boundary: an order paid at 23:30 Cairo on day D belongs to D, 00:30 next day to D+1
await admin.query(`alter table orders disable trigger audit_orders`);
await admin.query(`update orders set paid_at = (($2::date)::timestamp + interval '23 hours 30 minutes') at time zone 'Africa/Cairo' where id=$1`, [o1.id, '2030-05-10']);
await admin.query(`update orders set paid_at = (($2::date)::timestamp + interval '1 day 30 minutes') at time zone 'Africa/Cairo' where id=$1`, [o3.id, '2030-05-10']);
await admin.query(`alter table orders enable trigger audit_orders`);
assert.equal((await as(emp, q=>q(`select daily_report($1,'2030-05-10') r`, [ta]))).rows[0].r.paid_count, 1);
assert.equal((await as(emp, q=>q(`select daily_report($1,'2030-05-11') r`, [ta]))).rows[0].r.paid_count, 1); ok('report day boundaries follow Cairo time');
// idempotent create: same key returns the first order, different key makes a new one
const key = '11111111-1111-4111-8111-111111111111';
const k1 = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb,$3::uuid) r`, [ta, lines(1, 0 + 1), key]))).rows[0].r;
const k2 = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb,$3::uuid) r`, [ta, lines(1, 0 + 1), key]))).rows[0].r;
assert.equal(k1.id, k2.id); assert.equal(k1.number, k2.number);
assert.equal((await admin.query(`select count(*)::int c from orders where tenant_id=$1 and client_key=$2`, [ta, key])).rows[0].c, 1); ok('create_order is idempotent per client key');
await denied('same key in another tenant does not leak the order', as(cb, q=>q(`select create_order($1,null,null,$2::jsonb,$3::uuid)`, [ta, lines(1, 1), key])));
const k3 = (await as(cb, q=>q(`select create_order($1,null,null,$2::jsonb,$3::uuid) r`, [tb, JSON.stringify([{menu_item_id: sugarB, qty: 1}]), key]))).rows[0].r;
assert.notEqual(k3.id, k1.id); ok('client keys are scoped per tenant');
// money rounding: 3 x 33.33 stays exact
const odd = (await as(ca, q=>q(`insert into menu_items(tenant_id,name,price) values($1,'Odd',33.33) returning id`, [ta]))).rows[0].id;
const ro = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, JSON.stringify([{menu_item_id: odd, qty: 3}])]))).rows[0].r;
assert.equal(money(ro.total), 99.99); ok('totals are exact to the piastre');
await as(emp, q=>q(`select set_order_status($1,'cancelled')`, [ro.id]));
// real concurrency: two staff pay the same order with different methods, and create with one key, on separate connections
const c1 = pg.getPgClient(), c2 = pg.getPgClient(); await c1.connect(); await c2.connect();
const asOn = async (c, uid, sql, params) => { await c.query('begin'); try { await c.query('set local role authenticated'); await c.query(`select set_config('request.uid',$1,true)`, [uid]); const r = await c.query(sql, params); await c.query('commit'); return r; } catch (e) { await c.query('rollback'); throw e; } };
const oc = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, lines(1, 0 + 1)]))).rows[0].r;
const race = await Promise.allSettled([asOn(c1, emp, `select pay_order($1,'cash')`, [oc.id]), asOn(c2, emp, `select pay_order($1,'card')`, [oc.id])]);
assert.equal(race.filter(r => r.status === 'fulfilled').length, 1, 'exactly one payment wins');
const won = (await admin.query(`select payment_method from orders where id=$1`, [oc.id])).rows[0].payment_method;
assert(won === 'cash' || won === 'card'); ok('two staff paying at once: exactly one method is recorded, the other is refused');
const ck = '22222222-2222-4222-8222-222222222222';
const race2 = await Promise.all([asOn(c1, emp, `select create_order($1,null,null,$2::jsonb,$3::uuid) r`, [ta, lines(1, 0 + 1), ck]), asOn(c2, emp, `select create_order($1,null,null,$2::jsonb,$3::uuid) r`, [ta, lines(1, 0 + 1), ck])]);
assert.equal(race2[0].rows[0].r.id, race2[1].rows[0].r.id); ok('simultaneous double tap creates one order');
const race3 = await Promise.allSettled([asOn(c1, emp, `select set_order_status($1,'preparing')`, [oc.id]), asOn(c2, emp, `select set_order_status($1,'cancelled')`, [oc.id])]);
assert((await admin.query(`select status from orders where id=$1`, [oc.id])).rows[0].status !== 'new'); ok('concurrent status changes serialise to one valid outcome');
await c1.end(); await c2.end();
// gates
await admin.query(`update tenants set status='suspended' where id=$1`, [ta]);
await denied('suspended tenant cannot order', as(emp, q=>q(`select create_order($1,null,null,$2::jsonb)`, [ta, lines(1, 1)])));
await denied('suspended tenant cannot move orders', as(emp, q=>q(`select set_order_status($1,'preparing')`, [o4.id])));
assert.equal((await as(emp, q=>q('select * from orders'))).rowCount, 0);
await admin.query(`update tenants set status='active' where id=$1`, [ta]);
await admin.query(`update tenant_modules set enabled=false where tenant_id=$1 and module_code='cashier'`, [ta]);
await denied('tenant without the cashier module cannot order', as(emp, q=>q(`select create_order($1,null,null,$2::jsonb)`, [ta, lines(1, 1)])));
await denied('...nor read its report', as(emp, q=>q(`select daily_report($1,$2::date)`, [ta, today])));
await admin.query(`update tenant_modules set enabled=true where tenant_id=$1 and module_code='cashier'`, [ta]);
ok('suspended tenants and tenants without the module are blocked');
await denied('anon cannot call order functions', (async()=>{await admin.query('begin'); try{ await admin.query('set local role anon'); await admin.query(`select create_order($1,null,null,'[]'::jsonb)`, [ta]); } finally { await admin.query('rollback'); }})());
await denied('helper guard is not callable by users', as(emp, q=>q(`select require_order_access($1)`, [ta])));
const au9 = (await admin.query(`select actor_email, table_name, action from audit_log where table_name in ('orders','menu_items') order by id`)).rows;
assert(au9.some(x=>x.table_name==='orders' && x.actor_email==='emp@x')); assert(au9.some(x=>x.table_name==='menu_items' && x.actor_email==='a@x')); ok('orders and menu changes are audited with the actor ('+au9.length+' rows)');

// ---- catalogue, raw materials, recipes, stock (0010)
const cnt = async (sql, p) => (await admin.query(sql, p)).rows[0].c;
const catA = (await as(ca, q=>q(`insert into menu_categories(tenant_id,name,sort_order) values($1,'Hot drinks',1),($1,'Pastry',2) returning id,name`, [ta]))).rows;
const hot = catA.find(r=>r.name==='Hot drinks').id, pastry = catA.find(r=>r.name==='Pastry').id;
const catB = (await as(cb, q=>q(`insert into menu_categories(tenant_id,name) values($1,'Drinks') returning id`, [tb]))).rows[0].id;
await denied('plain staff cannot add a category', as(emp, q=>q(`insert into menu_categories(tenant_id,name) values($1,'X')`, [ta])));
await denied('duplicate category name rejected', as(ca, q=>q(`insert into menu_categories(tenant_id,name) values($1,'Pastry')`, [ta])));
await denied('empty category name rejected', as(ca, q=>q(`insert into menu_categories(tenant_id,name) values($1,'  ')`, [ta])));
await denied('category in another business rejected', as(ca, q=>q(`insert into menu_categories(tenant_id,name) values($1,'Hack')`, [tb])));
assert.equal((await as(emp, q=>q('select * from menu_categories'))).rowCount, 2);
assert.equal((await as(rando, q=>q('select * from menu_categories'))).rowCount, 0);
await as(ca, q=>q(`update menu_items set category_id=$1 where id=$2`, [hot, latte]));
await as(ca, q=>q(`update menu_items set category_id=$1 where id=$2`, [pastry, crois]));
await denied('product cannot join a category of another business', as(ca, q=>q(`update menu_items set category_id=$1 where id=$2`, [catB, latte])));
ok('categories: admin-only writes, isolated, products only join their own tenant categories');
// raw materials
const mats = (await as(ca, q=>q(`insert into raw_materials(tenant_id,name,unit,min_stock) values($1,'Coffee beans','g',500),($1,'Milk','ml',2000),($1,'Flour','g',0) returning id,name`, [ta]))).rows;
const beans = mats.find(r=>r.name==='Coffee beans').id, milk = mats.find(r=>r.name==='Milk').id, flour = mats.find(r=>r.name==='Flour').id;
const matB = (await as(cb, q=>q(`insert into raw_materials(tenant_id,name,unit) values($1,'Sugar','g') returning id`, [tb]))).rows[0].id;
assert.equal(Number((await admin.query(`select stock from raw_materials where id=$1`, [beans])).rows[0].stock), 0);
await denied('stock cannot be set directly on insert', as(ca, q=>q(`insert into raw_materials(tenant_id,name,unit,stock) values($1,'Cheat','g',999)`, [ta])));
await denied('stock cannot be edited directly', as(ca, q=>q(`update raw_materials set stock=999 where id=$1`, [beans])));
await denied('unit cannot be changed directly', as(ca, q=>q(`update raw_materials set unit='ml' where id=$1`, [beans])));
await denied('bad unit rejected', as(ca, q=>q(`insert into raw_materials(tenant_id,name,unit) values($1,'Bad','kg')`, [ta])));
await denied('duplicate material name rejected', as(ca, q=>q(`insert into raw_materials(tenant_id,name,unit) values($1,'Milk','ml')`, [ta])));
await denied('plain staff cannot add a material', as(emp, q=>q(`insert into raw_materials(tenant_id,name,unit) values($1,'X','g')`, [ta])));
await denied('plain staff cannot receive stock', as(emp, q=>q(`select adjust_stock($1,100,'purchase')`, [beans])));
await denied('other business cannot touch my material', as(cb, q=>q(`select adjust_stock($1,100,'purchase')`, [beans])));
assert.equal((await as(emp, q=>q('select * from raw_materials'))).rowCount, 3);
assert.equal((await as(cb, q=>q('select * from raw_materials'))).rowCount, 1);
assert.equal((await as(rando, q=>q('select * from raw_materials'))).rowCount, 0);
assert.equal(Number((await as(ca, q=>q(`select adjust_stock($1,2000,'purchase','first delivery') s`, [beans]))).rows[0].s), 2000);
await as(ca, q=>q(`select adjust_stock($1,10000,'initial')`, [milk]));
await denied('purchase must be positive', as(ca, q=>q(`select adjust_stock($1,-5,'purchase')`, [beans])));
await denied('zero quantity rejected', as(ca, q=>q(`select adjust_stock($1,0,'adjust')`, [beans])));
await denied('sale reason not allowed by hand', as(ca, q=>q(`select adjust_stock($1,5,'sale')`, [beans])));
ok('raw materials: admin-only, stock moves only through adjust_stock, isolated');
// recipes: a separate module. The basic plan has inventory but NOT recipes, so recipe edits are refused until the module is on
await denied('basic plan (no recipes module) cannot edit recipes', as(ca, q=>q(`select set_recipe($1,$2::jsonb)`, [latte, JSON.stringify([{raw_material_id: beans, qty: 18}])])));
await as(ca, q=>q(`select adjust_stock($1,1,'purchase')`, [flour])); // stock itself works with inventory only
await admin.query(`update tenant_modules set enabled=true where tenant_id=$1 and module_code='recipes'`, [ta]).then(r => r.rowCount || admin.query(`insert into tenant_modules(tenant_id,module_code) values($1,'recipes')`, [ta]));
await as(ca, q=>q(`select set_recipe($1,$2::jsonb)`, [latte, JSON.stringify([{raw_material_id: beans, qty: 18}, {raw_material_id: milk, qty: 200}])]));
await as(ca, q=>q(`select set_recipe($1,$2::jsonb)`, [crois, JSON.stringify([{raw_material_id: flour, qty: 80}])]));
assert.equal((await as(emp, q=>q('select * from recipe_items'))).rowCount, 3);
await denied('plain staff cannot edit recipes', as(emp, q=>q(`select set_recipe($1,'[]'::jsonb)`, [latte])));
await denied('recipe with a material of another business', as(ca, q=>q(`select set_recipe($1,$2::jsonb)`, [latte, JSON.stringify([{raw_material_id: matB, qty: 1}])])));
await denied('recipe for a product of another business', as(cb, q=>q(`select set_recipe($1,'[]'::jsonb)`, [latte])));
await denied('duplicate ingredient rejected', as(ca, q=>q(`select set_recipe($1,$2::jsonb)`, [latte, JSON.stringify([{raw_material_id: beans, qty: 1}, {raw_material_id: beans, qty: 2}])])));
await denied('zero ingredient quantity rejected', as(ca, q=>q(`select set_recipe($1,$2::jsonb)`, [latte, JSON.stringify([{raw_material_id: beans, qty: 0}])])));
await denied('non-array recipe rejected', as(ca, q=>q(`select set_recipe($1,'{}'::jsonb)`, [latte])));
await denied('direct recipe write denied', as(ca, q=>q(`insert into recipe_items(menu_item_id,raw_material_id,tenant_id,qty) values($1,$2,$3,1)`, [latte, flour, ta])));
assert.equal(await cnt(`select count(*)::int c from recipe_items where menu_item_id=$1`, [latte]), 2); ok('failed recipe edits leave the recipe unchanged');
await denied('a used material cannot be deleted', admin.query(`delete from raw_materials where id=$1`, [beans]));
// stock rule: deduct when preparation starts; block when short; cancel never returns stock
const sBefore = async id => Number((await admin.query(`select stock from raw_materials where id=$1`, [id])).rows[0].stock);
const movCount = async () => Number((await admin.query(`select count(*)::int c from stock_movements where reason='sale'`)).rows[0].c);
const prep = id => as(emp, q=>q(`select set_order_status($1,'preparing')`, [id]));
const ob = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, lines(2, 1)]))).rows[0].r;
assert.equal(await sBefore(beans), 2000); assert.equal(await sBefore(milk), 10000); assert.equal(await sBefore(flour), 1);
ok('creating an order does not touch stock');
const m0 = await movCount();
await denied('start preparing is refused when a raw material is short', prep(ob.id));
assert.equal((await admin.query(`select status from orders where id=$1`, [ob.id])).rows[0].status, 'new');
assert.equal(await sBefore(beans), 2000); assert.equal(await sBefore(flour), 1); assert.equal(await movCount(), m0);
ok('a refused start leaves the order new and stock and ledger untouched (nothing partial)');
await as(ca, q=>q(`select adjust_stock($1,200,'purchase')`, [flour]));
await prep(ob.id);
assert.equal(await sBefore(beans), 2000 - 36); assert.equal(await sBefore(milk), 10000 - 400); assert.equal(await sBefore(flour), 201 - 80);
ok('starting preparation deducts recipe x quantity (2 lattes = 36 g beans, 400 ml milk)');
const b1 = await sBefore(beans);
await as(emp, q=>q(`select set_order_status($1,'preparing')`, [ob.id])); // repeat: no-op
assert.equal(await sBefore(beans), b1); ok('repeating the start does not deduct twice');
const again = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb,$3::uuid) r`, ['' + ta, lines(1, 0 + 1), '33333333-3333-4333-8333-333333333333']))).rows[0].r;
const again2 = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb,$3::uuid) r`, [ta, lines(1, 0 + 1), '33333333-3333-4333-8333-333333333333']))).rows[0].r;
assert.equal(again.id, again2.id); ok('retrying with the same key returns the same order');
await as(emp, q=>q(`select set_order_status($1,'cancelled')`, [again.id]));
assert.equal(await sBefore(beans), b1); assert.equal(await movCount(), m0 + 3);
ok('cancelling before preparation leaves stock as it was (nothing was consumed)');
await as(emp, q=>q(`select set_order_status($1,'cancelled')`, [ob.id]));
assert.equal(await sBefore(beans), b1); assert.equal(await sBefore(milk), 10000 - 400);
ok('cancelling after preparation started does NOT return materials');
const paidO = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, lines(1, 0 + 1)]))).rows[0].r;
await as(emp, q=>q(`select pay_order($1,'cash')`, [paidO.id]));
const b2 = await sBefore(beans);
await denied('paid order cannot be cancelled', as(emp, q=>q(`select set_order_status($1,'cancelled')`, [paidO.id])));
assert.equal(await sBefore(beans), b2); ok('a refused cancel leaves stock alone');
// recipe edits do not rewrite past stock
await as(ca, q=>q(`select set_recipe($1,$2::jsonb)`, [latte, JSON.stringify([{raw_material_id: beans, qty: 25}])]));
const ob2 = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, lines(1, 0 + 1)]))).rows[0].r;
await prep(ob2.id);
assert.equal(await sBefore(beans), b2 - 25); ok('a recipe change applies to orders started after it, not to past deductions');
await as(emp, q=>q(`select set_order_status($1,'cancelled')`, [ob2.id]));
// ledger adds up
for (const id of [beans, milk, flour]) assert.equal(await sBefore(id), Number((await admin.query(`select coalesce(sum(delta),0) s from stock_movements where raw_material_id=$1`, [id])).rows[0].s));
ok('every material stock equals the sum of its movements');
assert.equal((await as(emp, q=>q('select * from stock_movements'))).rowCount > 0, true);
assert.equal((await as(cb, q=>q('select * from stock_movements where tenant_id=$1', [ta]))).rowCount, 0);
await denied('movements cannot be written directly', as(ca, q=>q(`insert into stock_movements(tenant_id,raw_material_id,delta,reason) values($1,$2,1,'adjust')`, [ta, beans])));
// a tenant without the inventory module keeps ordering but does not touch stock or recipes
await admin.query(`update tenant_modules set enabled=false where tenant_id=$1 and module_code='inventory'`, [ta]);
const b3 = await sBefore(beans);
const oNoInv = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, lines(1, 0 + 1)]))).rows[0].r;
assert.equal(await sBefore(beans), b3);
await denied('no inventory module: no stock receipt', as(ca, q=>q(`select adjust_stock($1,5,'purchase')`, [beans])));
await denied('no inventory module: no recipe edit', as(ca, q=>q(`select set_recipe($1,'[]'::jsonb)`, [latte])));
await as(emp, q=>q(`select set_order_status($1,'cancelled')`, [oNoInv.id]));
assert.equal(await sBefore(beans), b3); // nothing was deducted, nothing is returned
await admin.query(`update tenant_modules set enabled=true where tenant_id=$1 and module_code='inventory'`, [ta]);
ok('without the inventory module orders work and stock is untouched');
// recipes module off but inventory on: orders work, no deduction
await admin.query(`update tenant_modules set enabled=false where tenant_id=$1 and module_code='recipes'`, [ta]);
const b4 = await sBefore(beans);
const oNoRec = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, lines(1, 0 + 1)]))).rows[0].r;
assert.equal(await sBefore(beans), b4);
await denied('recipes module off: no recipe edit', as(ca, q=>q(`select set_recipe($1,'[]'::jsonb)`, [latte])));
await prep(oNoRec.id); assert.equal(await sBefore(beans), b4);
await as(emp, q=>q(`select set_order_status($1,'cancelled')`, [oNoRec.id]));
await admin.query(`update tenant_modules set enabled=true where tenant_id=$1 and module_code='recipes'`, [ta]);
ok('without the recipes module orders and preparation work and nothing is deducted');
await denied('anon cannot call stock functions', (async()=>{await admin.query('begin'); try{ await admin.query('set local role anon'); await admin.query(`select adjust_stock($1,1,'purchase')`, [beans]); } finally { await admin.query('rollback'); }})());
await denied('helpers are not callable by users', as(ca, q=>q(`select require_inventory_admin($1)`, [ta])));
// deleting a category keeps its products
await as(ca, q=>q(`delete from menu_categories where id=$1`, [pastry]));
assert.equal((await admin.query(`select category_id from menu_items where id=$1`, [crois])).rows[0].category_id, null); ok('deleting a category keeps its products (uncategorised)');
// concurrency: two simultaneous preparation starts and a stock receipt never lose an update
await as(ca, q=>q(`select adjust_stock($1,1000,'purchase')`, [beans]));
const lat = JSON.stringify([{menu_item_id: latte, qty: 1}]);
const q1 = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, lat]))).rows[0].r;
const q2 = (await as(emp, q=>q(`select create_order($1,null,null,$2::jsonb) r`, [ta, lat]))).rows[0].r;
const bb = await sBefore(beans);
const cc1 = pg.getPgClient(), cc2 = pg.getPgClient(); await cc1.connect(); await cc2.connect();
const asOn2 = async (c, uid, sql, params) => { await c.query('begin'); try { await c.query('set local role authenticated'); await c.query(`select set_config('request.uid',$1,true)`, [uid]); const r = await c.query(sql, params); await c.query('commit'); return r; } catch (e) { await c.query('rollback'); throw e; } };
await Promise.all([asOn2(cc1, emp, `select set_order_status($1,'preparing')`, [q1.id]), asOn2(cc2, emp, `select set_order_status($1,'preparing')`, [q2.id]), asOn2(cc1, ca, `select adjust_stock($1,100,'purchase')`, [beans])]);
assert.equal(await sBefore(beans), bb - 25 - 25 + 100);
await cc1.end(); await cc2.end();
ok('simultaneous preparation starts and a stock receipt all land (no lost update)');
const au10 = (await admin.query(`select table_name, action from audit_log where table_name in ('menu_categories','raw_materials','recipe_items')`)).rows;
assert(au10.some(x=>x.table_name==='raw_materials')); assert(au10.some(x=>x.table_name==='recipe_items' && x.action==='recipe_set')); ok('catalogue, materials and recipe changes are audited');

console.log(`\n${n} test groups passed`);
await admin.end(); await pg.stop();
