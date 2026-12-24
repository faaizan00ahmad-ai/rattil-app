// A donor stops their own monthly gift from the app (B-086): My gifts →
// Stop monthly gift. The Admin can stop any (Donations, Monthly gifts). Cancels the Stripe subscription, then marks the gift
// stopped (the webhook's customer.subscription.deleted does the same, so a
// late webhook changes nothing). Earlier gifts and receipts are kept.
import { admin, callingUser, json, stripe } from "../_shared/clients.ts";
import { decideStop } from "./check.ts";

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
  const { data: me } = await db.from("profiles").select("role").eq("id", user.id).maybeSingle();
  const decision = decideStop(gift, user.id, me?.role === "admin");
  if (decision.kind === "refuse") return json({ error: decision.error }, decision.status);
  if (decision.kind === "already_stopped") return json({ stopped: true });

  if (decision.kind === "cancel_in_stripe") {
    try {
      await stripe().subscriptions.cancel(decision.subscriptionId);
    } catch (e) {
      // Already cancelled in Stripe is fine; anything else: try again.
      if ((e as { code?: string }).code !== "resource_missing") {
        return json({ error: "Could not stop your monthly gift. Try again or contact the academy." }, 502);
      }
    }
    const { error } = await db.rpc("stripe_donation_subscription_ended", { p_subscription_id: decision.subscriptionId });
    if (error) return json({ error: error.message }, 500);
  } else {
    const { error } = await db.from("donations").update({ monthly_ended_at: new Date().toISOString() })
      .eq("id", gift!.id).is("monthly_ended_at", null);
    if (error) return json({ error: error.message }, 500);
  }
  return json({ stopped: true });
});
