// Stripe sends the parent here after Checkout or the portal. It forwards
// them back into the app (rattil://app/parent), which refreshes billing.
Deno.serve((req) => {
  const status = new URL(req.url).searchParams.get("status") ?? "done";
  return new Response(null, {
    status: 302,
    headers: { Location: `rattil://app/parent?billing=${encodeURIComponent(status)}` },
  });
});
