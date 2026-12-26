-- UK payment gate, round 4 (B-016 rework): QA-R4-UK-01, -02 and -03 from
-- docs/team/qa_verify_r4.md, section "UK payment gate (round 4)". Replaces
-- qa_verify_r4_uk_probe.sql. Runs on top of supabase/demo_people.sql, in a
-- transaction that rolls back.
--   psql -h /var/tmp/rattilpg -p 54329 -U postgres -d ci -v ON_ERROR_STOP=1 -f supabase/tests/uk_billing_r4_check.sql
--
-- Times are relative to now(), so the result does not depend on the date or
-- the time of day.
-- People (demo_people.sql): Admin ...ad, Coordinator ...c1, parent Ahmed ...a0
-- (Khan family ...fa, GB, paying), QC Sana ...012 (team ...f1), Team Bilal
-- ...f2. A new GB family (parent ...4c9, learner Omar U) is made below.
begin;

create temp table uk_fail (n int, what text);
create temp table uk_ids (k text primary key, v uuid);
grant all on uk_fail, uk_ids to public;

-- ================================================================ 1. QA-R4-UK-01 (B-016): subscription and invoice events
-- The webhook re-reads the subscription on customer.subscription.updated,
-- so that call carries the state now. A later invoice event must not make
-- it 'stale'; an older subscription event still is.
update public.subscriptions set stripe_subscription_id = 'sub_uk_fa', stripe_event_at = null, cancel_at = null
 where family_id = 'd0000000-0000-4000-8000-0000000000fa';
-- 1a. The parent taps Cancel (event 30 min ago, delivered late); an invoice
--     retry failed 10 min ago and was delivered first.
do $$
declare v text;
begin
  perform public.stripe_invoice_failed('sub_uk_fa', 'in_uk_f1', 8000, 'gbp', now() - interval '10 minutes');
  v := public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_uk_fa', 'past_due',
         now() - interval '5 days', date_trunc('day', now()) + interval '20 days',
         date_trunc('day', now()) + interval '20 days', now() - interval '30 minutes');
  if v <> 'applied' or (select cancel_at from public.subscriptions
                         where family_id = 'd0000000-0000-4000-8000-0000000000fa') is null then
    insert into uk_fail values (1, 'cancel after a newer invoice event was answered ' || v || ' (no cancel_at)');
  end if;
  if not exists (select 1 from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa'
                   and kind = 'cancellation') then
    insert into uk_fail values (1, 'no Cancellation confirmed notice');
  end if;
  -- The invoice time is kept for invoice events.
  if (select stripe_event_at from public.subscriptions where family_id = 'd0000000-0000-4000-8000-0000000000fa')
     < now() - interval '11 minutes' then
    insert into uk_fail values (1, 'stripe_event_at went back to the older subscription event');
  end if;
end $$;
-- 1b. An older subscription event (made before the cancel) is still stale.
do $$
declare v text;
begin
  v := public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_uk_fa', 'past_due',
         now() - interval '5 days', date_trunc('day', now()) + interval '20 days', null, now() - interval '45 minutes');
  if v <> 'stale' or (select cancel_at from public.subscriptions
                       where family_id = 'd0000000-0000-4000-8000-0000000000fa') is null then
    insert into uk_fail values (1, 'an older subscription event was answered ' || v || ' and undid the cancel');
  end if;
