// Admin ends (or restores) a staff member's employment (B-030): the
// database marks the profile inactive (Admin only, refused while they are
// on a team, audited), then this bans the login and deletes their device
// tokens. Reactivating lifts the ban. History stays.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { admin, callingUser, env, json } from "../_shared/clients.ts";
import { applyToLogin, parseRequest } from "./check.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  const parsed = parseRequest(await req.json().catch(() => ({})));
  if ("error" in parsed) return json({ error: parsed.error }, 400);

  // The RPC runs as the caller, so its Admin check and rules apply.
  const asCaller = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: req.headers.get("Authorization")! } },
    auth: { persistSession: false },
  });
  const { error } = await asCaller.rpc("admin_set_staff_active", { p_user_id: parsed.userId, p_active: parsed.active });
  if (error) return json({ error: error.message }, error.code === "42501" ? 403 : 400);

  const db = admin();
  const problem = await applyToLogin({
    updateUserById: (id, attributes) => db.auth.admin.updateUserById(id, attributes),
    deleteDeviceTokens: async (id) => {
      const { error } = await db.from("device_tokens").delete().eq("user_id", id);
      return { error };
    },
  }, parsed.userId, parsed.active);
  if (problem) return json({ error: problem }, 502);
  return json({ active: parsed.active });
});
