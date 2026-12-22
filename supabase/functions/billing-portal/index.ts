// Billing actions that need Stripe. POST body { action }:
//   portal (default)  Stripe's customer portal: change card, see invoices.
//   cancel            B-016: cancel at the end of the paid period
//                     (cancel_at_period_end). Classes continue until then.
//   keep              B-016: undo the cancellation ("Keep my subscription").
//   refund            B-021, Admin only, body { refund_id }: refunds a
//                     cooling-off cancellation and ends the subscription now.
// No status is written here: Stripe's events come back through
// stripe-webhook, which stores cancel_at, the end and the refund result.
import { admin, callingUser, json, returnUrl, stripe } from "../_shared/clients.ts";

// deno-lint-ignore no-explicit-any
type Loose = any;

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  let body: { action?: string; refund_id?: string } = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }
  const action = body.action ?? "portal";
  const db = admin();
  const s = stripe();

  if (action === "refund") {
    if (!body.refund_id) return json({ error: "Which refund?" }, 400);
    // refund_to_issue checks the caller is an Admin, recomputes the amount and
    // marks it pending.
    const { data, error } = await db.rpc("refund_to_issue", { p_refund_id: body.refund_id, p_admin_id: user.id });
    if (error) return json({ error: error.message }, error.code === "42501" ? 403 : 400);
    const r = data as { refund_id: string; amount_cents: number; stripe_invoice_id: string | null; stripe_subscription_id: string | null };
    try {
      if (!r.stripe_invoice_id) throw new Error("This payment has no Stripe invoice");
      const invoice: Loose = await s.invoices.retrieve(r.stripe_invoice_id);
      const paymentIntent = typeof invoice.payment_intent === "string" ? invoice.payment_intent : invoice.payment_intent?.id;
      const charge = typeof invoice.charge === "string" ? invoice.charge : invoice.charge?.id;
      if (!paymentIntent && !charge) throw new Error("Stripe has no payment for this invoice");
      if (r.amount_cents > 0) {
        await s.refunds.create({
          ...(paymentIntent ? { payment_intent: paymentIntent } : { charge }),
          amount: r.amount_cents,
          reason: "requested_by_customer",
          metadata: { refund_id: r.refund_id, kind: "cooling_off" },
        });
      }
      if (r.stripe_subscription_id) await s.subscriptions.cancel(r.stripe_subscription_id);
    } catch (e) {
      await db.rpc("refund_not_sent", { p_refund_id: r.refund_id });
      return json({ error: `Stripe: ${(e as Error).message}` }, 502);
    }
    return json({ ok: true, amount_cents: r.amount_cents });
  }

  const { data: family } = await db
    .from("families")
    .select("id, stripe_customer_id, subscriptions(stripe_subscription_id, status)")
    .eq("parent_id", user.id)
    .maybeSingle();
  if (!family?.stripe_customer_id) return json({ error: "No payments yet" }, 400);

  if (action === "cancel" || action === "keep") {
    const sub = (family.subscriptions as { stripe_subscription_id: string | null; status: string }[] | null)?.[0];
    if (!sub?.stripe_subscription_id || !["active", "past_due"].includes(sub.status)) {
      return json({ error: "There is no subscription to change" }, 400);
    }
    const updated = await s.subscriptions.update(sub.stripe_subscription_id, { cancel_at_period_end: action === "cancel" });
    return json({ ok: true, cancel_at: updated.cancel_at ? new Date(updated.cancel_at * 1000).toISOString() : null });
  }

  if (action !== "portal") return json({ error: "Unknown action" }, 400);
  const session = await s.billingPortal.sessions.create({
    customer: family.stripe_customer_id,
    return_url: returnUrl("portal"),
  });
  return json({ url: session.url });
});
