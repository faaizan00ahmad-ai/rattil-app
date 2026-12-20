// Opens Stripe's customer portal: change card, see invoices, cancel.
import { admin, callingUser, json, returnUrl, stripe } from "../_shared/clients.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  const { data: family } = await admin()
    .from("families")
    .select("stripe_customer_id")
    .eq("parent_id", user.id)
    .maybeSingle();
  if (!family?.stripe_customer_id) return json({ error: "No payments yet" }, 400);

  const session = await stripe().billingPortal.sessions.create({
    customer: family.stripe_customer_id,
    return_url: returnUrl("portal"),
  });
  return json({ url: session.url });
});
