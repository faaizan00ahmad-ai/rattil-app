-- QA verify round 3 fixes (docs/team/qa_verify_r3.md, migration
-- 20261254000100_qa_r3_fixes.sql): what QA's probe does not already show.
-- On top of supabase/demo_people.sql, in a transaction that rolls back.
--   QA-R3-01 Meet rooms are compared by meeting code;
--   QA-R3-04 one checkout per family; a second subscription never replaces
--            the first; its invoices are not "unknown";
--   QA-R3-06 events older than the stored state are ignored;
--   QA-R3-02/-03/-05/-17 refunds: renewals inside the 14 days, missed
--            classes, the amount fixed at the request, parts and retries,
--            one live refund per payment, a returning family starts anew;
--   QA-R3-08/-12/-13 records: agreements kept, country only by the office;
--   QA-R3-09 a held seat stays held while the checkout page is open;
--   QA-R3-10 a notice for every price change.
begin;

create temp table r3_ids (k text primary key, v uuid);
grant all on r3_ids to public;

-- ================================================================ QA-R3-01 Meet rooms
do $$ begin
  assert private.meet_room_code('https://meet.google.com/abc-defg-hij') = 'abc-defg-hij', 'code';
  assert private.meet_room_code('meet.google.com/ABC-DEFG-HIJ?pli=1') = 'abc-defg-hij', 'code ignores case and query';
  assert private.meet_room_code('https://example.com/abc') is null, 'not Meet';
  assert private.clean_meet_url('meet.google.com/ABC-DEFG-HIJ?authuser=1') = 'https://meet.google.com/abc-defg-hij',
    'stored as the room itself';
  begin
    perform private.clean_meet_url('https://example.com/abc');
    raise exception 'FAIL: not a Meet link accepted';
  exception when invalid_parameter_value then null;
  end;
end $$;
-- Sana uses a room for Aisha (Khan); the office cannot put it on a Rahman
-- class by writing the column directly in another spelling either.
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at)
values ('d0000000-0000-4000-8000-00000000c3c1', 'd0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f1',
        date_trunc('day', now()) + interval '3 days 4 hours', date_trunc('day', now()) + interval '3 days 4 hours 30 minutes');
insert into r3_ids values ('aisha_next', (select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000ea1'
                                            and starts_at > now() + interval '1 hour' and status = 'scheduled' order by starts_at limit 1));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
do $$ begin
  assert public.set_class_link((select v from r3_ids where k = 'aisha_next'), 'meet.google.com/R3-Room?pli=1')
         = 'https://meet.google.com/r3-room', 'set_class_link stores the room';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
do $$ begin
  begin
    update public.class_sessions set meet_url = 'https://meet.google.com/R3-ROOM?hs=1' where id = 'd0000000-0000-4000-8000-00000000c3c1';
    raise exception 'FAIL: another family got the room by a direct write';
  exception when invalid_parameter_value then null;
  end;
end $$;
reset role;

-- ================================================================ fixtures: a new GB family (Rania, learner Hamza)
insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-4000-8000-0000000004b9', 'rania.r3@example.test', '{"full_name": "Rania Saeed"}');
insert into r3_ids values ('slot16', (select sl.id from public.slots sl join public.shifts sh on sh.id = sl.shift_id
                                      where sh.region = 'uk_ie' and sl.start_time = '16:00'));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004b9', true);
select public.submit_onboarding('GB', 'Europe/London', null, jsonb_build_array(
  jsonb_build_object('full_name', 'Hamza R', 'category', 'child', 'age', 9, 'gender', 'male', 'course', 'noorani_qaida',
    'class_minutes', 30, 'teacher_gender', 'male', 'qc_gender', 'male',
    'preferred_slot_id', (select v from r3_ids where k = 'slot16'))), '["data_processing"]', 'test');
