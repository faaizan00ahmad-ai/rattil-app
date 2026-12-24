-- Checks B-071: Scholars ("Ask a scholar", "Book a call with a scholar").
-- Runs on top of supabase/demo_people.sql (docs/team/db_checks.sh and CI), in
-- a transaction that rolls back.
--   * access: row level security on every scholar table, no direct writes,
--     nothing for anon; the Admin alone changes the settings;
--   * who may ask or book: parents, readers who confirm 18+, adult learners;
--     not learners under 18 or staff; a call for a child needs the parent
--     present and only the child's own parent books it;
--   * questions: asker sees own, scholars the queue (female-only questions
--     only for female scholars), names kept private, answers notified, one
--     follow-up, assignment rules;
--   * the library shows only Admin-approved anonymised copies the asker
--     allowed, and only while it is on;
--   * calls: open slots from the scholar's weekly times, no double booking
--     (also by a direct insert: the exclusion constraint), paid calls
--     refused while a price is set, join on Meet or in the app following the
--     Admin's switches, cancel and reschedule cut-off, reminders, concerns;
--   * a deleted reader's questions go, the approved library copy stays.
begin;
grant usage on schema public to service_role;

-- Two more scholars for the checks: Ustadha Khadija (female) and Ustadh
-- Idris (male), neither of them a lead scholar.
insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-4000-8000-0000000000d2', 'khadija@rattil.test', '{"full_name": "Ustadha Khadija"}'),
  ('d0000000-0000-4000-8000-0000000000d3', 'idris@rattil.test', '{"full_name": "Ustadh Idris"}');
select public.setup_staff('d0000000-0000-4000-8000-0000000000d2', 'Ustadha Khadija', 'scholar', 'female', 'monthly', 0);
select public.setup_staff('d0000000-0000-4000-8000-0000000000d3', 'Ustadh Idris', 'scholar', 'male', 'monthly', 0);

-- An adult learner of the Rahman family with her own login.
insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-4000-8000-0000000000b9', 'sumayya@learners.rattil.app', '{"full_name": "Sumayya"}');
update public.profiles set role = 'learner' where id = 'd0000000-0000-4000-8000-0000000000b9';
insert into public.students (family_id, full_name, category, gender, course, user_id, login_username)
values ('d0000000-0000-4000-8000-0000000000fb', 'Sumayya', 'adult', 'female', 'tajweed', 'd0000000-0000-4000-8000-0000000000b9', 'sumayya');

do $$
declare t text;
begin
  assert not exists (select 1 from public.staff_profiles where user_id = 'd0000000-0000-4000-8000-0000000000d2'),
         'a scholar has no staff (payroll) profile';
  assert (select gender from public.scholar_profiles where user_id = 'd0000000-0000-4000-8000-0000000000d2') = 'female', 'gender kept';
  foreach t in array array['scholar_profiles', 'scholar_availability', 'scholar_questions', 'scholar_answers',
                           'scholar_qa_library', 'scholar_bookings', 'scholar_call_concerns'] loop
    assert (select relrowsecurity from pg_class where oid = ('public.' || t)::regclass), t || ' has row level security';
    assert not has_table_privilege('authenticated', 'public.' || t, 'insert'), t || ': no direct inserts';
    assert not has_table_privilege('authenticated', 'public.' || t, 'update'), t || ': no direct updates';
    assert not has_table_privilege('authenticated', 'public.' || t, 'delete'), t || ': no direct deletes';
    assert not has_table_privilege('anon', 'public.' || t, 'select'), t || ': nothing for anon';
  end loop;
  assert not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and (p.proname like '%scholar%' or p.proname = 'qa_library')
      and has_function_privilege('anon', p.oid, 'execute')
      -- The guest browse (20261262000100): the switches, the scholars and
      -- their free times. Asking and booking stay signed-in only.
      and p.proname not in ('scholar_settings', 'guest_scholars', 'guest_scholar_slots')), 'no other scholar function for anon';
  assert has_function_privilege('authenticated', 'public.ask_scholar(text, text, boolean, boolean, boolean, boolean)', 'execute'),
         'signed in may ask';
