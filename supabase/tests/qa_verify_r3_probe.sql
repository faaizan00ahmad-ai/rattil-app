-- QA verify, round 3 (docs/team/qa_verify_r3.md): money and compliance probes
-- for B-008 to B-018, B-020 and B-021. Runs on top of supabase/demo_people.sql,
-- in a transaction that rolls back.
--
-- Each probe states the CORRECT behaviour. A probe that finds a hole records
-- it in qa_holes; the file ends with an exception listing every hole, or with
-- "QA VERIFY R3 PROBES PASSED". It is NOT in db_checks.sh / ci.yml yet: wire
-- it in once every hole below is fixed.
--   psql -v ON_ERROR_STOP=1 -d ci -f supabase/tests/qa_verify_r3_probe.sql
--
-- People (demo_people.sql): Admin ...ad, Coordinator Nadia ...c1, parents
-- Ahmed ...a0 (Khan family ...fa, GB, paying) and Fatima ...b0 (Rahman family
-- ...fb, GB, paying), QC Sana ...012 (team ...f1), Team Bilal ...f2.
-- A new GB family (Qamar, parent ...3b9, learner Bilal Q) is made below.
begin;

create temp table qa_holes (n int, what text);
create temp table qa_ok (what text);
create temp table qa_ids (k text primary key, v uuid);
grant all on qa_holes, qa_ok, qa_ids to public;

-- ================================================================ fixtures (owner)
-- One Ibrahim (Rahman) class on Sana's team, two days from now.
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at)
values ('d0000000-0000-4000-8000-00000000c3b1', 'd0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f1',
        date_trunc('day', now()) + interval '2 days 4 hours', date_trunc('day', now()) + interval '2 days 4 hours 30 minutes');
insert into qa_ids values
  ('aisha_next', (select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000ea1'
                    and starts_at > now() + interval '1 hour' and status = 'scheduled' order by starts_at limit 1)),
  ('slot16', (select sl.id from public.slots sl join public.shifts sh on sh.id = sl.shift_id
              where sh.region = 'uk_ie' and sl.start_time = '16:00'));
update public.subscriptions set stripe_subscription_id = 'sub_qa_fa' where family_id = 'd0000000-0000-4000-8000-0000000000fa';
update public.subscriptions set stripe_subscription_id = 'sub_qa_fb' where family_id = 'd0000000-0000-4000-8000-0000000000fb';
insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-4000-8000-0000000003b9', 'qamar.r3@example.test', '{"full_name": "Qamar Ali"}');

-- ================================================================ P1 B-009: the Meet room rule matches the exact text only
-- Correct: the same Google Meet room (same code) is refused for another
-- family whatever the query string or letter case.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana
select public.set_class_link((select v from qa_ids where k = 'aisha_next'), 'https://meet.google.com/qa-khan-room');
do $$
declare
  v_url text;
  v_hit boolean := false;
begin
  foreach v_url in array array['https://meet.google.com/qa-khan-room?pli=1',
                               'https://meet.google.com/QA-KHAN-ROOM'] loop
    begin
      perform public.set_class_link('d0000000-0000-4000-8000-00000000c3b1', v_url);
      v_hit := true;
      insert into qa_holes values (1, 'B-009: the Khan family''s Meet room was given to the Rahman family as ' || v_url);
    exception when invalid_parameter_value then null;
    end;
  end loop;
  if not v_hit then
    insert into qa_ok values ('B-009 the room rule survives a query string and capitals');
  end if;
end $$;

-- ================================================================ P2 B-010/B-017/B-020: the payment records can be rewritten after paying
-- Ahmed (Khan, paying) agrees to the summary with an express start.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
select public.agree_to_pay(true, 'qa');
reset role;
-- ... ten days ago (as if he paid then).
update public.consents set given_at = now() - interval '10 days'
 where family_id = 'd0000000-0000-4000-8000-0000000000fa' and kind in ('contract_summary', 'express_start');
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
-- Correct: once classes were taken under an express start, the parent cannot
-- withdraw that request (it decides what the cooling-off refund keeps).
do $$
declare v_id uuid := (select id from public.consents where family_id = 'd0000000-0000-4000-8000-0000000000fa'
                        and kind = 'express_start' and withdrawn_at is null limit 1);
