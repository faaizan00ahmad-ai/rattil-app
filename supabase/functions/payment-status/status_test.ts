import { assertEquals } from "jsr:@std/assert@1";
import { secretStatus, stripeKeyMode } from "./status.ts";

Deno.test("only whether each secret is set, never its value", () => {
  const env: Record<string, string> = { A: "sk_live_secretvalue", B: "  " };
  const s = secretStatus(["A", "B", "C"], (n) => env[n]);
  assertEquals(s, [{ name: "A", set: true }, { name: "B", set: false }, { name: "C", set: false }]);
  assertEquals(JSON.stringify(s).includes("secretvalue"), false);
});

Deno.test("Stripe's key says its mode", () => {
  assertEquals(stripeKeyMode("sk_test_x"), "test");
  assertEquals(stripeKeyMode("rk_live_x"), "live");
  assertEquals(stripeKeyMode("x"), null);
  assertEquals(stripeKeyMode(undefined), null);
});
