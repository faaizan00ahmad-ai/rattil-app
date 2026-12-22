-- Round 2 billing and pay items, on top of supabase/demo_people.sql, in a
-- transaction that rolls back.
--   B-013 team first, then pay: a 48-hour hold, no classes before payment;
--   B-014 waiting learners are not charged; first payment pro rata, in the
--         family's time zone, at month ends and around clock changes;
--   B-015 payroll and history follow who actually taught each class;
--   B-016 cancel at the end of the period (Stripe's cancel_at);
--   B-017 the payment summary is agreed before checkout (contract_summary);
--   B-018 notices: renewal in 7 days, price change, cancellation, failed payment;
--   B-020 express start or start after 14 days (GB, IE);
--   B-021 cooling-off refund and the Admin's refunds.
begin;

create temp table r2_ids (k text primary key, val uuid);
grant all on r2_ids to public;

-- Fixtures (as the owner). Two new families who have not paid: Layla (GB,
-- Adam) and Niamh (IE, Yahya). A second male Teacher, Kareem.
insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-4000-8000-0000000002b9', 'layla.r2@example.test', '{"full_name": "Layla Hassan"}'),
  ('d0000000-0000-4000-8000-0000000002b8', 'niamh.r2@example.test', '{"full_name": "Niamh Byrne"}'),
  ('d0000000-0000-4000-8000-000000000029', 'kareem.r2@example.test', '{"full_name": "Ustadh Kareem"}');
update public.profiles set role = 'teacher' where id = 'd0000000-0000-4000-8000-000000000029';
insert into public.staff_profiles (user_id, gender, languages, pay_type, pay_rate_cents)
values ('d0000000-0000-4000-8000-000000000029', 'male', '{English}', 'monthly', 25000);
insert into r2_ids
select 'slot' || to_char(sl.start_time, 'HH24'), sl.id
from public.slots sl join public.shifts sh on sh.id = sl.shift_id where sh.region = 'uk_ie';

-- ================================================================ B-013, B-014, B-017, B-020
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000002b9', true);
select public.submit_onboarding('GB', 'Europe/London', null, jsonb_build_array(
  jsonb_build_object('full_name', 'Adam', 'category', 'child', 'age', 8, 'gender', 'male', 'course', 'noorani_qaida',
    'class_minutes', 30, 'teacher_gender', 'male', 'qc_gender', 'male',
    'preferred_slot_id', (select val from r2_ids where k = 'slot16')),
  jsonb_build_object('full_name', 'Sara', 'category', 'child', 'age', 6, 'gender', 'female', 'course', 'noorani_qaida',
    'class_minutes', 30, 'teacher_gender', 'female', 'qc_gender', 'female')), '["data_processing"]', 'test');
do $$
declare v_family uuid := (select id from public.families where parent_id = auth.uid());
begin
  assert (select count(*) from public.quote_family(v_family)) = 0, 'B-014: waiting learners are not charged';
  assert jsonb_array_length(public.checkout_plan(v_family) -> 'lines') = 0, 'nothing to pay yet';
  begin
    perform public.agree_to_pay(true, 'test');
    raise exception 'FAIL: agreed to pay with no team';
  exception when invalid_parameter_value then
    assert sqlerrm = 'We will tell you when your team is ready', sqlerrm;
  end;
end $$;
reset role;
insert into r2_ids values
  ('layla_family', (select id from public.families where parent_id = 'd0000000-0000-4000-8000-0000000002b9')),
  ('adam', (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Adam')),
  ('sara', (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Sara'));

-- The Coordinator confirms Team Bilal at 16:00 for Adam: held, no classes.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
do $$
declare
  v_adam uuid := (select val from r2_ids where k = 'adam');
  v_slot uuid := (select val from r2_ids where k = 'slot16');
  v_zaid uuid := 'd0000000-0000-4000-8000-000000000eb2';
begin
  assert (select paid from public.allotment_queue where enrollment_id = v_adam) = false, 'queue shows not paid';
  assert (select count(*) from public.suggest_teams(v_zaid, v_slot) where team_id = 'd0000000-0000-4000-8000-0000000000f2') = 1,
    'fixture: Team Bilal free at 16:00';
  assert public.confirm_allotment(v_adam, 'd0000000-0000-4000-8000-0000000000f2', v_slot) = 0, 'a hold makes no classes';
  assert (select status from public.enrollments where id = v_adam) = 'awaiting_team', 'still waiting for payment';
  assert (select team_held_until between now() + interval '47 hours' and now() + interval '49 hours'
          from public.enrollments where id = v_adam), '48-hour hold';
  assert (select count(*) from public.class_sessions where enrollment_id = v_adam) = 0, 'no classes before payment';
  assert not exists (select 1 from public.allotment_queue where enrollment_id = v_adam), 'held learner leaves the queue';
  assert exists (select 1 from public.allotment_holds where enrollment_id = v_adam), 'office sees the hold';
  assert (select count(*) from public.suggest_teams(v_zaid, v_slot) where team_id = 'd0000000-0000-4000-8000-0000000000f2') = 0,
    'a held seat is taken';
  begin
    perform public.confirm_allotment(v_adam, 'd0000000-0000-4000-8000-0000000000f2', v_slot);
    raise exception 'FAIL: confirmed twice';
  exception when invalid_parameter_value then null;
  end;
end $$;

-- The parent is told, and is charged for Adam only.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000002b9', true);
do $$
declare v_family uuid := (select id from public.families where parent_id = auth.uid()); v jsonb;
begin
  assert exists (select 1 from public.notifications where user_id = auth.uid() and title = 'Your team is ready. Pay to start'),
    'parent told the team is ready';
  assert (select array_agg(student_name) from public.quote_family(v_family)) = array['Adam'], 'only the held learner is charged';
  assert (select team_held_until from public.my_learners where full_name = 'Adam') is not null, 'Account shows the hold';
  assert (select team_held_until from public.my_learners where full_name = 'Sara') is null, 'Sara still waiting';
  v := public.checkout_plan(v_family);
  assert jsonb_array_length(v -> 'lines') = 1 and (v ->> 'monthly_cents')::int = 8000, 'plan: Adam at 80.00';
  assert (v ->> 'cooling_off')::boolean, 'GB has cooling-off';
  assert (v ->> 'hold_until') is not null, 'plan carries the hold end';
  begin
    perform public.agree_to_pay(null, 'test');
    raise exception 'FAIL: GB family agreed without choosing when classes start';
  exception when invalid_parameter_value then null;
  end;
  v := public.agree_to_pay(true, 'test');
  assert (v ->> 'agreed_at') is not null, 'B-017: agreement time stored';
  assert (select count(*) from public.consents where family_id = v_family and kind = 'contract_summary' and withdrawn_at is null) = 1,
    'contract_summary consent for Adam';
  begin
    perform public.withdraw_consent((select id from public.consents where family_id = v_family and kind = 'contract_summary'));
    raise exception 'FAIL: the agreement record was withdrawn';
  exception when invalid_parameter_value then null;
  end;
  assert (select count(*) from public.consents where family_id = v_family and kind = 'express_start' and withdrawn_at is null) = 1,
    'B-020: express start stored';
end $$;

-- The hold runs out with no payment: back in the queue, the seat is free,
-- the job clears it (one hour later) and tells the parent.
reset role;
update public.enrollments set team_held_until = now() - interval '2 hours' where id = (select val from r2_ids where k = 'adam');
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
do $$
declare v_adam uuid := (select val from r2_ids where k = 'adam'); v_slot uuid := (select val from r2_ids where k = 'slot16');
begin
  assert exists (select 1 from public.allotment_queue where enrollment_id = v_adam), 'back in the queue';
  assert (select count(*) from public.suggest_teams('d0000000-0000-4000-8000-000000000eb2', v_slot)
          where team_id = 'd0000000-0000-4000-8000-0000000000f2') = 1, 'the seat is free again';
  assert (select count(*) from public.quote_family((select val from r2_ids where k = 'layla_family'))) = 0, 'not charged after the hold';
  assert public.release_expired_holds() >= 1, 'job releases the hold';
  assert (select team_id is null and team_held_until is null from public.enrollments where id = v_adam), 'hold cleared';
  assert public.release_expired_holds() = 0, 'job safe to rerun';
  -- Held again, then the family pays.
  assert public.confirm_allotment(v_adam, 'd0000000-0000-4000-8000-0000000000f2', v_slot) = 0, 'held again';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000002b9', true);
do $$ begin
  begin
    perform public.release_expired_holds();
    raise exception 'FAIL: a parent ran the hold job';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Stripe says paid (webhook, no user): Adam starts today with classes.
reset role;
select set_config('request.jwt.claim.sub', '', true);
select public.stripe_subscription_changed((select val from r2_ids where k = 'layla_family'), 'sub_r2_layla', 'active',
                                          now(), now() + interval '1 month');
select public.stripe_invoice_paid('sub_r2_layla', 'in_r2_layla', 8000, 'gbp', now(), now() + interval '1 month');
do $$
declare v_adam uuid := (select val from r2_ids where k = 'adam');
begin
  assert (select status from public.enrollments where id = v_adam) = 'active', 'payment starts held learners';
  assert (select team_held_until from public.enrollments where id = v_adam) is null, 'hold done';
  assert (select start_date from public.enrollments where id = v_adam) = (now() at time zone 'Europe/London')::date,
    'express start: from the family''s today';
  assert (select count(*) from public.class_sessions where enrollment_id = v_adam) > 0, 'classes after payment';
  assert (select count(*) from public.class_sessions where enrollment_id = v_adam and is_assessment) = 1, 'one assessment class';
  assert (select count(*) from public.enrollments where id = (select val from r2_ids where k = 'sara') and status = 'awaiting_team') = 1,
    'Sara still waiting';
end $$;

-- Niamh (IE) chooses "Start after 14 days": the first class is 14+ days after payment.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000002b8', true);
select public.submit_onboarding('IE', 'Europe/Dublin', null, jsonb_build_array(
  jsonb_build_object('full_name', 'Yahya', 'category', 'child', 'age', 9, 'gender', 'male', 'course', 'nazra',
    'class_minutes', 30, 'teacher_gender', 'male', 'qc_gender', 'male',
    'preferred_slot_id', (select val from r2_ids where k = 'slot19'))), '["data_processing"]', 'test');
reset role;
insert into r2_ids values
  ('niamh_family', (select id from public.families where parent_id = 'd0000000-0000-4000-8000-0000000002b8')),
  ('yahya', (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Yahya'));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
select public.confirm_allotment((select val from r2_ids where k = 'yahya'), 'd0000000-0000-4000-8000-0000000000f2',
                                (select val from r2_ids where k = 'slot19'));
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000002b8', true);
do $$
declare v jsonb;
begin
  v := public.agree_to_pay(false, 'test');
  assert (v ->> 'express_start')::boolean = false, 'start after 14 days';
  assert (v ->> 'first_from')::date = (now() at time zone 'Europe/Dublin')::date + 14, 'billed from the start date';
  assert not exists (select 1 from public.consents where family_id = (select val from r2_ids where k = 'niamh_family')
                      and kind = 'express_start' and withdrawn_at is null), 'no express start consent';
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
select public.stripe_subscription_changed((select val from r2_ids where k = 'niamh_family'), 'sub_r2_niamh', 'active',
                                          now(), now() + interval '1 month');
do $$
declare v_yahya uuid := (select val from r2_ids where k = 'yahya');
begin
  assert (select status from public.enrollments where id = v_yahya) = 'active', 'Yahya active';
  assert (select start_date from public.enrollments where id = v_yahya) = (now() at time zone 'Europe/Dublin')::date + 14,
    'starts 14 days after payment';
  assert (select min(starts_at) from public.class_sessions where enrollment_id = v_yahya)
         >= ((now() at time zone 'Europe/Dublin')::date + 14)::timestamp at time zone 'Europe/Dublin',
    'no class inside the 14 days';
end $$;

-- ================================================================ B-014: first payment pro rata (dates in the family's zone)
do $$
declare
  v_fa uuid := 'd0000000-0000-4000-8000-0000000000fa';
  v jsonb;
  v_monthly int := (select sum(total_cents) from public.quote_family('d0000000-0000-4000-8000-0000000000fa'));
begin
  -- New Year's Eve, ten minutes to midnight UTC, London.
  v := private.checkout_plan(v_fa, '2026-12-31 23:50Z', true);
  assert (v ->> 'monthly_cents')::int = v_monthly, 'monthly total';
  assert (v ->> 'first_from')::date = '2026-12-31' and (v ->> 'first_days')::int = 1 and (v ->> 'days_in_month')::int = 31,
    'London: one day of December';
  assert (v ->> 'renews_on')::date = '2027-01-01', 'renews on the 1st';
  assert (v ->> 'anchor_at')::timestamptz = '2027-01-01 00:00Z', 'anchor midnight London (GMT)';
  assert (v ->> 'first_cents')::int = (select sum(round(total_cents / 31.0))::int from public.quote_family(v_fa)), 'one day pro rata';
  -- Same moment in Toronto (still 31 December) and Auckland (already 1 January).
  update public.profiles set timezone = 'America/Toronto' where id = 'd0000000-0000-4000-8000-0000000000a0';
  v := private.checkout_plan(v_fa, '2026-12-31 23:50Z', true);
  assert (v ->> 'first_from')::date = '2026-12-31' and (v ->> 'anchor_at')::timestamptz = '2027-01-01 05:00Z', 'Toronto';
  update public.profiles set timezone = 'Pacific/Auckland' where id = 'd0000000-0000-4000-8000-0000000000a0';
  v := private.checkout_plan(v_fa, '2026-12-31 23:50Z', true);
  assert (v ->> 'first_from')::date = '2027-01-01' and (v ->> 'first_days')::int = 31, 'Auckland: all of January';
  assert (v ->> 'first_cents')::int = v_monthly, 'a whole month costs the monthly price';
  assert (v ->> 'anchor_at')::timestamptz = '2027-01-31 11:00Z', 'anchor 1 February midnight Auckland (NZDT)';
  update public.profiles set timezone = 'Europe/London' where id = 'd0000000-0000-4000-8000-0000000000a0';
  -- February, and a leap year.
  v := private.checkout_plan(v_fa, '2027-02-28 12:00Z', true);
  assert (v ->> 'first_days')::int = 1 and (v ->> 'days_in_month')::int = 28 and (v ->> 'renews_on')::date = '2027-03-01', 'February';
  v := private.checkout_plan(v_fa, '2028-02-29 12:00Z', true);
  assert (v ->> 'first_days')::int = 1 and (v ->> 'days_in_month')::int = 29, 'leap February';
  -- Clocks go forward (28 March 2027, 01:00 UTC) and back (31 October 2027, 01:00 UTC).
  v := private.checkout_plan(v_fa, '2027-03-28 00:30Z', true);
  assert (v ->> 'first_from')::date = '2027-03-28' and (v ->> 'first_days')::int = 4, 'spring forward: 28 to 31 March';
  assert (v ->> 'anchor_at')::timestamptz = '2027-03-31 23:00Z', '1 April midnight BST';
  v := private.checkout_plan(v_fa, '2027-10-31 00:30Z', true);
  assert (v ->> 'first_from')::date = '2027-10-31' and (v ->> 'first_days')::int = 1, 'fall back: 31 October';
  assert (v ->> 'anchor_at')::timestamptz = '2027-11-01 00:00Z', '1 November midnight GMT';
  -- Start after 14 days: billed from the start date, which may be next month.
  v := private.checkout_plan(v_fa, '2026-12-20 12:00Z', false);
  assert (v ->> 'first_from')::date = '2027-01-03' and (v ->> 'first_to')::date = '2027-01-31'
     and (v ->> 'first_days')::int = 29 and (v ->> 'renews_on')::date = '2027-02-01', 'after 14 days';
end $$;

-- ================================================================ B-015: who taught the class
-- Ibrahim (Team Bilal): a class 3 hours ago (Bilal taught it), one in 3 days.
-- Then the Admin puts Kareem on the team; a class 2 hours ago is Kareem's.
delete from public.class_sessions
 where team_id = 'd0000000-0000-4000-8000-0000000000f2'
   and (tstzrange(starts_at, ends_at) && tstzrange(now() - interval '3 hours', now() - interval '1 hour 30 minutes')
        or tstzrange(starts_at, ends_at) && tstzrange(date_trunc('day', now()) + interval '3 days 3 hours',
                                                     date_trunc('day', now()) + interval '3 days 3 hours 30 minutes'));
insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at)
values ('d0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f2', now() - interval '3 hours', now() - interval '2 hours 30 minutes'),
       ('d0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f2',
        date_trunc('day', now()) + interval '3 days 3 hours', date_trunc('day', now()) + interval '3 days 3 hours 30 minutes');
insert into r2_ids values
  ('p1', (select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000eb1'
           and starts_at = (select max(starts_at) from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000eb1'
                            and starts_at < now() - interval '2 hours 50 minutes' and starts_at > now() - interval '3 hours 10 minutes'))),
  ('f1', (select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000eb1'
           and starts_at = date_trunc('day', now()) + interval '3 days 3 hours'));
insert into public.attendance (session_id, attendee, mark) values
  ((select val from r2_ids where k = 'p1'), 'teacher', 'present'), ((select val from r2_ids where k = 'p1'), 'qc', 'present');
do $$ begin
  assert (select teacher_id from public.class_sessions where id = (select val from r2_ids where k = 'p1')) = 'd0000000-0000-4000-8000-000000000021',
    'new class takes the team''s Teacher';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_update_team('d0000000-0000-4000-8000-0000000000f2', null,
                                'd0000000-0000-4000-8000-000000000029', 'd0000000-0000-4000-8000-000000000022');
reset role;
-- Kareem teaches a class just after the change (it started 2 hours ago).
delete from public.class_sessions
 where team_id = 'd0000000-0000-4000-8000-0000000000f2'
   and tstzrange(starts_at, ends_at) && tstzrange(now() - interval '2 hours', now() - interval '1 hour 30 minutes');
insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at)
values ('d0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f2', now() - interval '2 hours', now() - interval '1 hour 30 minutes');
insert into r2_ids values
  ('p2', (select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000eb1'
           and starts_at > now() - interval '2 hours 10 minutes' and starts_at < now() - interval '1 hour 50 minutes'));
insert into public.attendance (session_id, attendee, mark) values
  ((select val from r2_ids where k = 'p2'), 'teacher', 'present'), ((select val from r2_ids where k = 'p2'), 'qc', 'present');
do $$
declare v_bilal uuid := 'd0000000-0000-4000-8000-000000000021'; v_kareem uuid := 'd0000000-0000-4000-8000-000000000029';
begin
  assert (select teacher_id from public.class_sessions where id = (select val from r2_ids where k = 'p1')) = v_bilal, 'past class keeps Bilal';
  assert (select teacher_id from public.class_sessions where id = (select val from r2_ids where k = 'f1')) = v_kareem, 'future class moves to Kareem';
  assert (select teacher_id from public.class_sessions where id = (select val from r2_ids where k = 'p2')) = v_kareem, 'class after the change is Kareem''s';
  assert not exists (select 1 from public.class_sessions where team_id = 'd0000000-0000-4000-8000-0000000000f2'
                      and starts_at > now() and teacher_id = v_bilal), 'no future class left with Bilal';
  assert (select qc_id from public.class_sessions where id = (select val from r2_ids where k = 'f1')) = 'd0000000-0000-4000-8000-000000000022',
    'QC unchanged';
end $$;

-- Payroll splits at the change (the Admin reads the month activity).
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$
declare
  v_m1 date := (select date_trunc('month', starts_at)::date from public.class_sessions where id = (select val from r2_ids where k = 'p1'));
  v_m2 date := (select date_trunc('month', starts_at)::date from public.class_sessions where id = (select val from r2_ids where k = 'p2'));
begin
  assert (select sum(classes_taken) from public.staff_month_activity
          where staff_id = 'd0000000-0000-4000-8000-000000000029') = 1, 'Kareem paid for his one class';
  assert (select classes_taken from public.staff_month_activity
          where staff_id = 'd0000000-0000-4000-8000-000000000029' and month = v_m2) = 1, 'in the month he taught it';
  assert (select classes_taken from public.staff_month_activity
          where staff_id = 'd0000000-0000-4000-8000-000000000021' and month = v_m1) >= 1, 'Bilal still paid for his class';
  assert (select count(*) from public.attendance_evidence_flags(v_m2) f
          where f.session_id = (select val from r2_ids where k = 'p2') and f.attendee = 'teacher' and f.person_name = 'Ustadh Kareem') = 1,
    'evidence flags name who taught';
end $$;

-- Bilal still sees the class he taught (and Ibrahim), not the future one.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true);
do $$ begin
  assert (select count(*) from public.class_sessions where id = (select val from r2_ids where k = 'p1')) = 1, 'Bilal sees his past class';
  assert (select count(*) from public.attendance where session_id = (select val from r2_ids where k = 'p1')) = 2, 'and its attendance';
  assert (select count(*) from public.class_sessions where id = (select val from r2_ids where k = 'f1')) = 0, 'not the future class';
  assert (select count(*) from public.class_sessions where team_id = 'd0000000-0000-4000-8000-0000000000f2' and starts_at > now()) = 0,
    'no future classes of the team';
  assert (select count(*) from public.students where id = 'd0000000-0000-4000-8000-0000000005b1') = 1, 'Bilal sees Ibrahim in his history';
  assert (select teacher_name from public.class_reports where session_id = (select val from r2_ids where k = 'p1')) = 'Ustadh Bilal',
    'history names who taught';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000029', true);
do $$ begin
  assert (select count(*) from public.class_sessions where id = (select val from r2_ids where k = 'f1')) = 1, 'Kareem sees the future class';
  assert (select count(*) from public.class_sessions where id = (select val from r2_ids where k = 'p1')) = 0, 'not Bilal''s past class';
end $$;
reset role;

-- ================================================================ B-016: cancel at the end of the period
select set_config('request.jwt.claim.sub', '', true);
update public.subscriptions set stripe_subscription_id = 'sub_r2_fa' where family_id = 'd0000000-0000-4000-8000-0000000000fa';
update public.subscriptions set stripe_subscription_id = 'sub_r2_fb' where family_id = 'd0000000-0000-4000-8000-0000000000fb';
select public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_r2_fa', 'active',
  now() - interval '25 days', now() + interval '5 days', now() + interval '5 days');
select public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_r2_fa', 'active',
  now() - interval '25 days', now() + interval '5 days', now() + interval '5 days');
select public.generate_sessions((date_trunc('month', now()) + interval '1 month')::date);
select public.generate_sessions((date_trunc('month', now()) + interval '2 months')::date);
do $$
declare v_end timestamptz := (select cancel_at from public.subscriptions where family_id = 'd0000000-0000-4000-8000-0000000000fa');
begin
  assert v_end is not null, 'cancel_at stored';
  assert not exists (select 1 from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
                     join public.students s on s.id = e.student_id
                     where s.family_id = 'd0000000-0000-4000-8000-0000000000fa' and cs.starts_at >= v_end), 'no classes after the end';
  assert (select count(*) from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa' and kind = 'cancellation') = 1,
    'one cancellation notice (webhook rerun safe)';
  assert (select applies_on from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa' and kind = 'cancellation')
         = (v_end at time zone 'Europe/London')::date, 'notice gives the end date';
end $$;
-- Keep my subscription: Stripe clears cancel_at, classes come back.
select public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_r2_fa', 'active',
  now() - interval '25 days', now() + interval '5 days', null);
select public.generate_sessions((date_trunc('month', now()) + interval '1 month')::date);
do $$ begin
  assert (select cancel_at from public.subscriptions where family_id = 'd0000000-0000-4000-8000-0000000000fa') is null, 'kept';
  assert exists (select 1 from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
                 join public.students s on s.id = e.student_id
                 where s.family_id = 'd0000000-0000-4000-8000-0000000000fa'
                   and cs.starts_at >= date_trunc('month', now()) + interval '1 month'), 'classes next month again';
  assert (select count(*) from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa' and kind = 'cancellation_undone') = 1,
    'kept notice';
end $$;

-- Reason for leaving goes to the Coordinator.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
select public.cancel_reason('moving', 'Moving abroad');
do $$ begin
  begin
    perform public.cancel_reason('bored');
    raise exception 'FAIL: unknown reason accepted';
  exception when invalid_parameter_value then null;
  end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
do $$ begin
  assert exists (select 1 from public.request_inbox where type = 'cancel_subscription' and details like 'Reason: moving%'),
    'Coordinator sees the reason';
end $$;
reset role;

-- ================================================================ B-018: notices
select set_config('request.jwt.claim.sub', '', true);
update public.subscriptions set current_period_end = now() + interval '6 days' where family_id = 'd0000000-0000-4000-8000-0000000000fb';
do $$
declare v_fb uuid := 'd0000000-0000-4000-8000-0000000000fb';
begin
  assert public.send_renewal_notices() >= 1, 'renewal notice sent';
  assert public.send_renewal_notices() = 0, 'no duplicate on rerun';
  assert (select count(*) from public.notices where family_id = v_fb and kind = 'renewal') = 1, 'one renewal notice';
  assert (select amount_cents from public.notices where family_id = v_fb and kind = 'renewal')
         = (select sum(total_cents) from public.quote_family(v_fb)), 'renewal amount is the monthly total (Zaid not charged)';
  assert (select title from public.notices where family_id = v_fb and kind = 'renewal') like 'Renewal on % £%', 'title has date and amount';
  -- Price change: 30 days' notice, from a renewal date.
  update public.plans set prices = jsonb_set(prices, '{GBP}', '8500')
   where id = (select plan_id from public.enrollments where id = 'd0000000-0000-4000-8000-000000000eb1');
  assert (select applies_on from public.notices where family_id = v_fb and kind = 'price_change')
         >= ((now() + interval '30 days') at time zone 'Europe/London')::date, 'price change at least 30 days ahead';
  assert exists (select 1 from generate_series(0, 3) k
                 where ((now() + interval '6 days') at time zone 'Europe/London')::date + make_interval(months => k)
                       = (select applies_on from public.notices where family_id = v_fb and kind = 'price_change')),
    'applies on a renewal date';
  -- Payment failed.
  perform public.stripe_invoice_failed('sub_r2_fb', 'in_r2_fb_fail', 8000, 'gbp');
  assert (select count(*) from public.notices where family_id = v_fb and kind = 'payment_failed') = 1, 'payment failed notice';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true);
do $$ begin
  assert (select count(*) from public.notices) >= 3, 'Fatima reads her notices';
  assert (select count(*) from public.notices where family_id <> 'd0000000-0000-4000-8000-0000000000fb') = 0, 'only her own';
  begin
    insert into public.notices (family_id, kind, title, body, dedupe_key)
    values ('d0000000-0000-4000-8000-0000000000fb', 'renewal', 'x', 'x', 'x');
    raise exception 'FAIL: parent wrote a notice';
  exception when insufficient_privilege then null;
  end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true);
do $$ begin
  assert (select count(*) from public.notices) = 0, 'staff do not read family notices';
end $$;
reset role;

-- ================================================================ B-021: cooling-off refund
do $$ begin
  assert private.refund_due(8000, 8000, 3, 20) = 6800, '3 classes taken out of 20';
  assert private.refund_due(8000, 8000, 25, 20) = 0, 'never below zero';
  assert private.classes_in_month('2027-02-10') = 20 - (select count(*) from public.academy_holidays
          where day between '2027-02-01' and '2027-02-28' and extract(isodow from day) <= 5), 'February 2027: 20 weekdays';
end $$;
-- Layla paid 3 days ago; Adam has had 3 classes since.
select set_config('request.jwt.claim.sub', '', true);
update public.payments set paid_at = now() - interval '3 days' where stripe_invoice_id = 'in_r2_layla';
delete from public.class_sessions where enrollment_id = (select val from r2_ids where k = 'adam') and starts_at <= now();
delete from public.class_sessions
 where team_id = 'd0000000-0000-4000-8000-0000000000f2'
   and (tstzrange(starts_at, ends_at) && tstzrange(now() - interval '50 hours', now() - interval '49 hours')
     or tstzrange(starts_at, ends_at) && tstzrange(now() - interval '30 hours', now() - interval '29 hours')
     or tstzrange(starts_at, ends_at) && tstzrange(now() - interval '26 hours', now() - interval '25 hours')
     or tstzrange(starts_at, ends_at) && tstzrange(now() - interval '6 hours', now() - interval '5 hours'));
-- Held (done). QA-R3-17: only classes that were held are charged, so a
-- fourth one the learner missed is not.
insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, status)
select (select val from r2_ids where k = 'adam'), 'd0000000-0000-4000-8000-0000000000f2', now() - h, now() - h + interval '30 minutes',
       case when h = interval '30 hours' then 'missed' else 'done' end::public.session_status
from unnest(array[interval '50 hours', interval '30 hours', interval '26 hours', interval '6 hours']) h;
do $$
declare
  v_fam uuid := (select val from r2_ids where k = 'layla_family');
  v jsonb := private.cooling_off_refund((select val from r2_ids where k = 'layla_family'), now());
  v_in int := private.classes_in_month(((now() - interval '3 days') at time zone 'Europe/London')::date);
begin
  assert (v ->> 'eligible')::boolean, 'within 14 days';
  assert (v ->> 'classes_taken')::int = 3, 'three classes taken';
  -- The plan price is 85.00 since the B-018 price change above; Layla paid
  -- 80.00, and classes are charged at the price paid (QA-R3-02).
  assert (select total_cents from public.quote_family(v_fam)) = 8500, 'price changed since';
  assert (v ->> 'refund_cents')::int = 8000 - round(8000 * 3.0 / v_in)::int,
    'paid less 3 classes at the monthly price paid';
  assert not (private.cooling_off_refund(v_fam, now() + interval '12 days') ->> 'eligible')::boolean, 'not after 14 days';
  assert not (private.cooling_off_refund('d0000000-0000-4000-8000-0000000000fb', now()) ->> 'eligible')::boolean
      or (select count(*) from public.payments p join public.subscriptions s on s.id = p.subscription_id
          where s.family_id = 'd0000000-0000-4000-8000-0000000000fb' and p.status = 'paid') = 1, 'Rahman: one payment 10 days ago';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000002b9', true);
do $$
declare v jsonb;
begin
  v := public.cooling_off_refund();
  assert (v ->> 'eligible')::boolean, 'parent sees the refund before confirming';
  v := public.request_cooling_off_refund();
  assert (select status from public.refunds) = 'requested', 'refund requested';
  begin
    perform public.request_cooling_off_refund();
    raise exception 'FAIL: asked twice';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.refund_list();
    raise exception 'FAIL: a parent listed refunds';
  exception when insufficient_privilege then null;
  end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true);
do $$ begin
  assert (select count(*) from public.refunds) = 0, 'other families do not see the refund';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
create temp table r2_rev as select coalesce((public.admin_dashboard() -> 'revenue_this_month' ->> 'GBP')::int, 0) as gbp;
do $$ begin
  assert (select count(*) from public.refund_list() where status = 'requested') = 1, 'Admin sees the refund to issue';
  assert (public.admin_dashboard() ->> 'refunds_to_issue')::int = 1, 'dashboard counts it';
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
do $$
declare v_id uuid := (select id from public.refunds); v jsonb; v_amount int;
begin
  begin
    perform public.refund_to_issue(v_id, 'd0000000-0000-4000-8000-0000000000c1');
    raise exception 'FAIL: a Coordinator issued a refund';
  exception when insufficient_privilege then null;
  end;
  v := public.refund_to_issue(v_id, 'd0000000-0000-4000-8000-0000000000ad');
  assert v ->> 'stripe_invoice_id' = 'in_r2_layla' and v ->> 'stripe_subscription_id' = 'sub_r2_layla', 'what Stripe needs';
  v_amount := (v ->> 'amount_cents')::int;
  assert (select status from public.refunds where id = v_id) = 'pending', 'pending until Stripe confirms';
  perform public.stripe_refund_changed(v_id, 're_r2', 'succeeded', v_amount);
  perform public.stripe_refund_changed(v_id, 're_r2', 'succeeded', v_amount);
  assert (select status from public.refunds where id = v_id) = 'succeeded', 'refunded';
  assert (select count(*) from public.notices where kind = 'refund' and family_id = (select val from r2_ids where k = 'layla_family')) = 1,
    'family gets one refund notice';
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ begin
  assert coalesce((public.admin_dashboard() -> 'revenue_this_month' ->> 'GBP')::int, 0)
         = (select gbp from r2_rev) - (select amount_cents from public.refunds), 'revenue net of the refund';
end $$;

reset role;
select 'R2 BILLING CHECKS PASSED' as result;
rollback;
