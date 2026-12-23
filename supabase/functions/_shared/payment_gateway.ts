// Gateway-agnostic payments for gifts (donations v2).
//
// A gateway makes a hosted checkout for a pending gift, verifies the
// signature of what it sends back, and maps its status to ours. The gift
// row's `gateway` column (set by start_donation from the currency) decides
// which one is used: PKR -> "pk" (the Pakistani gateway), every other
// currency -> "stripe". Nothing here marks a gift paid: the webhook hands a
// verified result to the database (gateway_donation_result or the stripe_*
// functions), where the rules live and are tested.
//
// Keys are Supabase function secrets, never in the database or the app.

export type GatewayId = "stripe" | "pk";

/** Our statuses for a gift. */
export type GiftStatus = "paid" | "failed" | "refunded" | "pending";

/** A pending gift, as the checkout needs it. */
export interface CheckoutGift {
  id: string;
  amountCents: number;
  currency: string;
  recurring: boolean;
  fund: string;
  causeName: string;
  email: string | null;
}

export interface CheckoutUrls {
  success: string;
  cancel: string;
}

export interface CheckoutResult {
  /** Where the donor pays. */
  url: string;
  /** The gateway's own id for this checkout (Stripe session, Safepay tracker). */
  providerRef: string;
}

/** A webhook result, after its signature was verified. */
export interface GatewayEvent {
  providerRef: string;
  status: GiftStatus;
  paymentRef: string | null;
  amountCents: number | null;
  currency: string | null;
}

export interface PaymentGateway {
  readonly id: GatewayId;
  createCheckout(gift: CheckoutGift, urls: CheckoutUrls): Promise<CheckoutResult>;
  /** True only when the body was signed with this gateway's webhook secret. */
  verifyWebhook(rawBody: string, headers: Headers): Promise<boolean>;
}

/** The currency decides the gateway (the database checks the same rule). */
export const gatewayForCurrency = (currency: string): GatewayId =>
  currency.toUpperCase() === "PKR" ? "pk" : "stripe";

/**
 * Which gateway a donor in [country] starts with: the Admin's choice for
 * that country if there is one, else Pakistan -> pk and everyone else
 * Stripe. A gateway that is off falls back to the other one that is on.
 */
export function routeForCountry(
  country: string | null,
  routes: Record<string, string>,
  enabled: Record<string, boolean>,
): GatewayId | null {
  const code = (country ?? "").toUpperCase();
  const chosen = (routes[code] as GatewayId | undefined) ?? (code === "PK" ? "pk" : "stripe");
  if (enabled[chosen]) return chosen;
  const other: GatewayId = chosen === "pk" ? "stripe" : "pk";
  return enabled[other] ? other : null;
}

/** Hex HMAC-SHA256 of [message] with [secret]. */
export async function hmacSha256Hex(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(message));
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Compares two strings in time that does not depend on where they differ. */
export function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/** Minor units (paisa, pence) from a major-unit amount such as 2500 or "2500.00". */
export function toMinor(amount: unknown): number | null {
  const n = typeof amount === "string" ? Number(amount) : amount;
  if (typeof n !== "number" || !Number.isFinite(n)) return null;
  return Math.round(n * 100);
}
