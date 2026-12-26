-- Access-rule check. Runs inside one transaction and rolls everything back.
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_check.sql
-- Any failed rule stops the script with an error.
begin;

-- ---------------------------------------------------------------- fixtures (as owner)
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'parent.a@test', '{"full_name":"Parent A"}'),
  ('00000000-0000-0000-0000-00000000000b', 'parent.b@test', '{"full_name":"Parent B"}'),
  ('00000000-0000-0000-0000-000000000011', 't1@test', '{"full_name":"Teacher 1"}'),
  ('00000000-0000-0000-0000-000000000012', 'q1@test', '{"full_name":"QC 1"}'),
  ('00000000-0000-0000-0000-000000000021', 't2@test', '{"full_name":"Teacher 2"}'),
  ('00000000-0000-0000-0000-000000000022', 'q2@test', '{"full_name":"QC 2"}'),
  ('00000000-0000-0000-0000-0000000000c0', 'coord@test', '{"full_name":"Coord"}'),
  ('00000000-0000-0000-0000-00000000000d', 'parent.d@test', '{"full_name":"Parent D"}'),
  ('00000000-0000-0000-0000-0000000000ad', 'admin@test', '{"full_name":"Admin"}');

do $$ begin
  assert (select count(*) from public.profiles where role = 'parent') = 9, 'sign-up trigger makes every new user a parent';
end $$;

update public.profiles set role = 'teacher' where id in ('00000000-0000-0000-0000-000000000011', '00000000-0000-0000-0000-000000000021');
update public.profiles set role = 'qc' where id in ('00000000-0000-0000-0000-000000000012', '00000000-0000-0000-0000-000000000022');
update public.profiles set role = 'coordinator' where id = '00000000-0000-0000-0000-0000000000c0';
update public.profiles set role = 'admin' where id = '00000000-0000-0000-0000-0000000000ad';

insert into public.private_contacts (user_id, phone) values
  ('00000000-0000-0000-0000-00000000000a', '+44 7000 000001');

insert into public.staff_profiles (user_id, gender) values
  ('00000000-0000-0000-0000-000000000011', 'male'), ('00000000-0000-0000-0000-000000000012', 'male'),
  ('00000000-0000-0000-0000-000000000021', 'female'), ('00000000-0000-0000-0000-000000000022', 'female');

insert into public.teams (id, name, teacher_id, qc_id) values
  ('00000000-0000-0000-0000-0000000000f1', 'Team 1', '00000000-0000-0000-0000-000000000011', '00000000-0000-0000-0000-000000000012'),
  ('00000000-0000-0000-0000-0000000000f2', 'Team 2', '00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000022');

insert into public.families (id, parent_id, country, currency) values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a', 'GB', 'GBP'),
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-00000000000b', 'US', 'USD');

insert into public.students (id, family_id, full_name, category, course) values
  ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a1', 'Aisha', 'child', 'nazra'),
  ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-0000000000b1', 'Bilal', 'child', 'tajweed');

insert into public.subscriptions (id, family_id, status) values
  ('00000000-0000-0000-0000-0000000000a3', '00000000-0000-0000-0000-0000000000a1', 'active');
insert into public.payments (subscription_id, amount_cents, currency, status) values
  ('00000000-0000-0000-0000-0000000000a3', 8000, 'GBP', 'paid');

insert into public.enrollments (id, student_id, plan_id, team_id, teacher_gender, qc_gender, start_date, status)
select '00000000-0000-0000-0000-0000000000a4', '00000000-0000-0000-0000-0000000000a2', id,
       '00000000-0000-0000-0000-0000000000f1', 'male', 'male', '2027-01-01', 'active'
from public.plans limit 1;
insert into public.enrollments (id, student_id, plan_id, team_id, teacher_gender, qc_gender, start_date, status)
select '00000000-0000-0000-0000-0000000000b4', '00000000-0000-0000-0000-0000000000b2', id,
       '00000000-0000-0000-0000-0000000000f2', 'female', 'female', '2027-01-01', 'active'
from public.plans limit 1;

insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at) values
  ('00000000-0000-0000-0000-0000000000a5', '00000000-0000-0000-0000-0000000000a4', '00000000-0000-0000-0000-0000000000f1', '2027-01-04 16:00Z', '2027-01-04 16:30Z'),
  ('00000000-0000-0000-0000-0000000000b5', '00000000-0000-0000-0000-0000000000b4', '00000000-0000-0000-0000-0000000000f2', '2027-01-04 16:00Z', '2027-01-04 16:30Z');

insert into public.daily_reports (session_id, qc_notes) values
  ('00000000-0000-0000-0000-0000000000a5', 'draft, not sent');
insert into public.recordings (session_id, storage_key, expires_at) values
  ('00000000-0000-0000-0000-0000000000a5', 'rec/a5.mp4', '2027-02-04');

-- No double booking: a second class for Team 1 at the same time must fail.
do $$ begin
  begin
    insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at) values
      ('00000000-0000-0000-0000-0000000000a4', '00000000-0000-0000-0000-0000000000f1', '2027-01-04 16:15Z', '2027-01-04 16:45Z');
    raise exception 'FAIL: overlapping class for one team was allowed';
  exception when exclusion_violation then null;
  end;
end $$;

-- ---------------------------------------------------------------- as Parent A
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);

do $$ begin
  assert (select count(*) from public.students) = 1, 'parent sees only own learner';
  assert (select full_name from public.students) = 'Aisha', 'parent sees own learner';
  assert (select count(*) from public.families) = 1, 'parent sees only own family';
  assert (select count(*) from public.class_sessions) = 1, 'parent sees only own classes';
  assert (select count(*) from public.payments) = 1, 'parent sees own payments';
  assert (select count(*) from public.daily_reports) = 0, 'parent cannot see unsent report';
  assert (select count(*) from public.recordings) = 1, 'parent sees own recording';
  assert (select count(*) from public.profiles where full_name = 'Teacher 1') = 1, 'parent sees own teacher name';
  assert (select count(*) from public.profiles where full_name = 'Teacher 2') = 0, 'parent cannot see other teams';
  assert (select count(*) from public.profiles where full_name = 'Parent B') = 0, 'parent cannot see other parents';
end $$;

do $$ begin
  begin
    update public.profiles set role = 'admin' where id = auth.uid();
    raise exception 'FAIL: parent changed own role';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_set_role(auth.uid(), 'admin');
    raise exception 'FAIL: parent called admin_set_role';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.students (family_id, full_name, category, course)
    values ('00000000-0000-0000-0000-0000000000b1', 'Intruder', 'child', 'nazra');
    raise exception 'FAIL: parent added a learner to another family';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Time changes: 2 a month allowed, the 3rd is refused.
insert into public.time_changes (enrollment_id, to_slot_id, month)
select '00000000-0000-0000-0000-0000000000a4', id, '2027-01-01' from public.slots limit 2;
do $$ begin
  begin
    insert into public.time_changes (enrollment_id, to_slot_id, month)
    select '00000000-0000-0000-0000-0000000000a4', id, '2027-01-01' from public.slots limit 1;
    raise exception 'FAIL: third time change in a month was allowed';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
end $$;

-- ---------------------------------------------------------------- as Teacher 1
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);

do $$ begin
  assert (select count(*) from public.students) = 1, 'teacher sees only team learners';
  assert (select full_name from public.students) = 'Aisha', 'teacher sees allotted learner';
  assert (select count(*) from public.class_sessions) = 1, 'teacher sees only team classes';
  assert (select count(*) from public.private_contacts) = 0, 'teacher never sees parent phone';
  assert (select count(*) from public.profiles where full_name = 'Parent A') = 1, 'teacher sees parent name for chat';
  assert (select count(*) from public.profiles where full_name = 'Parent B') = 0, 'teacher cannot see other families';
  assert (select status from public.subscriptions) = 'active', 'teacher sees billing status';
  assert (select count(*) from public.payments) = 0, 'teacher cannot see payments';
  assert (select count(*) from public.recordings) = 0, 'teacher cannot see recordings';
  assert (select count(*) from public.daily_reports) = 1, 'team sees draft report';
end $$;

insert into public.lesson_logs (session_id, course, lesson, homework)
values ('00000000-0000-0000-0000-0000000000a5', 'nazra', 'Surah Al-Mulk 1-5', 'Revise ayah 3');

do $$ begin
  begin
    insert into public.lesson_logs (session_id, course, lesson)
    values ('00000000-0000-0000-0000-0000000000b5', 'tajweed', 'not my class');
    raise exception 'FAIL: teacher logged a lesson for another team';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------- as QC 1
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);

do $$ begin
  assert (select count(*) from public.recordings) = 1, 'QC sees team recordings';
  -- The QC writes reports only through send_daily_report (tested below).
  update public.daily_reports set sent_at = now() where session_id = '00000000-0000-0000-0000-0000000000a5';
  assert not found, 'QC cannot send a report by a direct update';
end $$;
-- The report as the QC sends it (send_daily_report is tested in "class day").
reset role;
update public.daily_reports set sent_at = now(), minutes_taught = 30
where session_id = '00000000-0000-0000-0000-0000000000a5';

