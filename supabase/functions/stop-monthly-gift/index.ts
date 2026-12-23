// A donor stops their own monthly gift from the app (B-086): My gifts →
// Stop monthly gift. Cancels the Stripe subscription, then marks the gift
// stopped (the webhook's customer.subscription.deleted does the same, so a
// late webhook changes nothing). Earlier gifts and receipts are kept.
import { admin, callingUser, json, stripe } from "../_shared/clients.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  const body = await req.json().catch(() => ({}));
  const id = typeof body?.donation_id === "string" ? body.donation_id : "";
  if (!id) return json({ error: "Choose the monthly gift to stop" }, 400);

  const db = admin();
  const { data: gift } = await db.from("donations")
    .select("id, donor_id, recurring, parent_id, monthly_ended_at, stripe_subscription_id")
    .eq("id", id).maybeSingle();
  // Someone else's gift reads as not found.
  if (!gift || gift.donor_id !== user.id) return json({ error: "No such gift" }, 404);
  if (!gift.recurring || gift.parent_id) return json({ error: "This is not a monthly gift" }, 400);
  if (gift.monthly_ended_at) return json({ stopped: true });

  if (gift.stripe_subscription_id) {
    try {
      await stripe().subscriptions.cancel(gift.stripe_subscription_id);
    } catch (e) {
      // Already cancelled in Stripe is fine; anything else: try again.
      if ((e as { code?: string }).code !== "resource_missing") {
        return json({ error: "Could not stop your monthly gift. Try again or contact the academy." }, 502);
      }
    }
    const { error } = await db.rpc("stripe_donation_subscription_ended", {
      p_subscription_id: gift.stripe_subscription_id,
    });
    if (error) return json({ error: error.message }, 500);
  } else {
    // Checkout never finished: nothing to cancel in Stripe.
    const { error } = await db.from("donations").update({ monthly_ended_at: new Date().toISOString() })
      .eq("id", gift.id).is("monthly_ended_at", null);
    if (error) return json({ error: error.message }, 500);
  }
  return json({ stopped: true });
});
