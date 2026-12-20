// Starts a Stripe Checkout for the calling parent's family.
// The price comes from the database (quote_family), never from the app.
import { admin, callingUser, json, returnUrl, stripe } from "../_shared/clients.ts";

type QuoteLine = { description: string; total_cents: number; currency: string };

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

  const { data: quote, error: quoteError } = await db.rpc("quote_family", { p_family_id: family.id });
  if (quoteError) return json({ error: quoteError.message }, 500);
  const lines = (quote ?? []) as QuoteLine[];
  if (lines.length === 0) return json({ error: "No learners to pay for" }, 400);

  const s = stripe();
  let customer = family.stripe_customer_id as string | null;
  if (!customer) {
    const created = await s.customers.create({ email: user.email, metadata: { family_id: family.id } });
    customer = created.id;
    await db.from("families").update({ stripe_customer_id: customer }).eq("id", family.id);
  }

  const session = await s.checkout.sessions.create({
    mode: "subscription",
    customer,
    line_items: lines.map((l) => ({
      quantity: 1,
      price_data: {
        currency: l.currency.toLowerCase(),
        unit_amount: l.total_cents,
        recurring: { interval: "month" },
        product_data: { name: l.description },
      },
    })),
    metadata: { family_id: family.id },
    subscription_data: { metadata: { family_id: family.id } },
    success_url: returnUrl("success"),
    cancel_url: returnUrl("cancelled"),
  });

  return json({ url: session.url });
});