end $$;

set local role authenticated;

-- ================================================================ settings
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia (Coordinator)
do $$ begin
  assert (public.scholar_settings() ->> 'ask_enabled')::boolean, 'demo: ask is on';
  begin
    perform public.admin_set_scholar_settings(false, false, false, 72, 12, '{}');
    raise exception 'FAIL: the Coordinator changed scholar settings';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  begin
    perform public.admin_set_scholar_settings(true, true, true, 0, 12, '{}');
    raise exception 'FAIL: answer due in 0 hours';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_set_scholar_settings(true, true, true, 72, 12, '{"GBP": -5}');
    raise exception 'FAIL: a negative price';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_set_scholar_settings(true, true, true, 72, 12, '{"JPY": 500}');
    raise exception 'FAIL: a price in another currency';
  exception when invalid_parameter_value then null; end;
  assert (public.admin_set_scholar_settings(true, true, true, 48, 12, '{"GBP": 0, "USD": 0}') ->> 'answer_due_hours')::int = 48,
         'the Admin sets them';
end $$;

-- ================================================================ who may ask
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza (reader)
do $$ declare v uuid; begin
  begin
    perform public.ask_scholar('salah', 'How do I make up a missed prayer?', false, false, true, false);
    raise exception 'FAIL: a reader asked without confirming 18+';
  exception when invalid_parameter_value then null; end;
  v := public.ask_scholar('salah', 'How do I make up a missed prayer?', false, false, true, true);
  perform set_config('test.q_hamza', v::text, true);
  assert (select count(*) from public.scholar_questions) = 1, 'a reader sees only his own question';
  assert (select due_at from public.scholar_questions where id = v) between now() + interval '47 hours' and now() + interval '49 hours',
         'due after the Admin''s hours';
  begin
    perform public.ask_scholar('jinn', 'x', false, false, false, true);
    raise exception 'FAIL: an unknown topic';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.ask_scholar('other', repeat('a', 2001), false, false, false, true);
    raise exception 'FAIL: over 2000 characters';
  exception when invalid_parameter_value then null; end;
  begin
    insert into public.scholar_questions (asker_id, category, body, due_at) values (auth.uid(), 'other', 'x', now());
    raise exception 'FAIL: wrote a question directly';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a1', true); -- Aisha (child learner)
do $$ begin
  begin
    perform public.ask_scholar('salah', 'Can I ask?', false, false, false, true);
    raise exception 'FAIL: a child learner asked';
  exception when insufficient_privilege then null; end;
  assert (select count(*) from public.scholar_questions) = 0, 'a child learner sees no questions';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina (Teacher)
do $$ begin
  begin
    perform public.ask_scholar('salah', 'Staff question', false, false, false, true);
    raise exception 'FAIL: a Teacher asked';
  exception when insufficient_privilege then null; end;
  assert (select count(*) from public.scholar_questions) = 0, 'a Teacher sees no questions';
  assert (select count(*) from public.scholar_answers) = 0, 'or answers';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b9', true); -- Sumayya (adult learner)
do $$ begin
  perform set_config('test.q_sumayya', public.ask_scholar('fasting', 'Can I fast while travelling?', false, true, false, false)::text, true);
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed (parent)
do $$ begin
  perform set_config('test.q_ahmed', public.ask_scholar('family', 'A private family question', true, true, false, false)::text, true);
  assert (select count(*) from public.scholar_questions) = 3, 'Ahmed sees his two demo questions and the new one';
  assert (select asker_name from public.scholar_questions_list() where id = current_setting('test.q_ahmed')::uuid) = 'Ahmed Khan',
         'the asker sees his own name';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima (parent)
