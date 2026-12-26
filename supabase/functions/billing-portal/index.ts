// Billing actions that need Stripe. POST body { action }:
//   portal (default)  Stripe's customer portal: change card, see invoices.
//   cancel            B-016: cancel at the end of the paid period
//                     (cancel_at_period_end). Classes continue until then.
//   keep              B-016: undo the cancellation ("Keep my subscription").
//   refund            B-021, Admin only, body { refund_id }: refunds a
//                     cooling-off cancellation and ends the subscription now.
//                     QA-R3-03: each part (one per payment) is refunded with
//                     an idempotency key from its id, and skipped if Stripe
//                     already has a refund for it; the two steps (refund
//                     sent, subscription ended) are stored, so Try again
//                     after a failed cancel never refunds twice.
// No status is written here: Stripe's events come back through
// stripe-webhook, which stores cancel_at, the end and the refund result.
import { admin, callingUser, json, officeCodeMissing, returnUrl, stripe } from "../_shared/clients.ts";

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
    // R5-7: once office sign-in codes are on, only a session with the code.
    if (await officeCodeMissing(req, db)) return json({ error: "Enter your sign-in code first" }, 403);
    // refund_to_issue checks the caller is an Admin, marks it pending and
    // returns the parts and the steps still to do (the amount was fixed when
    // the family asked).
    const { data, error } = await db.rpc("refund_to_issue", { p_refund_id: body.refund_id, p_admin_id: user.id });
    if (error) return json({ error: error.message }, error.code === "42501" ? 403 : 400);
    const r = data as {
      refund_id: string;
      amount_cents: number;
      refund_sent: boolean;
      subscription_ended: boolean;
      parts: { part_id: string; stripe_invoice_id: string | null; amount_cents: number; sent: boolean }[];
      stripe_subscription_id: string | null;
    };

    if (!r.refund_sent) {
      let asked = false;
      try {
        for (const part of r.parts) {
          if (part.sent) continue;
          if (!part.stripe_invoice_id) throw new Error("This payment has no Stripe invoice");
          const invoice: Loose = await s.invoices.retrieve(part.stripe_invoice_id);
          const paymentIntent = typeof invoice.payment_intent === "string" ? invoice.payment_intent : invoice.payment_intent?.id;
          const charge = typeof invoice.charge === "string" ? invoice.charge : invoice.charge?.id;
          if (!paymentIntent && !charge) throw new Error("Stripe has no payment for this invoice");
          const target = paymentIntent ? { payment_intent: paymentIntent } : { charge };
          // Already refunded for this part (an earlier try whose answer was lost)?
          const existing = await s.refunds.list({ ...target, limit: 100 });
          if (existing.data.some((x: Loose) => x.metadata?.part_id === part.part_id && x.status !== "failed" && x.status !== "canceled")) {
            continue;
          }
          asked = true;
          await s.refunds.create({
            ...target,
            amount: part.amount_cents,
            reason: "requested_by_customer",
            metadata: { refund_id: r.refund_id, part_id: part.part_id, kind: "cooling_off" },
          }, { idempotencyKey: `refund-part-${part.part_id}` });
        }
        await db.rpc("refund_marked_sent", { p_refund_id: r.refund_id });
      } catch (e) {
        // Only when Stripe was never asked does the refund go back to "to
        // issue"; otherwise it stays pending for Try again (same keys).
        if (!asked) await db.rpc("refund_not_sent", { p_refund_id: r.refund_id });
        return json({ error: `Stripe: ${(e as Error).message}` }, 502);
      }
    }

    if (!r.subscription_ended) {
      try {
        if (r.stripe_subscription_id) {
          try {
            await s.subscriptions.cancel(r.stripe_subscription_id);
          } catch (e) {
            const current: Loose = await s.subscriptions.retrieve(r.stripe_subscription_id);
            if (current.status !== "canceled") throw e;
          }
        }
        await db.rpc("refund_subscription_ended", { p_refund_id: r.refund_id });
      } catch (e) {
        return json({
          error: `The refund was sent, but ending the subscription failed (${(e as Error).message}). ` +
            "Tap Try again to end it; the refund will not be sent again.",
        }, 502);
      }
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