-- ---------------------------------------------------------------- Parent A again: report now visible
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);
select public.mark_report_read('00000000-0000-0000-0000-0000000000a5');
do $$ begin
  assert (select count(*) from public.daily_reports where read_at is not null) = 1, 'parent sees sent report and marks it read';
  assert (select count(*) from public.lesson_logs) = 1, 'parent sees lesson log';
end $$;

-- ---------------------------------------------------------------- as Coordinator
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);
do $$ begin
  assert (select count(*) from public.students) = 2, 'coordinator sees all learners';
  assert (select count(*) from public.private_contacts) = 1, 'coordinator sees contacts';
end $$;

-- ---------------------------------------------------------------- onboarding (Parent D, new)
-- Class recordings on for this family's price checks (B-008: off by default;
-- r1_compliance_check.sql checks the off state).
reset role;
update public.app_settings set value = 'true' where key = 'recordings_enabled';
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);

do $$
declare v_slot uuid := (select sl.id from public.slots sl join public.shifts sh on sh.id = sl.shift_id
                         where sh.region = 'uk_ie' and sl.start_time = '18:00');
begin
  begin
    perform public.submit_onboarding('FR', 'Europe/Paris', null, '[{"full_name":"X"}]');
    raise exception 'FAIL: unsupported country accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.submit_onboarding('GB', 'Europe/London', null, '[]');
    raise exception 'FAIL: onboarding with no learners accepted';
  exception when invalid_parameter_value then null;
  end;

  perform public.submit_onboarding('GB', 'Europe/London', '+44 7000 000002', jsonb_build_array(
    jsonb_build_object('full_name', 'Zara', 'category', 'child', 'age', 8, 'gender', 'female',
      'course', 'noorani_qaida', 'level', 'Beginner', 'class_minutes', 30,
      'teacher_gender', 'female', 'qc_gender', 'female', 'preferred_slot_id', v_slot, 'recording_addon', true),
    jsonb_build_object('full_name', 'Omar', 'category', 'child', 'age', 11, 'gender', 'male',
      'course', 'nazra', 'class_minutes', 45, 'teacher_gender', 'male', 'qc_gender', 'male')),
    '["data_processing", "recording"]');

  assert (select currency from public.families) = 'GBP', 'family currency follows country';
  assert (select count(*) from public.students) = 2, 'onboarding created two learners';
  assert (select count(*) from public.enrollments where status = 'awaiting_team' and team_id is null) = 2,
    'enrollments wait for a team';
  assert (select birth_year from public.students where full_name = 'Zara') = extract(year from now())::int - 8,
    'age stored as birth year';
  assert (select recording_addon from public.enrollments e join public.students s on s.id = e.student_id
          where s.full_name = 'Zara'), 'recording add-on saved';
  assert (select phone from public.private_contacts) = '+44 7000 000002', 'phone saved privately';
  assert (select timezone from public.profiles where id = auth.uid()) = 'Europe/London', 'time zone saved';

  -- Calling again adds learners to the same family.
  perform public.submit_onboarding('GB', 'Europe/London', null, jsonb_build_array(
    jsonb_build_object('full_name', 'Mum', 'category', 'adult', 'age', 38, 'gender', 'female',
      'course', 'tajweed', 'class_minutes', 30, 'teacher_gender', 'female', 'qc_gender', 'female')), '["data_processing"]');
  assert (select count(*) from public.families) = 1, 'still one family';
  assert (select count(*) from public.students) = 3, 'third learner added';
end $$;

-- Teacher 1 cannot see the new family or run onboarding.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);
do $$ begin
  assert (select count(*) from public.students where full_name in ('Zara', 'Omar')) = 0, 'unallotted learners hidden from teachers';
  begin
    perform public.submit_onboarding('GB', 'Europe/London', null, '[{"full_name":"X"}]');
    raise exception 'FAIL: teacher ran onboarding';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Parent D pays (as the Stripe webhook would), so learners can be allotted.
reset role;
select public.stripe_subscription_changed(
  (select id from public.families where parent_id = '00000000-0000-0000-0000-00000000000d'),
  'sub_D', 'active', now(), now() + interval '1 month');

-- ---------------------------------------------------------------- allotment (Coordinator)
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);

do $$
declare
  v_zara uuid := (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Zara');
  v_omar uuid := (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Omar');
  v_mum uuid := (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Mum');
  v_slot uuid := (select preferred_slot_id from public.enrollments where id = (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Zara'));
  v_team2 uuid := '00000000-0000-0000-0000-0000000000f2';
  v_n int;
begin
  assert (select count(*) from public.allotment_queue) = 3, 'three learners wait in the queue';

  -- Zara wants a female teacher and QC: only Team 2 fits.
  assert (select array_agg(team_id) from public.suggest_teams(v_zara)) = array[v_team2], 'suggests the female team';
  -- Omar wants male staff: Team 1.
  assert (select team_id from public.suggest_teams(v_omar) limit 1) = '00000000-0000-0000-0000-0000000000f1', 'suggests the male team';

  begin
    perform public.confirm_allotment(v_omar, v_team2, v_slot);
    raise exception 'FAIL: allotted to a team with the wrong gender';
  exception when invalid_parameter_value then null;
  end;

  v_n := public.confirm_allotment(v_zara, v_team2, v_slot);
  assert v_n > 0, 'allotment creates classes';
  assert (select count(*) from public.schedule_patterns where enrollment_id = v_zara) = 5, 'Monday to Friday pattern';
  assert (select count(*) from public.class_sessions where enrollment_id = v_zara and is_assessment) = 1, 'first class is the assessment';
  assert (select bool_and(extract(isodow from starts_at at time zone 'Europe/London') <= 5
                         and (starts_at at time zone 'Europe/London')::time = '18:00')
          from public.class_sessions where enrollment_id = v_zara), 'classes at 18:00 London time on weekdays';
  assert (select count(*) from public.allotment_queue) = 2, 'Zara left the queue';

  begin
    perform public.confirm_allotment(v_zara, v_team2, v_slot);
    raise exception 'FAIL: allotted twice';
  exception when invalid_parameter_value then null;
  end;

  -- Mum also wants female staff at the same time: Team 2's slot is now taken,
  -- so nothing fits until the Coordinator picks another time.
  assert (select count(*) from public.suggest_teams(v_mum, v_slot)) = 0, 'taken slot is not offered';
  assert (select team_id from public.suggest_teams(v_mum, (select id from public.slots sl where sl.id <> v_slot
            and sl.shift_id = (select shift_id from public.slots where id = v_slot) order by start_time limit 1))) = v_team2,
         'same team suggested at another time (sibling first)';

  -- A later month's classes: created once, the second run adds nothing.
  -- (The month after next: from the 25th allotment already books next month.)
  v_n := public.generate_sessions((date_trunc('month', now()) + interval '2 months')::date);
  assert v_n > 0, 'monthly job creates a new month';
  assert public.generate_sessions((date_trunc('month', now()) + interval '2 months')::date) = 0, 'monthly job is safe to rerun';
end $$;

-- Daylight saving: a London 18:00 class is 17:00 UTC in summer, 18:00 UTC in winter.
do $$ begin
  assert ('2027-07-05'::date + '18:00'::time) at time zone 'Europe/London' = '2027-07-05 17:00Z', 'summer time';
  assert ('2027-01-04'::date + '18:00'::time) at time zone 'Europe/London' = '2027-01-04 18:00Z', 'winter time';
end $$;

-- Parent D sees Zara's timetable; Teacher 2 now sees Zara; Teacher 1 does not.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);
do $$ begin
  assert (select count(*) from public.class_sessions) > 0, 'parent sees allotted classes';
  begin
    perform public.confirm_allotment((select id from public.enrollments where status = 'awaiting_team' limit 1),
                                     '00000000-0000-0000-0000-0000000000f1', (select id from public.slots limit 1));
    raise exception 'FAIL: parent allotted a learner';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000021', true);
do $$ begin
  assert (select count(*) from public.students where full_name = 'Zara') = 1, 'Teacher 2 sees allotted learner';
  assert (select count(*) from public.allotment_queue) = 0, 'teachers do not see the queue';
end $$;

-- ---------------------------------------------------------------- class day (Team 1, Aisha's class a5)
reset role;
-- R4-5: attendance is marked only once a class starts, so the class day
-- happens in the past (a5 and Team 2's b5 move back to January 2027 below).
update public.class_sessions set starts_at = now() - interval '2 hours', ends_at = now() - interval '90 minutes'
 where id in ('00000000-0000-0000-0000-0000000000a5', '00000000-0000-0000-0000-0000000000b5');
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);  -- Teacher 1
select public.save_lesson_log('00000000-0000-0000-0000-0000000000a5', 'Surah Al-Mulk', '1', '10', 'madd in ayah 3', 'Revise 1-10', null);
do $$ begin
  assert (select to_ref from public.lesson_logs where session_id = '00000000-0000-0000-0000-0000000000a5') = '10', 'teacher updated the log';
  begin
    perform public.send_daily_report('00000000-0000-0000-0000-0000000000a5', 'x', 30);
    raise exception 'FAIL: teacher sent the QC report';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.mark_attendance('00000000-0000-0000-0000-0000000000b5', 'student', 'present');
    raise exception 'FAIL: teacher marked another team''s class';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Reset the earlier report so this section starts from a draft.
reset role;
update public.class_sessions set starts_at = '2027-01-04 16:00Z', ends_at = '2027-01-04 16:30Z'
 where id = '00000000-0000-0000-0000-0000000000b5';
update public.daily_reports set sent_at = null, read_at = null where session_id = '00000000-0000-0000-0000-0000000000a5';
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);  -- QC 1
do $$ begin
  begin
    perform public.send_daily_report('00000000-0000-0000-0000-0000000000a5', 'Good class', 30);
    raise exception 'FAIL: report sent without attendance';
  exception when invalid_parameter_value then null;
  end;
end $$;
select public.mark_attendance('00000000-0000-0000-0000-0000000000a5', 'student', 'late');
select public.mark_attendance('00000000-0000-0000-0000-0000000000a5', 'teacher', 'present');
-- B-134: the report goes out only after the class. Put the class well in the
-- future first, so this holds whatever the date the check runs.
reset role;
update public.class_sessions set starts_at = '2099-01-05 16:00Z', ends_at = '2099-01-05 16:30Z'
 where id = '00000000-0000-0000-0000-0000000000a5';
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);  -- QC 1
do $$ begin
  begin
    perform public.send_daily_report('00000000-0000-0000-0000-0000000000a5', 'Too early', 28);
    raise exception 'FAIL: report sent before the class ended';
  exception when invalid_parameter_value then null;
  end;
end $$;
reset role;
update public.class_sessions set starts_at = now() - interval '1 hour', ends_at = now() - interval '30 minutes'
 where id = '00000000-0000-0000-0000-0000000000a5';
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);  -- QC 1
select public.send_daily_report('00000000-0000-0000-0000-0000000000a5', 'Aisha read well today.', 28);
-- Back to its date (January 2027) for the monthly report below.
reset role;
update public.class_sessions set starts_at = '2027-01-04 16:00Z', ends_at = '2027-01-04 16:30Z'
 where id = '00000000-0000-0000-0000-0000000000a5';
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);  -- QC 1
do $$ begin
  assert (select status from public.class_sessions where id = '00000000-0000-0000-0000-0000000000a5') = 'done', 'class closed';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);  -- Parent A
do $$ begin
  assert (select count(*) from public.notifications where kind = 'daily_report') = 1, 'parent notified';
  assert (select student_mark from public.class_reports where sent_at is not null) = 'late', 'parent sees attendance';
  assert (select lesson from public.class_reports where sent_at is not null) = 'Surah Al-Mulk', 'parent sees the lesson';
  assert (select count(*) from public.class_reports where student_name = 'Bilal') = 0, 'parent cannot see other reports';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);  -- Teacher 1
