// Stripe → database. Verifies the signature, then hands each event to a SQL
// function (stripe_* in the billing migration), where the rules live and are
// tested.
import Stripe from "npm:stripe@17.7.0";
import { admin, env, json, stripe } from "../_shared/clients.ts";

// Stripe moved some fields between API versions; read both shapes.
// deno-lint-ignore no-explicit-any
type Loose = any;

const toIso = (seconds?: number | null) => (seconds ? new Date(seconds * 1000).toISOString() : null);

function subscriptionPeriod(sub: Loose) {
  const item = sub.items?.data?.[0];
  return {
    start: toIso(item?.current_period_start ?? sub.current_period_start),
    end: toIso(item?.current_period_end ?? sub.current_period_end),
  };
}

function invoiceSubscriptionId(invoice: Loose): string | null {
  const id = invoice.subscription ?? invoice.parent?.subscription_details?.subscription;
  return typeof id === "string" ? id : id?.id ?? null;
}

Deno.serve(async (req) => {
  const signature = req.headers.get("stripe-signature");
  if (!signature) return json({ error: "No signature" }, 400);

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
    return json({ error: `Bad signature: ${(e as Error).message}` }, 400);
  }

  const db = admin();
  const call = async (fn: string, args: Record<string, unknown>) => {
    const { error } = await db.rpc(fn, args);
    if (error) throw new Error(`${fn}: ${error.message}`);
  };

  try {
    const obj = event.data.object as Loose;
    switch (event.type) {
      case "checkout.session.completed": {
        if (obj.mode !== "subscription" || !obj.subscription) break;
        const sub: Loose = await s.subscriptions.retrieve(obj.subscription as string);
        const period = subscriptionPeriod(sub);
        await call("stripe_subscription_changed", {
          p_family_id: obj.metadata?.family_id ?? sub.metadata?.family_id,
          p_stripe_subscription_id: sub.id,
          p_status: sub.status,
          p_period_start: period.start,
          p_period_end: period.end,
        });
        break;
      }
      case "customer.subscription.updated":
      case "customer.subscription.deleted": {
        if (!obj.metadata?.family_id) break;
        const period = subscriptionPeriod(obj);
        await call("stripe_subscription_changed", {
          p_family_id: obj.metadata.family_id,
          p_stripe_subscription_id: obj.id,
          p_status: event.type === "customer.subscription.deleted" ? "canceled" : obj.status,
          p_period_start: period.start,
          p_period_end: period.end,
        });
        break;
      }
      case "invoice.paid": {
        const subId = invoiceSubscriptionId(obj);
        if (!subId) break;
        const line = obj.lines?.data?.[0];
        await call("stripe_invoice_paid", {
          p_stripe_subscription_id: subId,
          p_invoice_id: obj.id,
          p_amount_cents: obj.amount_paid,
          p_currency: obj.currency,
          p_period_start: toIso(line?.period?.start),
          p_period_end: toIso(line?.period?.end),
        });
        break;
      }
      case "invoice.payment_failed": {
        const subId = invoiceSubscriptionId(obj);
        if (!subId) break;
        await call("stripe_invoice_failed", {
          p_stripe_subscription_id: subId,
          p_invoice_id: obj.id,
          p_amount_cents: obj.amount_due,
          p_currency: obj.currency,
        });
        break;
      }
    }
  } catch (e) {
    // 500 makes Stripe retry later.
    return json({ error: (e as Error).message }, 500);
  }
  return json({ received: true });
});
