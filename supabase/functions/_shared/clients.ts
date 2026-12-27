import Stripe from "npm:stripe@17.7.0";
import { createClient, type SupabaseClient, type User } from "jsr:@supabase/supabase-js@2";

export function env(name: string, fallback?: string): string {
  const value = Deno.env.get(name) ?? fallback;
  if (value === undefined) throw new Error(`Missing environment variable ${name}`);
  return value;
}

export const stripe = () =>
  new Stripe(env("STRIPE_SECRET_KEY"), { httpClient: Stripe.createFetchHttpClient() });

/** Service-role client: bypasses row level security. Server use only. */
export const admin = (): SupabaseClient =>
  createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });

/** The signed-in user who called the function, or null. */
export async function callingUser(req: Request): Promise<User | null> {
  const authorization = req.headers.get("Authorization");
  if (!authorization) return null;
  const client = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false },
  });
  const { data } = await client.auth.getUser();
  return data.user;
}

/** The `aal` claim of the caller's access token ('aal2' after the
 * authenticator code). Read only after callingUser() has checked the token
 * with Supabase Auth. */
export function callerAal(req: Request): string {
  try {
    const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    const part = token.split(".")[1] ?? "";
    const payload = JSON.parse(atob(part.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(part.length / 4) * 4, "=")));
    return typeof payload.aal === "string" ? payload.aal : "aal1";
  } catch {
    return "aal1";
  }
}

/** R5-7: true when the Admin has turned on office sign-in codes and this
 * session has not passed the code. For service-role office actions, which
 * private.is_admin() does not see. */
export async function officeCodeMissing(req: Request, db: SettingsReader): Promise<boolean> {
  const { data } = await db.from("app_settings").select("value").eq("key", "office_mfa_required").maybeSingle();
  return data?.value === true && callerAal(req) !== "aal2";
}

/** The settings read [officeCodeMissing] needs (a Supabase client, or a fake
 * in tests). */
export type SettingsReader = Pick<SupabaseClient, "from">;

/** R5-7, QA-R5-07: the 403 every office Edge Function gives a session
 * without the sign-in code once codes are on; null when it may go on. */
export async function officeCodeRefusal(req: Request, db: SettingsReader): Promise<Response | null> {
  return (await officeCodeMissing(req, db)) ? json({ error: "Enter your sign-in code first" }, 403) : null;
}

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

/** Where Stripe sends the parent after paying or cancelling. */
export const returnUrl = (status: string) =>
  `${env("SUPABASE_URL")}/functions/v1/billing-return?status=${status}`;