do $$ begin
  assert (select lesson from public.student_progress where full_name = 'Aisha') = 'Surah Al-Mulk', 'teacher sees latest lesson';
  assert (select count(*) from public.student_progress) = 1, 'teacher sees only own learners';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);  -- Coordinator
do $$ begin
  assert public.build_monthly_reports('2027-01-01') >= 1, 'monthly reports built';
  assert (select attendance_pct from public.monthly_reports m join public.students s on s.id = m.student_id
          where s.full_name = 'Aisha' and m.month = '2027-01-01') = 100, 'late counts as attended';
end $$;

-- ---------------------------------------------------------------- requests (Parent D, Zara on Team 2)
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);
do $$
declare
  v_zara uuid := (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Zara');
  v_17 uuid := (select sl.id from public.slots sl join public.shifts sh on sh.id = sl.shift_id where sh.region = 'uk_ie' and sl.start_time = '17:00');
  v_19 uuid := (select sl.id from public.slots sl join public.shifts sh on sh.id = sl.shift_id where sh.region = 'uk_ie' and sl.start_time = '19:00');
  v_16 uuid := (select sl.id from public.slots sl join public.shifts sh on sh.id = sl.shift_id where sh.region = 'uk_ie' and sl.start_time = '16:00');
  v_last uuid;
begin
  assert (select count(*) from public.available_slots(v_zara) where same_team) = 3, 'three other times free with the same team';
  assert public.time_changes_left(v_zara) = 2, 'two changes a month';

  perform public.change_class_time(v_zara, v_17);
  assert (select bool_and((starts_at at time zone 'Europe/London')::time = '17:00')
          from public.class_sessions where enrollment_id = v_zara and status = 'scheduled'), 'future classes moved to 17:00';
  assert (select count(*) from public.class_sessions where enrollment_id = v_zara and status = 'rescheduled') > 0, 'old classes marked rescheduled';
  assert public.time_changes_left(v_zara) = 1, 'one change left';

  perform public.change_class_time(v_zara, v_19);
  begin
    perform public.change_class_time(v_zara, v_16);
    raise exception 'FAIL: third time change allowed';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  assert public.time_changes_left(v_zara) = 0, 'no changes left';

  -- Cancel the last two classes with notice: makeup credits. The third counts as taken.
  for i in 1..3 loop
    select id into v_last from public.class_sessions
     where enrollment_id = v_zara and status = 'scheduled' order by starts_at desc limit 1;
    assert public.cancel_class(v_last, 'travel') = case when i < 3 then 'makeup_credit' else 'counts_as_taken' end,
      format('cancellation %s', i);
  end loop;
  assert (select count(*) from public.makeup_credits) = 2, 'two credits';

  perform public.raise_complaint((select id from public.students where full_name = 'Zara'), 'The video kept freezing.');
end $$;

-- Parent A cannot touch Parent D's learner.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);
do $$ begin
  begin
    perform public.cancel_class((select id from public.class_sessions cs where cs.team_id = '00000000-0000-0000-0000-0000000000f2'
                                  and cs.status = 'scheduled' limit 1));
    raise exception 'FAIL: parent cancelled another family''s class';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.raise_complaint((select id from public.students limit 1), 'x');  -- own learner: allowed
  end;
end $$;

-- QC 2 handles the complaint; Teacher 2 cannot.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000022', true);
do $$
declare v_req uuid := (select id from public.request_inbox where type = 'complaint' and student_name = 'Zara');
begin
  assert (select count(*) from public.notifications where kind = 'complaint') = 1, 'QC notified of complaint';
  perform public.handle_request(v_req, 'resolved', 'We moved the class to a better connection time.');
  assert (select status from public.request_inbox where id = v_req) = 'resolved', 'complaint resolved';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000021', true);
do $$ begin
  begin
    perform public.handle_request((select id from public.request_inbox limit 1), 'resolved', 'x');
    raise exception 'FAIL: teacher handled a request';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Coordinator books a makeup.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);
do $$
declare v_credit uuid := (select id from public.open_makeup_credits order by created_at limit 1);
begin
  assert (select count(*) from public.open_makeup_credits) = 2, 'coordinator sees open credits';
  perform public.book_makeup(v_credit, date_trunc('week', now()) + interval '12 days 10 hours');
  assert (select count(*) from public.open_makeup_credits) = 1, 'credit used';
  begin
    perform public.book_makeup(v_credit, now() + interval '20 days');
    raise exception 'FAIL: credit used twice';
  exception when invalid_parameter_value then null;
  end;
end $$;

-- ---------------------------------------------------------------- chat (Zara: Parent D, Team 2)
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);
do $$
declare v_thread uuid := public.open_chat((select id from public.students where full_name = 'Zara'));
begin
  assert public.open_chat((select id from public.students where full_name = 'Zara')) = v_thread, 'one thread per learner';
  insert into public.chat_messages (thread_id, sender_id, body)
  values (v_thread, auth.uid(), 'Call me on +44 7700 900123 or mum@example.com please');
  assert (select body from public.chat_messages order by created_at desc limit 1)
         = 'Call me on [contact details removed] or [contact details removed] please', 'contact details removed';
  assert (select count(*) from public.chat_participants(v_thread)) = 3, 'parent, teacher and QC in the thread';
  begin
    insert into public.chat_messages (thread_id, sender_id, body) values (v_thread, '00000000-0000-0000-0000-000000000021', 'spoof');
    raise exception 'FAIL: sent as someone else';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000022', true);  -- QC 2
do $$
declare v_thread uuid := (select thread_id from public.chat_inbox where student_name = 'Zara');
begin
  assert (select unread from public.chat_inbox where student_name = 'Zara') = 1, 'QC has one unread';
  assert (select count(*) from public.notifications where kind = 'chat') = 1, 'QC notified';
  perform public.mark_chat_read(v_thread);
  assert (select unread from public.chat_inbox where student_name = 'Zara') = 0, 'marked read';
  assert (select count(*) from public.notifications where kind = 'chat' and read_at is null) = 0, 'reading the chat clears its notification';
  insert into public.chat_messages (thread_id, sender_id, body) values (v_thread, auth.uid(), 'Wa alaikum salam, noted.');
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);  -- Teacher 1
do $$ begin
  assert (select count(*) from public.chat_messages) = 0, 'other teams cannot read the chat';
  begin
    perform public.open_chat((select id from public.students where full_name = 'Zara'));
    raise exception 'FAIL: teacher opened a chat for another team''s learner';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------- billing
