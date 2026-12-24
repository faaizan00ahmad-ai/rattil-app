// Starts the checkout for a gift (B-070; donations v2).
// Body: { cause_id, amount_cents, currency, recurring, anonymous?, message?,
//         gift_aid?, email?, in_name_of?, country?, gift_aid_name?,
//         gift_aid_address?, gift_aid_postcode? }
// The gift row is made by start_donation() *as the caller* (a signed-in
// person, or a guest's anonymous login), so the database rules apply
// (donations on, fund open, currency and gateway allowed, not a learner,
// amount limits, a guest's receipt email). The row's gateway (PKR -> the
// Pakistani gateway, else Stripe) decides where the donor pays, and the
// amount charged is read back from that row. The gift stays 'pending'
// until a webhook hears from the gateway; nothing here marks it paid.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { admin, callingUser, env, json, returnUrl } from "../_shared/clients.ts";
import { gatewayFor } from "../_shared/gateways/index.ts";
import type { GatewayId } from "../_shared/payment_gateway.ts";

type Body = {
  cause_id?: string;
  amount_cents?: number;
  currency?: string;
  recurring?: boolean;
  anonymous?: boolean;
  message?: string | null;
  gift_aid?: boolean;
  email?: string | null;
  in_name_of?: string | null;
  country?: string | null;
  gift_aid_name?: string | null;
  gift_aid_address?: string | null;
  gift_aid_postcode?: string | null;
};

const text = (v: unknown) => (typeof v === "string" ? v : null);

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
    p_message: text(body.message),
    p_gift_aid: body.gift_aid === true,
    p_email: text(body.email),
    p_in_name_of: text(body.in_name_of),
    p_country: text(body.country),
    p_gift_aid_name: text(body.gift_aid_name),
    p_gift_aid_address: text(body.gift_aid_address),
    p_gift_aid_postcode: text(body.gift_aid_postcode),
  });
  if (startError) {
    const status = startError.code === "42501" ? 403 : 400;
    return json({ error: startError.message }, status);
  }

  const db = admin();
  const { data: gift, error } = await db
    .from("donations")
    .select("id, amount_cents, currency, recurring, fund, gateway, receipt_email, donation_causes(name)")
    .eq("id", donationId)
    .single();
  if (error) return json({ error: error.message }, 500);

  const gatewayId = gift.gateway as GatewayId;
  let checkout;
  try {
    const gateway = await gatewayFor(db, gatewayId);
    checkout = await gateway.createCheckout({
      id: gift.id as string,
      amountCents: gift.amount_cents as number,
      currency: gift.currency as string,
      recurring: gift.recurring as boolean,
      fund: gift.fund as string,
      causeName: (gift.donation_causes as unknown as { name: string } | null)?.name ?? "Donation",
      email: user.email || (gift.receipt_email as string | null),
    }, { success: returnUrl("success"), cancel: returnUrl("cancelled") });
  } catch (e) {
    return json({ error: `Could not start the payment. Try again. (${(e as Error).message})` }, 502);
  }

  // Stripe keeps its own column (stripe-webhook finds gifts by it).
  const { error: saveError } = gatewayId === "stripe"
    ? await db.rpc("stripe_donation_session", { p_donation_id: gift.id, p_session_id: checkout.providerRef })
    : await db.rpc("gateway_donation_session", { p_donation_id: gift.id, p_gateway: gatewayId, p_ref: checkout.providerRef });
  if (saveError) return json({ error: saveError.message }, 500);

  return json({ url: checkout.url, donation_id: gift.id, gateway: gatewayId });
});
