// Isolated logic test of supabase/functions/staff-admin/index.ts with a mocked Supabase client.
// Local only: proves success, denial, validation and rollback ordering; it does not touch any live project.
import fs from 'fs'; import assert from 'assert';
let src = fs.readFileSync(new URL('../supabase/functions/staff-admin/index.ts', import.meta.url), 'utf8');
src = src.replace(/^import .*$/m, 'const createClient = globalThis.__cc;').replace('let b: any;', 'let b;').replace('(status: number, body: unknown)', '(status, body)').replace('(p: unknown)', '(p)').replace(/Deno\.env\.get\("([A-Z_]+)"\)!/g, 'Deno.env.get("$1")');
let handler; globalThis.Deno = { env: { get: k => 'x' }, serve: h => { handler = h; } };
let S; // scenario state
globalThis.__cc = (url, key) => {
  const isAdmin = key === 'x' && S.adminMarker; S.n = (S.n || 0) + 1;
  return null;
};
// distinguish caller vs admin by call order: caller is created first, admin second, each request
let created = 0;
globalThis.__cc = (url, key, opts) => {
  const idx = created++ % 2; // 0 caller, 1 admin
  if (idx === 0) return { rpc: async (name, args) => { S.log.push('caller.rpc:' + name); return S.rpc(name, args); } };
  return { auth: { admin: {
    createUser: async a => { S.log.push('admin.createUser'); return S.createUser(a); },
    deleteUser: async id => { S.log.push('admin.deleteUser:' + id); return {}; },
    updateUserById: async (id, a) => { S.log.push('admin.updateUserById'); return S.update(id, a); } } } };
};
await import('data:text/javascript;base64,' + Buffer.from(src).toString('base64'));
const call = async (body, auth = 'Bearer jwt') => {
  created = 0; const r = await handler(new Request('http://x', { method: 'POST', headers: auth ? { Authorization: auth } : {}, body: JSON.stringify(body) }));
  return { status: r.status, body: await r.json() };
};
const base = { log: [], rpc: async n => n === 'is_owner' ? { data: true, error: null } : { data: null, error: null }, createUser: async () => ({ data: { user: { id: 'u1' } }, error: null }), update: async () => ({ error: null }) };
const fresh = o => (S = { ...base, log: [], ...o });
const good = { action: 'create', email: 'Staff@Example.test', password: 'Passw0rd1234', name: 'N', role: 'r', perms: ['support.view'], tasks: 't' };
let r;
fresh(); r = await call(good, ''); assert.equal(r.status, 401); console.log('ok no auth -> 401');
fresh({ rpc: async () => ({ data: false, error: null }) }); r = await call(good); assert.equal(r.status, 403); assert.deepEqual(S.log, ['caller.rpc:is_owner']); console.log('ok non-owner -> 403, no admin call');
fresh({ rpc: async () => ({ data: null, error: { message: 'e' } }) }); r = await call(good); assert.equal(r.status, 403); console.log('ok owner check error -> 403 (fail closed)');
fresh(); r = await call({ ...good, password: 'short1' }); assert.equal(r.status, 400); assert.ok(!S.log.includes('admin.createUser')); console.log('ok weak password rejected before any user is created');
fresh(); r = await call({ ...good, email: 'bad' }); assert.equal(r.status, 400); assert.ok(!S.log.includes('admin.createUser')); console.log('ok invalid email rejected');
fresh(); r = await call(good); assert.equal(r.status, 200); assert.equal(r.body.user_id, 'u1'); assert.deepEqual(S.log, ['caller.rpc:is_owner', 'admin.createUser', 'caller.rpc:owner_attach_staff']); console.log('ok create success: createUser then attach as caller (audit names owner)');
fresh({ rpc: async n => n === 'is_owner' ? { data: true } : { data: null, error: { message: 'permission list invalid' } } }); r = await call(good); assert.equal(r.status, 400); assert.ok(S.log.includes('admin.deleteUser:u1')); console.log('ok attach failure -> auth user rolled back (deleteUser u1)');
fresh({ createUser: async () => ({ data: null, error: { message: 'already registered' } }) }); r = await call(good); assert.equal(r.status, 400); assert.ok(!S.log.includes('caller.rpc:owner_attach_staff')); console.log('ok duplicate email -> 400, nothing attached');
fresh(); r = await call({ action: 'reset', user_id: 'u1', password: 'NewPassw0rd99' }); assert.equal(r.status, 200); assert.deepEqual(S.log, ['caller.rpc:is_owner', 'caller.rpc:owner_check_staff_target', 'admin.updateUserById', 'caller.rpc:owner_finish_reset']); console.log('ok reset success: check target, set password, finish (sessions revoked in DB)');
fresh({ rpc: async n => n === 'owner_check_staff_target' ? { error: { message: 'cannot reset owner' } } : { data: true, error: null } }); r = await call({ action: 'reset', user_id: 'o', password: 'NewPassw0rd99' }); assert.equal(r.status, 400); assert.ok(!S.log.includes('admin.updateUserById')); console.log('ok reset of owner/non-staff target refused before password change');
fresh({ update: async () => ({ error: { message: 'x' } }) }); r = await call({ action: 'reset', user_id: 'u1', password: 'NewPassw0rd99' }); assert.equal(r.status, 400); assert.ok(!S.log.includes('caller.rpc:owner_finish_reset')); console.log('ok admin API failure -> no finish step');
fresh({ rpc: async n => n === 'owner_finish_reset' ? { error: { message: 'f' } } : { data: true, error: null } }); r = await call({ action: 'reset', user_id: 'u1', password: 'NewPassw0rd99' }); assert.equal(r.status, 500); console.log('ok finish failure surfaces 500');
fresh(); r = await call({ action: 'nope' }); assert.equal(r.status, 400); console.log('ok unknown action -> 400');
console.log('staff-admin logic tests passed');
