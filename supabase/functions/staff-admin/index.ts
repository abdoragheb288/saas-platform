// Owner-only staff provisioning through the supported Supabase Auth Admin API.
// The service key exists only inside the function runtime. The caller's own JWT is used
// for the owner check and for the database writes, so the audit log names the owner.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const okPassword = (p: unknown) =>
  typeof p === "string" && p.length >= 10 && p.length <= 72 && /[A-Za-z]/.test(p) && /[0-9]/.test(p);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { error: "method not allowed" });
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return json(401, { error: "unauthorized" });

  const url = Deno.env.get("SUPABASE_URL")!;
  const caller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false },
  });
  const { data: isOwner, error: oe } = await caller.rpc("is_owner");
  if (oe || isOwner !== true) return json(403, { error: "owner only" });

  let b: any;
  try { b = await req.json(); } catch { return json(400, { error: "bad request" }); }
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

  if (b.action === "create") {
    const email = String(b.email ?? "").trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json(400, { error: "invalid email" });
    if (!okPassword(b.password)) return json(400, { error: "password must be 10-72 characters with letters and digits" });
    const { data, error } = await admin.auth.admin.createUser({
      email, password: b.password, email_confirm: true,
      user_metadata: { full_name: String(b.name ?? "").trim() || null },
    });
    if (error || !data.user) return json(400, { error: error?.message ?? "could not create user" });
    const { error: ae } = await caller.rpc("owner_attach_staff", {
      p_user: data.user.id, p_role: b.role, p_perms: b.perms ?? null, p_tasks: b.tasks ?? null,
    });
    if (ae) {
      await admin.auth.admin.deleteUser(data.user.id); // roll back: no half-made account
      return json(400, { error: ae.message });
    }
    return json(200, { ok: true, user_id: data.user.id });
  }

  if (b.action === "reset") {
    if (!okPassword(b.password)) return json(400, { error: "password must be 10-72 characters with letters and digits" });
    const { error: ce } = await caller.rpc("owner_check_staff_target", { p_user: b.user_id });
    if (ce) return json(400, { error: ce.message });
    const { error } = await admin.auth.admin.updateUserById(b.user_id, { password: b.password });
    if (error) return json(400, { error: error.message });
    const { error: fe } = await caller.rpc("owner_finish_reset", { p_user: b.user_id });
    if (fe) return json(500, { error: fe.message });
    return json(200, { ok: true });
  }
  return json(400, { error: "unknown action" });
});