-- Price for family D matches the app's preview rules:
-- Omar 45 min male = 100.00 (full price, most expensive)
-- Zara 30 min female + recording = 80 + 10 + 30 - 10% of 90 = 111.00
-- Mum adult 30 min female = 80 + 10 - 9 = 81.00
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);
-- B-013 (D2): only learners with a held or active team are charged. Omar and
-- Mum are still waiting (no team), so only Zara is charged, at full price.
do $$
declare v_family uuid := (select id from public.families where parent_id = auth.uid());
begin
  assert (select count(*) from public.quote_family(v_family)) = 1, 'waiting learners are not charged';
  assert (select total_cents from public.quote_family(v_family) where student_name = 'Zara') = 12000, 'Zara alone: no discount';
  assert (select monthly_total_cents from public.billing_overview) = 12000, 'monthly total without waiting learners';
end $$;
-- With a team held for Omar and Mum (as the server would after confirm_allotment
-- for an unpaid family), all three are charged with the sibling discount.
reset role;
update public.enrollments e set team_id = '00000000-0000-0000-0000-0000000000f1', team_held_until = now() + interval '1 day'
  from public.students s where s.id = e.student_id and s.full_name in ('Omar', 'Mum');
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);
do $$
declare v_family uuid := (select id from public.families where parent_id = auth.uid());
begin
  assert (select total_cents from public.quote_family(v_family) where student_name = 'Omar') = 10000, 'Omar full price';
  assert (select total_cents from public.quote_family(v_family) where student_name = 'Zara') = 11100, 'Zara with discount and recording';
  assert (select total_cents from public.quote_family(v_family) where student_name = 'Mum') = 8100, 'Mum with discount';
  assert (select monthly_total_cents from public.billing_overview) = 29200, 'monthly total';
end $$;
reset role;
update public.enrollments e set team_id = null, team_held_until = null
  from public.students s where s.id = e.student_id and s.full_name in ('Omar', 'Mum');

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000021', true);  -- Teacher 2 (teaches Zara)
do $$ begin
  assert (select count(*) from public.quote_family((select family_id from public.students where full_name = 'Zara'))) = 0,
    'teachers do not see prices';
  assert (select count(*) from public.billing_overview) = 0, 'teachers do not see billing';
  begin
    perform public.stripe_invoice_paid('sub_D', 'in_fake', 1, 'gbp', null, null);
    raise exception 'FAIL: a user called the webhook handler';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Webhooks for family A: payment fails, grace period passes, classes pause; payment clears, classes resume.
-- Runs as the server: no signed-in user.
reset role;
select set_config('request.jwt.claim.sub', '', true);
select public.stripe_subscription_changed(
  '00000000-0000-0000-0000-0000000000a1', 'sub_A', 'active', now(), now() + interval '1 month');
select public.stripe_invoice_failed('sub_A', 'in_A1', 8000, 'gbp');
do $$ begin
  assert (select status from public.subscriptions where stripe_subscription_id = 'sub_A') = 'past_due', 'past due';
  assert (select grace_until > now() + interval '4 days' from public.subscriptions where stripe_subscription_id = 'sub_A'), '5-day grace';
  assert public.pause_overdue_families() = 0, 'not paused inside the grace period';
  update public.subscriptions set grace_until = now() - interval '1 minute' where stripe_subscription_id = 'sub_A';
  assert public.pause_overdue_families() = 1, 'paused after the grace period';
  assert (select status from public.enrollments where id = '00000000-0000-0000-0000-0000000000a4') = 'paused', 'enrollment paused';
  assert (select count(*) from public.notifications n join public.families f on f.parent_id = n.user_id
          where f.id = '00000000-0000-0000-0000-0000000000a1' and n.kind = 'billing') = 2, 'parent told twice';
end $$;
select public.stripe_invoice_paid('sub_A', 'in_A2', 8000, 'gbp', now(), now() + interval '1 month');
do $$ begin
  assert (select status from public.subscriptions where stripe_subscription_id = 'sub_A') = 'active', 'active again';
  assert (select status from public.enrollments where id = '00000000-0000-0000-0000-0000000000a4') = 'active', 'classes resume';
  assert (select count(*) from public.payments where stripe_invoice_id in ('in_A1', 'in_A2')) = 2, 'both invoices recorded';
end $$;

-- No classes before the first payment (B-013, D2): the class generator makes
-- none for a family that is not paying. (Team first, then pay is checked in
-- r2_billing_check.sql.)
do $$
declare v_zara uuid := (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Zara');
begin
  update public.subscriptions set status = 'incomplete' where stripe_subscription_id = 'sub_D';
  assert private.create_sessions(v_zara, current_date, (current_date + 60)) = 0, 'no classes for an unpaid family';
  update public.subscriptions set status = 'active' where stripe_subscription_id = 'sub_D';
end $$;

-- ---------------------------------------------------------------- video (a class for Zara starting now)
reset role;
select set_config('request.jwt.claim.sub', '', true);
update public.app_settings set value = case key when 'video_default' then '"livekit"'::jsonb else 'true'::jsonb end
 where key in ('video_livekit_enabled', 'video_default');   -- in-app video first (B-067 settings)
-- Clear Zara's team's other classes from that half hour (one class at a time per team),
-- whatever the time of day the check runs; the check's own fixed classes stay.
delete from public.class_sessions o
 using public.enrollments e join public.students s on s.id = e.student_id
 where s.full_name = 'Zara' and o.team_id = e.team_id
   and o.id::text not like '00000000-0000-0000-0000-%'
   and tstzrange(o.starts_at, o.ends_at) && tstzrange(now() + interval '-20 minutes', now() + interval '10 minutes');
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at)
select '00000000-0000-0000-0000-0000000000d5', e.id, e.team_id, now() - interval '20 minutes', now() + interval '10 minutes'
from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Zara';

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);  -- Parent D
do $$ begin
  assert (select can_join from public.class_join_info('00000000-0000-0000-0000-0000000000d5')), 'parent can join now';
  assert (select role from public.class_join_info('00000000-0000-0000-0000-0000000000d5')) = 'family', 'joins as family';
  assert (select display_name from public.class_join_info('00000000-0000-0000-0000-0000000000d5')) = 'Zara', 'shown as the learner';
  assert not (select can_join from public.class_join_info(
    (select id from public.class_sessions where status = 'scheduled' and starts_at > now() + interval '1 hour' limit 1))),
    'room closed until 10 minutes before';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000022', true);  -- QC 2
do $$ begin
  assert (select role from public.class_join_info('00000000-0000-0000-0000-0000000000d5')) = 'qc', 'QC joins as QC';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);  -- Teacher 1, other team
do $$ begin
  begin
    perform public.class_join_info('00000000-0000-0000-0000-0000000000d5');
    raise exception 'FAIL: another team joined the class';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.record_video_presence('00000000-0000-0000-0000-0000000000d5', auth.uid(), 'participant_joined', now());
    raise exception 'FAIL: a user faked presence';
  exception when insufficient_privilege then null;
  end;
end $$;

-- LiveKit webhook (server): teacher on time, learner 18 minutes late; QC never comes.
reset role;
select set_config('request.jwt.claim.sub', '', true);
select public.record_video_presence('00000000-0000-0000-0000-0000000000d5', '00000000-0000-0000-0000-000000000021',
                                    'participant_joined', now() - interval '20 minutes');
select public.record_video_presence('00000000-0000-0000-0000-0000000000d5', '00000000-0000-0000-0000-00000000000d',
                                    'participant_joined', now() - interval '2 minutes');
select public.record_video_presence('00000000-0000-0000-0000-0000000000d5', '00000000-0000-0000-0000-00000000000d',
                                    'participant_left', now());
do $$ begin
  assert (select mark from public.attendance where session_id = '00000000-0000-0000-0000-0000000000d5' and attendee = 'teacher') = 'present', 'teacher present';
  assert (select mark from public.attendance where session_id = '00000000-0000-0000-0000-0000000000d5' and attendee = 'student') = 'late', 'learner late';
  assert (select left_at is not null from public.attendance where session_id = '00000000-0000-0000-0000-0000000000d5' and attendee = 'student'), 'leave time kept';
  assert (select status from public.class_sessions where id = '00000000-0000-0000-0000-0000000000d5') = 'live', 'class is live';
  update public.class_sessions set starts_at = now() - interval '25 minutes' where id = '00000000-0000-0000-0000-0000000000d5';
  perform public.mark_no_shows();
  assert (select mark from public.attendance where session_id = '00000000-0000-0000-0000-0000000000d5' and attendee = 'qc') = 'absent', 'QC no-show';
  assert (select mark from public.attendance where session_id = '00000000-0000-0000-0000-0000000000d5' and attendee = 'student') = 'late', 'existing mark kept';
end $$;

-- ---------------------------------------------------------------- Google Meet (the default)
reset role;
select set_config('request.jwt.claim.sub', '', true);
update public.app_settings set value = case key when 'video_default' then '"google_meet"'::jsonb else 'false'::jsonb end
 where key in ('video_livekit_enabled', 'video_default');   -- back to Google Meet only
