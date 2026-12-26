// R5-7: the aal claim is read from the caller's token.
import { assertEquals } from "jsr:@std/assert@1";
import { callerAal } from "./clients.ts";

const b64url = (o: unknown) => btoa(JSON.stringify(o)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const req = (payload: unknown) =>
  new Request("http://x", { headers: { Authorization: `Bearer ${b64url({ alg: "HS256" })}.${b64url(payload)}.sig` } });

Deno.test("aal2 after the code", () => assertEquals(callerAal(req({ sub: "u", aal: "aal2" })), "aal2"));
Deno.test("aal1 without it", () => assertEquals(callerAal(req({ sub: "u", aal: "aal1" })), "aal1"));
Deno.test("no claim or no token counts as aal1", () => {
  assertEquals(callerAal(req({ sub: "u" })), "aal1");
  assertEquals(callerAal(new Request("http://x")), "aal1");
  assertEquals(callerAal(new Request("http://x", { headers: { Authorization: "Bearer junk" } })), "aal1");
});
