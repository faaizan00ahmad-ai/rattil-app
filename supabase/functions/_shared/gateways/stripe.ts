// Stripe as a PaymentGateway: the same Checkout session create-donation
// always made (B-070, B-086), moved here unchanged. stripe-webhook keeps
// handling Stripe's events itself (with the stripe_* database functions).
import Stripe from "npm:stripe@17.7.0";
import type { CheckoutGift, CheckoutResult, CheckoutUrls, PaymentGateway } from "../payment_gateway.ts";

export class StripeGateway implements PaymentGateway {
  readonly id = "stripe" as const;
  constructor(private readonly client: () => Stripe, private readonly webhookSecret: () => string) {}

  async createCheckout(gift: CheckoutGift, urls: CheckoutUrls): Promise<CheckoutResult> {
    const name = `${gift.fund === "zakat" ? "Zakat" : "Donation"}: ${gift.causeName}`;
    const metadata = { kind: "donation", donation_id: gift.id };
    const session = await this.client().checkout.sessions.create({
      mode: gift.recurring ? "subscription" : "payment",
      customer_email: gift.email ?? undefined,
      line_items: [{
        quantity: 1,
        price_data: {
          currency: gift.currency.toLowerCase(),
          unit_amount: gift.amountCents,
          ...(gift.recurring ? { recurring: { interval: "month" as const } } : {}),
          product_data: { name },
        },
      }],
      metadata,
      ...(gift.recurring
        ? { subscription_data: { metadata } }
        : { payment_intent_data: { metadata }, submit_type: "donate" as const }),
      success_url: urls.success,
      cancel_url: urls.cancel,
    });
    return { url: session.url!, providerRef: session.id };
  }

  async verifyWebhook(rawBody: string, headers: Headers): Promise<boolean> {
    const signature = headers.get("stripe-signature");
    if (!signature) return false;
    try {
      await this.client().webhooks.constructEventAsync(
        rawBody,
        signature,
        this.webhookSecret(),
        undefined,
        Stripe.createSubtleCryptoProvider(),
      );
      return true;
    } catch {
      return false;
    }
  }
}