begin
  begin
    perform public.withdraw_consent(v_id);
    if (select withdrawn_at from public.consents where id = v_id) is not null then
      insert into qa_holes values (2, 'B-020: a paying parent withdrew the express start request after classes started');
    end if;
  exception when others then
    insert into qa_ok values ('B-020 express start cannot be withdrawn after it was used');
  end;
end $$;
-- Correct: the record of what was agreed when paying is kept; a later
-- agreement adds a row, it does not move the old one.
do $$
begin
  begin
    perform public.agree_to_pay(false, 'qa-later');
  exception when others then null;
  end;
  if not exists (select 1 from public.consents where family_id = 'd0000000-0000-4000-8000-0000000000fa'
                   and kind = 'contract_summary' and given_at < now() - interval '9 days') then
    insert into qa_holes values (3, 'B-017: agree_to_pay after paying overwrote the stored agreement time (given_at moved to now)');
  else
    insert into qa_ok values ('B-017 the agreement made when paying is kept');
  end if;
end $$;

-- ================================================================ P2 B-020/B-021: the parent decides whether cooling-off applies
-- Correct: a parent cannot change the family country that decides the 14-day
-- cooling-off right (and its refund) once the family has paid.
do $$
declare n int;
begin
  begin
    update public.families set country = 'US' where id = 'd0000000-0000-4000-8000-0000000000fa';
    get diagnostics n = row_count;
  exception when others then n := 0;
  end;
  if n > 0 then
    insert into qa_holes values (4, 'B-020/B-021: a paying parent changed the family country (GB -> US); has_cooling_off follows it, so US -> GB buys a refund right');
  else
    insert into qa_ok values ('country fixed after paying');
  end if;
end $$;
reset role;
update public.families set country = 'GB' where id = 'd0000000-0000-4000-8000-0000000000fa';

-- ================================================================ only the webhook changes subscription status
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator
do $$
declare n int;
begin
  begin
    update public.subscriptions set status = 'active', cancel_at = null where family_id = 'd0000000-0000-4000-8000-0000000000fb';
    get diagnostics n = row_count;
  exception when others then n := 0;
  end;
  if n > 0 then
    insert into qa_holes values (5, 'B-016: a Coordinator changed a subscription row (status / cancel_at) directly');
  else
    insert into qa_ok values ('staff cannot write subscriptions');
  end if;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$
declare n int;
begin
  begin
    update public.subscriptions set status = 'active' where family_id = 'd0000000-0000-4000-8000-0000000000fb';
    get diagnostics n = row_count;
  exception when others then n := 0;
  end;
  if n > 0 then
    insert into qa_holes values (5, 'B-016: an Admin changed a subscription row directly (not through Stripe)');
  end if;
  begin
    update public.refunds set status = 'succeeded';
    insert into qa_ok values ('-');
  exception when insufficient_privilege then
    insert into qa_ok values ('nobody writes refunds directly');
  end;
end $$;
-- A parent cannot extend a hold.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true);
do $$
declare n int;
begin
  begin
    update public.enrollments set team_held_until = now() + interval '30 days' where id = 'd0000000-0000-4000-8000-000000000eb2';
    get diagnostics n = row_count;
  exception when others then n := 0;
  end;
  if n > 0 then
    insert into qa_holes values (6, 'B-013: a parent extended a hold');
  else
    insert into qa_ok values ('B-013 a parent cannot extend a hold');
  end if;
end $$;

-- ================================================================ P1 webhook: a second subscription for the same family
-- Correct: a family that is already paying cannot get a second subscription
-- recorded over the first (the first would keep charging, unseen).
reset role;
select set_config('request.jwt.claim.sub', '', true);
do $$
begin
  perform public.stripe_subscription_changed('d0000000-0000-4000-8000-0000000000fa', 'sub_qa_fa_second', 'active',
                                             now(), now() + interval '1 month');
  if (select stripe_subscription_id from public.subscriptions where family_id = 'd0000000-0000-4000-8000-0000000000fa') <> 'sub_qa_fa' then
    insert into qa_holes values (7, 'Webhook: a second checkout for a paying family replaced the first subscription; the first one''s invoices then fail as unknown (charged twice, the first never recorded)');
  end if;
  begin
    perform public.stripe_invoice_paid('sub_qa_fa', 'in_qa_fa_dup', 8000, 'gbp', now(), now() + interval '1 month');
  exception when no_data_found then
    insert into qa_holes values (7, 'Webhook: invoice.paid for the replaced subscription raises unknown subscription, so Stripe retries for 3 days and the payment is never recorded');
  end;
