import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { hmacSha256Hex } from "../payment_gateway.ts";
import { mapSafepayStatus, readSafepayEvent, SafepayGateway, SIGNATURE_HEADER } from "./safepay.ts";

const SECRET = "whsec_fake_for_tests";
const gift = {
  id: "gift-1",
  amountCents: 250000,
  currency: "PKR",
  recurring: false,
  fund: "general",
  causeName: "Give water",
  email: "donor@example.com",
};

function fakeFetch(answer: (url: string, init?: RequestInit) => Response) {
  const calls: { url: string; init?: RequestInit }[] = [];
  const f = ((input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    calls.push({ url, init });
    return Promise.resolve(answer(url, init));
  }) as typeof fetch;
  return { f, calls };
}

const gateway = (f?: typeof fetch, mode: "test" | "live" = "test") =>
  new SafepayGateway({ mode, merchantId: "pub_fake", secret: "sec_fake", webhookSecret: SECRET, fetch: f });

Deno.test("a webhook signed with the shared secret is accepted", async () => {
  const body = JSON.stringify({ data: { tracker: { token: "track_1", state: "PAID" } } });
  const sig = await hmacSha256Hex(SECRET, body);
  assert(await gateway().verifyWebhook(body, new Headers({ [SIGNATURE_HEADER]: sig })));
  assert(await gateway().verifyWebhook(body, new Headers({ "X-SFPY-SIGNATURE": sig.toUpperCase() })));
});

Deno.test("a wrong, missing or replayed-with-changes signature is refused", async () => {
  const body = JSON.stringify({ data: { tracker: { token: "track_1", state: "PAID" } } });
  const sig = await hmacSha256Hex(SECRET, body);
  assert(!(await gateway().verifyWebhook(body, new Headers())));
  assert(!(await gateway().verifyWebhook(body, new Headers({ [SIGNATURE_HEADER]: "00" + sig.slice(2) }))));
  assert(!(await gateway().verifyWebhook(body.replace("track_1", "track_2"), new Headers({ [SIGNATURE_HEADER]: sig }))));
  const other = await hmacSha256Hex("another-secret", body);
  assert(!(await gateway().verifyWebhook(body, new Headers({ [SIGNATURE_HEADER]: other }))));
  const noSecret = new SafepayGateway({ mode: "test", merchantId: "p", secret: "s", webhookSecret: "" });
  assert(!(await noSecret.verifyWebhook(body, new Headers({ [SIGNATURE_HEADER]: sig }))));
});

Deno.test("statuses map to ours; unknown ones stay pending", () => {
  assertEquals(mapSafepayStatus("PAID"), "paid");
  assertEquals(mapSafepayStatus("TRACKER_ENDED"), "paid");
  assertEquals(mapSafepayStatus("payment.succeeded"), "paid");
  assertEquals(mapSafepayStatus("payment.failed"), "failed");
  assertEquals(mapSafepayStatus("REFUNDED"), "refunded");
  assertEquals(mapSafepayStatus("TRACKER_STARTED"), "pending");
  assertEquals(mapSafepayStatus(undefined), "pending");
});

Deno.test("reads tracker, state and amount from either payload shape", () => {
  assertEquals(readSafepayEvent({ data: { tracker: { token: "t1", state: "PAID", amount: 2500, currency: "pkr" } } }), {
    providerRef: "t1",
    status: "paid",
    paymentRef: null,
    amountCents: 250000,
    currency: "PKR",
  });
  assertEquals(readSafepayEvent({ type: "payment.failed", data: { tracker: "t2" } })?.status, "failed");
  assertEquals(readSafepayEvent({ data: {} }), null);
  assertEquals(readSafepayEvent(null), null);
});

Deno.test("checkout: a tracker, then the hosted page for it (sandbox in test mode)", async () => {
  const { f, calls } = fakeFetch(() => Response.json({ data: { token: "track_abc" } }));
  const result = await gateway(f).createCheckout(gift, { success: "https://x/ok", cancel: "https://x/no" });
  assertEquals(result.providerRef, "track_abc");
  assert(result.url.startsWith("https://sandbox.api.getsafepay.com/components?"));
  const url = new URL(result.url);
  assertEquals(url.searchParams.get("beacon"), "track_abc");
  assertEquals(url.searchParams.get("order_id"), "gift-1");
  assertEquals(url.searchParams.get("redirect_url"), "https://x/ok");
  assertEquals(calls[0].url, "https://sandbox.api.getsafepay.com/order/v1/init");
  const sent = JSON.parse(String(calls[0].init?.body));
  assertEquals(sent, { client: "pub_fake", amount: 2500, currency: "PKR", environment: "sandbox" });
  assert(!String(calls[0].init?.body).includes("sec_fake"), "the secret key never goes to the browser page");
});

Deno.test("checkout: live mode uses production; monthly and non-PKR gifts are refused", async () => {
  const { f, calls } = fakeFetch(() => Response.json({ data: { token: "t" } }));
  await gateway(f, "live").createCheckout(gift, { success: "s", cancel: "c" });
  assertEquals(calls[0].url, "https://api.getsafepay.com/order/v1/init");
  await assertRejects(() => gateway(f).createCheckout({ ...gift, recurring: true }, { success: "s", cancel: "c" }));
  await assertRejects(() => gateway(f).createCheckout({ ...gift, currency: "GBP" }, { success: "s", cancel: "c" }));
  const bad = fakeFetch(() => new Response("no", { status: 401 }));
  await assertRejects(() => gateway(bad.f).createCheckout(gift, { success: "s", cancel: "c" }));
});

Deno.test("confirm asks Safepay with the secret key and reads its answer", async () => {
  const { f, calls } = fakeFetch((url) =>
    url.endsWith("/track_404")
      ? new Response("", { status: 404 })
      : Response.json({ data: { tracker: { token: "track_abc", state: "TRACKER_ENDED", amount: "2500.00", currency: "PKR" } } })
  );
  const e = await gateway(f).confirm("track_abc");
  assertEquals(e?.status, "paid");
  assertEquals(e?.amountCents, 250000);
  assertEquals((calls[0].init?.headers as Record<string, string>)["X-SFPY-MERCHANT-SECRET"], "sec_fake");
  assertEquals(await gateway(f).confirm("track_404"), null);
});