-- QA-R3-13: before billing starts the parent may still correct the country.
update public.families set country = 'IE' where parent_id = 'd0000000-0000-4000-8000-0000000004b9';
update public.families set country = 'GB' where parent_id = 'd0000000-0000-4000-8000-0000000004b9';
reset role;
insert into r3_ids values
  ('fam', (select id from public.families where parent_id = 'd0000000-0000-4000-8000-0000000004b9')),
  ('enr', (select e.id from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Hamza R'));
do $$ begin
  assert (select country from public.families where id = (select v from r3_ids where k = 'fam')) = 'GB', 'parent changed country before paying';
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
select public.confirm_allotment((select v from r3_ids where k = 'enr'), 'd0000000-0000-4000-8000-0000000000f2',
                                (select v from r3_ids where k = 'slot16'));
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004b9', true);
select public.agree_to_pay(true, 'test');
reset role;
select set_config('request.jwt.claim.sub', '', true);

-- ================================================================ QA-R3-04/-09 one checkout per family; the seat stays held
-- The hold ends in 5 minutes; the checkout page stays open at least 31.
update public.enrollments set team_held_until = now() + interval '5 minutes' where id = (select v from r3_ids where k = 'enr');
do $$
declare
  v_fam uuid := (select v from r3_ids where k = 'fam');
  a jsonb;
  b jsonb;
begin
  a := public.checkout_reserve(v_fam);
  assert not (a ->> 'reused')::boolean, 'a new checkout';
  assert (a ->> 'expires_at')::timestamptz >= now() + interval '31 minutes', 'open at least 31 minutes';
  assert (select team_held_until from public.enrollments where id = (select v from r3_ids where k = 'enr'))
         >= (a ->> 'expires_at')::timestamptz, 'QA-R3-09: the seat is held while the page is open';
  perform public.checkout_created((a ->> 'id')::uuid, 'cs_r3_1', 'https://checkout.stripe.test/cs_r3_1');
  b := public.checkout_reserve(v_fam);
  assert b ->> 'id' = a ->> 'id' and (b ->> 'reused')::boolean and b ->> 'url' = 'https://checkout.stripe.test/cs_r3_1',
    'the same page again, not a second one';
  begin
    insert into public.checkout_attempts (family_id, expires_at) values (v_fam, now() + interval '1 hour');
    raise exception 'FAIL: two open checkouts';
  exception when unique_violation then null;
  end;
  -- Paid: until the webhook arrives, no new page.
  perform public.checkout_finished('cs_r3_1', 'completed', 'sub_r3_1');
  begin
    perform public.checkout_reserve(v_fam);
    raise exception 'FAIL: a new checkout while the payment is being confirmed';
  exception when invalid_parameter_value then null;
  end;
end $$;
-- Stripe: paid.
select public.stripe_subscription_changed((select v from r3_ids where k = 'fam'), 'sub_r3_1', 'active',
  now(), now() + interval '1 month', null, now() - interval '10 seconds');
select public.stripe_invoice_paid('sub_r3_1', 'in_r3_1', 4000, 'gbp', now(), now() + interval '1 month');
do $$
declare v_fam uuid := (select v from r3_ids where k = 'fam');
begin
  assert (select status from public.enrollments where id = (select v from r3_ids where k = 'enr')) = 'active', 'started';
  assert (select stripe_subscription_id from public.payments where stripe_invoice_id = 'in_r3_1') = 'sub_r3_1', 'payment knows its subscription';
  assert jsonb_array_length((select lines from public.payments where stripe_invoice_id = 'in_r3_1')) = 1, 'the price paid is kept';
  update public.checkout_attempts set finished_at = now() - interval '2 hours' where family_id = v_fam;
  begin
    perform public.checkout_reserve(v_fam);
    raise exception 'FAIL: checkout while subscribed';
  exception when invalid_parameter_value then null;
  end;

  -- A second subscription (two pages paid): recorded, Admins told, never stored over the first.
  assert public.stripe_subscription_changed(v_fam, 'sub_r3_dup', 'active', now(), now() + interval '1 month') = 'duplicate', 'dup';
  assert public.stripe_subscription_changed(v_fam, 'sub_r3_dup', 'active', now(), now() + interval '1 month') = 'duplicate', 'rerun';
  assert (select count(*) from public.duplicate_subscriptions where stripe_subscription_id = 'sub_r3_dup') = 1, 'recorded once';
  assert (select stripe_subscription_id from public.subscriptions where family_id = v_fam) = 'sub_r3_1', 'first one kept';
  assert (select count(*) from public.notifications n join public.profiles p on p.id = n.user_id
          where p.role = 'admin' and n.title = 'A family paid twice') >= 1, 'Admins told';
  assert public.stripe_invoice_paid('sub_r3_dup', 'in_r3_dup', 4000, 'gbp', null, null) = 'duplicate', 'its invoice is not unknown';
  perform public.stripe_invoice_failed('sub_r3_dup', 'in_r3_dup2', 4000, 'gbp');
  assert not exists (select 1 from public.payments where stripe_invoice_id in ('in_r3_dup', 'in_r3_dup2')), 'not recorded as ours';
  assert public.stripe_subscription_changed(v_fam, 'sub_r3_dup', 'canceled', now(), now()) = 'duplicate', 'its end';
  perform public.duplicate_subscription_resolved('sub_r3_dup');
  assert (select resolved_at from public.duplicate_subscriptions where stripe_subscription_id = 'sub_r3_dup') is not null, 'resolved';
  assert (select status from public.subscriptions where family_id = v_fam) = 'active', 'first one still active';
  begin
    perform public.stripe_invoice_paid('sub_r3_nobody', 'in_r3_x', 1, 'gbp', null, null);
    raise exception 'FAIL: unknown subscription accepted';
  exception when no_data_found then null;
  end;

  -- QA-R3-06: events out of order.
  perform public.stripe_subscription_changed(v_fam, 'sub_r3_1', 'active', now(), now() + interval '1 month',
                                             now() + interval '20 days', now());
  assert (select cancel_at from public.subscriptions where family_id = v_fam) is not null, 'cancel stored';
  assert public.stripe_subscription_changed(v_fam, 'sub_r3_1', 'active', now(), now() + interval '1 month',
                                            null, now() - interval '5 seconds') = 'stale', 'older event ignored';
  assert (select cancel_at from public.subscriptions where family_id = v_fam) is not null, 'an older event does not clear cancel_at';
  perform public.stripe_invoice_failed('sub_r3_1', 'in_r3_f', 4000, 'gbp', now());
  assert (select status from public.subscriptions where family_id = v_fam) = 'past_due', 'failed';
  perform public.stripe_invoice_paid('sub_r3_1', 'in_r3_old', 4000, 'gbp', null, null, now() - interval '1 minute');
  assert (select status from public.subscriptions where family_id = v_fam) = 'past_due', 'an older invoice.paid does not reopen';
  assert exists (select 1 from public.payments where stripe_invoice_id = 'in_r3_old' and status = 'paid'), 'but is recorded';
  delete from public.payments where stripe_invoice_id in ('in_r3_old', 'in_r3_f');
  -- Keep my subscription (newer): cleared.
  perform public.stripe_subscription_changed(v_fam, 'sub_r3_1', 'active', now(), now() + interval '1 month',
                                             null, now() + interval '1 second');
  assert (select status = 'active' and cancel_at is null from public.subscriptions where family_id = v_fam), 'newer event applies';
end $$;

-- ================================================================ QA-R3-13 country: office only once billing started, audited
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004b9', true);
do $$ begin
  begin
    update public.families set country = 'US' where parent_id = auth.uid();
    raise exception 'FAIL: parent changed country after paying';
  exception when insufficient_privilege then null;
  end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
update public.families set country = 'IE' where id = (select v from r3_ids where k = 'fam');
update public.families set country = 'GB' where id = (select v from r3_ids where k = 'fam');
reset role;
do $$ begin
  assert (select count(*) from public.audit_log where table_name = 'families' and row_id = (select v from r3_ids where k = 'fam')::text
            and actor_id = 'd0000000-0000-4000-8000-0000000000ad') = 2, 'office country changes audited';
end $$;
-- Nobody writes subscriptions or payments directly, the Admin included.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ begin
  begin
    insert into public.payments (subscription_id, amount_cents, currency, status)
    values ((select id from public.subscriptions limit 1), 1, 'GBP', 'paid');
    raise exception 'FAIL: Admin wrote a payment';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.subscriptions;
    raise exception 'FAIL: Admin deleted subscriptions';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);

-- ================================================================ QA-R3-02/-05/-17 refunds
-- Paid 6 days ago (4000, part month) and the renewal on the 1st 2 days ago
-- (8000). Classes since: 3 held, 1 missed, 1 that nobody marked.
update public.payments set paid_at = now() - interval '6 days' where stripe_invoice_id = 'in_r3_1';
select public.stripe_invoice_paid('sub_r3_1', 'in_r3_2', 8000, 'gbp', null, null);
update public.payments set paid_at = now() - interval '2 days' where stripe_invoice_id = 'in_r3_2';
delete from public.class_sessions where enrollment_id = (select v from r3_ids where k = 'enr') and starts_at <= now();
delete from public.class_sessions
 where team_id = 'd0000000-0000-4000-8000-0000000000f2' and starts_at <= now() and starts_at > now() - interval '5 days';
insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, status)
select (select v from r3_ids where k = 'enr'), 'd0000000-0000-4000-8000-0000000000f2', now() - h, now() - h + interval '30 minutes', s::public.session_status
from (values (interval '98 hours', 'done'), (interval '74 hours', 'done'), (interval '50 hours', 'missed'),
             (interval '26 hours', 'scheduled'), (interval '4 hours', 'done')) x(h, s);