do $$ begin
  assert (select count(*) from public.scholar_questions) = 0, 'Fatima sees nobody else''s questions';
  assert (select count(*) from public.scholar_questions_list()) = 0, 'not through the list either';
  begin
    perform public.ask_scholar_follow_up(current_setting('test.q_hamza')::uuid, 'And this?');
    raise exception 'FAIL: a follow-up to someone else''s question';
  exception when insufficient_privilege then null; end;
end $$;

-- ================================================================ scholars and the queue
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d3', true); -- Ustadh Idris (male)
do $$
declare r record;
begin
  -- Queue: open questions, but not the ones asking for a female scholar.
  assert exists (select 1 from public.scholar_questions_list() where id = current_setting('test.q_hamza')::uuid), 'Idris sees Hamza''s';
  assert not exists (select 1 from public.scholar_questions_list() where id = current_setting('test.q_ahmed')::uuid),
         'a female-only question is hidden from a male scholar';
  assert not exists (select 1 from public.scholar_questions where id = current_setting('test.q_sumayya')::uuid), 'also in the table';
  select * into r from public.scholar_questions_list() where id = current_setting('test.q_hamza')::uuid;
  assert r.asker_name = 'Hamza', 'name shown when not kept private';
  begin
    perform public.claim_scholar_question(current_setting('test.q_ahmed')::uuid);
    raise exception 'FAIL: a male scholar took a female-only question';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.assign_scholar_question(current_setting('test.q_hamza')::uuid, 'd0000000-0000-4000-8000-0000000000d3');
    raise exception 'FAIL: a scholar who is not a lead assigned a question';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d2', true); -- Ustadha Khadija (female)
do $$
declare r record;
begin
  select * into r from public.scholar_questions_list() where id = current_setting('test.q_ahmed')::uuid;
  assert r.id is not null and r.asker_name is null and r.keep_private, 'female scholar sees it, without the private name';
  perform public.claim_scholar_question(current_setting('test.q_sumayya')::uuid);
  assert (select scholar_id from public.scholar_questions where id = current_setting('test.q_sumayya')::uuid)
         = 'd0000000-0000-4000-8000-0000000000d2', 'Khadija took Sumayya''s question';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia (office)
do $$ begin
  assert (select asker_name from public.scholar_questions_list() where id = current_setting('test.q_ahmed')::uuid) = 'Ahmed Khan',
         'the office sees who asked';
  begin
    perform public.assign_scholar_question(current_setting('test.q_ahmed')::uuid, 'd0000000-0000-4000-8000-0000000000d3');
    raise exception 'FAIL: gave a female-only question to a male scholar';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.assign_scholar_question(current_setting('test.q_ahmed')::uuid, 'd0000000-0000-4000-8000-000000000011');
    raise exception 'FAIL: gave a question to a Teacher';
  exception when invalid_parameter_value then null; end;
  perform public.assign_scholar_question(current_setting('test.q_ahmed')::uuid, 'd0000000-0000-4000-8000-0000000000d2');
  -- Hamza's question to the demo scholar.
  perform public.assign_scholar_question(current_setting('test.q_hamza')::uuid, 'd0000000-0000-4000-8000-0000000000d1');
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d3', true); -- Idris
do $$ begin
  assert not exists (select 1 from public.scholar_questions where id = current_setting('test.q_hamza')::uuid),
         'once given to a scholar it leaves the others'' queue';
  begin
    perform public.answer_scholar_question(current_setting('test.q_hamza')::uuid, 'My answer');
    raise exception 'FAIL: answered another scholar''s question';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true); -- Shaykh Hamza (lead)
do $$ begin
  perform public.answer_scholar_question(current_setting('test.q_hamza')::uuid,
    'Make it up as soon as you remember, in the same form. General guidance only.');
  begin
    perform public.answer_scholar_question(current_setting('test.q_hamza')::uuid, 'Again');
    raise exception 'FAIL: answered twice';
  exception when invalid_parameter_value then null; end;
