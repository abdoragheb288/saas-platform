// UNTESTED: needs a real Supabase project. Not deployed.
// Owner-only: records the invite via the owner_invite_staff RPC (as the caller,
// so DB authorization + audit apply), then sends the invitation email.
import { createClient } from 'jsr:@supabase/supabase-js@2';

Deno.serve(async (req) => {
  const auth = req.headers.get('Authorization') ?? '';
  const { email, role_id } = await req.json();
  const url = Deno.env.get('SUPABASE_URL')!;
  const asCaller = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: auth } } });
  const { error } = await asCaller.rpc('owner_invite_staff', { p_email: email, p_role: role_id });
  if (error) return new Response(JSON.stringify({ error: error.message }), { status: 403 });
  const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { error: e2 } = await admin.auth.admin.inviteUserByEmail(email);
  if (e2) return new Response(JSON.stringify({ error: e2.message }), { status: 500 });
  return new Response(JSON.stringify({ ok: true }));
});
