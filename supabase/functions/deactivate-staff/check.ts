/** The parts of the Supabase admin API that ending employment uses. */
export interface StaffAuthApi {
  /** Bans the login (a long ban) or lifts the ban ("none"). */
  updateUserById(id: string, attributes: { ban_duration: string }): Promise<{ error: { message: string } | null }>;
  /** Deletes the person's push tokens, so no notices reach the phone. */
  deleteDeviceTokens(userId: string): Promise<{ error: { message: string } | null }>;
}

/** About a hundred years: Supabase's way of saying "for good". */
export const endedBan = "876000h";

/** Reads the request body: who, and whether they work here from now on. */
export function parseRequest(body: unknown): { userId: string; active: boolean } | { error: string } {
  const b = (body ?? {}) as Record<string, unknown>;
  if (typeof b.user_id !== "string" || b.user_id.length < 10) return { error: "Choose the staff member" };
  if (typeof b.active !== "boolean") return { error: "Say whether they are active" };
  return { userId: b.user_id, active: b.active };
}

/**
 * After the database has ended (or restored) the employment: ban the login
 * and delete device tokens, or lift the ban. Returns an error message or null.
 */
export async function applyToLogin(api: StaffAuthApi, userId: string, active: boolean): Promise<string | null> {
  const { error } = await api.updateUserById(userId, { ban_duration: active ? "none" : endedBan });
  if (error) return error.message;
  if (!active) {
    const tokens = await api.deleteDeviceTokens(userId);
    if (tokens.error) return tokens.error.message;
  }
  return null;
}