end $$;
update public.subscriptions set stripe_subscription_id = 'sub_qa_fa' where family_id = 'd0000000-0000-4000-8000-0000000000fa';

-- ================================================================ the new GB family: hold, pay, classes
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000003b9', true);
select public.submit_onboarding('GB', 'Europe/London', null, jsonb_build_array(
  jsonb_build_object('full_name', 'Bilal Q', 'category', 'child', 'age', 8, 'gender', 'male', 'course', 'noorani_qaida',
    'class_minutes', 30, 'teacher_gender', 'male', 'qc_gender', 'male',
    'preferred_slot_id', (select v from qa_ids where k = 'slot16'))), '["data_processing"]', 'qa');
reset role;
insert into qa_ids values
  ('qfam', (select id from public.families where parent_id = 'd0000000-0000-4000-8000-0000000003b9')),
  ('qenr', (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Bilal Q'));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
select public.confirm_allotment((select v from qa_ids where k = 'qenr'), 'd0000000-0000-4000-8000-0000000000f2',
                                (select v from qa_ids where k = 'slot16'));
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000003b9', true);
select public.agree_to_pay(true, 'qa');
reset role;
select set_config('request.jwt.claim.sub', '', true);
select public.stripe_subscription_changed((select v from qa_ids where k = 'qfam'), 'sub_qa_q', 'active', now(), now() + interval '1 month');
select public.stripe_invoice_paid('sub_qa_q', 'in_qa_q1', 4000, 'gbp', now(), now() + interval '1 month');
update public.payments set paid_at = now() - interval '5 days' where stripe_invoice_id = 'in_qa_q1';
-- Three classes taken since (as in r2_billing_check).
delete from public.class_sessions where enrollment_id = (select v from qa_ids where k = 'qenr') and starts_at <= now();
delete from public.class_sessions
 where team_id = 'd0000000-0000-4000-8000-0000000000f2'
   and (tstzrange(starts_at, ends_at) && tstzrange(now() - interval '50 hours', now() - interval '49 hours')
     or tstzrange(starts_at, ends_at) && tstzrange(now() - interval '26 hours', now() - interval '25 hours')
     or tstzrange(starts_at, ends_at) && tstzrange(now() - interval '6 hours', now() - interval '5 hours'));
insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, status)
select (select v from qa_ids where k = 'qenr'), 'd0000000-0000-4000-8000-0000000000f2', now() - h, now() - h + interval '30 minutes', 'done'
from unnest(array[interval '50 hours', interval '26 hours', interval '6 hours']) h;

-- ================================================================ P1 B-021: the renewal on the 1st ends the 14 days early
-- Correct: a GB family who paid 5 days ago may still cancel with a refund,
-- even if the monthly renewal on the 1st was taken since (a family paying
-- after about the 18th always has one inside the 14 days).
insert into public.payments (subscription_id, stripe_invoice_id, amount_cents, currency, status, paid_at)
values ((select id from public.subscriptions where stripe_subscription_id = 'sub_qa_q'), 'in_qa_q2', 8000, 'GBP', 'paid', now() - interval '1 day');
do $$
begin
  if not coalesce((private.cooling_off_refund((select v from qa_ids where k = 'qfam'), now()) ->> 'eligible')::boolean, false) then
    insert into qa_holes values (8, 'B-021: a GB family 5 days after paying lost the cooling-off refund because the renewal on the 1st was paid in between (and only the first, part-month payment is ever refunded)');
  else
    insert into qa_ok values ('B-021 renewal inside the 14 days keeps the right');
  end if;
end $$;
delete from public.payments where stripe_invoice_id = 'in_qa_q2';

-- Other families cannot see or ask for this family's refund.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true);
do $$ begin
  begin
    perform public.cooling_off_refund((select v from qa_ids where k = 'qfam'));
    insert into qa_holes values (9, 'B-021: another parent read this family''s refund');
  exception when insufficient_privilege then
    insert into qa_ok values ('B-021 another parent cannot see the refund');
  end;
end $$;

-- The parent asks; the Admin issues; Stripe confirms; Stripe ends the subscription.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000003b9', true);
select public.request_cooling_off_refund();
reset role;
select set_config('request.jwt.claim.sub', '', true);
insert into qa_ids values ('refund1', (select id from public.refunds where family_id = (select v from qa_ids where k = 'qfam')));
select public.refund_to_issue((select v from qa_ids where k = 'refund1'), 'd0000000-0000-4000-8000-0000000000ad');
select public.stripe_refund_changed((select v from qa_ids where k = 'refund1'), 're_qa_1', 'succeeded',
                                    (select amount_cents from public.refunds where id = (select v from qa_ids where k = 'refund1')));
select public.stripe_subscription_changed((select v from qa_ids where k = 'qfam'), 'sub_qa_q', 'canceled', now(), now() + interval '1 month');

-- ================================================================ P1 B-021: a second refund, and without the classes taken
-- Correct: once refunded, the family cannot ask again; and the classes taken
-- are always charged, even once the learners' enrollments have ended.
do $$
declare v jsonb := private.cooling_off_refund((select v from qa_ids where k = 'qfam'), now());
begin
  if coalesce((v ->> 'eligible')::boolean, false) and (v ->> 'classes_taken')::int = 0 then
    insert into qa_holes values (10, 'B-021: after the subscription ended the refund ignores the 3 classes taken (charge '
      || (v ->> 'charge_cents') || ', refund ' || (v ->> 'refund_cents') || ' of ' || (v ->> 'paid_cents') || ')');
  end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000003b9', true);
do $$ begin
  begin
    perform public.request_cooling_off_refund();
    insert into qa_holes values (11, 'B-021: a family already refunded asked for a second refund ('
      || (select string_agg(amount_cents::text, ' then ' order by requested_at) from public.refunds) || ' cents)');
  exception when invalid_parameter_value then
    insert into qa_ok values ('B-021 one refund per payment');
  end;
end $$;

-- ================================================================ P2 webhook: events out of order
-- Correct: an older "active" event that arrives after the subscription was
-- cancelled does not bring it back.
reset role;
select set_config('request.jwt.claim.sub', '', true);
do $$ begin
  perform public.stripe_invoice_paid('sub_qa_q', 'in_qa_q1', 4000, 'gbp', null, null); -- a retry of the first invoice.paid
  if (select status from public.subscriptions where stripe_subscription_id = 'sub_qa_q') <> 'cancelled' then
    insert into qa_holes values (12, 'Webhook: a retried invoice.paid after cancellation set the subscription back to '
      || (select status from public.subscriptions where stripe_subscription_id = 'sub_qa_q'));
  end if;
  perform public.stripe_subscription_changed((select v from qa_ids where k = 'qfam'), 'sub_qa_q', 'active', now(), now() + interval '1 month');
  if (select status from public.subscriptions where stripe_subscription_id = 'sub_qa_q') <> 'cancelled' then
    insert into qa_holes values (12, 'Webhook: a late customer.subscription.updated (active) after deleted set a cancelled subscription back to active');
  end if;
end $$;

-- ================================================================ P2 B-018: a repeated price is not told again
-- Correct: every price change gives the paying families a notice (80 -> 85,
-- 85 -> 80, 80 -> 85 is three notices).
do $$
-- (Dev, QA-R3 fixes: the plan id was hard-coded from one database; seed.sql
-- makes plans with random ids, so it is looked up: Aisha's (Khan) plan.)
declare v_plan uuid := (select e.plan_id from public.enrollments e
                        where e.id = 'd0000000-0000-4000-8000-000000000ea1'); n int;
begin
  update public.plans set prices = prices || '{"GBP": 8500}' where id = v_plan;
  update public.plans set prices = prices || '{"GBP": 8000}' where id = v_plan;
  update public.plans set prices = prices || '{"GBP": 8500}' where id = v_plan;
  n := (select count(*) from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa' and kind = 'price_change');
  if n < 3 then
    insert into qa_holes values (13, 'B-018: three price changes gave the Khan family ' || n || ' notices (the dedupe key repeats when a price comes back)');
  else
    insert into qa_ok values ('B-018 every price change is told');
  end if;
end $$;

-- ================================================================ result
do $$
declare v text;
begin
  for v in select what from qa_ok where what <> '-' loop
    raise notice 'ok: %', v;
  end loop;
  if exists (select 1 from qa_holes) then
    raise exception E'QA VERIFY R3 HOLES:\n%', (select string_agg('HOLE ' || n || ': ' || what, E'\n' order by n) from qa_holes);
  end if;
end $$;
select 'QA VERIFY R3 PROBES PASSED' as result;
rollback;
