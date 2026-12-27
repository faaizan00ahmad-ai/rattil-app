// Admin -> Payment settings (donations v2): for each gateway, which secrets
// are set (never their values), Stripe's key mode, the webhook URL to
// register, and, with { "test": "stripe" | "pk" }, a "Test connection".
import { admin, callingUser, env, json, officeCodeRefusal, stripe } from "../_shared/clients.ts";
import { gatewayConfig, gatewaySecrets, safepay } from "../_shared/gateways/index.ts";
import type { GatewayId } from "../_shared/payment_gateway.ts";
import { secretStatus, stripeKeyMode, webhookPath } from "./status.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);
  const db = admin();
  const { data: me } = await db.from("profiles").select("role").eq("id", user.id).maybeSingle();
  if (me?.role !== "admin") return json({ error: "Only the Admin sees payment settings" }, 403);
  // QA-R5-07: once office sign-in codes are on, only a session with the code.
  const noCode = await officeCodeRefusal(req, db);
  if (noCode) return noCode;

  const body = await req.json().catch(() => ({}));
  const test = body?.test === "stripe" || body?.test === "pk" ? (body.test as GatewayId) : null;
  const read = (name: string) => Deno.env.get(name);
  const base = env("SUPABASE_URL");

  const gateways = [];
  for (const id of ["stripe", "pk"] as GatewayId[]) {
    const secrets = secretStatus(gatewaySecrets[id], read);
    const entry: Record<string, unknown> = {
      id,
      secrets,
      key_set: secrets.every((s) => s.set),
      webhook_url: `${base}${webhookPath[id]}`,
      key_mode: id === "stripe" ? stripeKeyMode(read("STRIPE_SECRET_KEY")) : null,
    };
    if (test === id) {
      if (!entry.key_set) {
        entry.test = { ok: false, detail: "Set the keys first." };
      } else if (id === "stripe") {
        try {
          await stripe().balance.retrieve();
          entry.test = { ok: true, detail: "Stripe accepted the key." };
        } catch (e) {
          entry.test = { ok: false, detail: `Stripe refused the key: ${(e as Error).message}` };
        }
      } else {
        entry.test = await safepay((await gatewayConfig(db, "pk")).mode).testConnection();
      }
    }
    gateways.push(entry);
  }
  return json({ gateways });
});
