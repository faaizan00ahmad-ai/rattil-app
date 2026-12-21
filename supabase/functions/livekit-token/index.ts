// Gives the caller a LiveKit token for one class room, if the database says
// they may join it now (class_join_info checks the caller may see the class
// and gives the class's own provider: only in-app classes get a token).
//
// {check: true}: for the Admin's "Check in-app video" button. Says whether
// LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET are set. Never returns
// their values.
import { AccessToken } from "npm:livekit-server-sdk@2.13.3";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { env, json } from "../_shared/clients.ts";

type JoinInfo = {
  session_id: string;
  room: string;
  role: string;
  display_name: string;
  can_join: boolean;
  opens_at: string;
  provider: string;
  started: boolean;
};

/** True when every LiveKit setting is present (values are never sent). */
export function liveKitConfigured(get: (name: string) => string | undefined = (n) => Deno.env.get(n)): boolean {
  return ["LIVEKIT_URL", "LIVEKIT_API_KEY", "LIVEKIT_API_SECRET"].every((n) => (get(n) ?? "").trim().length > 0);
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const authorization = req.headers.get("Authorization");
  if (!authorization) return json({ error: "Sign in first" }, 401);

  const body = await req.json().catch(() => ({}));
  const { session_id, check } = body as { session_id?: unknown; check?: unknown };

  const db = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false },
  });
  const { data: user } = await db.auth.getUser();
  if (!user.user) return json({ error: "Sign in first" }, 401);

  if (check === true) {
    // Only the office checks the set-up.
    const { data: profile } = await db.from("profiles").select("role").eq("id", user.user.id).maybeSingle();
    if (!profile || !["admin", "coordinator"].includes(profile.role as string)) {
      return json({ error: "Only the office can check the in-app video set-up" }, 403);
    }
    return json({ configured: liveKitConfigured() });
  }

  if (typeof session_id !== "string") return json({ error: "session_id is required" }, 400);
  if (!liveKitConfigured()) {
    return json({ error: "In-app video is not set up yet. Ask the office to check the in-app video settings." }, 503);
  }

  const { data, error } = await db.rpc("class_join_info", { p_session_id: session_id });
  if (error) return json({ error: error.message }, error.code === "42501" ? 403 : 500);
  const info = (data as JoinInfo[])[0];
  if (!info) return json({ error: "Not your class" }, 403);
  if (info.provider !== "livekit") return json({ error: "This class runs on Google Meet. Use Join class." }, 409);
  if (!info.can_join) {
    return json({ error: "The class room opens 10 minutes before the start.", opens_at: info.opens_at }, 409);
  }

  const token = new AccessToken(env("LIVEKIT_API_KEY"), env("LIVEKIT_API_SECRET"), {
    identity: user.user.id,
    name: info.display_name,
    metadata: JSON.stringify({ role: info.role }),
    ttl: "2h",
  });
  token.addGrant({
    room: info.room,
    roomJoin: true,
    canSubscribe: true,
    canPublish: info.role !== "observer",
    hidden: info.role === "observer", // office staff can watch quietly
  });

  return json({ url: env("LIVEKIT_URL"), token: await token.toJwt(), room: info.room, role: info.role });
});