end $$;

-- ================================================================ the asker reads the answer, one follow-up
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza (reader)
do $$
declare r record; v uuid;
begin
  select * into r from public.scholar_questions_list() where id = current_setting('test.q_hamza')::uuid;
  assert r.status = 'answered' and r.answer like 'Make it up%' and r.scholar_name = 'Shaykh Hamza', 'Hamza reads the answer';
  assert (select count(*) from public.scholar_answers) = 1, 'and only his own answer';
  assert exists (select 1 from public.notifications where kind = 'scholar_answer'), 'Hamza was told';
  v := public.ask_scholar_follow_up(current_setting('test.q_hamza')::uuid, 'What if I missed several?');
  assert (select scholar_id from public.scholar_questions where id = v) = 'd0000000-0000-4000-8000-0000000000d1'
         and (select status from public.scholar_questions where id = v) = 'assigned', 'the follow-up goes to the same scholar';
  begin
    perform public.ask_scholar_follow_up(current_setting('test.q_hamza')::uuid, 'And one more?');
    raise exception 'FAIL: a second follow-up';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.ask_scholar_follow_up(v, 'A follow-up to the follow-up');
    raise exception 'FAIL: a follow-up to a follow-up';
  exception when invalid_parameter_value then null; end;
  -- Nothing is published until the Admin approves.
  assert (select count(*) from public.qa_library()) = 2, 'only the two demo answers in the library';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  begin
    perform public.ask_scholar_follow_up(current_setting('test.q_ahmed')::uuid, 'Any news?');
    raise exception 'FAIL: a follow-up before the answer';
  exception when invalid_parameter_value then null; end;
end $$;

-- ================================================================ the library
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia
do $$ begin
  begin
    perform public.approve_scholar_publish(current_setting('test.q_hamza')::uuid, 'Q', 'A');
    raise exception 'FAIL: the Coordinator published';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  begin
    perform public.approve_scholar_publish(current_setting('test.q_sumayya')::uuid, 'Q', 'A');
    raise exception 'FAIL: published an unanswered question the asker did not allow';
  exception when invalid_parameter_value then null; end;
  perform public.approve_scholar_publish(current_setting('test.q_hamza')::uuid,
    'How do I make up a missed prayer?', 'Make it up as soon as you remember, in the same form.');
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima
do $$ begin
  assert (select count(*) from public.qa_library()) = 3, 'approved copy is in the library for everyone';
  assert (select count(*) from public.qa_library('salah', null)) = 2, 'by topic';
  assert (select count(*) from public.qa_library(null, 'missed prayer')) = 1, 'by search';
  assert (select count(*) from public.scholar_qa_library) = 0, 'the table itself is not readable';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.admin_set_scholar_settings(true, true, false, 48, 12, '{}');
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima
do $$ begin
  assert (select count(*) from public.qa_library()) = 0, 'library off: nothing';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert (select count(*) from public.qa_library()) = 3, 'the office still sees it';
  perform public.admin_set_scholar_settings(true, true, true, 48, 12, '{}');
end $$;
-- The asker withdraws: the copy comes out.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  perform public.set_question_publish(current_setting('test.q_hamza')::uuid, false);
  assert (select count(*) from public.qa_library()) = 2, 'withdrawn copy removed';
  perform public.set_question_publish(current_setting('test.q_hamza')::uuid, true);
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.approve_scholar_publish(current_setting('test.q_hamza')::uuid,
    'How do I make up a missed prayer?', 'Make it up as soon as you remember, in the same form.');
end $$;

