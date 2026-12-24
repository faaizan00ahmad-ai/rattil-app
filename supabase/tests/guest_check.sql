-- The free side without a sign-in (owner request): anonymous logins for
-- Donate, and the guest Scholars browse. Runs on top of demo_people.sql and
-- demo_donations.sql inside a transaction, and rolls back.
--   g1  an anonymous login (a guest who gave)
--   g2  a second anonymous login
begin;

insert into auth.users (id, email, raw_user_meta_data, is_anonymous) values
  ('d0000000-0000-4000-8000-0000000000f1', null, '{}', true),
  ('d0000000-0000-4000-8000-0000000000f2', null, '{"account_type":"parent"}', true);

do $$ begin
  -- Donations v2 (20261268000200): an anonymous login is not a person in
  -- the academy, so it gets no profile and no role at all.
  assert not exists (select 1 from public.profiles where id = 'd0000000-0000-4000-8000-0000000000f1'),
    'an anonymous login has no profile';
  assert not exists (select 1 from public.profiles where id = 'd0000000-0000-4000-8000-0000000000f2'),
    'sign-up data cannot make an anonymous login a parent';
  assert has_function_privilege('anon', 'public.guest_scholars()', 'execute'), 'guests can list scholars';
  assert has_function_privilege('anon', 'public.guest_scholar_slots(uuid, timestamptz, timestamptz)', 'execute'),
    'guests can see free times';
  assert has_function_privilege('anon', 'public.scholar_settings()', 'execute'), 'guests can see the Scholars switches';
  assert not has_function_privilege('anon', 'public.ask_scholar(text, text, boolean, boolean, boolean, boolean)', 'execute'),
    'signed-out callers cannot ask';
  assert not has_function_privilege('anon', 'public.list_scholars()', 'execute'), 'list_scholars stays signed-in only';
  assert not has_function_privilege('anon', 'private.is_anonymous_user(uuid)', 'execute'), 'the helper is private';
end $$;

-- ---------------------------------------------------------------- signed out (anon)
set local role anon;
select set_config('request.jwt.claim.sub', '', true);
do $$ declare n int; begin
  select count(*) into n from public.guest_scholars();
  assert n >= 1, 'a guest sees the active scholars';
  assert not exists (select 1 from public.guest_scholars() where not active), 'only active scholars';
  select count(*) into n from public.guest_scholar_slots('d0000000-0000-4000-8000-0000000000d1', now(), now() + interval '14 days');
  assert n > 0, 'a guest sees Shaykh Hamza''s free times';
  assert (public.scholar_settings() ->> 'ask_enabled') is not null, 'the switches read';
  -- Signed out: no profiles, families or questions (refused or empty).
  begin
    select count(*) into n from public.profiles;
    assert n = 0, 'FAIL: anon read profiles';
  exception when insufficient_privilege then null;
  end;
  begin
    select count(*) into n from public.families;
    assert n = 0, 'FAIL: anon read families';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------- an anonymous login
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000f1', true);
do $$ declare v uuid; begin
  -- No academy data.
  assert (select count(*) from public.profiles where id <> auth.uid()) = 0, 'sees no other profiles';
  assert (select count(*) from public.families) = 0, 'sees no families';
  assert (select count(*) from public.students) = 0, 'sees no learners';
  assert (select count(*) from public.class_sessions) = 0, 'sees no classes';
  assert (select count(*) from public.teams) = 0, 'sees no teams';
  assert (select count(*) from public.payments) = 0, 'sees no payments';
  assert (select count(*) from public.scholar_questions) = 0, 'sees no one''s questions';
  assert (select count(*) from public.scholar_bookings) = 0, 'sees no one''s calls';
  assert (select count(*) from public.donations) = 0, 'sees no one else''s gifts';
  -- Gives (an email for the receipt), and sees that gift only.
  v := public.start_donation('fd000000-0000-4000-8000-000000000005', 1500, 'GBP', false,
         p_email => 'guest@example.com');
  assert (select count(*) from public.donations) = 1, 'sees their own gift';
  assert (select guest_id from public.donations where id = v) = auth.uid(), 'kept under the anonymous login';
  perform set_config('test.guest_gift', v::text, true);
  -- QA-R4-03: a guest gives once only (only an account can stop a monthly gift).
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000005', 1500, 'GBP', true, p_email => 'guest@example.com');
    raise exception 'FAIL: a guest started a monthly gift';
  exception when invalid_parameter_value then null;
  end;
  -- No role change, no enrolling.
  begin
    perform public.become_parent();
    raise exception 'FAIL: an anonymous login became a parent';
  exception when insufficient_privilege then null;
  end;
  -- Scholars need a real account.
  begin
    perform public.ask_scholar('salah', 'How do I pray Witr?', false, false, false, true);
    raise exception 'FAIL: an anonymous login asked a scholar';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1',
      (select starts_at from public.guest_scholar_slots('d0000000-0000-4000-8000-0000000000d1', now(), now() + interval '14 days') limit 1),
      '', null, false, true);
    raise exception 'FAIL: an anonymous login booked a call';
  exception when insufficient_privilege then null;
  end;
end $$;

-- A second anonymous login does not see the first one's gift.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000f2', true);
do $$ begin
  assert (select count(*) from public.donations) = 0, 'guests do not see each other''s gifts';
  assert not exists (select 1 from public.profiles where id = 'd0000000-0000-4000-8000-0000000000f1'),
    'guests do not see each other';
end $$;

-- A real reader still asks (with the 18+ box), as before.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true);
do $$ declare v uuid; begin
  v := public.ask_scholar('salah', 'How do I pray Witr?', false, false, false, true);
  assert v is not null, 'a reader account asks';
end $$;

-- The office cannot turn an anonymous login into staff either: it has no
-- profile to give a role to.
reset role;
do $$ begin
  assert not exists (select 1 from public.profiles where id = 'd0000000-0000-4000-8000-0000000000f1'),
    'an anonymous login still has no profile';
end $$;

select 'GUEST CHECKS PASSED' as result;
rollback;
