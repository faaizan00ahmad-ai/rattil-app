// What the Admin's Payment settings show about the keys: only whether each
// secret is set, never its value.
import type { GatewayId } from "../_shared/payment_gateway.ts";

export interface SecretStatus {
  name: string;
  set: boolean;
}

export function secretStatus(names: string[], read: (name: string) => string | undefined): SecretStatus[] {
  return names.map((name) => ({ name, set: (read(name) ?? "").trim().length > 0 }));
}

/** Stripe keys say their mode in their prefix (sk_test_, sk_live_, rk_...). */
export function stripeKeyMode(key: string | undefined): "test" | "live" | null {
  if (!key) return null;
  if (/^(sk|rk)_test_/.test(key)) return "test";
  if (/^(sk|rk)_live_/.test(key)) return "live";
  return null;
}

export const webhookPath: Record<GatewayId, string> = {
  stripe: "/functions/v1/stripe-webhook",
  pk: "/functions/v1/pk-webhook",
};