-- ================================================================ open slots and booking
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza (reader)
do $$
declare v_slot timestamptz; v_late timestamptz; v uuid; n int;
begin
  assert (select count(*) from public.list_scholars()) = 3, 'three active scholars listed';
  assert (select bio from public.list_scholars() where full_name = 'Shaykh Hamza') like 'Teaches Tajweed%', 'with the bio';
  assert (select count(*) from public.scholar_profiles) = 0, 'the profile table itself is not readable';
  select count(*) into n from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now(), now() + interval '3 days');
  assert n > 0, 'Shaykh Hamza has open slots';
  assert not exists (select 1 from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now(), now() + interval '3 days') s
                     where (s.starts_at at time zone 'Europe/London')::time < '09:00'
                        or (s.ends_at at time zone 'Europe/London')::time > '21:00'
                        or extract(minute from s.starts_at at time zone 'Europe/London') not in (0, 30)
                        or s.ends_at - s.starts_at <> interval '30 minutes'
                        or s.starts_at < now() + interval '1 hour'),
         'slots are 30 minutes, on the half hour, 09:00 to 21:00 London time, from an hour ahead';
  assert (select count(*) from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d2', now(), now() + interval '3 days')) = 0,
         'no weekly times: no slots';
  -- A slot two days ahead (outside the 12-hour cut-off).
  select starts_at into v_slot from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now() + interval '2 days',
                                                              now() + interval '3 days') order by 1 limit 1;
  select starts_at into v_late from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now() + interval '2 days',
                                                              now() + interval '3 days') order by 1 offset 3 limit 1;
  perform set_config('test.slot', v_slot::text, true);
  perform set_config('test.slot_late', v_late::text, true);
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', v_slot, 'Prayer', null, false, false);
    raise exception 'FAIL: a reader booked without confirming 18+';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', v_slot + interval '7 minutes', 'Prayer', null, false, true);
    raise exception 'FAIL: booked a time that is not a slot';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', now() + interval '40 days', 'Prayer', null, false, true);
    raise exception 'FAIL: booked more than four weeks ahead';
  exception when invalid_parameter_value then null; end;
  v := public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', v_slot, 'Prayer', null, false, true);
  perform set_config('test.call_hamza', v::text, true);
  assert (select ends_at - starts_at from public.scholar_bookings where id = v) = interval '30 minutes', 'a 30-minute call';
  assert not exists (select 1 from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', v_slot, v_slot + interval '1 minute')),
         'the slot is no longer offered';
  begin
    insert into public.scholar_bookings (scholar_id, booker_id, starts_at, ends_at)
    values ('d0000000-0000-4000-8000-0000000000d1', auth.uid(), v_slot, v_slot + interval '30 minutes');
    raise exception 'FAIL: wrote a booking directly';
  exception when insufficient_privilege then null; end;
end $$;

-- The database itself refuses a double booking (exclusion constraint).
reset role;
do $$ begin
  begin
    insert into public.scholar_bookings (scholar_id, booker_id, starts_at, ends_at)
    values ('d0000000-0000-4000-8000-0000000000d1', 'd0000000-0000-4000-8000-0000000000b0',
            current_setting('test.slot')::timestamptz + interval '15 minutes', current_setting('test.slot')::timestamptz + interval '45 minutes');
    raise exception 'FAIL: an overlapping booking was stored';
  exception when exclusion_violation then null; end;
  -- A cancelled booking does not hold the time.
  insert into public.scholar_bookings (scholar_id, booker_id, starts_at, ends_at, status)
  values ('d0000000-0000-4000-8000-0000000000d1', 'd0000000-0000-4000-8000-0000000000b0',
          current_setting('test.slot')::timestamptz, current_setting('test.slot')::timestamptz + interval '30 minutes', 'cancelled');
end $$;
set local role authenticated;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima
do $$ begin
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', current_setting('test.slot')::timestamptz, 'Mine', null, false, false);
    raise exception 'FAIL: double booked through the function';
  exception when invalid_parameter_value then null; end;
  assert (select count(*) from public.scholar_bookings where status = 'booked') = 0, 'Fatima sees nobody else''s calls';
  assert (select count(*) from public.scholar_calls_list(now() - interval '1 day', now() + interval '30 days')) = 1,
         'only her own (cancelled) row';
  begin
    perform public.scholar_call_join_info(current_setting('test.call_hamza')::uuid);
    raise exception 'FAIL: joined someone else''s call';
  exception when insufficient_privilege then null; end;
  begin
    perform public.report_scholar_call_concern(current_setting('test.call_hamza')::uuid, 'Not my call');
    raise exception 'FAIL: reported a concern about someone else''s call';
  exception when insufficient_privilege then null; end;
  -- Booking for a learner who is not hers.
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', current_setting('test.slot_late')::timestamptz, 'x',
                                     'd0000000-0000-4000-8000-0000000005a1', true, false);
    raise exception 'FAIL: booked for another family''s child';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a1', true); -- Aisha (child learner)
