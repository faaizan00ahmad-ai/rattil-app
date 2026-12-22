// Starts a Stripe Checkout for the calling parent's family.
// The amounts come from the database (checkout_plan), never from the app:
//   * B-013 (team first, then pay): only learners with a held or active team
//     are charged; with none, there is nothing to pay yet.
//   * B-017: the parent must have tapped "Agree and pay" on the payment
//     summary in the app (agree_to_pay) in the last day.
//   * B-014: the first payment is pro rata from the start date to the end of
//     that month (a one-off line); the monthly lines renew on the 1st, in the
//     family's time zone (billing_cycle_anchor, no Stripe proration, so the
//     parent pays exactly what the summary showed).
// Stripe's answer comes back through stripe-webhook; this function changes
// no status itself.
import { admin, callingUser, json, returnUrl, stripe } from "../_shared/clients.ts";

type PlanLine = { enrollment_id: string; student_name: string; description: string; total_cents: number; first_cents: number };
type Plan = {
  currency: string;
  lines: PlanLine[];
  monthly_cents: number;
  first_cents: number;
  first_from: string;
  first_to: string;
  anchor_at: string;
  hold_until: string | null;
  agreed_at: string | null;
};

const DAY = 24 * 60 * 60;

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  const db = admin();
  const { data: family, error } = await db
    .from("families")
    .select("id, stripe_customer_id, subscriptions(status)")
    .eq("parent_id", user.id)
    .maybeSingle();
  if (error) return json({ error: error.message }, 500);
  if (!family) return json({ error: "Add your learners first" }, 400);

  const status = (family.subscriptions as { status: string }[] | null)?.[0]?.status;
  if (status === "active" || status === "past_due") {
    return json({ error: "Already subscribed. Use Manage billing to change your card." }, 409);
  }

  const { data: planData, error: planError } = await db.rpc("checkout_plan", { p_family_id: family.id });
  if (planError) return json({ error: planError.message }, 500);
  const plan = planData as Plan | null;
  if (!plan || plan.lines.length === 0) {
    return json({ error: "We will tell you when your team is ready" }, 400);
  }
  const now = Math.floor(Date.now() / 1000);
  if (!plan.agreed_at || Date.parse(plan.agreed_at) / 1000 < now - DAY) {
    return json({ error: "Open the payment summary in the app and tap Agree and pay" }, 409);
  }

  const s = stripe();
  let customer = family.stripe_customer_id as string | null;
  if (!customer) {
    const created = await s.customers.create({ email: user.email, metadata: { family_id: family.id } });
    customer = created.id;
    await db.from("families").update({ stripe_customer_id: customer }).eq("id", family.id);
  }

  const currency = plan.currency.toLowerCase();
  const lineItems = plan.lines.map((l) => ({
    quantity: 1,
    price_data: {
      currency,
      unit_amount: l.total_cents,
      recurring: { interval: "month" as const },
      product_data: { name: l.description },
    },
  }));
  // The first, part month: a one-off line on the first invoice.
  if (plan.first_cents > 0) {
    lineItems.push({
      quantity: 1,
      price_data: {
        currency,
        unit_amount: plan.first_cents,
        product_data: { name: `Classes ${plan.first_from} to ${plan.first_to}` },
      } as typeof lineItems[number]["price_data"],
    });
  }

  // Renewals on the 1st. Stripe takes an anchor up to one month ahead; a
  // later 1st (a start after the 14 days that falls next month) uses a free
  // period to the 1st instead, so the monthly price is still first charged then.
  const anchor = Math.floor(Date.parse(plan.anchor_at) / 1000);
  const subscriptionData: Record<string, unknown> = { metadata: { family_id: family.id } };
  if (anchor - now <= 28 * DAY) {
    subscriptionData.billing_cycle_anchor = anchor;
    subscriptionData.proration_behavior = "none";
  } else {
    subscriptionData.trial_end = anchor;
  }

  // The checkout page closes when the held team is released (30 minutes to
  // 24 hours, Stripe's limits); the hold job waits one hour more.
  const holdEnd = plan.hold_until ? Math.floor(Date.parse(plan.hold_until) / 1000) : now + DAY;
  const expiresAt = Math.min(now + DAY - 60, Math.max(now + 31 * 60, holdEnd));

  const session = await s.checkout.sessions.create({
    mode: "subscription",
    customer,
    line_items: lineItems,
    metadata: { family_id: family.id },
    subscription_data: subscriptionData,
    expires_at: expiresAt,
    success_url: returnUrl("success"),
    cancel_url: returnUrl("cancelled"),
  });

  return json({ url: session.url });
});
