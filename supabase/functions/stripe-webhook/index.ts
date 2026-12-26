// Stripe → database. Verifies the signature, then hands each event to a SQL
// function (stripe_* in the billing migrations), where the rules live and are
// tested.
//
// Order and repeats (QA-R3-06): Stripe may send events late, twice or out of
// order. Every subscription and invoice call passes the event's own time
// (event.created); the database ignores one older than the state it has and
// never reopens a cancelled subscription. subscription.updated re-reads the
// subscription from Stripe, so its current state is stored. Subscription
// events are compared only with earlier subscription events, not with
// invoice events (QA-R4-UK-01), so a late cancel or Keep is never lost
// behind an invoice retry.
//
// A second subscription for a family that already pays (QA-R3-04): the
// database records it and answers "duplicate"; it is then cancelled and its
// paid invoices refunded here (idempotency keys per invoice), and the Admins
// are told.
import Stripe from "npm:stripe@17.7.0";
import { admin, env, json, stripe } from "../_shared/clients.ts";
import { logFailure, logInfo } from "../_shared/log.ts";

const FN = "stripe-webhook";

// Stripe moved some fields between API versions; read both shapes.
// deno-lint-ignore no-explicit-any
type Loose = any;

const toIso = (seconds?: number | null) => (seconds ? new Date(seconds * 1000).toISOString() : null);

const idOf = (x: Loose): string | null => (typeof x === "string" ? x : x?.id ?? null);

// QA-R3-04: end a second subscription and give its money back.
async function endDuplicate(s: Stripe, subscriptionId: string) {
  try {
    await s.subscriptions.cancel(subscriptionId);
  } catch (e) {
    // Rethrown failures are logged once, by the handler's catch (R5-3).
    const current: Loose = await s.subscriptions.retrieve(subscriptionId);
    if (current.status !== "canceled") throw e;
  }
  const invoices = await s.invoices.list({ subscription: subscriptionId, status: "paid", limit: 100 });
  for (const invoice of invoices.data as Loose[]) {
    if (!invoice.amount_paid) continue;
    const paymentIntent = idOf(invoice.payment_intent);
    const charge = idOf(invoice.charge);
    if (!paymentIntent && !charge) continue;
    try {
      await s.refunds.create({
        ...(paymentIntent ? { payment_intent: paymentIntent } : { charge: charge! }),
        reason: "duplicate",
        metadata: { kind: "duplicate_subscription", subscription_id: subscriptionId },
      }, { idempotencyKey: `duplicate-${invoice.id}` });
    } catch (e) {
      // Already refunded in full (an earlier try): nothing more to do.
      // Other failures are rethrown and logged once by the handler's catch.
      if ((e as Loose)?.code !== "charge_already_refunded") throw e;
    }
  }
}

function subscriptionPeriod(sub: Loose) {
  const item = sub.items?.data?.[0];
  return {
    start: toIso(item?.current_period_start ?? sub.current_period_start),
    end: toIso(item?.current_period_end ?? sub.current_period_end),
  };
}

// B-016: cancelling at the end of the period. Stripe sets cancel_at (and
// cancel_at_period_end); "Keep my subscription" clears both.
function cancelAt(sub: Loose): string | null {
  if (sub.cancel_at) return toIso(sub.cancel_at);
  if (sub.cancel_at_period_end) return subscriptionPeriod(sub).end;
  return null;
}

// Gifts (create-donation) carry metadata kind=donation; on invoices it comes
// from the subscription.
const isDonation = (meta: Loose) => meta?.kind === "donation";
const invoiceMeta = (invoice: Loose) =>
  invoice.parent?.subscription_details?.metadata ?? invoice.subscription_details?.metadata;

function invoiceSubscriptionId(invoice: Loose): string | null {
  const id = invoice.subscription ?? invoice.parent?.subscription_details?.subscription;
  return typeof id === "string" ? id : id?.id ?? null;
}

