import { assertEquals } from "jsr:@std/assert@1";
import { decideStop, type GiftRow } from "./check.ts";

const gift: GiftRow = {
  id: "g1",
  donor_id: "donor",
  recurring: true,
  parent_id: null,
  monthly_ended_at: null,
  stripe_subscription_id: "sub_123",
};

Deno.test("the donor's running monthly gift is cancelled in Stripe", () => {
  assertEquals(decideStop(gift, "donor"), { kind: "cancel_in_stripe", subscriptionId: "sub_123" });
});

Deno.test("another donor's gift reads as not found", () => {
  assertEquals(decideStop(gift, "someone-else"), { kind: "refuse", status: 404, error: "No such gift" });
  assertEquals(decideStop(null, "donor"), { kind: "refuse", status: 404, error: "No such gift" });
});

Deno.test("a one-off gift or a later month's payment is not stopped", () => {
  assertEquals(decideStop({ ...gift, recurring: false }, "donor").kind, "refuse");
  assertEquals(decideStop({ ...gift, parent_id: "g0" }, "donor").kind, "refuse");
});

Deno.test("stopping twice is fine; an unfinished checkout is only marked", () => {
  assertEquals(decideStop({ ...gift, monthly_ended_at: "2026-12-01T00:00:00Z" }, "donor"), { kind: "already_stopped" });
  assertEquals(decideStop({ ...gift, stripe_subscription_id: null }, "donor"), { kind: "mark_stopped" });
});

Deno.test("the Admin may stop any donor's running monthly gift", () => {
  assertEquals(decideStop(gift, "the-admin", true), { kind: "cancel_in_stripe", subscriptionId: "sub_123" });
  assertEquals(decideStop(null, "the-admin", true).kind, "refuse");
  assertEquals(decideStop({ ...gift, recurring: false }, "the-admin", true).kind, "refuse");
});
