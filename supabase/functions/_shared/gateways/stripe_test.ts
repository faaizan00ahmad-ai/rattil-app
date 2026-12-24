import Stripe from "npm:stripe@17.7.0";
import { assert } from "jsr:@std/assert@1";
import { hmacSha256Hex } from "../payment_gateway.ts";
import { StripeGateway } from "./stripe.ts";

const secret = "whsec_test_fake";
const client = new Stripe("sk_test_fake", { httpClient: Stripe.createFetchHttpClient() });
const gateway = new StripeGateway(() => client, () => secret);
const payload = JSON.stringify({ id: "evt_1", type: "checkout.session.completed", data: { object: {} } });

// Stripe's documented scheme: t=<seconds>,v1=<HMAC-SHA256 of "t.body">.
async function signed(body: string, key: string) {
  const t = Math.floor(Date.now() / 1000);
  return `t=${t},v1=${await hmacSha256Hex(key, `${t}.${body}`)}`;
}

Deno.test("Stripe: a webhook signed with the endpoint secret is accepted", async () => {
  const header = await signed(payload, secret);
  assert(await gateway.verifyWebhook(payload, new Headers({ "stripe-signature": header })));
});

Deno.test("Stripe: a wrong secret, a changed body or no header is refused", async () => {
  const wrong = await signed(payload, "whsec_other");
  assert(!(await gateway.verifyWebhook(payload, new Headers({ "stripe-signature": wrong }))));
  const header = await signed(payload, secret);
  assert(!(await gateway.verifyWebhook(payload.replace("evt_1", "evt_2"), new Headers({ "stripe-signature": header }))));
  assert(!(await gateway.verifyWebhook(payload, new Headers())));
});
