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

// QA-R5-07: every office Edge Function refuses a session without the code
// once codes are on, with the same 403.
import { officeCodeRefusal, type SettingsReader } from "./clients.ts";

const settings = (on: boolean | null) =>
  ({
    from: () => ({
      select: () => ({ eq: () => ({ maybeSingle: () => Promise.resolve({ data: on === null ? null : { value: on } }) }) }),
    }),
  }) as unknown as SettingsReader;

Deno.test("codes on, no code: 403 Enter your sign-in code first", async () => {
  const res = await officeCodeRefusal(req({ sub: "u", aal: "aal1" }), settings(true));
  assertEquals(res?.status, 403);
  assertEquals(await res?.json(), { error: "Enter your sign-in code first" });
});
Deno.test("codes on, with the code: goes on", async () => {
  assertEquals(await officeCodeRefusal(req({ sub: "u", aal: "aal2" }), settings(true)), null);
});
Deno.test("codes off or never set: goes on", async () => {
  assertEquals(await officeCodeRefusal(req({ sub: "u", aal: "aal1" }), settings(false)), null);
  assertEquals(await officeCodeRefusal(req({ sub: "u", aal: "aal1" }), settings(null)), null);
});
Deno.test("payment-status, livekit-token (check), billing-portal and invite-staff check the code", async () => {
  const dir = new URL("../", import.meta.url);
  for (const fn of ["payment-status", "livekit-token", "billing-portal", "invite-staff"]) {
    const src = await Deno.readTextFile(new URL(`${fn}/index.ts`, dir));
    assertEquals(/officeCode(Missing|Refusal)\(req,/.test(src), true, fn);
  }
});
