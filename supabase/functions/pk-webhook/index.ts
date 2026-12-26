// Safepay -> database for PKR gifts (donations v2). Register this URL in the
// Safepay dashboard as the webhook endpoint:
//   https://<project>.supabase.co/functions/v1/pk-webhook
// Checks the X-SFPY-SIGNATURE header (HMAC-SHA256 of the body with
// PK_GATEWAY_WEBHOOK_SECRET), then asks Safepay for the tracker's state and
// amount, then records it with gateway_donation_result (which ignores
// repeats and never marks a wrong amount paid). A 500 makes Safepay retry.
import { admin, json } from "../_shared/clients.ts";
import { gatewayConfig, safepay } from "../_shared/gateways/index.ts";
import { handlePkWebhook } from "./handler.ts";
import { logFailure, logInfo } from "../_shared/log.ts";

const FN = "pk-webhook";

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const db = admin();
  try {
    const gateway = safepay((await gatewayConfig(db, "pk")).mode);
    const answer = await handlePkWebhook(await req.text(), req.headers, {
      verify: (body, headers) => gateway.verifyWebhook(body, headers),
      confirm: (tracker) => gateway.confirm(tracker),
      record: async (e) => {
        const { data, error } = await db.rpc("gateway_donation_result", {
          p_gateway: "pk",
          p_ref: e.providerRef,
          p_status: e.status,
          p_payment_ref: e.paymentRef,
          p_amount_cents: e.amountCents,
          p_currency: e.currency,
        });
        if (error) throw new Error(`gateway_donation_result: ${error.message}`);
        return data as string;
      },
    });
    // The tracker is not known out here, so event_id is null.
    if (answer.status >= 400) {
      logFailure(FN, null, answer.status, String(answer.body.error ?? "refused"));
    } else {
      logInfo(FN, null, answer.status);
    }
    return json(answer.body, answer.status);
  } catch (e) {
    logFailure(FN, null, 500, e);
    return json({ error: (e as Error).message }, 500);
  }
});
