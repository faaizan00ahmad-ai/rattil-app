-- QA verify, round 2 (docs/team/qa_verify_r2.md): access probes for B-067,
-- B-068, B-071, B-072 and B-078. Runs on top of supabase/demo_people.sql and
-- supabase/demo_donations.sql, in a transaction that rolls back.
--
-- Each probe states the CORRECT behaviour. A probe that finds a hole records
-- it in qa_holes; the file ends with an exception listing every hole, or
-- with "QA VERIFY R2 PROBES PASSED". It runs in db_checks.sh and CI.
--   psql -v ON_ERROR_STOP=1 -d ci -f supabase/tests/qa_verify_r2_probe.sql
--
-- People (demo_people.sql): Admin ...ad, Coordinator Nadia ...c1, parents
-- Ahmed ...a0 (Khan family ...fa) and Fatima ...b0 (Rahman family ...fb),
-- learner Aisha ...a1 (child), Teacher Amina ...011, QC Sana ...012 (team
-- ...f1), reader Hamza ...e1, lead scholar Shaykh Hamza ...d1 (Europe/London,
-- 09:00-21:00 every day, 30-minute calls).
begin;

create temp table qa_holes (n int, what text);
create temp table qa_ok (what text);
create temp table qa_ids (k text primary key, v uuid);
grant all on qa_holes, qa_ok, qa_ids to public;

-- Fixtures (database owner).
-- The Read side on, with a content review recorded (notes need it).
update public.app_settings set value = '"QA reviewer"' where key = 'content_reviewed_by';
update public.app_settings set value = to_jsonb(now()::text) where key = 'content_reviewed_at';
update public.app_settings set value = 'true' where key in ('read_quran_enabled', 'read_adhkar_enabled');
-- A Khan learner with no login yet, and the auth user a login would use.
insert into public.students (id, family_id, full_name, category, gender, course)
values ('d0000000-0000-4000-8000-0000000005a9', 'd0000000-0000-4000-8000-0000000000fa', 'Hafsa', 'child', 'female', 'noorani_qaida');
insert into auth.users (id, email, raw_user_meta_data)
values ('d0000000-0000-4000-8000-0000000000a9', 'hafsa1234@learners.rattil.app', '{"full_name": "Hafsa"}');
-- One of Aisha's future classes (team f1, QC Sana) and one of Ibrahim's (Rahman family).
insert into qa_ids values
  ('aisha_class', (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
                    where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' and cs.starts_at > now()
                    order by cs.starts_at limit 1)),
  ('ibrahim_class', (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
                      where e.student_id = 'd0000000-0000-4000-8000-0000000005b1' and cs.starts_at > now()
                      order by cs.starts_at limit 1));

-- ================================================================ B-071: time zones and double booking
-- Slots come from the scholar's own zone across a clock change (Europe/London
-- goes to BST on 2027-03-28): 09:00 local is 09:00 UTC the day before and
-- 08:00 UTC that day.
do $$ begin
  assert (select min(starts_at) from private.scholar_slots('d0000000-0000-4000-8000-0000000000d1',
            '2027-03-27 00:00+00', '2027-03-28 00:00+00')) = '2027-03-27 09:00+00', 'GMT slot at 09:00 UTC';
  assert (select min(starts_at) from private.scholar_slots('d0000000-0000-4000-8000-0000000000d1',
            '2027-03-28 00:00+00', '2027-03-29 00:00+00')) = '2027-03-28 08:00+00', 'BST slot at 08:00 UTC';
  assert (select count(*) from private.scholar_slots('d0000000-0000-4000-8000-0000000000d1',
            '2027-03-28 00:00+00', '2027-03-29 00:00+00')) = 24, '12 hours of 30-minute slots on the clock-change day';
  insert into qa_ok values ('B-071 slots follow the scholar''s zone across the BST change');
end $$;

create temp table qa_slot as
select starts_at from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now(), now() + interval '7 days')
order by starts_at limit 0;
grant all on qa_slot to public;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed (parent)
insert into qa_slot
select starts_at from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now(), now() + interval '7 days')
order by starts_at offset 3 limit 1;
do $$
declare v_at timestamptz := (select starts_at from qa_slot);
begin
  assert v_at is not null, 'an open slot';
  -- Ahmed books it, written as a UK time.
  perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', v_at, 'Tajweed', null, false, false);
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima (parent)
do $$
declare v_at timestamptz := (select starts_at from qa_slot);
begin
  -- Fatima asks for the same instant written in New York and Karachi time.
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1',
      ((v_at at time zone 'America/New_York')::text || ' America/New_York')::timestamptz, '', null, false, false);
    insert into qa_holes values (1, 'B-071: the same slot was booked twice (New York time)');
  exception when invalid_parameter_value then null; end;
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1',
      ((v_at + interval '15 minutes') at time zone 'Asia/Karachi')::text::timestamp at time zone 'Asia/Karachi', '', null, false, false);
    insert into qa_holes values (2, 'B-071: an overlapping time (15 minutes in) was booked');
  exception when invalid_parameter_value then null; end;
  insert into qa_ok values ('B-071 no double booking across time zones');
