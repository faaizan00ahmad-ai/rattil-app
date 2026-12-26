-- R5-7 (B-299 part 1): office sign-in needs a code from an authenticator app.
-- 1. office_mfa_required exists and is off; session_aal/office_mfa_ok are
--    not open to anon.
-- 2. Setting off: the Admin and a Coordinator read every family with no
--    aal claim at all (as before).
-- 3. Setting on, aal1: the Admin and a Coordinator read 0 families, and
--    approve_payroll raises 42501 for the Admin. The Admin cannot turn the
--    setting off from that session.
-- 4. Setting on, aal2: both read the families again; the Admin builds a
--    payroll.
-- 5. A parent (own family) and a Teacher (their team's families) read the
--    same with aal1, on or off.
-- 6. Only the Admin changes office_mfa_required: a Coordinator's update
--    changes nothing. Once it is on, not even the Admin turns it off
--    without the code. The Admin still reads their own profile (the app
--    needs the role to show the second step).
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a
-- transaction that rolls back. Prints "OFFICE MFA CHECK PASSED".
begin;

do $$ begin
  if (select value from public.app_settings where key = 'office_mfa_required') is distinct from 'false'::jsonb then
    raise exception 'OFFICE MFA CHECK: office_mfa_required is missing or not off by default';
  end if;
  if has_function_privilege('anon', 'private.office_mfa_ok()', 'execute')
     or has_function_privilege('anon', 'private.session_aal()', 'execute') then
    raise exception 'OFFICE MFA CHECK: anon may run the MFA helpers';
  end if;
end $$;

-- Counts as each person, before the switch (no aal claim at all).
create temp table mfa_counts (who text, phase text, n int) on commit drop;
grant all on mfa_counts to authenticated;

create or replace function pg_temp.count_as(p_who text, p_id uuid, p_phase text, p_claims text) returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', p_id::text, true);
  perform set_config('request.jwt.claims', coalesce(p_claims, ''), true);
  execute 'set local role authenticated';
  insert into mfa_counts select p_who, p_phase, count(*) from public.families;
  execute 'reset role';
end $$;

select pg_temp.count_as('admin', 'd0000000-0000-4000-8000-0000000000ad', 'off', null);
select pg_temp.count_as('coord', 'd0000000-0000-4000-8000-0000000000c1', 'off', null);
select pg_temp.count_as('parent', 'd0000000-0000-4000-8000-0000000000a0', 'off', '{"aal":"aal1"}');
select pg_temp.count_as('teacher', 'd0000000-0000-4000-8000-000000000011', 'off', '{"aal":"aal1"}');

do $$ begin
  if (select n from mfa_counts where who = 'admin' and phase = 'off') < 2
     or (select n from mfa_counts where who = 'coord' and phase = 'off') < 2 then
    raise exception 'OFFICE MFA CHECK: with the setting off the office does not see every family';
  end if;
  if (select n from mfa_counts where who = 'parent' and phase = 'off') <> 1 then
    raise exception 'OFFICE MFA CHECK: the parent does not see their own family';
  end if;
  if (select n from mfa_counts where who = 'teacher' and phase = 'off') < 1 then
    raise exception 'OFFICE MFA CHECK: the Teacher sees no family of their team';
  end if;
end $$;

-- 6. A Coordinator cannot turn it on; the Admin can.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
select set_config('request.jwt.claims', '{"aal":"aal2"}', true);
set local role authenticated;
update public.app_settings set value = 'true' where key = 'office_mfa_required';
reset role;
do $$ begin
  if (select value from public.app_settings where key = 'office_mfa_required') <> 'false'::jsonb then
    raise exception 'OFFICE MFA CHECK: a Coordinator changed office_mfa_required';
  end if;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select set_config('request.jwt.claims', '{"aal":"aal1"}', true);
set local role authenticated;
update public.app_settings set value = 'true' where key = 'office_mfa_required';
reset role;
do $$ begin
  if (select value from public.app_settings where key = 'office_mfa_required') <> 'true'::jsonb then
    raise exception 'OFFICE MFA CHECK: the Admin could not turn office_mfa_required on';
  end if;
end $$;

-- 3. On, aal1 (and no claim at all): no office rights.
select pg_temp.count_as('admin', 'd0000000-0000-4000-8000-0000000000ad', 'aal1', '{"aal":"aal1"}');
select pg_temp.count_as('coord', 'd0000000-0000-4000-8000-0000000000c1', 'aal1', '{"aal":"aal1"}');
select pg_temp.count_as('admin', 'd0000000-0000-4000-8000-0000000000ad', 'none', null);
select pg_temp.count_as('parent', 'd0000000-0000-4000-8000-0000000000a0', 'aal1', '{"aal":"aal1"}');
select pg_temp.count_as('teacher', 'd0000000-0000-4000-8000-000000000011', 'aal1', '{"aal":"aal1"}');

do $$ begin
  if (select n from mfa_counts where who = 'admin' and phase = 'aal1') <> 0
     or (select n from mfa_counts where who = 'coord' and phase = 'aal1') <> 0
     or (select n from mfa_counts where who = 'admin' and phase = 'none') <> 0 then
    raise exception 'OFFICE MFA CHECK: the office reads families without the code';
  end if;
  if (select n from mfa_counts where who = 'parent' and phase = 'aal1')
       <> (select n from mfa_counts where who = 'parent' and phase = 'off')
     or (select n from mfa_counts where who = 'teacher' and phase = 'aal1')
       <> (select n from mfa_counts where who = 'teacher' and phase = 'off') then
    raise exception 'OFFICE MFA CHECK: a parent or a Teacher lost access when the setting came on';
  end if;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select set_config('request.jwt.claims', '{"aal":"aal1"}', true);
set local role authenticated;
do $$ begin
  begin
    perform public.approve_payroll('2025-01-01', 'office mfa check');
    raise exception 'OFFICE MFA CHECK: the Admin approved payroll without the code';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.build_payroll('2025-03-01');
    raise exception 'OFFICE MFA CHECK: the Admin built payroll without the code';
  exception when insufficient_privilege then null;
  end;
  if private.is_admin() or private.is_office() then
    raise exception 'OFFICE MFA CHECK: is_admin/is_office true without the code';
  end if;
  -- The app still reads the Admin's own role at sign-in, before the code.
  if (select role from public.profiles where id = auth.uid()) is distinct from 'admin' then
    raise exception 'OFFICE MFA CHECK: the Admin cannot read their own profile before the code';
  end if;
end $$;
-- The Admin cannot turn it off from a session without the code.
update public.app_settings set value = 'false' where key = 'office_mfa_required';
reset role;
do $$ begin
  if (select value from public.app_settings where key = 'office_mfa_required') <> 'true'::jsonb then
    raise exception 'OFFICE MFA CHECK: the setting was turned off from a session without the code';
  end if;
end $$;

-- 4. On, aal2: office rights again.
select pg_temp.count_as('admin', 'd0000000-0000-4000-8000-0000000000ad', 'aal2', '{"aal":"aal2"}');
select pg_temp.count_as('coord', 'd0000000-0000-4000-8000-0000000000c1', 'aal2', '{"aal":"aal2"}');
select pg_temp.count_as('parent', 'd0000000-0000-4000-8000-0000000000a0', 'aal2', '{"aal":"aal2"}');
do $$ begin
  if (select n from mfa_counts where who = 'admin' and phase = 'aal2')
       <> (select n from mfa_counts where who = 'admin' and phase = 'off')
     or (select n from mfa_counts where who = 'coord' and phase = 'aal2')
       <> (select n from mfa_counts where who = 'coord' and phase = 'off') then
    raise exception 'OFFICE MFA CHECK: the office does not see every family with the code';
  end if;
  if (select n from mfa_counts where who = 'parent' and phase = 'aal2') <> 1 then
    raise exception 'OFFICE MFA CHECK: the parent sees more than their own family with aal2';
  end if;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select set_config('request.jwt.claims', '{"aal":"aal2"}', true);
set local role authenticated;
do $$ begin
  if not private.is_admin() or not private.is_office() then
    raise exception 'OFFICE MFA CHECK: is_admin/is_office false with the code';
  end if;
  perform public.build_payroll('2025-03-01');
end $$;
-- With the code, the Admin turns it off again.
update public.app_settings set value = 'false' where key = 'office_mfa_required';
reset role;
do $$ begin
  if (select value from public.app_settings where key = 'office_mfa_required') <> 'false'::jsonb then
    raise exception 'OFFICE MFA CHECK: the Admin with the code could not turn the setting off';
  end if;
end $$;

-- A Coordinator with aal2 still cannot do an Admin-only step.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
set local role authenticated;
do $$ begin
  perform public.approve_payroll('2025-01-01', 'office mfa check');
  raise exception 'OFFICE MFA CHECK: a Coordinator approved payroll';
exception when insufficient_privilege then null;
end $$;
reset role;

rollback;
select 'OFFICE MFA CHECK PASSED';