Deno.serve(async (req) => {
  const signature = req.headers.get("stripe-signature");
  if (!signature) {
    logFailure(FN, null, 400, "No signature");
    return json({ error: "No signature" }, 400);
  }

  const s = stripe();
  let event: Stripe.Event;
  try {
    event = await s.webhooks.constructEventAsync(
      await req.text(),
      signature,
      env("STRIPE_WEBHOOK_SECRET"),
      undefined,
      Stripe.createSubtleCryptoProvider(),
    );
  } catch (e) {
    logFailure(FN, null, 400, e);
    return json({ error: `Bad signature: ${(e as Error).message}` }, 400);
  }

  const db = admin();
  const call = async (fn: string, args: Record<string, unknown>): Promise<unknown> => {
    const { data, error } = await db.rpc(fn, args);
    if (error) throw new Error(`${fn}: ${error.message}`);
    return data;
  };
  const eventAt = toIso(event.created);
  const settleDuplicate = async (result: unknown, subscriptionId: string) => {
    if (result !== "duplicate") return;
    await endDuplicate(s, subscriptionId);
    await call("duplicate_subscription_resolved", { p_stripe_subscription_id: subscriptionId });
  };

  try {
    const obj = event.data.object as Loose;
    switch (event.type as string) {
      case "checkout.session.completed": {
        if (isDonation(obj.metadata)) {
          if (obj.payment_status !== "paid" && obj.payment_status !== "no_payment_required") break;
          const pi = obj.payment_intent;
          const sub = obj.subscription;
          await call("stripe_donation_completed", {
            p_donation_id: obj.metadata.donation_id,
            p_session_id: obj.id,
            p_subscription_id: typeof sub === "string" ? sub : sub?.id ?? null,
            p_payment_intent: typeof pi === "string" ? pi : pi?.id ?? null,
            p_amount_cents: obj.amount_total,
            p_currency: obj.currency,
          });
          break;
        }
        if (obj.mode !== "subscription" || !obj.subscription) break;
        const sub: Loose = await s.subscriptions.retrieve(idOf(obj.subscription)!);
        const period = subscriptionPeriod(sub);
        const result = await call("stripe_subscription_changed", {
          p_family_id: obj.metadata?.family_id ?? sub.metadata?.family_id,
          p_stripe_subscription_id: sub.id,
          p_status: sub.status,
          p_period_start: period.start,
          p_period_end: period.end,
          p_cancel_at: cancelAt(sub),
          p_event_at: eventAt,
        });
        await settleDuplicate(result, sub.id);
        await call("checkout_finished", { p_session_id: obj.id, p_status: "completed", p_stripe_subscription_id: sub.id });
        break;
      }
      case "checkout.session.async_payment_succeeded": {
        if (!isDonation(obj.metadata)) break;
        const pi = obj.payment_intent;
        await call("stripe_donation_completed", {
          p_donation_id: obj.metadata.donation_id,
          p_session_id: obj.id,
          p_subscription_id: null,
          p_payment_intent: typeof pi === "string" ? pi : pi?.id ?? null,
          p_amount_cents: obj.amount_total,
          p_currency: obj.currency,
        });
        break;
      }
      case "checkout.session.expired":
      case "checkout.session.async_payment_failed": {
        if (!isDonation(obj.metadata)) {
          if (event.type === "checkout.session.expired" && obj.mode === "subscription") {
            await call("checkout_finished", { p_session_id: obj.id, p_status: "expired" });
          }
          break;
        }
        await call("stripe_donation_failed", { p_donation_id: obj.metadata.donation_id });
        break;
      }
      case "charge.refunded": {
        if (!isDonation(obj.metadata) || !obj.refunded) break;
        const pi = obj.payment_intent;
        await call("stripe_donation_refunded", { p_payment_intent: typeof pi === "string" ? pi : pi?.id });
        break;
      }
      case "customer.subscription.updated":
      case "customer.subscription.deleted": {
        if (isDonation(obj.metadata)) {
          if (event.type === "customer.subscription.deleted") {
            await call("stripe_donation_subscription_ended", { p_subscription_id: obj.id });
          }
          break;
        }
        if (!obj.metadata?.family_id) break;
        const deleted = event.type === "customer.subscription.deleted";
        // The state now, not the state when this (maybe late) event was made.
        const sub: Loose = deleted ? obj : await s.subscriptions.retrieve(obj.id);
        const period = subscriptionPeriod(sub);
        const result = await call("stripe_subscription_changed", {
          p_family_id: obj.metadata.family_id,
          p_stripe_subscription_id: sub.id,
          p_status: deleted ? "canceled" : sub.status,
          p_period_start: period.start,
          p_period_end: period.end,
          p_cancel_at: cancelAt(sub),
          p_event_at: eventAt,
        });
        if (!deleted && sub.status !== "canceled") await settleDuplicate(result, sub.id);
        break;
      }
      // B-021: a cooling-off refund the Admin issued (billing-portal, action
      // refund) carries metadata refund_id; its result is stored here.
      case "refund.created":
      case "refund.updated": {
        if (!obj.metadata?.refund_id) break;
        await call("stripe_refund_changed", {
          p_refund_id: obj.metadata.refund_id,
          p_stripe_refund_id: obj.id,
          p_status: obj.status,
          p_amount_cents: obj.amount,
          p_part_id: obj.metadata.part_id ?? null,
        });
        break;
      }
      case "invoice.paid": {
        const subId = invoiceSubscriptionId(obj);
        if (!subId) break;
        if (isDonation(invoiceMeta(obj))) {
          const { data: known, error } = await db.rpc("stripe_donation_renewed", {
            p_subscription_id: subId,
            p_invoice_id: obj.id,
            p_amount_cents: obj.amount_paid,
            p_currency: obj.currency,
            p_first: obj.billing_reason === "subscription_create",
          });
          if (error) throw new Error(`stripe_donation_renewed: ${error.message}`);
          // Not recorded yet (checkout event still on its way): retry later.
          if (known === false) throw new Error(`unknown donation subscription ${subId}`);
          break;
        }
        const line = obj.lines?.data?.[0];
        const result = await call("stripe_invoice_paid", {
          p_stripe_subscription_id: subId,
          p_invoice_id: obj.id,
          p_amount_cents: obj.amount_paid,
          p_currency: obj.currency,
          p_period_start: toIso(line?.period?.start),
          p_period_end: toIso(line?.period?.end),
          p_event_at: eventAt,
        });
        await settleDuplicate(result, subId);
        break;
      }
      case "invoice.payment_failed": {
        const subId = invoiceSubscriptionId(obj);
        if (!subId || isDonation(invoiceMeta(obj))) break;
        await call("stripe_invoice_failed", {
          p_stripe_subscription_id: subId,
          p_invoice_id: obj.id,
          p_amount_cents: obj.amount_due,
          p_currency: obj.currency,
          p_event_at: eventAt,
        });
        break;
      }
    }
  } catch (e) {
    // 500 makes Stripe retry later.
    logFailure(FN, event.id, 500, e);
    return json({ error: (e as Error).message }, 500);
  }
  logInfo(FN, event.id, 200);
  return json({ received: true });
});
