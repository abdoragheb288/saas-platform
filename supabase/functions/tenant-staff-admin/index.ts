// tenant-staff-admin: owner manages their OWN tenant's staff accounts.
// Actions: create (email + permanent password), reset (new password), delete.
// Ownership and audit live in the database: every state-changing RPC runs with the
// CALLER's JWT (tenant_attach_staff_account / tenant_check_staff_target /
// tenant_finish_staff_reset / tenant_detach_staff_account, migration 0040), so the audit
// log names the owner and no action can touch another tenant. The service role key is used
// only for the Auth Admin API calls, never exposed to the client, and passwords are never
// logged, stored or returned.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const ok = (body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { headers: { ...cors, 'Content-Type': 'application/json' } });
const err = (message: string, status = 400) =>
  new Response(JSON.stringify({ error: message }), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

const validEmail = (e: unknown): e is string => typeof e === 'string' && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(e.trim());
const validPassword = (p: unknown): p is string => typeof p === 'string' && p.length >= 8;
const validPerms = (p: unknown) => p === null || p === undefined || (Array.isArray(p) && p.every((x) => typeof x === 'string'));

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  try {
    const authHeader = req.headers.get('Authorization') ?? '';
    const body = await req.json();
    const { action, tenant_id, email, password, name, perms, user_id } = body ?? {};
    if (typeof tenant_id !== 'string' || !tenant_id) return err('tenant_id required');

    // caller-scoped client: RPCs run as the owner, so ownership checks and audit use their identity
    const caller = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: u, error: ue } = await caller.auth.getUser();
    if (ue || !u?.user) return err('sign in first', 401);

    // service client: Auth Admin API only
    const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

    const rpc = async (fn: string, args: Record<string, unknown>) => {
      const { error } = await caller.rpc(fn, args);
      if (error) throw new Error(error.message);
    };

    if (action === 'create') {
      if (!validEmail(email)) return err('invalid email');
      if (!validPassword(password)) return err('كلمة السر لازم 8 حروف على الأقل');
      if (!validPerms(perms)) return err('invalid perms');
      const { data: cu, error: ce } = await admin.auth.admin.createUser({
        email: (email as string).trim().toLowerCase(),
        password: password as string,
        email_confirm: true,
        user_metadata: { full_name: typeof name === 'string' && name.trim() ? name.trim() : null },
      });
      if (ce || !cu?.user) return err(/already|registered|exists/i.test(ce?.message ?? '') ? 'الإيميل ده مسجل قبل كده' : (ce?.message ?? 'create failed'));
      try {
        await rpc('tenant_attach_staff_account', {
          t: tenant_id,
          p_user: cu.user.id,
          p_perms: perms ?? null,
          p_name: typeof name === 'string' ? name : '',
        });
      } catch (e) {
        // rollback the auth user so no orphan account is left behind
        await admin.auth.admin.deleteUser(cu.user.id);
        return err((e as Error).message);
      }
      return ok({ user_id: cu.user.id });
    }

    if (action === 'reset') {
      if (typeof user_id !== 'string' || !user_id) return err('user_id required');
      if (!validPassword(password)) return err('كلمة السر لازم 8 حروف على الأقل');
      await rpc('tenant_check_staff_target', { t: tenant_id, p_user: user_id });
      const { error: re } = await admin.auth.admin.updateUserById(user_id, { password: password as string });
      if (re) return err(re.message);
      await rpc('tenant_finish_staff_reset', { t: tenant_id, p_user: user_id });
      return ok({});
    }

    if (action === 'delete') {
      if (typeof user_id !== 'string' || !user_id) return err('user_id required');
      await rpc('tenant_check_staff_target', { t: tenant_id, p_user: user_id });
      await rpc('tenant_detach_staff_account', { t: tenant_id, p_user: user_id });
      const { error: de } = await admin.auth.admin.deleteUser(user_id);
      // the member row is already gone, so access is revoked even if this fails
      if (de) return err('اتشال من النشاط، لكن تعذر حذف الحساب نفسه');
      return ok({});
    }

    return err('unknown action');
  } catch (e) {
    return err((e as Error).message ?? 'unexpected error');
  }
});