-- Clear Zara's team's other classes from that half hour (one class at a time per team),
-- whatever the time of day the check runs; the check's own fixed classes stay.
delete from public.class_sessions o
 using public.enrollments e join public.students s on s.id = e.student_id
 where s.full_name = 'Zara' and o.team_id = e.team_id
   and o.id::text not like '00000000-0000-0000-0000-%'
   and tstzrange(o.starts_at, o.ends_at) && tstzrange(now() + interval '50 minutes', now() + interval '80 minutes');
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at)
select '00000000-0000-0000-0000-0000000000d7', e.id, e.team_id, now() + interval '50 minutes', now() + interval '80 minutes'
from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Zara';

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);  -- Parent D
do $$ begin
  assert (select provider from public.class_join_info('00000000-0000-0000-0000-0000000000d7')) = 'google_meet', 'Meet by default';
  assert not (select can_join from public.class_join_info('00000000-0000-0000-0000-0000000000d7')), 'wait until the QC starts it';
  assert (select meet_url from public.class_join_info('00000000-0000-0000-0000-0000000000d7')) is null, 'no link yet';
  begin
    perform public.set_class_link('00000000-0000-0000-0000-0000000000d7', 'https://meet.google.com/abc-defg-hij');
    raise exception 'FAIL: parent set the class link';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000021', true);  -- Teacher 2 (Zara's teacher)
do $$ begin
  begin
    perform public.set_class_link('00000000-0000-0000-0000-0000000000d7', 'https://meet.google.com/abc-defg-hij');
    raise exception 'FAIL: teacher set the class link';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000022', true);  -- QC 2 (Zara's QC)
do $$ begin
  begin
    perform public.set_class_link('00000000-0000-0000-0000-0000000000d7', 'https://evil.example.com/meet');
    raise exception 'FAIL: accepted a non-Meet link';
  exception when invalid_parameter_value then null;
  end;
  -- Prepared 50 minutes ahead, from a saved room.
  insert into public.meeting_rooms (label, url) values ('Zara''s room', 'https://meet.google.com/abc-defg-hij');
  assert public.set_class_link('00000000-0000-0000-0000-0000000000d7', '  meet.google.com/abc-defg-hij ')
         = 'https://meet.google.com/abc-defg-hij', 'pasted link cleaned up';
  assert (select last_used_at is not null from public.meeting_rooms), 'saved room marked used';
  assert (select meet_url from public.upcoming_class_links(7) where session_id = '00000000-0000-0000-0000-0000000000d7')
         = 'https://meet.google.com/abc-defg-hij', 'QC sees the prepared link';
  assert (select meet_url from public.class_join_info('00000000-0000-0000-0000-0000000000d7')) is not null, 'QC can open it now';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);  -- Parent D
do $$ begin
  assert not (select can_join from public.class_join_info('00000000-0000-0000-0000-0000000000d7')), 'prepared link waits for class time';
  assert (select meet_url from public.class_join_info('00000000-0000-0000-0000-0000000000d7')) is null, 'link hidden until then';
  assert not exists (select 1 from public.notifications where kind = 'class_link'), 'nobody told yet';
  begin
    insert into public.meeting_rooms (label, url) values ('mine', 'https://meet.google.com/xyz-abcd-efg');
    raise exception 'FAIL: parent saved a meeting room';
  exception when insufficient_privilege then null;
  end;
  assert (select count(*) from public.meeting_rooms) = 0, 'parent cannot see the QC''s rooms';
end $$;

reset role;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);  -- Teacher 1
set local role authenticated;
do $$ begin
  begin
    perform public.clear_class_link('00000000-0000-0000-0000-0000000000d7');
    raise exception 'FAIL: another teacher cleared the link';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Class time comes; the QC starts it with the same link.
reset role;
select set_config('request.jwt.claim.sub', '', true);
-- Clear Zara's team's other classes from that half hour (one class at a time per team),
-- whatever the time of day the check runs; the check's own fixed classes stay.
delete from public.class_sessions o
 using public.enrollments e join public.students s on s.id = e.student_id
 where s.full_name = 'Zara' and o.team_id = e.team_id
   and o.id::text not like '00000000-0000-0000-0000-%'
   and tstzrange(o.starts_at, o.ends_at) && tstzrange(now() + interval '10 minutes', now() + interval '40 minutes');
update public.class_sessions set starts_at = now() + interval '10 minutes', ends_at = now() + interval '40 minutes'
 where id = '00000000-0000-0000-0000-0000000000d7';
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000022', true);  -- QC 2
select public.set_class_link('00000000-0000-0000-0000-0000000000d7', 'https://meet.google.com/abc-defg-hij');

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);  -- Parent D
do $$ begin
  assert (select can_join from public.class_join_info('00000000-0000-0000-0000-0000000000d7')), 'parent can join now';
  assert (select meet_url from public.class_join_info('00000000-0000-0000-0000-0000000000d7')) = 'https://meet.google.com/abc-defg-hij', 'gets the link';
  assert exists (select 1 from public.notifications where kind = 'class_link'), 'parent told the class started';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000ad', true);  -- Admin
do $$ begin
  assert (select role from public.class_join_info('00000000-0000-0000-0000-0000000000d7')) = 'observer', 'admin joins as observer';
  assert (select can_join from public.class_join_info('00000000-0000-0000-0000-0000000000d7')), 'admin can join';
  assert public.mark_no_shows() = 0, 'no automatic absences with Meet';
  -- Admin assigns Teacher and QC.
  begin
    perform public.admin_update_team((select team_id from public.class_sessions where id = '00000000-0000-0000-0000-0000000000d7'),
                                     null, '00000000-0000-0000-0000-000000000011', '00000000-0000-0000-0000-000000000022');
    raise exception 'FAIL: moved a female-teacher learner to a male teacher';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.admin_update_team((select team_id from public.class_sessions where id = '00000000-0000-0000-0000-0000000000d7'),
                                     null, '00000000-0000-0000-0000-000000000022', '00000000-0000-0000-0000-000000000021');
    raise exception 'FAIL: QC set as teacher';
  exception when invalid_parameter_value then null;
  end;
  -- Zara asked for a female QC too: a male QC is refused (B-005).
  begin
    perform public.admin_update_team((select team_id from public.class_sessions where id = '00000000-0000-0000-0000-0000000000d7'),
                                     'Team Two', '00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000012');
    raise exception 'FAIL: moved a female-QC learner to a male QC';
  exception when invalid_parameter_value then null;
  end;
  perform public.admin_update_team((select team_id from public.class_sessions where id = '00000000-0000-0000-0000-0000000000d7'),
                                   'Team Two', '00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000022');
  assert (select qc_id from public.team_overview where name = 'Team Two') = '00000000-0000-0000-0000-000000000022', 'team renamed, same female staff';
  perform public.admin_update_team((select id from public.teams where name = 'Team Two'),
                                   'Team 2', '00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000022');
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);  -- Coordinator
do $$ begin
  begin
    perform public.admin_update_team((select id from public.teams where name = 'Team 2'), null,
                                     '00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000022');
    raise exception 'FAIL: coordinator reassigned a team';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------- admin and payroll
reset role;
select set_config('request.jwt.claim.sub', '', true);
update public.staff_profiles set pay_type = 'per_class', pay_rate_cents = 500 where user_id = '00000000-0000-0000-0000-000000000021';
update public.staff_profiles set pay_type = 'monthly', pay_rate_cents = 10000 where user_id = '00000000-0000-0000-0000-000000000022';

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);  -- Coordinator
do $$ begin
  assert (public.admin_dashboard() ->> 'active_learners')::int >= 2, 'dashboard counts learners';
  assert jsonb_array_length(public.admin_dashboard() -> 'free_capacity') >= 1, 'capacity per shift and gender';
  assert (select count(*) from public.staff_directory) = 4, 'office sees staff directory';
  assert (select learners from public.team_overview where name = 'Team 2') >= 1, 'team load';
  begin
    perform public.build_payroll(now()::date);
    raise exception 'FAIL: coordinator built payroll';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
-- Coordinators manage staff but cannot change pay.
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);  -- Coordinator
do $$ begin
  begin
    update public.staff_profiles set pay_rate_cents = 99999 where user_id = '00000000-0000-0000-0000-000000000022';
    raise exception 'FAIL: coordinator changed pay';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.set_staff_pay('00000000-0000-0000-0000-000000000022', 'monthly', 99999);
    raise exception 'FAIL: coordinator set pay';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000ad', true);  -- Admin
