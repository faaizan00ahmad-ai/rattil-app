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

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

/** Where Stripe sends the parent after paying or cancelling. */
export const returnUrl = (status: string) =>
  `${env("SUPABASE_URL")}/functions/v1/billing-return?status=${status}`;
