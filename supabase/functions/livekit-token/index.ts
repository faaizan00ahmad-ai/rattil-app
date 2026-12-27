// Gives the caller a LiveKit token for one class room, if the database says
// they may join it now (class_join_info checks the caller may see the class
// and gives the class's own provider: only in-app classes get a token).
//
// {booking_id}: the same for a call with a scholar (B-071), checked by
// scholar_call_join_info; the room is 'scholar-<booking id>'.
//
// {check: true}: for the Admin's "Check in-app video" button. Says whether
// LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET are set. Never returns
// their values.
import { AccessToken } from "npm:livekit-server-sdk@2.13.3";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { admin, env, json, officeCodeRefusal } from "../_shared/clients.ts";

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
  const { session_id, booking_id, check } = body as { session_id?: unknown; booking_id?: unknown; check?: unknown };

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
    // QA-R5-07: once office sign-in codes are on, only a session with the code
    // (the setting is read with the service role, as the other office functions).
    const noCode = await officeCodeRefusal(req, admin());
    if (noCode) return noCode;
    return json({ configured: liveKitConfigured() });
  }

  const forCall = typeof booking_id === "string";
  if (typeof session_id !== "string" && !forCall) return json({ error: "session_id or booking_id is required" }, 400);
  if (!liveKitConfigured()) {
    return json({ error: "In-app video is not set up yet. Ask the office to check the in-app video settings." }, 503);
  }

  const { data, error } = forCall
    ? await db.rpc("scholar_call_join_info", { p_booking_id: booking_id })
    : await db.rpc("class_join_info", { p_session_id: session_id });
  if (error) return json({ error: error.message }, error.code === "42501" ? 403 : 500);
  const info = (data as JoinInfo[])[0];
  if (!info) return json({ error: forCall ? "Not your call" : "Not your class" }, 403);
  if (info.provider !== "livekit") {
    return json({ error: forCall ? "This call runs on Google Meet. Use Join call." : "This class runs on Google Meet. Use Join class." }, 409);
  }
  if (!info.can_join) {
    return json({
      error: forCall ? "The call opens 10 minutes before the start." : "The class room opens 10 minutes before the start.",
      opens_at: info.opens_at,
    }, 409);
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
