-- QA verify, round 4, UK payment gate (docs/team/qa_verify_r4.md, section
-- "UK payment gate (round 4)"): holes still open in B-016 and B-021 after the
-- QA-R3 fixes. Runs on top of supabase/demo_people.sql, in a transaction that
-- rolls back. FAILS BY DESIGN while a hole is open; NOT in db_checks.sh or
-- ci.yml. Wire it in once every hole below is fixed.
--   psql -h /var/tmp/rattilpg -p 54329 -U postgres -d ci_qa -f supabase/tests/qa_verify_r4_uk_probe.sql
--
-- Each probe states the CORRECT behaviour. Times are relative to now(), so
-- the result does not depend on the date or the time of day.
-- People (demo_people.sql): Admin ...ad, Coordinator ...c1, parent Ahmed ...a0
-- (Khan family ...fa, GB, paying), QC Sana ...012 (team ...f1), Team Bilal
-- ...f2. A new GB family (parent ...4c9, learner Omar U) is made below.
begin;

create temp table uk_holes (n int, what text);
create temp table uk_ids (k text primary key, v uuid);
grant all on uk_holes, uk_ids to public;

-- ================================================================ HOLE 1 (B-016, QA-R3-06 fix): a cancellation or a Keep is lost
-- stripe_event_at is shared by subscription and invoice events. The webhook
-- re-reads the subscription from Stripe on customer.subscription.updated, so
-- that call carries the CURRENT state; but if its event is older than an
-- invoice event already stored (a delivery retried late, while Stripe retries
-- a past-due invoice), it is answered 'stale' and the state is dropped.
-- Correct: the subscription's own state (cancel_at) is stored.
update public.subscriptions set stripe_subscription_id = 'sub_uk_fa' where family_id = 'd0000000-0000-4000-8000-0000000000fa';
-- 1a. The parent taps Cancel (event 30 min ago, delivered late); an invoice
--     retry failed 10 min ago and was delivered first.
do $$
declare v text;
begin
  perform public.stripe_invoice_failed('sub_uk_fa', 'in_uk_f1', 8000, 'gbp', now() - interval '10 minutes');
  v := public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_uk_fa', 'past_due',
         now() - interval '5 days', date_trunc('day', now()) + interval '20 days',
         date_trunc('day', now()) + interval '20 days', now() - interval '30 minutes');
  if (select cancel_at from public.subscriptions where family_id = 'd0000000-0000-4000-8000-0000000000fa') is null then
    insert into uk_holes values (1, 'B-016: the cancellation (Stripe cancel_at set, state re-read) was answered ' || v
      || ' because an invoice event was newer; no cancel_at, no "Ends on", no "Cancellation confirmed" notice');
  end if;
end $$;
-- 1b. The cancellation is stored; then the parent taps Keep my subscription
--     (event 30 min ago, delivered late) after an invoice event 10 min ago.
--     Stripe goes on charging, but the database still ends the family.
do $$
declare v text;
begin
  perform public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_uk_fa', 'past_due',
         now() - interval '5 days', date_trunc('day', now()) + interval '20 days',
         date_trunc('day', now()) + interval '20 days', now() - interval '5 minutes');
  update public.subscriptions set stripe_event_at = now() - interval '60 minutes'
   where family_id = 'd0000000-0000-4000-8000-0000000000fa';
  perform public.stripe_invoice_failed('sub_uk_fa', 'in_uk_f2', 8000, 'gbp', now() - interval '10 minutes');
  v := public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_uk_fa', 'past_due',
         now() - interval '5 days', date_trunc('day', now()) + interval '20 days', null, now() - interval '30 minutes');
  -- Stripe renews the kept subscription.
  perform public.stripe_invoice_paid('sub_uk_fa', 'in_uk_renew', 27200, 'gbp', date_trunc('day', now()) + interval '20 days',
         date_trunc('day', now()) + interval '50 days', now());
  if (select cancel_at from public.subscriptions where family_id = 'd0000000-0000-4000-8000-0000000000fa') is not null then
    insert into uk_holes values (1, 'B-016: Keep my subscription was answered ' || v
      || '; after Stripe charged the next month the family still shows "Ends on" and gets no classes after that date');
  end if;
end $$;

