// Someone deletes their own account from the app (Account → Delete account).
// Parents: cancels the Stripe subscription, erases the family's data, then
// the login. Free reading accounts (readers): erases bookmarks, the reading
// place and notices, then the login. Either way a monthly gift is stopped
// and gifts are kept for the accounts, without the donor's name.
// Staff accounts are removed by the admin instead.
import { admin, callingUser, json, stripe } from "../_shared/clients.ts";

/** Roles that may delete their own account here. */
export const SELF_DELETE_ROLES = ["parent", "reader"];

export function canSelfDelete(role: unknown): boolean {
  return typeof role === "string" && SELF_DELETE_ROLES.includes(role);
}

/** Cancels Stripe subscriptions; false if one could not be cancelled. */
async function cancelAll(ids: (string | null | undefined)[]): Promise<boolean> {
  for (const id of ids) {
    if (!id) continue;
    try {
      await stripe().subscriptions.cancel(id);
    } catch (e) {
      // Already cancelled is fine; anything else stops the deletion.
      if ((e as { code?: string }).code !== "resource_missing") return false;
    }
  }
  return true;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  const body = await req.json().catch(() => ({}));
  if (body?.confirm !== "DELETE") return json({ error: "Type DELETE to confirm" }, 400);

  const db = admin();
  const { data: me } = await db.from("profiles").select("role").eq("id", user.id).single();
  if (!canSelfDelete(me?.role)) return json({ error: "Staff accounts are removed by the admin" }, 403);
  const role = me!.role as string;

  // Stop billing first, so nothing is charged after the data is gone.
  const { data: gifts } = await db.from("donations").select("stripe_subscription_id")
    .eq("donor_id", user.id).eq("recurring", true).is("parent_id", null).is("monthly_ended_at", null)
    .not("stripe_subscription_id", "is", null);
  if (!await cancelAll((gifts ?? []).map((g) => g.stripe_subscription_id))) {
    return json({ error: "Could not stop your monthly gift. Try again or contact the academy." }, 502);
  }

  if (role === "reader") {
    const { error: eraseError } = await db.rpc("erase_reader", { p_user_id: user.id });
    if (eraseError) return json({ error: eraseError.message }, 400);
    const { error: deleteError } = await db.auth.admin.deleteUser(user.id);
    if (deleteError) return json({ error: deleteError.message }, 500);
    return json({ deleted: true });
  }

  const { data: family } = await db.from("families").select("id, stripe_customer_id").eq("parent_id", user.id).maybeSingle();
  if (family) {
    const { data: subs } = await db.from("subscriptions").select("stripe_subscription_id").eq("family_id", family.id);
    if (!await cancelAll((subs ?? []).map((s) => s.stripe_subscription_id))) {
      return json({ error: "Could not cancel the subscription. Try again or contact the academy." }, 502);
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
