/** A donation row as stop-monthly-gift reads it. */
export interface GiftRow {
  id: string;
  donor_id: string | null;
  recurring: boolean;
  parent_id: string | null;
  monthly_ended_at: string | null;
  stripe_subscription_id: string | null;
}

/** What the function does with a request to stop [gift] from [userId]. The
 * Admin may stop any running monthly gift (Admin, Donations, Monthly gifts). */
export type StopDecision =
  | { kind: "refuse"; status: number; error: string }
  | { kind: "already_stopped" }
  | { kind: "cancel_in_stripe"; subscriptionId: string }
  | { kind: "mark_stopped" };

export function decideStop(gift: GiftRow | null, userId: string, isAdmin = false): StopDecision {
  // Someone else's gift reads as not found.
  if (!gift || (gift.donor_id !== userId && !isAdmin)) return { kind: "refuse", status: 404, error: "No such gift" };
  if (!gift.recurring || gift.parent_id) return { kind: "refuse", status: 400, error: "This is not a monthly gift" };
  if (gift.monthly_ended_at) return { kind: "already_stopped" };
  if (gift.stripe_subscription_id) return { kind: "cancel_in_stripe", subscriptionId: gift.stripe_subscription_id };
  // Checkout never finished: nothing to cancel in Stripe.
  return { kind: "mark_stopped" };
}