end $$;
-- 1c. Keep my subscription (event 20 min ago, delivered late) after an
--     invoice event 10 min ago; then Stripe renews.
do $$
declare v text;
begin
  perform public.stripe_invoice_failed('sub_uk_fa', 'in_uk_f2', 8000, 'gbp', now() - interval '10 minutes');
  v := public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_uk_fa', 'past_due',
         now() - interval '5 days', date_trunc('day', now()) + interval '20 days', null, now() - interval '20 minutes');
  if v <> 'applied' or (select cancel_at from public.subscriptions
                         where family_id = 'd0000000-0000-4000-8000-0000000000fa') is not null then
    insert into uk_fail values (1, 'Keep after a newer invoice event was answered ' || v || ' (cancel_at kept)');
  end if;
  if not exists (select 1 from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa'
                   and kind = 'cancellation_undone') then
    insert into uk_fail values (1, 'no Subscription kept notice');
  end if;
  -- An invoice event older than the last one stored still changes nothing.
  perform public.stripe_invoice_paid('sub_uk_fa', 'in_uk_old', 8000, 'gbp', null, null, now() - interval '15 minutes');
  if (select status from public.subscriptions where family_id = 'd0000000-0000-4000-8000-0000000000fa') <> 'past_due' then
    insert into uk_fail values (1, 'an older invoice.paid made the subscription active');
  end if;
  perform public.stripe_invoice_paid('sub_uk_fa', 'in_uk_renew', 27200, 'gbp', date_trunc('day', now()) + interval '20 days',
         date_trunc('day', now()) + interval '50 days', now());
  if (select status::text || coalesce(cancel_at::text, '') from public.subscriptions
       where family_id = 'd0000000-0000-4000-8000-0000000000fa') <> 'active' then
    insert into uk_fail values (1, 'after Keep and the renewal the subscription is not active without an end date');
  end if;
end $$;

-- ================================================================ fixtures: a new GB family that paid 13 days ago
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

-- ================================================================ 2. QA-R4-UK-02 (B-021): a timely refund that Stripe failed
-- The 14-day limit still holds for a first ask: two days later, without a
-- request, the family is not eligible.
do $$ begin
  if coalesce((private.cooling_off_refund((select v from uk_ids where k = 'fam'), now() + interval '2 days')
               ->> 'eligible')::boolean, false) then
    insert into uk_fail values (2, 'a first ask after day 14 is eligible');
  end if;
end $$;
-- Day 13: the parent asks (in time).
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004c9', true);
select public.request_cooling_off_refund();
reset role;
insert into uk_ids values ('refund', (select id from public.refunds where family_id = (select v from uk_ids where k = 'fam')));
-- Two days pass; a class is held in between (it must not be counted again).
update public.payments set paid_at = paid_at - interval '2 days' where stripe_invoice_id = 'in_uk_o1';
update public.refunds set requested_at = requested_at - interval '2 days' where id = (select v from uk_ids where k = 'refund');
update public.class_sessions set starts_at = now() - interval '1 day', ends_at = now() - interval '1 day' + interval '30 minutes',
       status = 'done'
 where id = (select id from public.class_sessions where enrollment_id = (select v from uk_ids where k = 'enr')
             order by starts_at limit 1);
-- The Admin issues it on day 15 and the Stripe refund fails (card closed).
select public.refund_to_issue((select v from uk_ids where k = 'refund'), 'd0000000-0000-4000-8000-0000000000ad');
select public.stripe_refund_changed((select v from uk_ids where k = 'refund'), 're_uk_1', 'failed', null,
  (select id from public.refund_parts where refund_id = (select v from uk_ids where k = 'refund') limit 1));
do $$ begin
  if (select status from public.refunds where id = (select v from uk_ids where k = 'refund')) <> 'failed' then
    insert into uk_fail values (2, 'fixture: the first refund is not failed');
  end if;
  if (select count(*) from public.class_sessions cs join public.payments p on p.stripe_invoice_id = 'in_uk_o1'
       where cs.enrollment_id = (select v from uk_ids where k = 'enr') and cs.starts_at >= p.paid_at
         and cs.starts_at <= now() and private.class_held(cs.id, cs.status)) <> 1 then
    insert into uk_fail values (2, 'fixture: the class held after the first request is not there');
  end if;
end $$;
-- The parent asks again on day 15.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004c9', true);
do $$ begin
  begin
    perform public.request_cooling_off_refund();
  exception when others then
    insert into uk_fail values (2, 'asking again on day 15 after a timely request whose refund failed is refused ("'
      || sqlerrm || '")');
  end;
