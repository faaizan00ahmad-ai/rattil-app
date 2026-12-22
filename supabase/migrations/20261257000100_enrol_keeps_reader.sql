-- B-118: "Learn with a teacher" keeps the reading account until the
-- onboarding is sent.
--
-- Before: the app called become_parent() as soon as a reader tapped Continue,
-- so a reader who stopped half way had lost the reading tabs. Now the app
-- opens the onboarding while the account is still a reader, and
-- submit_onboarding turns a reader into a parent in the same transaction as
-- the family and learners: if anything in the onboarding is refused, the
-- account is still a reader. become_parent() stays for older app versions.
--
-- The checks and writes are unchanged: they move to
-- private.submit_onboarding_checked (still security invoker, so row level
-- security applies as before), and public.submit_onboarding is a thin
-- wrapper with the same arguments.

alter function public.submit_onboarding(text, text, text, jsonb, jsonb, text) rename to submit_onboarding_checked;
alter function public.submit_onboarding_checked(text, text, text, jsonb, jsonb, text) set schema private;
revoke execute on function private.submit_onboarding_checked(text, text, text, jsonb, jsonb, text) from public, anon;
grant execute on function private.submit_onboarding_checked(text, text, text, jsonb, jsonb, text) to authenticated, service_role;

-- A reader who sends the onboarding becomes a parent (the reader_enroll
-- module must be on for them, as for become_parent).
create or replace function private.enrol_reader_as_parent()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or private.my_role() is distinct from 'reader' then
    raise exception 'only a free reading account can become a parent account' using errcode = '42501';
  end if;
  perform private.require_module('reader_enroll');
  update public.profiles set role = 'parent' where id = auth.uid();
end $$;
revoke execute on function private.enrol_reader_as_parent() from public, anon;
grant execute on function private.enrol_reader_as_parent() to authenticated, service_role;

create function public.submit_onboarding(
  p_country text,
  p_timezone text,
  p_phone text,
  p_learners jsonb,
  p_consents jsonb default null,
  p_app_version text default null
) returns uuid
language plpgsql security invoker set search_path = '' as $$
begin
  if private.my_role() = 'reader' then
    perform private.enrol_reader_as_parent();
  end if;
  return private.submit_onboarding_checked(p_country, p_timezone, p_phone, p_learners, p_consents, p_app_version);
end $$;
revoke execute on function public.submit_onboarding(text, text, text, jsonb, jsonb, text) from public, anon;
grant execute on function public.submit_onboarding(text, text, text, jsonb, jsonb, text) to authenticated, service_role;
