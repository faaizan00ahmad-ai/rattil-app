import { assertEquals } from "jsr:@std/assert@1";
import { applyToLogin, endedBan, parseRequest, type StaffAuthApi } from "./check.ts";

function fakeApi(fail?: string) {
  const calls: string[] = [];
  const api: StaffAuthApi = {
    updateUserById(id, a) {
      calls.push(`ban ${id} ${a.ban_duration}`);
      return Promise.resolve({ error: fail ? { message: fail } : null });
    },
    deleteDeviceTokens(id) {
      calls.push(`tokens ${id}`);
      return Promise.resolve({ error: null });
    },
  };
  return { api, calls };
}

Deno.test("ending employment bans the login and deletes device tokens", async () => {
  const { api, calls } = fakeApi();
  assertEquals(await applyToLogin(api, "user-1", false), null);
  assertEquals(calls, [`ban user-1 ${endedBan}`, "tokens user-1"]);
});

Deno.test("reactivating lifts the ban and keeps tokens alone", async () => {
  const { api, calls } = fakeApi();
  assertEquals(await applyToLogin(api, "user-1", true), null);
  assertEquals(calls, ["ban user-1 none"]);
});

Deno.test("a failed ban is reported and nothing else runs", async () => {
  const { api, calls } = fakeApi("User not found");
  assertEquals(await applyToLogin(api, "user-1", false), "User not found");
  assertEquals(calls.length, 1);
});

Deno.test("the request names the person and the state", () => {
  assertEquals(parseRequest({ user_id: "d0000000-0000-4000-8000-000000000021", active: false }),
    { userId: "d0000000-0000-4000-8000-000000000021", active: false });
  assertEquals("error" in parseRequest({ user_id: "x", active: false }), true);
  assertEquals("error" in parseRequest({ user_id: "d0000000-0000-4000-8000-000000000021" }), true);
});
