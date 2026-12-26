-- R5-9 (B-033): deleting a parent account erases the people and keeps the
-- records the academy must keep. Runs on top of supabase/demo_people.sql, in
-- a transaction that rolls back. The delete-account Edge Function calls
-- erase_parent as the service role, then deletes the learners' logins and
-- the parent's login; this does the same for the Khan family.
--   1. No personal data is left: no text, varchar or jsonb column of any
--      public table holds the parent's or a learner's name, the parent's
--      email or phone, or a learner's date of birth. Safeguarding concerns
--      are kept unchanged by design (only the DSL sees them).
--   2. The records are kept: the family row (parent_id null, erased_at
--      set), payments, refunds, notices with amounts, consents, attendance,
--      makeup credits and safeguarding concerns, with the same counts.
--   3. One audit_log row 'erase_parent', with no personal data.
--   4. An Admin, a parent or a learner still cannot call erase_parent.
--   5. The office screens still run (admin_dashboard, consents, refunds,
--      overdue families) and show "Deleted family".
-- Prints "PARENT ERASE CHECK PASSED".
begin;
-- Supabase gives the service role the public schema; the test stub does not.
grant usage on schema public to service_role;

-- ---------------------------------------------------------------- the Khan family's records
-- Ahmed Khan (…a0), family …fa, learners Aisha (…5a1, login …a1), Yusuf
-- (…5a2, login …a2), Maryam (…5a3, login …a3); Team Amina (…f1), Teacher
-- Amina (…11), QC Sana (…12). Values below are made up for the check.
update public.students set date_of_birth = date '2015-03-14' where id = 'd0000000-0000-4000-8000-0000000005a1';
update public.students set date_of_birth = date '2013-07-02' where id = 'd0000000-0000-4000-8000-0000000005a2';
update public.students set date_of_birth = date '2011-11-23' where id = 'd0000000-0000-4000-8000-0000000005a3';
update public.families set stripe_customer_id = 'cus_khan_check' where id = 'd0000000-0000-4000-8000-0000000000fa';
insert into public.private_contacts (user_id, phone) values ('d0000000-0000-4000-8000-0000000000a0', '+44 7700 900123')
  on conflict (user_id) do update set phone = excluded.phone;

-- Two past classes for Aisha, with attendance, a lesson log, a daily report
-- and a homework note that name her.
create temp table t_sessions as
select gen_random_uuid() as id, x.s from (values (timestamptz '2025-03-10 10:00+00'), (timestamptz '2025-03-11 10:00+00')) x(s);
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status, group_id)
select t.id, 'd0000000-0000-4000-8000-000000000ea1', 'd0000000-0000-4000-8000-0000000000f1', t.s, t.s + interval '30 minutes',
       'done', gen_random_uuid()
  from t_sessions t;
insert into public.attendance (session_id, attendee, person_id, mark)
select t.id, a.attendee, a.person, 'present'
  from t_sessions t
  cross join (values ('student'::public.attendee_type, 'd0000000-0000-4000-8000-0000000005a1'::uuid),
                     ('teacher'::public.attendee_type, 'd0000000-0000-4000-8000-000000000011'::uuid)) a(attendee, person);
insert into public.lesson_logs (session_id, course, lesson, teacher_notes, homework)
select id, 'noorani_qaida', 'Lesson 4', 'Aisha read well; Ahmed Khan asked about her level.', 'Aisha: read page 3 twice'
  from t_sessions;
insert into public.daily_reports (session_id, qc_notes, minutes_taught, sent_at)
select id, 'Aisha was focused. Born 2015-03-14.', 30, now() from t_sessions;
insert into public.homework_checks (session_id, marked_role, note)
select id, 'parent', 'Done with Maryam helping Aisha' from t_sessions;

