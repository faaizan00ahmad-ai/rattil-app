// LiveKit → database: participant joined or left a class room. The SQL
// function record_video_presence turns this into attendance.
import { WebhookReceiver } from "npm:livekit-server-sdk@2.13.3";
import { admin, env, json } from "../_shared/clients.ts";
import { logFailure, logInfo } from "../_shared/log.ts";

const FN = "livekit-webhook";

Deno.serve(async (req) => {
  const receiver = new WebhookReceiver(env("LIVEKIT_API_KEY"), env("LIVEKIT_API_SECRET"));
  let event;
  try {
    event = await receiver.receive(await req.text(), req.headers.get("Authorization") ?? undefined);
  } catch (e) {
    logFailure(FN, null, 401, e);
    return json({ error: `Bad signature: ${(e as Error).message}` }, 401);
  }

  if (event.event !== "participant_joined" && event.event !== "participant_left") return json({ ignored: event.event });
  const room = event.room?.name ?? "";
  const identity = event.participant?.identity;
  if (!room.startsWith("session-") || !identity) return json({ ignored: "not a class room" });

  const at = event.createdAt ? new Date(Number(event.createdAt) * 1000) : new Date();
  const { error } = await admin().rpc("record_video_presence", {
    p_session_id: room.slice("session-".length),
    p_user_id: identity,
    p_event: event.event,
    p_at: at.toISOString(),
  });
  const eventId = event.id || null;
  if (error) {
    logFailure(FN, eventId, 500, error.message);
    return json({ error: error.message }, 500);
  }
  logInfo(FN, eventId, 200);
  return json({ received: true });
});