do $$
declare
  v_fam uuid := (select v from r3_ids where k = 'fam');
  q jsonb := private.cooling_off_refund((select v from r3_ids where k = 'fam'), now());
  v_in int := private.classes_in_month(((now() - interval '6 days') at time zone 'Europe/London')::date);
  v_monthly int := ((select lines from public.payments where stripe_invoice_id = 'in_r3_1') -> 0 ->> 'total_cents')::int;
begin
  assert (q ->> 'eligible')::boolean, 'the renewal inside the 14 days keeps the right';
  assert (q ->> 'paid_cents')::int = 12000, 'both payments of the 14 days';
  assert (q ->> 'classes_taken')::int = 3, 'only held classes (not missed, not unmarked)';
  assert (q ->> 'refund_cents')::int = 12000 - round(v_monthly * 3.0 / v_in)::int, 'paid less 3 classes';
  assert jsonb_array_length(q -> 'payments') = 2, 'two payments';
  -- Ended enrollments still count (the subscription status does not matter).
  update public.enrollments set status = 'ended' where id = (select v from r3_ids where k = 'enr');
  assert (private.cooling_off_refund(v_fam, now()) ->> 'classes_taken')::int = 3, 'classes counted after the end';
  update public.enrollments set status = 'active' where id = (select v from r3_ids where k = 'enr');
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004b9', true);
create temp table r3_req as select public.request_cooling_off_refund() as v;
grant all on r3_req to public;
reset role;
select set_config('request.jwt.claim.sub', '', true);
insert into r3_ids values ('refund', (select id from public.refunds where family_id = (select v from r3_ids where k = 'fam')));
-- More classes run before the Admin issues it: the amount stays as confirmed.
insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, status)
values ((select v from r3_ids where k = 'enr'), 'd0000000-0000-4000-8000-0000000000f2', now() - interval '1 hour',
        now() - interval '30 minutes', 'done')
