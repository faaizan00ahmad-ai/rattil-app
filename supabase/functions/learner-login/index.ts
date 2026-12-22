// A parent gives a learner their own login (Account → learner → Learner login),
// or resets the learner's PIN. Learners sign in with a username and PIN, so a
// child needs no email address: the login uses an internal address
// <username>@LEARNER_EMAIL_DOMAIN that never receives mail.
import { admin, callingUser, env, json } from "../_shared/clients.ts";

const domain = () => env("LEARNER_EMAIL_DOMAIN", "learners.rattil.app");

function baseName(fullName: string): string {
  const ascii = fullName.normalize("NFKD").toLowerCase().replace(/[^a-z]/g, "");
  return (ascii || "learner").slice(0, 12);
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const user = await callingUser(req);
  if (!user) return json({ error: "Sign in first" }, 401);

  const body = await req.json().catch(() => ({}));
  const { student_id, pin } = body ?? {};
  if (typeof student_id !== "string") return json({ error: "student_id is required" }, 400);
  if (typeof pin !== "string" || !/^[0-9]{6,12}$/.test(pin)) return json({ error: "The PIN must be 6 to 12 digits" }, 400);

  const db = admin();
  // The caller must be this learner's parent.
  const { data: student } = await db
    .from("students")
    .select("id, full_name, user_id, login_username, families!inner(parent_id)")
    .eq("id", student_id)
    .maybeSingle();
  const parentId = (student?.families as unknown as { parent_id: string } | null)?.parent_id;
  if (!student || parentId !== user.id) return json({ error: "Not your learner" }, 403);

  // B-068: "Learner app logins" can be off for this parent. This function
  // runs as service_role (no auth.uid()), so the module is checked by id,
  // for a new login and for a PIN reset alike.
  const { data: allowed, error: moduleError } = await db.rpc("module_on_for", {
    p_person: user.id,
    p_key: "parent_learner_logins",
  });
  if (moduleError) return json({ error: moduleError.message }, 500);
  if (allowed !== true) return json({ error: "This feature is turned off for your account" }, 403);

  // Already has a login: set the new PIN.
  if (student.user_id) {
    const { error } = await db.auth.admin.updateUserById(student.user_id, { password: pin });
    if (error) return json({ error: error.message }, 400);
    return json({ username: student.login_username, reset: true });
  }

  // New login: a username nobody has yet, e.g. zara4821.
  for (let attempt = 0; attempt < 5; attempt++) {
    const username = baseName(student.full_name) + String(Math.floor(1000 + Math.random() * 9000));
    const { data: created, error } = await db.auth.admin.createUser({
      email: `${username}@${domain()}`,
      password: pin,
      email_confirm: true,
      user_metadata: { full_name: student.full_name },
    });
    if (error) {
      if (/already|exists|registered/i.test(error.message)) continue; // username taken: try another
      return json({ error: error.message }, 400);
    }
    const { error: linkError } = await db.rpc("link_learner_login", {
      p_parent_id: user.id,
      p_student_id: student.id,
      p_user_id: created.user.id,
      p_username: username,
    });
    if (linkError) {
      await db.auth.admin.deleteUser(created.user.id);
      if (linkError.code === "23505") continue;
      if (linkError.code === "42501") return json({ error: linkError.message }, 403);
      return json({ error: linkError.message }, 400);
    }
    return json({ username, reset: false });
  }
  return json({ error: "Could not find a free username. Try again." }, 503);
});