do $$
declare v_month date := date_trunc('month', now())::date; v_adj uuid;
begin
  perform public.build_payroll(v_month);
  -- Teacher 2 was present in the live class (d5) this month: 1 class x 5.00
  assert (select classes_taken from public.payroll_sheet where full_name = 'Teacher 2' and month = v_month) = 1, 'teacher 2 classes';
  assert (select amount_cents from public.payroll_sheet where full_name = 'Teacher 2' and month = v_month) = 500, 'per-class pay';
  -- QC 2 was absent there with no makeup: 100.00 less 100.00 / 220 = 99.55 (academy default)
  assert (select absences from public.payroll_sheet where full_name = 'QC 2' and month = v_month) = 1, 'QC 2 absence';
  assert (select amount_cents from public.payroll_sheet where full_name = 'QC 2' and month = v_month) = 9955, 'monthly pay less absences';

  -- Per-person rule: QC 2's absences are deducted as salary / 20.
  perform public.set_staff_pay('00000000-0000-0000-0000-000000000022', 'monthly', 10000, 20, null);
  perform public.build_payroll(v_month);
  assert (select amount_cents from public.payroll_sheet where full_name = 'QC 2' and month = v_month) = 9500, 'own divisor';
  -- Or a fixed amount per absence.
  perform public.set_staff_pay('00000000-0000-0000-0000-000000000022', 'monthly', 10000, null, 300);
  -- And a one-off bonus for the month, kept across rebuilds.
  v_adj := public.add_pay_adjustment(v_month, '00000000-0000-0000-0000-000000000022', 1500, 'Covered extra classes');
  perform public.build_payroll(v_month);
  assert (select amount_cents from public.payroll_sheet where full_name = 'QC 2' and month = v_month) = 11200, 'fixed deduction plus bonus';
  assert (select (base_cents, deduction_cents, adjustment_cents) from public.payroll_sheet
           where full_name = 'QC 2' and month = v_month) = (10000, 300, 1500), 'breakdown shown';
  perform public.remove_pay_adjustment(v_adj);
  perform public.build_payroll(v_month);
  assert (select amount_cents from public.payroll_sheet where full_name = 'QC 2' and month = v_month) = 9700, 'bonus removed';
  v_adj := public.add_pay_adjustment(v_month, '00000000-0000-0000-0000-000000000022', 200, 'Eid gift');
  perform public.build_payroll(v_month);

  -- Approval waits for every team's attendance sheet; the Admin can override.
  begin
    perform public.approve_payroll(v_month);
    raise exception 'FAIL: approved without attendance sheets';
  exception when invalid_parameter_value then null;
  end;
  perform public.approve_payroll(v_month, 'Approving before the sheets for the check');
  begin
    perform public.build_payroll(v_month);
    raise exception 'FAIL: rebuilt an approved payroll';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.add_pay_adjustment(v_month, '00000000-0000-0000-0000-000000000022', 100, 'Too late');
    raise exception 'FAIL: adjusted an approved month';
  exception when invalid_parameter_value then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000021', true);  -- Teacher 2
do $$ begin
  assert (select count(*) from public.payroll_sheet) = 1, 'staff see only their own pay';
  assert (select run_status from public.payroll_sheet) = 'approved', 'and its status';
  assert (select array_agg(full_name) from public.staff_directory) = array['Teacher 2'], 'staff see only themselves in the directory';
  begin
    perform public.admin_dashboard();
    raise exception 'FAIL: teacher opened the dashboard';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------- learners with their own login
reset role;
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000e1', 'zara1234@learners.test', '{"full_name":"zara1234"}');
do $$
declare v_zara uuid := (select id from public.students where full_name = 'Zara');
begin
  begin
    perform public.link_learner_login('00000000-0000-0000-0000-00000000000a', v_zara,
                                      '00000000-0000-0000-0000-0000000000e1', 'zara1234');
    raise exception 'FAIL: parent A linked parent D''s learner';
  exception when insufficient_privilege then null;
  end;
  perform public.link_learner_login('00000000-0000-0000-0000-00000000000d', v_zara,
                                    '00000000-0000-0000-0000-0000000000e1', 'zara1234');
  assert (select role from public.profiles where id = '00000000-0000-0000-0000-0000000000e1') = 'learner', 'learner role';
end $$;

-- Up to 5 learners per family: D has Zara, Omar and Mum.
do $$
declare v_family uuid := (select id from public.families where parent_id = '00000000-0000-0000-0000-00000000000d');
begin
  insert into public.students (family_id, full_name, category, course) values
    (v_family, 'Child 4', 'child', 'noorani_qaida'), (v_family, 'Child 5', 'child', 'noorani_qaida');
  begin
    insert into public.students (family_id, full_name, category, course) values (v_family, 'Child 6', 'child', 'noorani_qaida');
    raise exception 'FAIL: sixth learner added';
  exception when invalid_parameter_value then null;
  end;
  delete from public.students where full_name in ('Child 4', 'Child 5');
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);  -- Parent D
do $$ begin
  assert (select has_login from public.learner_logins where full_name = 'Zara'), 'parent sees Zara has a login';
  assert (select login_username from public.learner_logins where full_name = 'Zara') = 'zara1234', 'and the username';
  begin
    update public.students set user_id = '00000000-0000-0000-0000-00000000000a' where full_name = 'Omar';
    raise exception 'FAIL: parent linked a login by hand';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000e1', true);  -- Zara herself
do $$ begin
  assert (select array_agg(full_name) from public.students) = array['Zara'], 'learner sees only herself';
  assert (select full_name from public.my_learner_profile) = 'Zara', 'own profile';
  assert (select count(*) from public.class_sessions) >= 1, 'learner sees her classes';
  assert not exists (select 1 from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
                     join public.students s on s.id = e.student_id where s.full_name <> 'Zara'), 'only her classes';
  assert (select role from public.class_join_info('00000000-0000-0000-0000-0000000000d5')) = 'family', 'joins her class';
  assert (select can_join from public.class_join_info('00000000-0000-0000-0000-0000000000d7')), 'learner can join the Meet class';
  assert (select display_name from public.class_join_info('00000000-0000-0000-0000-0000000000d5')) = 'Zara', 'as herself';
  assert (select count(*) from public.families) = 0, 'no family or billing details';
  assert (select count(*) from public.billing_overview) = 0, 'no billing';
  -- Chat: her own learner's thread, with her parent, Teacher and QC.
  assert (select count(*) from public.chat_threads) = 1, 'only her own chat thread';
  assert public.open_chat((select id from public.students where full_name = 'Zara'))
         = (select id from public.chat_threads), 'opens her thread';
  insert into public.chat_messages (thread_id, sender_id, body)
  values ((select id from public.chat_threads), auth.uid(), 'Ustadha, I finished my homework.');
  assert (select count(*) from public.chat_participants((select id from public.chat_threads))) = 4, 'learner joins the thread';
  assert (select count(*) from public.chat_inbox) = 1, 'her inbox has her thread';
  assert (select count(*) from public.payments) = 0, 'no payments';
  assert (select count(*) from public.profiles where role = 'teacher') >= 1, 'sees her teacher''s name';
  update public.students set full_name = 'Hacked' where full_name = 'Zara';
  assert (select full_name from public.students) = 'Zara', 'learner cannot edit learner records';
  begin
    perform public.submit_onboarding('GB', 'Europe/London', null, '[{"full_name":"X","category":"child","age":8,"gender":"female","course":"noorani_qaida","plan_minutes":30,"teacher_gender":"female","slot_ids":[]}]'::jsonb);
    raise exception 'FAIL: learner did onboarding';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.change_class_time((select id from public.enrollments limit 1), (select id from public.slots limit 1));
    raise exception 'FAIL: learner changed class time';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
do $$ begin
  perform public.record_video_presence('00000000-0000-0000-0000-0000000000d5', '00000000-0000-0000-0000-0000000000e1',
                                       'participant_joined', now());
  assert (select joined_at is not null from public.attendance
           where session_id = '00000000-0000-0000-0000-0000000000d5' and attendee = 'student'), 'learner join recorded';
end $$;


-- ---------------------------------------------------------------- Teacher: accept, check in, learner chat
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000021', true);  -- Teacher 2
do $$
declare v_at timestamptz;
begin
  assert (select count(*) from public.notifications where kind = 'chat' and body like 'Ustadha, I finished%') = 1,
         'Teacher notified of the learner''s message';
  v_at := public.accept_class('00000000-0000-0000-0000-0000000000d5');
  assert v_at is not null, 'accepted';
  assert public.accept_class('00000000-0000-0000-0000-0000000000d5') = v_at, 'accepting twice keeps the first time';
  assert public.check_in('00000000-0000-0000-0000-0000000000d5') is not null, 'teacher checked in';
  perform public.check_in('00000000-0000-0000-0000-0000000000d5');
  assert (select joins from public.class_checkins where user_id = auth.uid()) = 2, 'second join counted';
  assert (select role from public.class_checkins where user_id = auth.uid()) = 'teacher', 'as the teacher';
end $$;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000022', true);  -- QC 2
do $$ begin
  begin
    perform public.accept_class('00000000-0000-0000-0000-0000000000d5');
    raise exception 'FAIL: QC accepted for the teacher';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);  -- Teacher 1
do $$ begin
  begin
    perform public.accept_class('00000000-0000-0000-0000-0000000000d5');
    raise exception 'FAIL: another team''s teacher accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.check_in('00000000-0000-0000-0000-0000000000d5');
    raise exception 'FAIL: checked in to another team''s class';
  exception when insufficient_privilege then null;
  end;
  assert (select count(*) from public.class_checkins) = 0, 'other teams see no check-ins';
end $$;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000e1', true);  -- Zara
do $$ begin
  perform public.check_in('00000000-0000-0000-0000-0000000000d5');
  assert (select role from public.class_checkins where user_id = auth.uid()) = 'learner', 'learner check-in';
end $$;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);  -- Parent D
do $$ begin
  assert (select count(*) from public.notifications where kind = 'chat' and body like 'Ustadha, I finished%') = 1,
         'parent sees the learner wrote';
  assert (select count(*) from public.class_checkins) = 2, 'parent sees who joined';
