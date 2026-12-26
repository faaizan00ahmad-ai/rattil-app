-- R5-7 (B-299 part 1, review round 4 F-37): office sign-in needs a code
-- from an authenticator app.
--
-- The Admin and the Coordinators see every family, change pay and refund
-- money. Once the Admin turns on `office_mfa_required` (Admin > Settings),
-- their office rights hold only in a session that has passed the second
-- step (Supabase Auth TOTP: the access token's `aal` claim is 'aal2').
-- The setting is OFF by default, so a fresh install and every existing
-- check keep working; the go-live checklist says when to turn it on.
--
-- Parents, Learners, Teachers, QCs, Scholars and Readers are not affected.
--
-- Direct role checks that do not go through is_office()/is_admin() (found
-- with grep in the migrations):
-- * meeting_rooms "own meeting rooms" (20261222000300): the insert check
--   named coordinator/admin directly. Redefined below with is_office().
-- * requests "staff handles request" (20261219000100): dropped already in
--   20261223000400 (updates go through the RPCs below). Nothing to do.
-- * request_action / handle_request (20261223000400): they also need
--   can_see_family() / can_handle_request(), which go through is_office().
--   Covered; not changed.
-- * refund_to_issue(p_refund_id, p_admin_id): run by the billing-portal
--   edge function with the service role; that function now refuses a
--   session without the code when the setting is on (and so does
--   invite-staff, which checks the role with the service role too).
-- * "notify every Admin" lookups (p.role = 'admin' ...) pick who is told,
--   not who may act. Not changed.

-- The assurance level of this request's session: 'aal2' after the code.
-- Read from the request's JWT claims (PostgREST sets request.jwt.claims);
-- none (service role jobs, plain Postgres) counts as 'aal1'.
create or replace function private.session_aal()
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', 'aal1')
$$;

-- True when office rights may be used in this session.
create or replace function private.office_mfa_ok()
returns boolean language sql stable security definer set search_path = '' as $$
  select not private.setting_on('office_mfa_required') or private.session_aal() = 'aal2'
$$;

create or replace function private.is_office()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() in ('coordinator', 'admin'), false) and private.office_mfa_ok()
$$;

create or replace function private.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() = 'admin', false) and private.office_mfa_ok()
$$;

revoke execute on function private.session_aal(), private.office_mfa_ok() from public, anon;
grant execute on function private.session_aal(), private.office_mfa_ok() to authenticated, service_role;

-- Direct role checks, now through is_office().
drop policy if exists "own meeting rooms" on public.meeting_rooms;
create policy "own meeting rooms" on public.meeting_rooms for all to authenticated
  using (owner_id = auth.uid())
  with check (owner_id = auth.uid() and (private.my_role() = 'qc' or private.is_office()));

-- Off by default. Only the Admin writes app_settings ("admin writes
-- settings"), so only the Admin turns it on or off, and once it is on only
-- from a session with the code.
insert into public.app_settings (key, value) values ('office_mfa_required', 'false') on conflict do nothing;
