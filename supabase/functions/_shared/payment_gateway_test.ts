import { assert, assertEquals } from "jsr:@std/assert@1";
import { gatewayForCurrency, hmacSha256Hex, routeForCountry, safeEqual, toMinor } from "./payment_gateway.ts";

Deno.test("PKR goes to the Pakistani gateway, everything else to Stripe", () => {
  assertEquals(gatewayForCurrency("PKR"), "pk");
  assertEquals(gatewayForCurrency("pkr"), "pk");
  for (const c of ["GBP", "EUR", "USD", "CAD"]) assertEquals(gatewayForCurrency(c), "stripe");
});

Deno.test("routing: Pakistan -> pk, others Stripe, the Admin's choice wins, an off gateway falls back", () => {
  const on = { stripe: true, pk: true };
  assertEquals(routeForCountry("PK", {}, on), "pk");
  assertEquals(routeForCountry("GB", {}, on), "stripe");
  assertEquals(routeForCountry(null, {}, on), "stripe");
  assertEquals(routeForCountry("PK", { PK: "stripe" }, on), "stripe");
  assertEquals(routeForCountry("AE", { AE: "pk" }, on), "pk");
  assertEquals(routeForCountry("PK", {}, { stripe: true, pk: false }), "stripe");
  assertEquals(routeForCountry("GB", {}, { stripe: false, pk: false }), null);
});

Deno.test("HMAC-SHA256 matches a known value", async () => {
  // RFC 4231 test case 2.
  assertEquals(
    await hmacSha256Hex("Jefe", "what do ya want for nothing?"),
    "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843",
  );
});

Deno.test("safeEqual and toMinor", () => {
  assert(safeEqual("abc", "abc"));
  assert(!safeEqual("abc", "abd"));
  assert(!safeEqual("abc", "ab"));
  assertEquals(toMinor(2500), 250000);
  assertEquals(toMinor("2500.50"), 250050);
  assertEquals(toMinor("x"), null);
  assertEquals(toMinor(null), null);
});
