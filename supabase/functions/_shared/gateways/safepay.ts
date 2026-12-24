// Safepay (Pakistan) as a PaymentGateway: PKR gifts, one-off only.
//
// Flow: create-donation asks Safepay for a tracker (a payment session) and
// sends the donor to Safepay's hosted checkout for it. Safepay calls the
// pk-webhook function, signed with the webhook shared secret; pk-webhook
// verifies that signature, then asks Safepay again for the tracker's state
// and amount before anything is recorded.
//
// Every Safepay-specific detail is in this file. The endpoint paths, query
// names and payload fields below follow Safepay's public integration
// samples; docs/team/payments_pakistan.md lists the ones to confirm in the
// sandbox before going live.
//
// Secrets (supabase secrets set ...):
//   PK_GATEWAY_MERCHANT_ID      Safepay API (public) key, the "client"
//   PK_GATEWAY_SECRET           Safepay secret key (server only)
//   PK_GATEWAY_WEBHOOK_SECRET   Safepay webhook shared secret
// The mode (sandbox or production) is the Admin's "test / live" setting.
import {
  type CheckoutGift,
  type CheckoutResult,
  type CheckoutUrls,
  type GatewayEvent,
  type GiftStatus,
  hmacSha256Hex,
  type PaymentGateway,
  safeEqual,
  toMinor,
} from "../payment_gateway.ts";

export type SafepayMode = "test" | "live";

export interface SafepayConfig {
  mode: SafepayMode;
  merchantId: string;
  secret: string;
  webhookSecret: string;
  fetch?: typeof fetch;
}

export const SIGNATURE_HEADER = "x-sfpy-signature";

export const safepayBase = (mode: SafepayMode) =>
  mode === "live" ? "https://api.getsafepay.com" : "https://sandbox.api.getsafepay.com";

const safepayEnv = (mode: SafepayMode) => (mode === "live" ? "production" : "sandbox");

/** Safepay's states and event names, mapped to ours. Unknown ones stay pending. */
export function mapSafepayStatus(state: string | null | undefined): GiftStatus {
  const s = (state ?? "").toLowerCase();
  if (["paid", "tracker_ended", "payment.succeeded", "succeeded", "captured"].includes(s)) return "paid";
  if (["refunded", "refund", "payment.refunded", "refund.succeeded"].includes(s)) return "refunded";
  if (["failed", "tracker_failed", "payment.failed", "cancelled", "canceled", "expired", "tracker_expired"].includes(s)) {
    return "failed";
  }
  return "pending";
}

/** The tracker, state and amount in a webhook body or a status reply. */
export function readSafepayEvent(body: unknown): GatewayEvent | null {
  // deno-lint-ignore no-explicit-any
  const b = body as any;
  const data = b?.data ?? b;
  const tracker = data?.tracker;
  const token: unknown = typeof tracker === "string" ? tracker : tracker?.token ?? data?.token ?? b?.tracker;
  if (typeof token !== "string" || token.length === 0) return null;
  const state = tracker?.state ?? data?.state ?? b?.type ?? b?.event;
  const amount = tracker?.amount ?? data?.amount ?? data?.net ?? null;
  const currency = tracker?.currency ?? data?.currency ?? null;
  const reference = data?.reference ?? data?.transaction_id ?? tracker?.reference ?? null;
  return {
    providerRef: token,
    status: mapSafepayStatus(typeof state === "string" ? state : null),
    paymentRef: typeof reference === "string" ? reference : null,
    amountCents: toMinor(amount),
    currency: typeof currency === "string" ? currency.toUpperCase() : null,
  };
}

export class SafepayGateway implements PaymentGateway {
  readonly id = "pk" as const;
  constructor(private readonly config: SafepayConfig) {}

  private get http(): typeof fetch {
    return this.config.fetch ?? fetch;
  }

  async createCheckout(gift: CheckoutGift, urls: CheckoutUrls): Promise<CheckoutResult> {
    if (gift.currency.toUpperCase() !== "PKR") throw new Error("Safepay takes PKR only");
    if (gift.recurring) throw new Error("Monthly gifts in PKR are not available yet");
    const base = safepayBase(this.config.mode);
    const res = await this.http(`${base}/order/v1/init`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        client: this.config.merchantId,
        amount: gift.amountCents / 100,
        currency: "PKR",
        environment: safepayEnv(this.config.mode),
      }),
    });
    if (!res.ok) throw new Error(`Safepay could not start the payment (${res.status})`);
    // deno-lint-ignore no-explicit-any
    const json: any = await res.json();
    const token = json?.data?.token ?? json?.data?.tracker?.token;
    if (typeof token !== "string" || !token) throw new Error("Safepay sent no tracker");
    const q = new URLSearchParams({
      env: safepayEnv(this.config.mode),
      beacon: token,
      source: "custom",
      order_id: gift.id,
      redirect_url: urls.success,
      cancel_url: urls.cancel,
    });
    return { url: `${base}/components?${q}`, providerRef: token };
  }

  /** HMAC-SHA256 (hex) of the raw body with the webhook shared secret. */
  async verifyWebhook(rawBody: string, headers: Headers): Promise<boolean> {
    const given = (headers.get(SIGNATURE_HEADER) ?? "").trim().toLowerCase();
    if (!given || !this.config.webhookSecret) return false;
    const expected = await hmacSha256Hex(this.config.webhookSecret, rawBody);
    return safeEqual(given, expected);
  }

  /** Asks Safepay for the tracker's state and amount (never trusts the webhook body alone). */
  async confirm(tracker: string): Promise<GatewayEvent | null> {
    const base = safepayBase(this.config.mode);
    const res = await this.http(`${base}/reporter/api/v1/payments/${encodeURIComponent(tracker)}`, {
      headers: { "X-SFPY-MERCHANT-SECRET": this.config.secret },
    });
    if (res.status === 404) return null;
    if (!res.ok) throw new Error(`Safepay status check failed (${res.status})`);
    const event = readSafepayEvent(await res.json());
    return event ? { ...event, providerRef: tracker } : null;
  }

  /** "Test connection": the keys are accepted by Safepay. */
  async testConnection(): Promise<{ ok: boolean; detail: string }> {
    try {
      const res = await this.http(`${safepayBase(this.config.mode)}/order/v1/init`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          client: this.config.merchantId,
          amount: 1,
          currency: "PKR",
          environment: safepayEnv(this.config.mode),
        }),
      });
      return res.ok
        ? { ok: true, detail: "Safepay accepted the key (a Rs 1 test checkout was made and is never paid)." }
        : { ok: false, detail: `Safepay refused the key (${res.status}).` };
    } catch (e) {
      return { ok: false, detail: `Could not reach Safepay: ${(e as Error).message}` };
    }
  }
}