do $$ begin
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', current_setting('test.slot_late')::timestamptz, 'x', null, false, true);
    raise exception 'FAIL: a child learner booked a call';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed, for Aisha
do $$ declare v uuid; begin
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', current_setting('test.slot_late')::timestamptz,
                                     'Aisha''s question', 'd0000000-0000-4000-8000-0000000005a1', false, false);
    raise exception 'FAIL: booked a child''s call without a parent present';
  exception when invalid_parameter_value then null; end;
  v := public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', current_setting('test.slot_late')::timestamptz,
                                'Aisha''s question', 'd0000000-0000-4000-8000-0000000005a1', true, false);
  perform set_config('test.call_aisha', v::text, true);
  assert (select parent_present and student_id = 'd0000000-0000-4000-8000-0000000005a1' from public.scholar_bookings where id = v),
         'parent present recorded';
  assert (select display_name from public.scholar_call_join_info(v)) = 'Ahmed Khan with Aisha', 'joins as the parent with the child';
end $$;

-- Paid calls wait: a price for the caller's currency refuses the booking.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin perform public.admin_set_scholar_settings(true, true, true, 48, 12, '{"GBP": 1500}'); end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b9', true); -- Sumayya (adult learner, GBP family)
do $$ declare v_slot timestamptz; begin
  select starts_at into v_slot from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now() + interval '4 days',
                                                              now() + interval '5 days') order by 1 limit 1;
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', v_slot, 'Fasting', null, false, false);
    raise exception 'FAIL: booked a paid call';
  exception when invalid_parameter_value then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin perform public.admin_set_scholar_settings(true, true, true, 48, 12, '{"GBP": 0}'); end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b9', true); -- Sumayya
do $$ declare v_slot timestamptz; begin
  select starts_at into v_slot from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now() + interval '4 days',
                                                              now() + interval '5 days') order by 1 limit 1;
  perform set_config('test.call_sumayya', public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', v_slot, 'Fasting',
                                                                   null, false, false)::text, true);
end $$;

-- ================================================================ the scholar sees the calls; reschedule and cancel
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true); -- Shaykh Hamza
do $$ begin
  assert (select count(*) from public.scholar_calls_list(now(), now() + interval '30 days') where status = 'booked' and i_am_scholar) = 3,
         'the scholar sees his three calls';
  assert (select booker_name from public.scholar_calls_list(now(), now() + interval '30 days')
          where id = current_setting('test.call_hamza')::uuid) = 'Hamza', 'with the caller''s name';
  assert exists (select 1 from public.notifications where kind = 'scholar_call' and title = 'New call booked'), 'told of the booking';
  assert (select count(*) from public.scholar_bookings) = 4, 'his calls only (three booked, one cancelled)';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza moves his call
do $$ declare v_new timestamptz; begin
  select starts_at into v_new from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now() + interval '6 days',
                                                             now() + interval '7 days') order by 1 limit 1;
  perform public.reschedule_scholar_call(current_setting('test.call_hamza')::uuid, v_new);
  assert (select starts_at from public.scholar_bookings where id = current_setting('test.call_hamza')::uuid) = v_new, 'moved';
  perform public.reschedule_scholar_call(current_setting('test.call_hamza')::uuid, current_setting('test.slot')::timestamptz);
