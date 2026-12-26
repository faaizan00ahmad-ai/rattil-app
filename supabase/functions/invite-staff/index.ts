// Admin invites a staff member by email: creates the login (Supabase sends
// the invite email), then sets role, gender and pay in the database. A
// scholar gets a scholar profile (no pay; B-071).
import { admin, callingUser, json, officeCodeMissing } from "../_shared/clients.ts";

const ROLES = ["teacher", "qc", "coordinator", "admin", "scholar"];

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  const db = admin();
  const { data: me } = await db.from("profiles").select("role").eq("id", user.id).single();
  if (me?.role !== "admin") return json({ error: "Only an admin can invite staff" }, 403);
  // R5-7: once office sign-in codes are on, only a session with the code.
  if (await officeCodeMissing(req, db)) return json({ error: "Enter your sign-in code first" }, 403);

  const body = await req.json().catch(() => ({}));
  const { email, full_name, role, gender, pay_type = "monthly", pay_rate_cents = 0 } = body;
  if (typeof email !== "string" || !email.includes("@")) return json({ error: "A valid email is required" }, 400);
  if (typeof full_name !== "string" || full_name.trim().length < 2) return json({ error: "A name is required" }, 400);
  if (!ROLES.includes(role)) return json({ error: "Role must be teacher, qc, coordinator, admin or scholar" }, 400);
  if (gender !== "male" && gender !== "female") return json({ error: "Gender must be male or female" }, 400);

  const { data: invited, error } = await db.auth.admin.inviteUserByEmail(email, { data: { full_name } });
  if (error || !invited.user) return json({ error: error?.message ?? "Could not invite" }, 400);

  const { error: setupError } = await db.rpc("setup_staff", {
    p_user_id: invited.user.id,
    p_full_name: full_name.trim(),
    p_role: role,
    p_gender: gender,
    p_pay_type: pay_type,
    p_pay_rate_cents: pay_rate_cents,
  });
  if (setupError) return json({ error: setupError.message }, 500);
  return json({ user_id: invited.user.id });
});