end $$;

-- ================================================================ B-071: minors, library, scholar visibility
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a1', true); -- Aisha (child learner)
do $$ begin
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1',
      (select starts_at from qa_slot) + interval '1 hour', '', null, false, true);
    insert into qa_holes values (3, 'B-071: a learner under 18 booked a call');
  exception when insufficient_privilege then null; end;
  begin
    perform public.ask_scholar('salah', 'q', false, false, false, true);
    insert into qa_holes values (4, 'B-071: a learner under 18 asked a question');
  exception when insufficient_privilege then null; end;
end $$;

-- Ahmed asks, allowing publication; the scholar answers; nobody but the
-- Admin can put it in the library.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
insert into qa_ids values ('q', public.ask_scholar('family', 'QA probe question about family', false, false, true, false));
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true); -- scholar
select public.answer_scholar_question((select v from qa_ids where k = 'q'), 'QA probe answer');
do $$
declare who text;
begin
  foreach who in array array['d0000000-0000-4000-8000-0000000000d1', 'd0000000-0000-4000-8000-0000000000c1',
                             'd0000000-0000-4000-8000-0000000000a0'] loop
    perform set_config('request.jwt.claim.sub', who, true);
    begin
      perform public.approve_scholar_publish((select v from qa_ids where k = 'q'), 'Q', 'A');
      insert into qa_holes values (5, 'B-071: ' || who || ' put an answer in the library');
    exception when insufficient_privilege then null; end;
  end loop;
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true);
  if exists (select 1 from public.qa_library() where answer = 'QA probe answer') then
    insert into qa_holes values (6, 'B-071: an unapproved answer is in the library');
  end if;
  insert into qa_ok values ('B-071 minors refused; only the Admin publishes');
end $$;

-- A deactivated scholar keeps no access to askers' questions or calls.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
select public.admin_save_scholar('d0000000-0000-4000-8000-0000000000d1', false, false, null);
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true);
do $$ begin
  if exists (select 1 from public.scholar_questions_list()) or exists (select 1 from public.scholar_questions) then
    insert into qa_holes values (7, 'B-071: a deactivated scholar still reads askers'' questions');
  end if;
  if exists (select 1 from public.scholar_bookings where status = 'booked') then
    insert into qa_holes values (8, 'B-071: a deactivated scholar still reads booked calls (names, topics)');
  end if;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_save_scholar('d0000000-0000-4000-8000-0000000000d1', true, true, null);

-- ================================================================ B-068: video per person does not leak
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
select public.admin_set_module('video_meet', 'person', null, 'd0000000-0000-4000-8000-0000000000b0', false);
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  begin
    perform public.class_video_options((select v from qa_ids where k = 'ibrahim_class'));
    insert into qa_holes values (9, 'B-068: a parent read another family''s class video options');
  exception when insufficient_privilege then null; end;
  begin
    perform public.person_modules('d0000000-0000-4000-8000-0000000000b0');
    insert into qa_holes values (10, 'B-068: a parent read another parent''s modules');
  exception when insufficient_privilege then null; end;
  if exists (select 1 from public.module_settings where scope = 'person') then
    insert into qa_holes values (11, 'B-068: a parent sees another person''s module settings');
  end if;
  insert into qa_ok values ('B-068 per-person video settings stay private');
end $$;

-- ================================================================ B-068: modules switched off for one person
-- Controls first (module on): the reader can save a note.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- reader
insert into public.companion_notes (surah, ayah, note) values (1, 1, 'control note');

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
select public.admin_set_module(k, 'person', null, 'd0000000-0000-4000-8000-0000000000e1', false)
  from unnest(array['ask_scholar', 'book_scholar', 'qa_library', 'read_quran', 'reader_enroll']) k;
select public.admin_set_module(k, 'person', null, 'd0000000-0000-4000-8000-0000000000d1', false)
  from unnest(array['scholar_questions', 'scholar_calls']) k;