end $$;

-- ================================================================ join: Google Meet, then in the app
-- Move Hamza's call to start in 5 minutes (inside the cut-off and the join window).
reset role;
update public.scholar_bookings set starts_at = now() + interval '5 minutes', ends_at = now() + interval '35 minutes'
 where id = current_setting('test.call_hamza')::uuid;
set local role authenticated;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ declare j record; begin
  select * into j from public.scholar_call_join_info(current_setting('test.call_hamza')::uuid);
  assert j.provider = 'google_meet' and not j.can_join and j.meet_url is null and not j.started, 'Meet: waits for the scholar''s link';
  assert j.room = 'scholar-' || current_setting('test.call_hamza'), 'its own room name';
  begin
    perform public.reschedule_scholar_call(current_setting('test.call_hamza')::uuid, current_setting('test.slot_late')::timestamptz);
    raise exception 'FAIL: moved a call inside the cut-off';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.cancel_scholar_call(current_setting('test.call_hamza')::uuid, 'Busy');
    raise exception 'FAIL: cancelled inside the cut-off';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.set_scholar_call_link(current_setting('test.call_hamza')::uuid, 'https://meet.google.com/abc-defg-hij');
    raise exception 'FAIL: the caller set the link';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true); -- Shaykh Hamza
do $$ begin
  begin
    perform public.set_scholar_call_link(current_setting('test.call_hamza')::uuid, 'https://zoom.us/j/123');
    raise exception 'FAIL: a link that is not Google Meet';
  exception when invalid_parameter_value then null; end;
  assert public.set_scholar_call_link(current_setting('test.call_hamza')::uuid, 'meet.google.com/abc-defg-hij')
         = 'https://meet.google.com/abc-defg-hij', 'link cleaned like a class link';
  begin
    perform public.start_scholar_call_in_app(current_setting('test.call_hamza')::uuid);
    raise exception 'FAIL: started in the app while in-app video is off';
  exception when invalid_parameter_value then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ declare j record; begin
  select * into j from public.scholar_call_join_info(current_setting('test.call_hamza')::uuid);
  assert j.provider = 'google_meet' and j.can_join and j.started and j.meet_url = 'https://meet.google.com/abc-defg-hij'
         and j.role = 'caller', 'Meet: Join opens the link';
end $$;

-- Reminders: 15 minutes before, once.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert public.queue_scholar_call_reminders() = 1, 'one reminder';
  assert public.queue_scholar_call_reminders() = 0, 'sent once';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  assert exists (select 1 from public.notifications where title = 'Call in 15 minutes'), 'the caller is reminded';
  begin
    perform public.queue_scholar_call_reminders();
    raise exception 'FAIL: a reader sent the reminders';
  exception when insufficient_privilege then null; end;
end $$;

-- In-app: both on, in-app the default. A call without its own way follows
-- the default; the scholar starts it; the caller joins in the app.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.admin_set_video_options(true, true, 'livekit');
  assert (select provider from public.scholar_call_join_info(current_setting('test.call_hamza')::uuid)) = 'google_meet',
         'a call started on Meet keeps its way';
  -- Meet switched off: the Meet call falls back to in-app (as classes do).
  perform public.admin_set_video_options(false, true, 'livekit');
  assert (select provider from public.scholar_call_join_info(current_setting('test.call_hamza')::uuid)) = 'livekit', 'falls back';
  assert (select meet_url from public.scholar_call_join_info(current_setting('test.call_hamza')::uuid)) is null, 'no Meet link';
  perform public.admin_set_video_options(true, true, 'livekit');
end $$;
-- Hamza's call is over; Aisha's starts in 20 minutes.
reset role;
update public.scholar_bookings set starts_at = now() - interval '40 minutes', ends_at = now() - interval '10 minutes'
 where id = current_setting('test.call_hamza')::uuid;
