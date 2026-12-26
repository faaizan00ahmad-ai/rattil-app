// One JSON line per failure (R5-3), so the Supabase function logs can be
// searched for "level":"error". Never log a body, a header or a person:
// only the function, the event id, the status and a short error message.

const MAX_MESSAGE = 300;

// Email-like text (someone@example.com) is replaced, so a message from a
// failed call can never carry an address.
const EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
// Bearer tokens, and long runs of key-like characters (push tokens, JWTs,
// API keys), are replaced too.
const BEARER = /Bearer\s+\S+/gi;
const TOKEN_LIKE = /[A-Za-z0-9_\-:.]{40,}/g;
// Card-like numbers (13 to 19 digits, maybe with spaces or dashes).
const CARD_LIKE = /\b(?:\d[ -]?){12,18}\d\b/g;

/** The error's message, without personal data, cut to 300 characters. */
export function cleanMessage(error: unknown): string {
  const raw = error instanceof Error ? error.message : typeof error === "string" ? error : String(error);
  const cleaned = raw
    .replace(EMAIL, "[email]")
    .replace(BEARER, "Bearer [token]")
    .replace(TOKEN_LIKE, "[token]")
    .replace(CARD_LIKE, "[number]");
  return cleaned.length > MAX_MESSAGE ? cleaned.slice(0, MAX_MESSAGE) : cleaned;
}

/** One error line: {"level":"error","fn",...,"event_id","status","error"}. */
export function logFailure(fn: string, eventId: string | null, status: number, error: unknown): void {
  console.error(JSON.stringify({ level: "error", fn, event_id: eventId, status, error: cleanMessage(error) }));
}

/** One success line for the webhooks: {"level":"info","fn","event_id","status"}. */
export function logInfo(fn: string, eventId: string | null, status: number): void {
  console.log(JSON.stringify({ level: "info", fn, event_id: eventId, status }));
}
