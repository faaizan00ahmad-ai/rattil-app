// QA-R5-06: the reply status of one push-dispatch run. pg_net keeps each
// reply in net._http_response, and run_health_check() raises "Push messages
// are failing" for any reply of 400 or more in the last hour
// (20261270000600_health_alerts.sql). The notices were claimed (pushed_at
// set) before the send, so a run where FCM refused every message must not
// answer 200, or nothing would ever tell the Admin.

/** 502 when messages failed and none went out; else 200. Stale tokens that
 * were dropped are not failures. */
export function dispatchStatus(counts: { sent: number; dropped: number; failed: number }): number {
  return counts.failed > 0 && counts.sent === 0 ? 502 : 200;
}