update public.scholar_bookings set starts_at = now() + interval '20 minutes', ends_at = now() + interval '50 minutes'
 where id = current_setting('test.call_aisha')::uuid;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ declare j record; begin
  begin
    perform public.scholar_call_join_info(current_setting('test.call_hamza')::uuid);
    raise exception 'FAIL: Ahmed opened Hamza''s call';
  exception when insufficient_privilege then null; end;
  select * into j from public.scholar_call_join_info(current_setting('test.call_aisha')::uuid);
  assert j.provider = 'livekit' and not j.can_join and not j.started, 'in-app: opens 10 minutes before';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true); -- Shaykh Hamza
do $$ begin
  perform public.start_scholar_call_in_app(current_setting('test.call_aisha')::uuid);
  assert not (select can_join from public.scholar_call_join_info(current_setting('test.call_hamza')::uuid)), 'an ended call can''t be joined';
  assert (select role from public.scholar_call_join_info(current_setting('test.call_aisha')::uuid)) = 'scholar', 'scholar role';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ declare j record; begin
  select * into j from public.scholar_call_join_info(current_setting('test.call_aisha')::uuid);
  assert j.provider = 'livekit' and j.can_join and j.started and j.meet_url is null, 'in-app: started, join now';
  assert exists (select 1 from public.notifications where title = 'Your call has started'), 'Ahmed told it started';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin perform public.admin_set_video_options(true, false, 'google_meet'); end $$;

-- ================================================================ cancel and concerns
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b9', true); -- Sumayya
do $$ begin
  perform public.cancel_scholar_call(current_setting('test.call_sumayya')::uuid, 'Changed my plans');
  assert (select status from public.scholar_bookings where id = current_setting('test.call_sumayya')::uuid) = 'cancelled', 'cancelled';
  begin
    perform public.cancel_scholar_call(current_setting('test.call_sumayya')::uuid, 'Again');
    raise exception 'FAIL: cancelled twice';
  exception when invalid_parameter_value then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  perform public.report_scholar_call_concern(current_setting('test.call_hamza')::uuid, 'Something felt wrong');
  assert (select count(*) from public.scholar_call_concerns_list()) = 1, 'the reporter sees his concern';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia
do $$ begin
  assert (select count(*) from public.scholar_call_concerns_list()) = 0, 'concerns go to the Admin';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert (select count(*) from public.scholar_call_concerns_list()) = 1, 'the Admin sees it';
  assert exists (select 1 from public.notifications where kind = 'concern'), 'the Admin is told';
  perform public.close_scholar_call_concern((select id from public.scholar_call_concerns_list() limit 1), 'Spoke to both');
end $$;
-- The scholar may cancel any time before the end.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true); -- Shaykh Hamza
do $$ begin
  perform public.cancel_scholar_call(current_setting('test.call_aisha')::uuid, 'Unwell');
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  assert exists (select 1 from public.notifications where title = 'Call cancelled'), 'the parent is told';
end $$;

-- ================================================================ a deleted reader
reset role;
set local role service_role;
select public.erase_reader('d0000000-0000-4000-8000-0000000000e1');
reset role;
delete from auth.users where id = 'd0000000-0000-4000-8000-0000000000e1';
do $$ begin
  assert not exists (select 1 from public.scholar_questions where asker_id = 'd0000000-0000-4000-8000-0000000000e1'), 'questions gone';
  assert not exists (select 1 from public.scholar_bookings where booker_id = 'd0000000-0000-4000-8000-0000000000e1'), 'calls gone';
  assert (select count(*) from public.scholar_qa_library where question_id is null) = 1, 'the approved anonymised copy stays';
  assert (select count(*) from public.scholar_call_concerns where reporter_id is null) = 1, 'the concern is kept for safeguarding';
end $$;

select 'SCHOLARS CHECKS PASSED';
rollback;
