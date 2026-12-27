import { assertEquals } from "jsr:@std/assert@1";
import { dispatchStatus } from "./reply.ts";

Deno.test("every message failed: 502, so the health check sees it", () => {
  assertEquals(dispatchStatus({ sent: 0, dropped: 0, failed: 3 }), 502);
  assertEquals(dispatchStatus({ sent: 0, dropped: 2, failed: 1 }), 502);
});
Deno.test("some went out, or only stale tokens: 200", () => {
  assertEquals(dispatchStatus({ sent: 1, dropped: 0, failed: 2 }), 200);
  assertEquals(dispatchStatus({ sent: 0, dropped: 2, failed: 0 }), 200);
  assertEquals(dispatchStatus({ sent: 5, dropped: 0, failed: 0 }), 200);
});