end $$;
reset role;
do $$
declare a public.refunds; b public.refunds;
begin
  select * into a from public.refunds where id = (select v from uk_ids where k = 'refund');
  select * into b from public.refunds where family_id = (select v from uk_ids where k = 'fam') and id <> a.id;
  if b.id is null then
    insert into uk_fail values (2, 'no second refund row');
  elsif b.status <> 'requested' or b.amount_cents <> a.amount_cents or b.classes_taken <> a.classes_taken
        or b.charge_cents <> a.charge_cents or b.paid_cents <> a.paid_cents or b.payment_id <> a.payment_id then
    insert into uk_fail values (2, format('the second ask is not the amount first confirmed: %s (%s classes), first %s (%s classes)',
      b.amount_cents, b.classes_taken, a.amount_cents, a.classes_taken));
  end if;
end $$;
-- Still one open refund at a time.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004c9', true);
do $$ begin
  begin
    perform public.request_cooling_off_refund();
    insert into uk_fail values (2, 'a third ask while the second is open was accepted');
  exception when sqlstate '22023' then null;
  end;
end $$;
reset role;

-- ================================================================ 3. QA-R4-UK-03 (B-009): the room rule on insert
-- New classes go after every class of team ...f1, so they never overlap one.
create temp table uk_t as
  select max(ends_at) + interval '1 day' as v from public.class_sessions where team_id = 'd0000000-0000-4000-8000-0000000000f1';
grant all on uk_t to public;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana
select public.set_class_link((select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000ea1'
                                and starts_at > now() + interval '1 hour' and status = 'scheduled' order by starts_at limit 1),
                             'https://meet.google.com/uk-khan-room');
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator
do $$ begin
  begin
    insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, meet_url)
    values ('d0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f1',
            (select v from uk_t) + interval '1 hour', (select v from uk_t) + interval '90 minutes', 'https://meet.google.com/UK-KHAN-ROOM?pli=1');
    insert into uk_fail values (3, 'the office inserted a Rahman class with the Khan family''s Meet room');
  exception when others then
    if sqlerrm <> 'This room belongs to another family. Make a new meeting.' then
      insert into uk_fail values (3, 'insert refused with the wrong message: ' || sqlerrm);
    end if;
  end;
  -- The same family's room, and a class without a room, are fine.
  begin
    insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, meet_url)
    values ('d0000000-0000-4000-8000-000000000ea1', 'd0000000-0000-4000-8000-0000000000f1',
            (select v from uk_t) + interval '3 hours', (select v from uk_t) + interval '210 minutes', 'https://meet.google.com/uk-khan-room');
    insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at)
    values ('d0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f1',
            (select v from uk_t) + interval '5 hours', (select v from uk_t) + interval '330 minutes');
  exception when others then
    insert into uk_fail values (3, 'a class with the family''s own room or no room was refused: ' || sqlerrm);
  end;
end $$;
reset role;

-- ================================================================ 1d. an end is always applied
-- customer.subscription.deleted is not re-read; Stripe never reopens, so an
-- end older than the last subscription event is still stored.
do $$
declare v text;
begin
  perform public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_uk_fa', 'active',
         now() - interval '5 days', date_trunc('day', now()) + interval '50 days', null, now() + interval '1 minute');
  v := public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_uk_fa', 'canceled',
         null, null, null, now() - interval '1 minute');
  if v <> 'applied' or (select status from public.subscriptions
                         where family_id = 'd0000000-0000-4000-8000-0000000000fa') <> 'cancelled' then
    insert into uk_fail values (1, 'an end older than the last subscription event was answered ' || v);
  end if;
end $$;

-- ================================================================ result
do $$
begin
  if exists (select 1 from uk_fail) then
    raise exception E'UK BILLING R4 CHECK FAILED:\n%', (select string_agg(n || ': ' || what, E'\n' order by n) from uk_fail);
  end if;
end $$;
select 'UK BILLING R4 CHECK PASSED' as result;
rollback;