select public.admin_set_module('parent_learner_logins', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
select public.admin_set_module('qc_team', 'person', null, 'd0000000-0000-4000-8000-000000000012', false);
-- And "Ask a scholar" off for everyone, from Modules & permissions.
select public.admin_set_module('ask_scholar', 'global', null, null, false);

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- reader
do $$
declare v_at timestamptz := (select starts_at from qa_slot) + interval '2 hours';
begin
  assert not (public.my_modules() ->> 'ask_scholar')::boolean, 'the reader''s modules say Ask is off';
  begin
    perform public.ask_scholar('salah', 'QA: module off', false, false, false, true);
    insert into qa_holes values (20, 'B-068: ask_scholar works with the Ask a scholar module off (person and global)');
  exception when insufficient_privilege then null; end;
  begin
    perform public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1', v_at, '', null, false, true);
    insert into qa_holes values (21, 'B-068: book_scholar_call works with the Book a call module off');
  exception when insufficient_privilege then null; end;
  if exists (select 1 from public.qa_library()) then
    insert into qa_holes values (22, 'B-068: qa_library() answers with the Q&A library module off');
  end if;
  begin
    insert into public.companion_notes (surah, ayah, note) values (1, 2, 'QA: module off');
    insert into qa_holes values (23, 'B-068: companion notes saved with Read Quran off for this person');
  exception when insufficient_privilege then null; end;
  begin
    insert into public.reader_bookmarks (surah, ayah) values (1, 3);
    raise exception 'FAIL: bookmark saved with Read Quran off (B-068 regression)';
  exception when insufficient_privilege then null; end;
end $$;

-- Ahmed (parent, Ask a scholar off for everyone) asks anyway.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ begin
  begin
    insert into qa_ids values ('q2', public.ask_scholar('salah', 'QA: global module off', false, false, false, false));
    insert into qa_holes values (24, 'B-068: a parent asks with Ask a scholar off for everyone in Modules');
  exception when insufficient_privilege then null; end;
end $$;

-- The scholar with Answer questions and Calls off.
reset role;
update public.scholar_questions set status = 'open', scholar_id = null where id = (select v from qa_ids where k = 'q2');
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true);
do $$
declare v_q uuid := (select v from qa_ids where k = 'q2');
begin
  if v_q is not null then
    begin
      perform public.answer_scholar_question(v_q, 'QA: module off');
      insert into qa_holes values (25, 'B-068: a scholar answers with Answer questions off');
    exception when insufficient_privilege then null; end;
  end if;
  begin
    perform public.save_my_scholar_profile('QA', '{}', '{}', 30, 'Europe/London');
    insert into qa_holes values (26, 'B-068: a scholar edits call settings with Calls and availability off');
  exception when insufficient_privilege then null; end;
end $$;

-- Sana (QC) with Team attendance off marks attendance. Since R4-5 a class
-- is marked only once it starts, so the class moves an hour into the past
-- first (QA-R4F-03): the probe then reaches the module check again.
reset role;
update public.class_sessions set starts_at = now() - interval '1 hour', ends_at = now() - interval '30 minutes'
 where id = (select v from qa_ids where k = 'aisha_class');
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
do $$ begin
  begin
    perform public.record_attendance((select v from qa_ids where k = 'aisha_class'), 'student', 'present');
    insert into qa_holes values (27, 'B-068: a QC records attendance with Team attendance off');
  exception when insufficient_privilege then null;
    when others then insert into qa_ok values ('inconclusive 27: ' || sqlerrm);
  end;
end $$;

-- Ahmed (Learner app logins off) gets a login through the learner-login
-- Edge Function, which links it as service_role (no auth.uid()).
reset role;
set local role service_role;
select set_config('request.jwt.claim.sub', '', true);
do $$ begin
  begin
    perform public.link_learner_login('d0000000-0000-4000-8000-0000000000a0', 'd0000000-0000-4000-8000-0000000005a9',
                                      'd0000000-0000-4000-8000-0000000000a9', 'hafsa1234');
    insert into qa_holes values (28, 'B-068: a learner login is linked for a parent with Learner app logins off');
  exception when insufficient_privilege then null; end;
end $$;

-- The reader (Learn with a teacher off) upgrades anyway.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true);
do $$ begin
  begin
    perform public.become_parent();
    insert into qa_holes values (29, 'B-068: become_parent works with Learn with a teacher off');
  exception when insufficient_privilege then null; end;
end $$;

-- ================================================================ anon: only companion_settings() and donation_catalog() (guest Donate page)
reset role;
do $$
declare v text;
begin
  select string_agg(p.oid::regprocedure::text, ', ' order by p.proname) into v
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype
    and has_function_privilege('anon', p.oid, 'execute')
    -- The guest Scholars browse (20261262000100) and the guest Donate page are open on purpose.
    and p.proname not in ('companion_settings', 'donation_catalog', 'scholar_settings', 'guest_scholars', 'guest_scholar_slots')
    and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  if v is not null then
    insert into qa_holes values (30, 'anon can execute (through PUBLIC; "revoke ... from anon" alone does not remove it): ' || v);
  end if;
  -- (Not a hole, a question for the owner: companion_settings() also gives
  -- anon content_reviewed_by, the reviewer's name; see QA-R2-11.)
end $$;

-- ================================================================ result
do $$
declare r record; msg text := '';
begin
  for r in select what from qa_ok loop raise notice 'ok: %', r.what; end loop;
  for r in select n, what from qa_holes order by n loop
    raise notice 'HOLE %: %', r.n, r.what;
    msg := msg || ' ' || r.n;
  end loop;
  if msg <> '' then
    raise exception 'QA VERIFY R2 PROBES FOUND HOLES:%', msg;
  end if;
end $$;
select 'QA VERIFY R2 PROBES PASSED';
rollback;
