// Starts a Stripe Checkout for a gift (B-070).
// Body: { cause_id, amount_cents, currency, recurring, anonymous?, message?, gift_aid? }
// The gift row is made by start_donation() *as the caller*, so the database
// rules apply (donations on, cause open, not a learner, amount limits). The
// amount charged is read back from that row. The gift stays 'pending' until
// stripe-webhook hears from Stripe; nothing here marks it paid.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { admin, callingUser, env, json, returnUrl, stripe } from "../_shared/clients.ts";

type Body = {
  cause_id?: string;
  amount_cents?: number;
  currency?: string;
  recurring?: boolean;
  anonymous?: boolean;
  message?: string | null;
  gift_aid?: boolean;
};

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  let body: Body;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Send the gift as JSON" }, 400);
  }

  // The caller's own client: start_donation checks who they are.
  const asUser = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: req.headers.get("Authorization")! } },
    auth: { persistSession: false },
  });
  const { data: donationId, error: startError } = await asUser.rpc("start_donation", {
    p_cause_id: body.cause_id,
    p_amount_cents: Math.round(Number(body.amount_cents)),
    p_currency: body.currency,
    p_recurring: body.recurring === true,
    p_anonymous: body.anonymous === true,
    p_message: body.message ?? null,
    p_gift_aid: body.gift_aid === true,
  });
  if (startError) {
    const status = startError.code === "42501" ? 403 : 400;
    return json({ error: startError.message }, status);
  }

  const db = admin();
  const { data: gift, error } = await db
    .from("donations")
    .select("id, amount_cents, currency, recurring, fund, donation_causes(name)")
    .eq("id", donationId)
    .single();
  if (error) return json({ error: error.message }, 500);

  const cause = (gift.donation_causes as unknown as { name: string } | null)?.name ?? "Donation";
  const name = `${gift.fund === "zakat" ? "Zakat" : "Donation"}: ${cause}`;
  const metadata = { kind: "donation", donation_id: gift.id as string };

  const session = await stripe().checkout.sessions.create({
    mode: gift.recurring ? "subscription" : "payment",
    customer_email: user.email,
    line_items: [{
      quantity: 1,
      price_data: {
        currency: (gift.currency as string).toLowerCase(),
        unit_amount: gift.amount_cents as number,
        ...(gift.recurring ? { recurring: { interval: "month" as const } } : {}),
        product_data: { name },
      },
    }],
    metadata,
    ...(gift.recurring
      ? { subscription_data: { metadata } }
      : { payment_intent_data: { metadata }, submit_type: "donate" as const }),
    success_url: returnUrl("success"),
    cancel_url: returnUrl("cancelled"),
  });

  const { error: saveError } = await db.rpc("stripe_donation_session", {
    p_donation_id: gift.id,
    p_session_id: session.id,
  });
  if (saveError) return json({ error: saveError.message }, 500);

  return json({ url: session.url, donation_id: gift.id });
});