on conflict do nothing;
do $$
declare
  v_id uuid := (select i.v from r3_ids i where i.k = 'refund');
  v_amount int := ((select r.v from r3_req r) ->> 'refund_cents')::int;
  v jsonb;
  p1 uuid;
  p2 uuid;
begin
  assert (select amount_cents from public.refunds where id = v_id) = v_amount, 'stored as confirmed';
  begin
    insert into public.refunds (family_id, payment_id, paid_cents, charge_cents, amount_cents, currency, classes_taken)
    select family_id, payment_id, 1, 0, 1, currency, 0 from public.refunds where id = v_id;
    raise exception 'FAIL: two live refunds for one payment';
  exception when unique_violation then null;
  end;
  v := public.refund_to_issue(v_id, 'd0000000-0000-4000-8000-0000000000ad');
  assert (v ->> 'amount_cents')::int = v_amount, 'QA-R3-17: not recomputed at issue';
  assert jsonb_array_length(v -> 'parts') = case when v_amount > 8000 then 2 else 1 end, 'split over the payments';
  assert ((v -> 'parts' -> 0 ->> 'amount_cents')::int + coalesce((v -> 'parts' -> 1 ->> 'amount_cents')::int, 0)) = v_amount, 'parts add up';
  assert exists (select 1 from public.refund_parts where refund_id = v_id and stripe_invoice_id = 'in_r3_2'
                   and amount_cents = least(8000, v_amount)), 'newest payment first';
  -- QA-R3-03: Stripe accepted the refund, ending the subscription failed.
  -- The row is not reset; Try again returns the same parts and says the
  -- refund is already sent.
  p1 := (v -> 'parts' -> 0 ->> 'part_id')::uuid;
  p2 := (v -> 'parts' -> 1 ->> 'part_id')::uuid;
  perform public.stripe_refund_changed(v_id, 're_r3_a', 'pending', null, p1);
  perform public.refund_marked_sent(v_id);
  perform public.refund_not_sent(v_id);
  assert (select status from public.refunds where id = v_id) = 'pending', 'never reset once sent';
  v := public.refund_to_issue(v_id, 'd0000000-0000-4000-8000-0000000000ad');
  assert (v ->> 'refund_sent')::boolean and not (v ->> 'subscription_ended')::boolean, 'retry only ends the subscription';
  assert (v -> 'parts' -> 0 ->> 'part_id')::uuid = p1, 'same parts, same idempotency keys';
  perform public.refund_subscription_ended(v_id);
  begin
    perform public.refund_to_issue(v_id, 'd0000000-0000-4000-8000-0000000000ad');
    raise exception 'FAIL: issued again after both steps';
  exception when invalid_parameter_value then null;
  end;
  -- Stripe confirms each part: succeeded only when all have.
  perform public.stripe_refund_changed(v_id, 're_r3_a', 'succeeded', null, p1);
  if p2 is not null then
    assert (select status from public.refunds where id = v_id) = 'pending', 'one of two parts done';
    perform public.stripe_refund_changed(v_id, 're_r3_b', 'succeeded', null, p2);
  end if;
  assert (select status from public.refunds where id = v_id) = 'succeeded', 'refunded';
  assert (select amount_cents from public.refunds where id = v_id) = v_amount, 'amount as confirmed';
