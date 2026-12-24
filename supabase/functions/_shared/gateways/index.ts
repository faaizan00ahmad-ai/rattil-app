// Picks the gateway for a gift. Keys come from function secrets; the mode
// (test or live) and the on/off switch from the Admin's payment settings
// (payment_gateways, read with the service role through gateway_config).
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { env, stripe } from "../clients.ts";
import type { GatewayId, PaymentGateway } from "../payment_gateway.ts";
import { SafepayGateway, type SafepayMode } from "./safepay.ts";
import { StripeGateway } from "./stripe.ts";

/** Secrets each gateway needs; the Admin sees only whether each is set. */
export const gatewaySecrets: Record<GatewayId, string[]> = {
  stripe: ["STRIPE_SECRET_KEY", "STRIPE_WEBHOOK_SECRET"],
  pk: ["PK_GATEWAY_MERCHANT_ID", "PK_GATEWAY_SECRET", "PK_GATEWAY_WEBHOOK_SECRET"],
};

export interface GatewayConfig {
  id: GatewayId;
  enabled: boolean;
  mode: SafepayMode;
}

export async function gatewayConfig(db: SupabaseClient, id: GatewayId): Promise<GatewayConfig> {
  const { data, error } = await db.rpc("gateway_config", { p_id: id });
  if (error) throw new Error(`gateway_config: ${error.message}`);
  const c = (data ?? {}) as { enabled?: boolean; mode?: string };
  return { id, enabled: c.enabled === true, mode: c.mode === "live" ? "live" : "test" };
}

export function safepay(mode: SafepayMode): SafepayGateway {
  return new SafepayGateway({
    mode,
    merchantId: env("PK_GATEWAY_MERCHANT_ID", ""),
    secret: env("PK_GATEWAY_SECRET", ""),
    webhookSecret: env("PK_GATEWAY_WEBHOOK_SECRET", ""),
  });
}

export async function gatewayFor(db: SupabaseClient, id: GatewayId): Promise<PaymentGateway> {
  if (id === "stripe") return new StripeGateway(stripe, () => env("STRIPE_WEBHOOK_SECRET"));
  const config = await gatewayConfig(db, "pk");
  return safepay(config.mode);
}
