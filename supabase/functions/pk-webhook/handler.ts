// The Pakistani gateway (Safepay) -> database, without the network parts,
// so it can be tested with fake payloads (handler_test.ts).
import type { GatewayEvent } from "../_shared/payment_gateway.ts";
import { readSafepayEvent } from "../_shared/gateways/safepay.ts";

export interface PkWebhookDeps {
  verify(rawBody: string, headers: Headers): Promise<boolean>;
  /** The gateway's own answer for a tracker (state and amount). */
  confirm(tracker: string): Promise<GatewayEvent | null>;
  /** gateway_donation_result in the database (service role). */
  record(event: GatewayEvent): Promise<string>;
}

export interface PkWebhookAnswer {
  status: number;
  body: Record<string, unknown>;
}

export async function handlePkWebhook(rawBody: string, headers: Headers, deps: PkWebhookDeps): Promise<PkWebhookAnswer> {
  if (!(await deps.verify(rawBody, headers))) return { status: 401, body: { error: "Bad signature" } };
  let parsed: unknown;
  try {
    parsed = JSON.parse(rawBody);
  } catch {
    return { status: 400, body: { error: "Not JSON" } };
  }
  const told = readSafepayEvent(parsed);
  if (!told) return { status: 200, body: { ignored: "no tracker" } };
  // Never trust the body alone: ask the gateway what happened.
  const confirmed = await deps.confirm(told.providerRef);
  if (!confirmed) return { status: 200, body: { ignored: "unknown tracker" } };
  // A refund the gateway reports through its webhook shows as refunded on the
  // tracker too; otherwise its state decides.
  const event: GatewayEvent = { ...confirmed, providerRef: told.providerRef };
  if (event.status === "pending") return { status: 200, body: { result: "pending" } };
  const result = await deps.record(event);
  return { status: 200, body: { result } };
}