-- Chat: the parent, a learner and the Teacher write in the family's thread.
insert into public.chat_threads (id, family_id, student_id)
values ('d0000000-0000-4000-8000-00000000c4a1', 'd0000000-0000-4000-8000-0000000000fa', 'd0000000-0000-4000-8000-0000000005a1');
insert into public.chat_messages (thread_id, sender_id, body) values
  ('d0000000-0000-4000-8000-00000000c4a1', 'd0000000-0000-4000-8000-0000000000a0', 'Salam, this is Ahmed Khan about Aisha.'),
  ('d0000000-0000-4000-8000-00000000c4a1', 'd0000000-0000-4000-8000-0000000000a1', 'Hello from Aisha'),
  ('d0000000-0000-4000-8000-00000000c4a1', 'd0000000-0000-4000-8000-000000000011', 'Aisha did well today, Ahmed Khan.');

-- A complaint with a reply.
insert into public.requests (id, family_id, student_id, type, category, details, resolution, status)
values ('d0000000-0000-4000-8000-00000000c4b1', 'd0000000-0000-4000-8000-0000000000fa',
        'd0000000-0000-4000-8000-0000000005a1', 'complaint', 'teacher',
        'Ahmed Khan: Yusuf and Aisha missed a class', null, 'open');
insert into public.request_events (request_id, action, note, public)
values ('d0000000-0000-4000-8000-00000000c4b1', 'replied', 'Sorry Ahmed Khan, we will add a class for Yusuf.', true);

-- Billing: a paid payment (its lines name the learners), a refund, notices.
insert into public.payments (id, subscription_id, stripe_invoice_id, amount_cents, currency, status, paid_at)
values ('d0000000-0000-4000-8000-00000000c4c1', 'd0000000-0000-4000-8000-0000000005fa', 'in_khan_1', 24000, 'GBP', 'paid',
        timestamptz '2025-03-01 09:00+00');
insert into public.refunds (family_id, payment_id, paid_cents, charge_cents, amount_cents, currency, classes_taken, details)
values ('d0000000-0000-4000-8000-0000000000fa', 'd0000000-0000-4000-8000-00000000c4c1', 24000, 4000, 20000, 'GBP', 2,
        '[{"student_name": "Maryam", "classes": 2}]');
insert into public.notices (family_id, kind, title, body, amount_cents, currency, applies_on, dedupe_key) values
  ('d0000000-0000-4000-8000-0000000000fa', 'renewal', 'Renewal for Aisha, Yusuf and Maryam',
   'Dear Ahmed Khan, your plan renews at £240.', 24000, 'GBP', date '2025-04-01', 'khan-renewal-1'),
  ('d0000000-0000-4000-8000-0000000000fa', 'refund', 'Refund', 'We refunded £200 to Ahmed.', 20000, 'GBP',
   date '2025-03-20', 'khan-refund-1');

-- A consent per learner exists in demo_people; a makeup credit; a concern.
insert into public.makeup_credits (enrollment_id, reason, expires_at)
values ('d0000000-0000-4000-8000-000000000ea1', 'academy_cancelled', timestamptz '2025-05-01');
insert into public.safeguarding_concerns (reporter_id, reporter_name, reporter_role, student_id, family_id, learner_name, what)
values ('d0000000-0000-4000-8000-000000000011', 'Ustadha Amina', 'teacher', 'd0000000-0000-4000-8000-0000000005a1',
        'd0000000-0000-4000-8000-0000000000fa', 'Aisha', 'Something to note.');

-- Notices to the people, and one to the Teacher about the thread.
insert into public.notifications (user_id, kind, title, body) values
  ('d0000000-0000-4000-8000-0000000000a0', 'x', 'Hello Ahmed Khan', null),
  ('d0000000-0000-4000-8000-0000000000a1', 'x', 'Hello Aisha', null);
insert into public.notifications (user_id, kind, title, body, data)
values ('d0000000-0000-4000-8000-000000000011', 'chat', 'New message about Aisha', 'Aisha did well',
        jsonb_build_object('thread_id', 'd0000000-0000-4000-8000-00000000c4a1'));
insert into public.device_tokens (token, user_id, platform) values
  ('tok-khan-parent', 'd0000000-0000-4000-8000-0000000000a0', 'android'),
  ('tok-khan-aisha', 'd0000000-0000-4000-8000-0000000000a1', 'android');