end $$;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);  -- Coordinator
do $$
declare r record;
begin
  select * into r from public.class_monitor(now() - interval '1 hour', now() + interval '1 hour')
   where session_id = '00000000-0000-0000-0000-0000000000d5';
  assert r.teacher_accepted_at is not null, 'monitor shows the accept';
  assert r.teacher_checkin_at is not null, 'and the teacher''s join';
  assert r.student_checkin_at is not null, 'and the learner''s join';
end $$;

-- ---------------------------------------------------------------- QC workspace (Aisha, Team 1, QC 1)
-- A week of last month: three classes and an assessment for Aisha. (R4-5:
-- only a month that has ended can be submitted, so the week is the one that
-- holds the day 10 days before this month starts: Monday to Thursday are
-- always in last month.)
reset role;
select set_config('request.jwt.claim.sub', '', true);
create temp table wk as select date_trunc('week', date_trunc('month', now()) - interval '10 days')::date as monday;
grant select on wk to authenticated;
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, is_assessment)
select x.id::uuid, '00000000-0000-0000-0000-0000000000a4', '00000000-0000-0000-0000-0000000000f1',
       (wk.monday + x.d)::timestamp at time zone 'UTC' + interval '16 hours',
       (wk.monday + x.d)::timestamp at time zone 'UTC' + interval '16 hours 30 minutes', x.assess
from wk, (values ('00000000-0000-0000-0000-0000000000e1', 0, true), ('00000000-0000-0000-0000-0000000000e2', 1, false),
                 ('00000000-0000-0000-0000-0000000000e3', 2, false), ('00000000-0000-0000-0000-0000000000e4', 3, false)) x(id, d, assess);

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);  -- Teacher 1
do $$ begin
  begin
    perform public.record_attendance('00000000-0000-0000-0000-0000000000e2', 'student', 'present');
    raise exception 'FAIL: teacher used the QC attendance sheet';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.save_assessment('00000000-0000-0000-0000-0000000000e1', '{"letters": 3}', null, 'Beginner', null, null, null, null, true);
    raise exception 'FAIL: teacher sent the assessment';
  exception when insufficient_privilege then null;
  end;
end $$;
select public.save_lesson_log('00000000-0000-0000-0000-0000000000e2', 'Qaida lesson 8', 'page 16', 'page 17', null, 'Read page 17', null);

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);  -- QC 1
do $$
declare v_month date := date_trunc('month', (select monday from wk))::date;
begin
  -- Assessment: scores 1 to 5, not visible to the family until sent.
  begin
    perform public.save_assessment('00000000-0000-0000-0000-0000000000e2', '{"letters": 3}', null, 'x', null, null, null, null, false);
    raise exception 'FAIL: assessment on a normal class';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.save_assessment('00000000-0000-0000-0000-0000000000e1', '{"letters": 7}', null, 'x', null, null, null, null, false);
    raise exception 'FAIL: score out of range';
  exception when invalid_parameter_value then null;
  end;
  perform public.save_assessment('00000000-0000-0000-0000-0000000000e1',
    '{"letters": 4, "makharij": 3, "harakat": 3, "fluency": 2, "tajweed": 1}', 'noorani_qaida', 'Developing reader',
    'Qaida lesson 8', 'Knows all letters', 'Joining letters', 'A good start.', false);

  -- Attendance with join and leave times; the Teacher only gets a mark.
  begin
    perform public.record_attendance('00000000-0000-0000-0000-0000000000e2', 'student', 'present',
                                     now(), now() - interval '1 hour');
    raise exception 'FAIL: left before joining';
  exception when invalid_parameter_value then null;
  end;
  perform public.record_attendance('00000000-0000-0000-0000-0000000000e2', 'student', 'late',
    ((select monday from wk) + 1)::timestamp at time zone 'UTC' + interval '16 hours 7 minutes',
    ((select monday from wk) + 1)::timestamp at time zone 'UTC' + interval '16 hours 30 minutes');
  perform public.record_attendance('00000000-0000-0000-0000-0000000000e2', 'teacher', 'present');
  perform public.send_class_report('00000000-0000-0000-0000-0000000000e2', 'Good effort.', 23, 4, 3, 5, 'partly');
  assert (select recitation from public.class_reports where session_id = '00000000-0000-0000-0000-0000000000e2') = 4, 'ratings saved';
  assert (select extract(minute from student_joined_at) from public.class_reports
          where session_id = '00000000-0000-0000-0000-0000000000e2') = 7, 'join time saved';
  assert (select qc_name from public.class_reports where session_id = '00000000-0000-0000-0000-0000000000e2') = 'QC 1', 'names for the PDF';
  perform public.record_attendance('00000000-0000-0000-0000-0000000000e3', 'student', 'absent', now(), now());
  assert (select student_joined_at from public.class_reports where session_id = '00000000-0000-0000-0000-0000000000e3') is null,
    'no times for an absent learner';

  -- The month cannot be submitted while classes lack attendance.
  assert (select unmarked from public.attendance_month_status(v_month) where team_name = 'Team 1') >= 2, 'two classes unmarked';
  begin
    perform public.submit_attendance_month('00000000-0000-0000-0000-0000000000f1', v_month);
    raise exception 'FAIL: submitted with gaps';
  exception when invalid_parameter_value then null;
  end;
  perform public.record_attendance('00000000-0000-0000-0000-0000000000e1', 'student', 'present');
  perform public.record_attendance('00000000-0000-0000-0000-0000000000e4', 'student', 'present');
  perform public.record_attendance(cs.id, 'student', 'present')
  from public.class_sessions cs
  where cs.team_id = '00000000-0000-0000-0000-0000000000f1' and cs.starts_at < now()
    and cs.starts_at >= v_month and cs.status not in ('cancelled', 'rescheduled')
    and not exists (select 1 from public.attendance a where a.session_id = cs.id and a.attendee = 'student');
  begin
    perform public.submit_attendance_month('00000000-0000-0000-0000-0000000000f2', v_month);
    raise exception 'FAIL: submitted another team''s month';
  exception when insufficient_privilege then null;
  end;
  perform public.submit_attendance_month('00000000-0000-0000-0000-0000000000f1', v_month);
  assert (select submitted_at from public.attendance_month_status(v_month) where team_name = 'Team 1') is not null, 'submitted';
  begin
    perform public.record_attendance('00000000-0000-0000-0000-0000000000e4', 'student', 'late');
    raise exception 'FAIL: changed a submitted month';
  exception when insufficient_privilege then null;
  end;

  -- Weekly report from the week's numbers.
  assert (select attended from public.weekly_report_stats('00000000-0000-0000-0000-0000000000a2', (select monday from wk))) = 3,
    'three of four attended';
  begin
    perform public.send_weekly_report('00000000-0000-0000-0000-0000000000a2', (select monday from wk) + 1, 'x', null);
    raise exception 'FAIL: week not on a Monday';
  exception when invalid_parameter_value then null;
  end;
  perform public.send_weekly_report('00000000-0000-0000-0000-0000000000a2', (select monday from wk),
    'Aisha came to 3 of 4 classes and is joining letters well.', 'Finish Qaida lesson 9');
  assert (select covered[1] from public.weekly_report_list) = 'Qaida lesson 8, page 16 to page 17', 'lessons listed';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);  -- Parent A
do $$ begin
  assert (select count(*) from public.assessments) = 0, 'draft assessment hidden from the family';
  assert (select count(*) from public.weekly_report_list where sent_at is not null) = 1, 'parent sees the weekly report';
  assert exists (select 1 from public.notifications where kind = 'weekly_report'), 'parent told about the weekly report';
  perform public.mark_weekly_report_read((select id from public.weekly_report_list limit 1));
  assert (select read_at from public.weekly_report_list limit 1) is not null, 'read';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);  -- QC 1
select public.save_assessment('00000000-0000-0000-0000-0000000000e1',
  '{"letters": 4, "makharij": 3, "harakat": 3, "fluency": 2, "tajweed": 1}', 'noorani_qaida', 'Developing reader',
  'Qaida lesson 8', 'Knows all letters', 'Joining letters', 'A good start.', true);

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);  -- Parent A
do $$
declare v_req uuid;
begin
  assert (select recommended_level from public.assessment_list) = 'Developing reader', 'parent sees the sent assessment';
  assert (select level from public.students where full_name = 'Aisha') = 'Developing reader', 'learner level updated';
  assert exists (select 1 from public.notifications where kind = 'assessment'), 'parent told about the assessment';

  -- Complaint: QC acknowledges, the family sees the public timeline only.
  v_req := public.raise_complaint('00000000-0000-0000-0000-0000000000a2', 'The teacher joined late twice.', null, 'teacher');
  assert (select level from public.request_inbox where id = v_req) = 1, 'starts with the QC';
  assert (select due_at from public.request_inbox where id = v_req) > now() + interval '47 hours', 'deadline set';
  perform set_config('test.req', v_req::text, true);
  begin
    perform public.request_action(v_req, 'resolve', 'done');
    raise exception 'FAIL: parent resolved their own complaint';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);  -- QC 1