-- ================================================================ fixtures: a new GB family that pays 13 days ago
insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-4000-8000-0000000004c9', 'omar.r4uk@example.test', '{"full_name": "Usman Parent"}');
insert into uk_ids values ('slot16', (select sl.id from public.slots sl join public.shifts sh on sh.id = sl.shift_id
                                        where sh.region = 'uk_ie' and sl.start_time = '16:00'));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004c9', true);
select public.submit_onboarding('GB', 'Europe/London', null, jsonb_build_array(
  jsonb_build_object('full_name', 'Omar U', 'category', 'child', 'age', 8, 'gender', 'male', 'course', 'noorani_qaida',
    'class_minutes', 30, 'teacher_gender', 'male', 'qc_gender', 'male',
    'preferred_slot_id', (select v from uk_ids where k = 'slot16'))), '["data_processing"]', 'qa');
reset role;
insert into uk_ids values
  ('fam', (select id from public.families where parent_id = 'd0000000-0000-4000-8000-0000000004c9')),
  ('enr', (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Omar U'));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
select public.confirm_allotment((select v from uk_ids where k = 'enr'), 'd0000000-0000-4000-8000-0000000000f2',
                                (select v from uk_ids where k = 'slot16'));
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004c9', true);
select public.agree_to_pay(true, 'qa');
reset role;
select set_config('request.jwt.claim.sub', '', true);
select public.stripe_subscription_changed((select v from uk_ids where k = 'fam'), 'sub_uk_o', 'active', now(), now() + interval '1 month');
select public.stripe_invoice_paid('sub_uk_o', 'in_uk_o1', 4000, 'gbp', now(), now() + interval '1 month');
update public.payments set paid_at = now() - interval '13 days' where stripe_invoice_id = 'in_uk_o1';

-- ================================================================ HOLE 2 (B-021): a refund asked in time that Stripe failed is lost after day 14
-- Day 13: the parent asks (in time). The Admin issues it on day 15 and the
-- Stripe refund fails (card closed). The parent asks again, as the app allows
-- after a failed refund.
-- Correct: the right was used in time, so asking again after a failed refund
-- is still allowed after day 14 (for the amount fixed at the first request).
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004c9', true);
select public.request_cooling_off_refund();
reset role;
insert into uk_ids values ('refund', (select id from public.refunds where family_id = (select v from uk_ids where k = 'fam')));
-- Two days pass.
update public.payments set paid_at = paid_at - interval '2 days' where stripe_invoice_id = 'in_uk_o1';
update public.refunds set requested_at = requested_at - interval '2 days' where id = (select v from uk_ids where k = 'refund');
select public.refund_to_issue((select v from uk_ids where k = 'refund'), 'd0000000-0000-4000-8000-0000000000ad');
select public.stripe_refund_changed((select v from uk_ids where k = 'refund'), 're_uk_1', 'failed', null,
  (select id from public.refund_parts where refund_id = (select v from uk_ids where k = 'refund') limit 1));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004c9', true);
do $$ begin
  begin
    perform public.request_cooling_off_refund();
  exception when others then
    insert into uk_holes values (2, 'B-021: after a timely request whose Stripe refund failed, asking again on day 15 is refused ("'
      || sqlerrm || '"); the family loses the refund it is owed');
  end;
end $$;
reset role;

-- ================================================================ HOLE 3 (B-009, P3): a new class can be written with another family's room
-- The rule is a trigger on UPDATE of meet_url only. Correct: an INSERT with a
-- room another family used in the last 60 days is refused too.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana
select public.set_class_link((select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000ea1'
                                and starts_at > now() + interval '1 hour' and status = 'scheduled' order by starts_at limit 1),
                             'https://meet.google.com/uk-khan-room');
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator
do $$ begin
  insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, meet_url)
  values ('d0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f1',
          now() + interval '3 days', now() + interval '3 days 30 minutes', 'https://meet.google.com/uk-khan-room');
  insert into uk_holes values (3, 'B-009 (P3): the office inserted a Rahman class with the Khan family''s Meet room');
exception when others then null;
end $$;
reset role;

-- ================================================================ result
do $$
begin
  if exists (select 1 from uk_holes) then
    raise exception E'QA VERIFY R4 UK HOLES:\n%', (select string_agg('HOLE ' || n || ': ' || what, E'\n' order by n) from uk_holes);
  end if;
end $$;
select 'QA VERIFY R4 UK PROBES PASSED' as result;
rollback;