-- ---------------------------------------------------------------- the scan
-- Every place (table.column) in public that holds a Khan value. Safeguarding
-- concerns are kept unchanged on purpose.
create temp table t_needles (needle text, pattern text);
insert into t_needles values
  ('parent name', '\mAhmed Khan\M'),
  ('parent email', 'ahmed@rattil\.demo'),
  ('parent phone', '7700 ?900 ?123'),
  ('learner Aisha', '\mAisha\M'),
  ('learner Yusuf', '\mYusuf\M'),
  ('learner Maryam', '\mMaryam\M'),
  ('birth date', '2015-03-14|2013-07-02|2011-11-23');

create function pg_temp.khan_hits() returns table (place text, needle text, n bigint)
language plpgsql as $$
declare c record; k record; v bigint;
begin
  for c in select cc.table_name, cc.column_name
             from information_schema.columns cc
             join information_schema.tables t on t.table_schema = cc.table_schema and t.table_name = cc.table_name
            where cc.table_schema = 'public' and t.table_type = 'BASE TABLE'
              and cc.data_type in ('text', 'character varying', 'jsonb', 'json', 'ARRAY')
              and cc.table_name <> 'safeguarding_concerns' loop
    for k in select * from t_needles loop
      execute format('select count(*) from public.%I where %I::text ~* %L', c.table_name, c.column_name, k.pattern) into v;
      if v > 0 then
        place := c.table_name || '.' || c.column_name; needle := k.needle; n := v;
        return next;
      end if;
    end loop;
  end loop;
end $$;

-- The scan sees the data before the erase (so it is not trivially empty).
do $$
declare v int;
begin
  select count(distinct place) into v from pg_temp.khan_hits();
  if v < 10 then
    raise exception 'PARENT ERASE CHECK: the scan found the Khan data in only % places before the erase', v;
  end if;
end $$;

