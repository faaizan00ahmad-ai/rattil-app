// Sends queued notifications as push messages through Firebase Cloud
// Messaging (HTTP v1). Called every minute by pg_cron (see the
// notifications migration) with the shared x-dispatch-secret header.
//
// Secrets: PUSH_DISPATCH_SECRET, FIREBASE_SERVICE_ACCOUNT (the service
// account JSON from Firebase console → Project settings → Service accounts).
import { admin, env, json } from "../_shared/clients.ts";
import { logFailure } from "../_shared/log.ts";
import { dispatchStatus } from "./reply.ts";

const FN = "push-dispatch";

type ServiceAccount = { project_id: string; client_email: string; private_key: string };
type Push = { notification_id: string; token: string; title: string; body: string; data: Record<string, unknown> };

const b64url = (bytes: Uint8Array | string) => {
  const raw = typeof bytes === "string" ? new TextEncoder().encode(bytes) : bytes;
  let s = "";
  for (const b of raw) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

let cached: { token: string; expires: number } | null = null;

/** OAuth access token for FCM from the service account (signed JWT grant). */
async function accessToken(sa: ServiceAccount): Promise<string> {
  if (cached && cached.expires > Date.now() + 60_000) return cached.token;
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const signature = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claims}`)),
  );
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${header}.${claims}.${b64url(signature)}`,
    }),
  });
  if (!res.ok) throw new Error(`Google token request failed: ${res.status} ${await res.text()}`);
  const body = await res.json();
  cached = { token: body.access_token, expires: Date.now() + body.expires_in * 1000 };
  return cached.token;
}

/** Same-length comparison that does not stop at the first difference. */
function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  if (!sameSecret(req.headers.get("x-dispatch-secret") ?? "", env("PUSH_DISPATCH_SECRET"))) {
    return json({ error: "Forbidden" }, 403);
  }

  const db = admin();
  const { data, error } = await db.rpc("claim_pushes", { p_limit: 200 });
  if (error) {
    logFailure(FN, null, 500, error.message);
    return json({ error: error.message }, 500);
  }
  const pushes = (data ?? []) as Push[];
  if (pushes.length === 0) return json({ sent: 0 });

  let sent = 0, dropped = 0, failed = 0;
  // A bad FIREBASE_SERVICE_ACCOUNT or a revoked key fails here: one log line,
  // and the same 500 as before (R5-3).
  try {
    const sa = JSON.parse(env("FIREBASE_SERVICE_ACCOUNT")) as ServiceAccount;
    const token = await accessToken(sa);

    await Promise.all(pushes.map(async (p) => {
      // FCM data values must be strings.
      const data: Record<string, string> = { notification_id: p.notification_id };
      for (const [k, v] of Object.entries(p.data ?? {})) data[k] = typeof v === "string" ? v : JSON.stringify(v);
      const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
        method: "POST",
        headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          message: {
            token: p.token,
            notification: { title: p.title, body: p.body },
            data,
            android: { priority: "high" },
          },
        }),
      });
      if (res.ok) {
        sent++;
      } else if (res.status === 404 || res.status === 400) {
        // UNREGISTERED or INVALID_ARGUMENT: the app was removed or the token is stale.
        await db.rpc("drop_device_token", { p_token: p.token });
        dropped++;
      } else {
        failed++;
        // The notice id, never the device token or the message text.
        logFailure(FN, p.notification_id, res.status, `FCM send failed: ${await res.text()}`);
      }
    }));
  } catch (e) {
    logFailure(FN, null, 500, e);
    return json({ error: (e as Error).message }, 500);
  }

  // QA-R5-06: 502 when FCM refused every message, so the health check's
  // push_http_errors sees it (the notices are already marked pushed).
  return json({ sent, dropped, failed }, dispatchStatus({ sent, dropped, failed }));
});