end $$;
select public.stripe_subscription_changed((select v from r3_ids where k = 'fam'), 'sub_r3_1', 'canceled',
  now(), now(), null, now() + interval '2 seconds');
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004b9', true);
do $$ begin
  assert (public.cooling_off_refund() ->> 'already_refunded')::boolean, 'parent sees it was refunded';
  begin
    perform public.request_cooling_off_refund();
    raise exception 'FAIL: refunded twice';
  exception when invalid_parameter_value then
    assert sqlerrm = 'You have already had a refund for this payment', sqlerrm;
  end;
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
-- A failed refund can be asked again.
update public.refunds set status = 'failed' where id = (select v from r3_ids where k = 'refund');
do $$ begin
  assert (private.cooling_off_refund((select v from r3_ids where k = 'fam'), now()) ->> 'eligible')::boolean, 'after a failure';
end $$;
update public.refunds set status = 'succeeded' where id = (select v from r3_ids where k = 'refund');

-- ================================================================ returning family: a new contract
-- The family comes back: the old cancelled subscription's payments stay its
-- own; the new subscription has its own 14 days. A late event of the old
-- one changes nothing.
update public.enrollments set status = 'awaiting_team', team_held_until = now() + interval '1 day',
                              team_id = 'd0000000-0000-4000-8000-0000000000f2', slot_id = (select v from r3_ids where k = 'slot16')
 where id = (select v from r3_ids where k = 'enr');
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004b9', true);
do $$
declare v_old uuid := (select id from public.consents where family_id = (select id from public.families where parent_id = auth.uid())
                        and kind = 'contract_summary' and withdrawn_at is null);