create temp table t_before as
select (select count(*) from public.payments p join public.subscriptions s on s.id = p.subscription_id
         where s.family_id = 'd0000000-0000-4000-8000-0000000000fa') as payments,
       (select count(*) from public.refunds where family_id = 'd0000000-0000-4000-8000-0000000000fa') as refunds,
       (select count(*) from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa') as notices,
       (select sum(amount_cents) from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa') as notice_cents,
       (select count(*) from public.consents where family_id = 'd0000000-0000-4000-8000-0000000000fa') as consents,
       (select count(*) from public.attendance where session_id in (select id from t_sessions)) as attendance,
       (select count(*) from public.makeup_credits where enrollment_id = 'd0000000-0000-4000-8000-000000000ea1') as makeups,
       (select count(*) from public.safeguarding_concerns where family_id = 'd0000000-0000-4000-8000-0000000000fa') as concerns,
       (select count(*) from public.chat_messages where thread_id = 'd0000000-0000-4000-8000-00000000c4a1') as messages,
       (select count(*) from public.students where family_id = 'd0000000-0000-4000-8000-0000000000fa') as learners;

-- ---------------------------------------------------------------- 4. still refused
do $$
declare who uuid;
begin
  foreach who in array array['d0000000-0000-4000-8000-0000000000ad'::uuid,   -- Admin
                             'd0000000-0000-4000-8000-0000000000a0'::uuid,   -- the parent
                             'd0000000-0000-4000-8000-0000000000a1'::uuid] loop -- a learner
    perform set_config('request.jwt.claim.sub', who::text, true);
    perform set_config('role', 'authenticated', true);
    begin
      perform public.erase_parent('d0000000-0000-4000-8000-0000000000a0');
      raise exception 'PARENT ERASE CHECK: % called erase_parent', who;
    exception when insufficient_privilege then null;
    end;
    perform set_config('role', 'postgres', true);
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
  assert not has_function_privilege('anon', 'public.erase_parent(uuid)', 'execute'), 'anon may not erase';
  assert not has_function_privilege('authenticated', 'public.erase_parent(uuid)', 'execute'), 'signed in may not erase';
  assert has_function_privilege('service_role', 'public.erase_parent(uuid)', 'execute'), 'service role may erase';
end $$;

-- ---------------------------------------------------------------- the erase, as the Edge Function does it
select set_config('request.jwt.claim.sub', '', true);
set local role service_role;
do $$ begin
  -- Not a parent: refused.
  begin
    perform public.erase_parent('d0000000-0000-4000-8000-000000000011');
    raise exception 'PARENT ERASE CHECK: erase_parent erased a Teacher';
  exception when insufficient_privilege then null; end;
  begin
    perform public.erase_parent('d0000000-0000-4000-8000-0000000000a1');
    raise exception 'PARENT ERASE CHECK: erase_parent erased a learner';
  exception when insufficient_privilege then null; end;
end $$;
select public.erase_parent('d0000000-0000-4000-8000-0000000000a0');
reset role;
delete from auth.users where id in ('d0000000-0000-4000-8000-0000000000a1', 'd0000000-0000-4000-8000-0000000000a2',
                                    'd0000000-0000-4000-8000-0000000000a3');
delete from auth.users where id = 'd0000000-0000-4000-8000-0000000000a0';

-- ---------------------------------------------------------------- 1. no personal data left
do $$
declare r record; v_bad text := '';
begin
  for r in select * from pg_temp.khan_hits() loop
    v_bad := v_bad || format(' %s (%s, %s rows);', r.place, r.needle, r.n);
  end loop;
  if v_bad <> '' then
    raise exception 'PARENT ERASE CHECK: personal data left in%', v_bad;
  end if;
  if exists (select 1 from public.chat_messages
              where thread_id = 'd0000000-0000-4000-8000-00000000c4a1' and body <> '(deleted)') then
    raise exception 'PARENT ERASE CHECK: chat text left';
  end if;
  if exists (select 1 from public.students where family_id = 'd0000000-0000-4000-8000-0000000000fa'
              and (full_name <> 'Deleted learner' or date_of_birth is not null or gender is not null
                   or level is not null or user_id is not null or login_username is not null
                   or status <> 'inactive')) then
    raise exception 'PARENT ERASE CHECK: a learner keeps personal fields';
  end if;
  if exists (select 1 from public.private_contacts where user_id = 'd0000000-0000-4000-8000-0000000000a0')
     or exists (select 1 from public.profiles where id in ('d0000000-0000-4000-8000-0000000000a0',
                'd0000000-0000-4000-8000-0000000000a1', 'd0000000-0000-4000-8000-0000000000a2',
                'd0000000-0000-4000-8000-0000000000a3')) then
    raise exception 'PARENT ERASE CHECK: a profile or phone of the family is left';
  end if;
  if exists (select 1 from public.notifications where user_id in ('d0000000-0000-4000-8000-0000000000a0',
               'd0000000-0000-4000-8000-0000000000a1'))
     or exists (select 1 from public.device_tokens where token in ('tok-khan-parent', 'tok-khan-aisha')) then
    raise exception 'PARENT ERASE CHECK: notifications or push tokens left';
  end if;
  if exists (select 1 from public.enrollments e join public.students s on s.id = e.student_id
              where s.family_id = 'd0000000-0000-4000-8000-0000000000fa' and e.status <> 'ended')
     or exists (select 1 from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
                 join public.students s on s.id = e.student_id
                 where s.family_id = 'd0000000-0000-4000-8000-0000000000fa'
                   and cs.status = 'scheduled' and cs.starts_at > now()) then
    raise exception 'PARENT ERASE CHECK: the family still has places or future classes';
  end if;
end $$;

-- ---------------------------------------------------------------- 2. the records are kept
do $$
declare b record;
begin
  select * into b from t_before;
  if not exists (select 1 from public.families where id = 'd0000000-0000-4000-8000-0000000000fa'
                  and parent_id is null and erased_at is not null) then
    raise exception 'PARENT ERASE CHECK: the family row is not kept as erased';
  end if;
  if (select count(*) from public.payments p join public.subscriptions s on s.id = p.subscription_id
       where s.family_id = 'd0000000-0000-4000-8000-0000000000fa') <> b.payments
     or (select amount_cents from public.payments where id = 'd0000000-0000-4000-8000-00000000c4c1') <> 24000 then
    raise exception 'PARENT ERASE CHECK: payments not kept';
  end if;
  if (select count(*) from public.refunds where family_id = 'd0000000-0000-4000-8000-0000000000fa') <> b.refunds then
    raise exception 'PARENT ERASE CHECK: refunds not kept';
  end if;
  if (select count(*) from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa') <> b.notices
     or (select sum(amount_cents) from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fa') <> b.notice_cents
     or not exists (select 1 from public.notices where dedupe_key = 'khan-renewal-1'
                     and applies_on = date '2025-04-01' and body like 'Dear the family,%') then
    raise exception 'PARENT ERASE CHECK: notices (amounts, dates) not kept, or names not replaced';
  end if;
  if (select count(*) from public.consents where family_id = 'd0000000-0000-4000-8000-0000000000fa') <> b.consents
     or b.consents = 0 then
    raise exception 'PARENT ERASE CHECK: consents not kept';
  end if;
  if (select count(*) from public.attendance where session_id in (select id from t_sessions)) <> b.attendance then
    raise exception 'PARENT ERASE CHECK: attendance not kept';
  end if;
  if (select count(*) from public.makeup_credits where enrollment_id = 'd0000000-0000-4000-8000-000000000ea1') <> b.makeups then
    raise exception 'PARENT ERASE CHECK: makeup credits not kept';
  end if;
  if (select count(*) from public.safeguarding_concerns where family_id = 'd0000000-0000-4000-8000-0000000000fa'
       and student_id = 'd0000000-0000-4000-8000-0000000005a1' and learner_name = 'Aisha') <> b.concerns then
    raise exception 'PARENT ERASE CHECK: safeguarding concerns changed';
  end if;
  if (select count(*) from public.chat_messages where thread_id = 'd0000000-0000-4000-8000-00000000c4a1') <> b.messages
     or (select count(*) from public.students where family_id = 'd0000000-0000-4000-8000-0000000000fa') <> b.learners then
    raise exception 'PARENT ERASE CHECK: chat rows or learner rows not kept';
  end if;
  if (select lesson from public.lesson_logs where session_id = (select id from t_sessions limit 1)) <> 'Lesson 4'
     or (select minutes_taught from public.daily_reports where session_id = (select id from t_sessions limit 1)) <> 30 then
    raise exception 'PARENT ERASE CHECK: lesson or minutes lost';
  end if;
  if (select stripe_customer_id from public.families where id = 'd0000000-0000-4000-8000-0000000000fa')
     is distinct from 'cus_khan_check' then
    raise exception 'PARENT ERASE CHECK: the Stripe customer id is not kept';
  end if;
end $$;

-- ---------------------------------------------------------------- 3. logged, with no personal data
do $$
declare v_row public.audit_log;
begin
  if (select count(*) from public.audit_log where action = 'erase_parent') <> 1 then
    raise exception 'PARENT ERASE CHECK: expected one erase_parent audit row';
  end if;
  select * into v_row from public.audit_log where action = 'erase_parent';
  if v_row.row_id <> 'd0000000-0000-4000-8000-0000000000fa' or v_row.new_data ->> 'who' <> 'self'
     or v_row.created_at is null then
    raise exception 'PARENT ERASE CHECK: the audit row lacks the family, who or when: %', to_jsonb(v_row);
  end if;
  if to_jsonb(v_row)::text ~* '(Ahmed|Khan|Aisha|Yusuf|Maryam|@|7700)' then
    raise exception 'PARENT ERASE CHECK: the audit row holds personal data';
  end if;
end $$;

-- ---------------------------------------------------------------- 5. office screens still run
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
set local role authenticated;
do $$ begin
  perform public.admin_dashboard();
  if not exists (select 1 from public.consent_records() c
                  where c.family = 'Deleted family' and c.learner = 'Deleted learner') then
    raise exception 'PARENT ERASE CHECK: consent records do not show the deleted family';
  end if;
  if not exists (select 1 from public.refund_list() r where r.family = 'Deleted family') then
    raise exception 'PARENT ERASE CHECK: refund list does not show the deleted family';
  end if;
  perform count(*) from public.overdue_families;
end $$;
reset role;

select 'PARENT ERASE CHECK PASSED';
rollback;
