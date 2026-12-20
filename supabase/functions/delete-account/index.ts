// A parent deletes their account from the app (Account → Delete account).
// Cancels the Stripe subscription, erases the family's data, then the login.
// Staff accounts are removed by the admin instead.
import { admin, callingUser, json, stripe } from "../_shared/clients.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  const body = await req.json().catch(() => ({}));
  if (body?.confirm !== "DELETE") return json({ error: "Type DELETE to confirm" }, 400);

  const db = admin();
  const { data: me } = await db.from("profiles").select("role").eq("id", user.id).single();
  if (me?.role !== "parent") return json({ error: "Staff accounts are removed by the admin" }, 403);

  // Stop billing first, so nothing is charged after the data is gone.
  const { data: family } = await db.from("families").select("id, stripe_customer_id").eq("parent_id", user.id).maybeSingle();
  if (family) {
    const { data: subs } = await db.from("subscriptions").select("stripe_subscription_id").eq("family_id", family.id);
    for (const s of subs ?? []) {
      if (!s.stripe_subscription_id) continue;
      try {
        await stripe().subscriptions.cancel(s.stripe_subscription_id);
      } catch (e) {
        // Already cancelled is fine; anything else stops the deletion.
        if ((e as { code?: string }).code !== "resource_missing") {
          return json({ error: "Could not cancel the subscription. Try again or contact the academy." }, 502);
        }
      }
    }
  }

  // Learners' own logins go with the family.
  const { data: learnerLogins } = family
    ? await db.from("students").select("user_id").eq("family_id", family.id).not("user_id", "is", null)
    : { data: [] };

  const { error: eraseError } = await db.rpc("erase_parent", { p_user_id: user.id });
  if (eraseError) return json({ error: eraseError.message }, 400);

  for (const l of learnerLogins ?? []) {
    if (l.user_id) await db.auth.admin.deleteUser(l.user_id);
  }

  const { error: deleteError } = await db.auth.admin.deleteUser(user.id);
  if (deleteError) return json({ error: deleteError.message }, 500);
  return json({ deleted: true });
});