begin
  perform public.agree_to_pay(true, 'test-2');
  assert (select withdrawn_at from public.consents where id = v_old) is not null, 'QA-R3-08: the paid agreement is kept, replaced';
  assert (select count(*) from public.consents where family_id = (select id from public.families where parent_id = auth.uid())
            and kind = 'contract_summary') = 2, 'a new agreement row';
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
select public.stripe_subscription_changed((select v from r3_ids where k = 'fam'), 'sub_r3_2', 'active', now(), now() + interval '1 month');
select public.stripe_invoice_paid('sub_r3_2', 'in_r3_new', 3000, 'gbp', now(), now() + interval '1 month');
do $$
declare v_fam uuid := (select i.v from r3_ids i where i.k = 'fam'); v jsonb;
begin
  assert (select stripe_subscription_id from public.payments where stripe_invoice_id = 'in_r3_1') = 'sub_r3_1', 'old payments keep the old id';
  v := private.cooling_off_refund(v_fam, now());
  assert (v ->> 'eligible')::boolean and (v ->> 'paid_cents')::int = 3000, 'a new 14 days for the new subscription';
  assert public.stripe_subscription_changed(v_fam, 'sub_r3_1', 'active', now(), now()) = 'ignored', 'old one''s late event';
  assert (select stripe_subscription_id from public.subscriptions where family_id = v_fam) = 'sub_r3_2', 'new one kept';
  assert public.stripe_invoice_paid('sub_r3_1', 'in_r3_late', 100, 'gbp', null, null) = 'applied', 'old one''s late invoice';
  assert (select stripe_subscription_id from public.payments where stripe_invoice_id = 'in_r3_late') = 'sub_r3_1', 'kept as the old one''s';
  assert ((private.cooling_off_refund(v_fam, now())) ->> 'paid_cents')::int = 3000, 'not part of the new 14 days';
  delete from public.payments where stripe_invoice_id = 'in_r3_late';
  assert public.stripe_subscription_changed(v_fam, 'sub_r3_2', 'canceled', now(), now()) = 'applied', 'ended';
  assert public.stripe_subscription_changed(v_fam, 'sub_r3_2', 'active', now(), now()) = 'ignored', 'never resurrected';
end $$;

-- ================================================================ QA-R3-10 every price change is told
do $$
declare v_plan uuid := (select plan_id from public.enrollments where id = 'd0000000-0000-4000-8000-000000000ea1'); n int;
begin
  n := (select count(*) from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa' and kind = 'price_change');
  update public.plans set prices = prices || '{"GBP": 9000}' where id = v_plan;
  update public.plans set prices = prices || '{"GBP": 8000}' where id = v_plan;
  assert (select count(*) from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa' and kind = 'price_change') = n + 2,
    'two changes, two notices';
end $$;

-- ================================================================ QA-R3-11 Copy my data has the notices and refunds
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000004b9', true);
do $$
declare v jsonb := public.export_my_data();
begin
  assert jsonb_array_length(v -> 'notices') = (select count(*) from public.notices), 'every notice of the family';
  assert jsonb_array_length(v -> 'notices') >= 2, 'refund and ended notices at least';
  assert jsonb_array_length(v -> 'refunds') = 1 and v -> 'refunds' -> 0 ->> 'status' = 'succeeded', 'the refund';
end $$;
reset role;

select 'R3 FIXES CHECKS PASSED' as result;
rollback;
