import { assertEquals } from "jsr:@std/assert@1";
import type { GatewayEvent } from "../_shared/payment_gateway.ts";
import { hmacSha256Hex } from "../_shared/payment_gateway.ts";
import { SafepayGateway, SIGNATURE_HEADER } from "../_shared/gateways/safepay.ts";
import { handlePkWebhook } from "./handler.ts";

const SECRET = "whsec_fake";
const safepay = new SafepayGateway({ mode: "test", merchantId: "p", secret: "s", webhookSecret: SECRET });

async function run(body: string, confirmed: GatewayEvent | null, signWith = SECRET) {
  const recorded: GatewayEvent[] = [];
  const headers = new Headers({ [SIGNATURE_HEADER]: await hmacSha256Hex(signWith, body) });
  const answer = await handlePkWebhook(body, headers, {
    verify: (b, h) => safepay.verifyWebhook(b, h),
    confirm: () => Promise.resolve(confirmed),
    record: (e) => {
      recorded.push(e);
      return Promise.resolve(e.status);
    },
  });
  return { answer, recorded };
}

const paidBody = JSON.stringify({ type: "payment.succeeded", data: { tracker: { token: "track_1", state: "PAID", amount: 2500 } } });
const paid: GatewayEvent = { providerRef: "track_1", status: "paid", paymentRef: "ref", amountCents: 250000, currency: "PKR" };

Deno.test("a signed, confirmed payment is recorded with Safepay's own amount", async () => {
  const { answer, recorded } = await run(paidBody, paid);
  assertEquals(answer.status, 200);
  assertEquals(recorded, [paid]);
});

Deno.test("a bad signature records nothing", async () => {
  const { answer, recorded } = await run(paidBody, paid, "not-the-secret");
  assertEquals(answer.status, 401);
  assertEquals(recorded.length, 0);
});

Deno.test("the body says paid but Safepay says not yet: nothing is recorded", async () => {
  const { answer, recorded } = await run(paidBody, { ...paid, status: "pending" });
  assertEquals(answer.body, { result: "pending" });
  assertEquals(recorded.length, 0);
});

Deno.test("the body's amount is not trusted", async () => {
  const forged = JSON.stringify({ data: { tracker: { token: "track_1", state: "PAID", amount: 1 } } });
  const { recorded } = await run(forged, paid);
  assertEquals(recorded[0].amountCents, 250000);
});

Deno.test("an unknown tracker or a body without one is ignored", async () => {
  assertEquals((await run(paidBody, null)).recorded.length, 0);
  const { answer, recorded } = await run(JSON.stringify({ hello: "world" }), paid);
  assertEquals(answer.body, { ignored: "no tracker" });
  assertEquals(recorded.length, 0);
});

Deno.test("a refund is passed on", async () => {
  const body = JSON.stringify({ type: "payment.refunded", data: { tracker: "track_1" } });
  const { recorded } = await run(body, { ...paid, status: "refunded" });
  assertEquals(recorded[0].status, "refunded");
});