do $$
declare v_req uuid := current_setting('test.req')::uuid;
begin
  assert exists (select 1 from public.notifications where kind = 'complaint' and data ->> 'request_id' = v_req::text), 'QC told';
  perform public.request_action(v_req, 'acknowledge', null);
  perform public.request_action(v_req, 'note', 'Teacher had a power cut both days.');
  begin
    perform public.request_action(v_req, 'escalate', '');
    raise exception 'FAIL: escalated without a reason';
  exception when invalid_parameter_value then null;
  end;
  perform public.request_action(v_req, 'escalate', 'Needs a teacher change.');
  assert (select level from public.request_inbox where id = v_req) = 2, 'with the Coordinator';
  begin
    perform public.request_action(v_req, 'resolve', 'Sorted.');
    raise exception 'FAIL: QC resolved after escalating';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);  -- Coordinator
do $$
declare v_req uuid := current_setting('test.req')::uuid;
begin
  assert exists (select 1 from public.notifications where kind = 'complaint' and data ->> 'request_id' = v_req::text), 'coordinator told';
  perform public.request_action(v_req, 'resolve', 'We moved Aisha to an earlier time with a backup teacher.');
  assert (select status from public.request_inbox where id = v_req) = 'resolved', 'resolved';
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);  -- Parent A
do $$
declare v_req uuid := current_setting('test.req')::uuid;
begin
  assert (select count(*) from public.request_events where request_id = v_req and action = 'note') = 0, 'staff notes hidden';
  assert (select count(*) from public.request_events where request_id = v_req) = 4, 'raised, acknowledged, escalated, resolved';
  perform public.reopen_request(v_req, 'Still late this week.');
  assert (select level from public.request_inbox where id = v_req) = 3, 'reopened goes to the Admin';
end $$;


-- ---------------------------------------------------------------- office oversight of QCs
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);  -- QC 1
do $$ begin
  begin
    perform * from public.class_monitor(now() - interval '30 days', now());
    raise exception 'FAIL: QC used the office monitor';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.nudge_qc('00000000-0000-0000-0000-0000000000f2', 'hi');
    raise exception 'FAIL: QC sent an office reminder';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c0', true);  -- Coordinator
do $$
declare v_monday date := (select monday from wk);
begin
  assert (select count(*) from public.class_monitor(v_monday::timestamptz, v_monday + 7)
          where team_name = 'Team 1') = 4, 'monitor lists last week''s classes';
  assert (select report_sent_at from public.class_monitor(v_monday::timestamptz, v_monday + 7)
          where session_id = '00000000-0000-0000-0000-0000000000e2') is not null, 'monitor shows the sent report';
  assert (select classes from public.qc_scorecard(v_monday, v_monday + 6) where team_name = 'Team 1') = 4, 'scorecard classes';
  assert (select attendance_marked from public.qc_scorecard(v_monday, v_monday + 6) where team_name = 'Team 1') = 4, 'all marked';
  assert (select reports_sent from public.qc_scorecard(v_monday, v_monday + 6) where team_name = 'Team 1') = 1, 'one daily report';
  assert (select reports_overdue from public.qc_scorecard(v_monday, v_monday + 6) where team_name = 'Team 1') = 2, 'two overdue';
  assert (select weekly_sent from public.qc_scorecard(v_monday, v_monday + 6) where team_name = 'Team 1') = 1, 'weekly sent';
  assert (select qc_name from public.qc_scorecard(v_monday, v_monday + 6) where team_name = 'Team 1') = 'QC 1', 'QC named';
  perform public.nudge_qc('00000000-0000-0000-0000-0000000000f1', 'Two daily reports are overdue.');
end $$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);  -- QC 1
do $$ begin
  assert exists (select 1 from public.notifications where kind = 'reminder' and body = 'Two daily reports are overdue.'), 'QC got the reminder';
end $$;

-- Overdue complaints move up by themselves.
reset role;
select set_config('request.jwt.claim.sub', '', true);
update public.requests set level = 1, status = 'open', due_at = now() - interval '1 minute'
 where id = current_setting('test.req')::uuid;
do $$ begin
  assert public.escalate_overdue_requests() = 1, 'one overdue complaint escalated';
  assert (select level from public.requests where id = current_setting('test.req')::uuid) = 2, 'moved to level 2';
end $$;

-- ---------------------------------------------------------------- notifications and privacy
reset role;
select set_config('request.jwt.claim.sub', '', true);
-- (Zara's Meet class above is over by now.)
update public.class_sessions set starts_at = now() - interval '3 hours', ends_at = now() - interval '150 minutes'
 where id = '00000000-0000-0000-0000-0000000000d7';
-- Clear Zara's team's other classes from that half hour (one class at a time per team),
-- whatever the time of day the check runs; the check's own fixed classes stay.
delete from public.class_sessions o
 using public.enrollments e join public.students s on s.id = e.student_id
 where s.full_name = 'Zara' and o.team_id = e.team_id
   and o.id::text not like '00000000-0000-0000-0000-%'
   and tstzrange(o.starts_at, o.ends_at) && tstzrange(now() + interval '12 minutes', now() + interval '42 minutes');
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at)
select '00000000-0000-0000-0000-0000000000d6', e.id, e.team_id, now() + interval '12 minutes', now() + interval '42 minutes'
from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Zara';
do $$ begin
  perform public.queue_class_reminders();
  assert (select count(*) from public.notifications where kind = 'class_reminder'
           and data ->> 'session_id' = '00000000-0000-0000-0000-0000000000d6') = 4, 'family, learner, teacher and QC reminded';
  assert public.queue_class_reminders() = 0, 'reminded once only';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);  -- Parent D
do $$ begin
  perform public.register_device('fcm-token-parent-d-0000000000000000', 'android');
  assert (select count(*) from public.device_tokens) = 1, 'own token saved';
  assert (select count(*) from public.notifications where kind = 'class_reminder') = 1, 'parent sees only their reminder';
  perform public.mark_all_notifications_read();
  assert (select count(*) from public.notifications where read_at is null) = 0, 'all read';
  assert jsonb_array_length(public.export_my_data() -> 'learners') >= 1, 'export has learners';
  assert (public.export_my_data() -> 'learners') @> '[{"full_name": "Zara"}]', 'export has Zara';
  begin
    perform * from public.claim_pushes(10);
    raise exception 'FAIL: parent claimed pushes';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.erase_parent('00000000-0000-0000-0000-00000000000a');
    raise exception 'FAIL: parent erased another family';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Same phone, another account signs in: the token moves.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);  -- Parent A
do $$ begin
  perform public.register_device('fcm-token-parent-d-0000000000000000', 'android');
  assert (select count(*) from public.device_tokens) = 1, 'token now belongs to parent A';
  assert (public.export_my_data() -> 'learners') @> '[{"full_name": "Aisha"}]', 'parent A exports their own';
  assert not (public.export_my_data() -> 'learners') @> '[{"full_name": "Zara"}]', 'and not parent D''s';
end $$;

reset role;
select set_config('request.jwt.claim.sub', '', true);
do $$
declare v_rows int;
begin
  update public.device_tokens set user_id = '00000000-0000-0000-0000-00000000000d';
  select count(*) into v_rows from public.claim_pushes(500) where token = 'fcm-token-parent-d-0000000000000000';
  assert v_rows >= 1, 'parent D''s reminder goes to the phone';
  assert (select count(*) from public.claim_pushes(500)) = 0, 'each notice is pushed once';
  perform public.drop_device_token('fcm-token-parent-d-0000000000000000');
  begin
    perform public.erase_parent('00000000-0000-0000-0000-000000000021');
    raise exception 'FAIL: erased a teacher';
  exception when insufficient_privilege then null;
  end;
  perform public.erase_parent('00000000-0000-0000-0000-00000000000d');
  assert not exists (select 1 from public.families where parent_id = '00000000-0000-0000-0000-00000000000d'), 'family erased';
  assert not exists (select 1 from public.students where full_name = 'Zara'), 'learners erased';
  delete from auth.users where id = '00000000-0000-0000-0000-00000000000d';
  assert not exists (select 1 from public.profiles where id = '00000000-0000-0000-0000-00000000000d'), 'login and profile gone';
end $$;

-- QA-R2-08: signed-out callers (anon) may run only companion_settings() and donation_catalog()
-- (Explore Islam free, the guest Donate page) and the guest Scholars browse (scholar_settings,
-- guest_scholars, guest_scholar_slots). "revoke ... from anon" alone is not enough: anon
-- also runs what PUBLIC may, so functions revoke from public and anon.
reset role;
do $$
declare v text;
begin
  select string_agg(p.oid::regprocedure::text, ', ' order by p.proname) into v
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private') and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype
    and has_function_privilege('anon', p.oid, 'execute')
    and (n.nspname = 'public' or has_schema_privilege('anon', n.oid, 'usage'))
    and p.oid not in ('public.companion_settings()'::regprocedure,
                      -- The Donate page for guests (donations v2): funds and gateways on, no gifts.
                      'public.donation_catalog()'::regprocedure,
                      'public.scholar_settings()'::regprocedure,
                      'public.guest_scholars()'::regprocedure,
                      'public.guest_scholar_slots(uuid, timestamptz, timestamptz)'::regprocedure)
    and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  if v is not null then
    raise exception 'FAIL: anon can execute %', v;
  end if;
end $$;

reset role;
select 'ALL ACCESS CHECKS PASSED' as result;
rollback;
