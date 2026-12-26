-- QA round 1: probes for the access holes found in the audit (docs/team/qa_report.md),
-- now fixed (backlog B-002 to B-007). Runs on top of supabase/demo_people.sql
-- (docs/team/db_checks.sh and CI), in a transaction that rolls back.
-- Every probe raises "HOLE n: ..." when the database allows something the
-- spec forbids, so a regression fails the run. Next to each probe, the
-- allowed way (the RPC the app uses) is checked to still work.
--   psql -v ON_ERROR_STOP=1 -d ci -f supabase/tests/qa_round1_probe.sql
begin;

-- Fixtures written as the database owner.
create temp table qa as
select (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' and cs.starts_at > now() + interval '1 hour'
         order by cs.starts_at limit 1) as aisha_next,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a2' and cs.starts_at > now() + interval '1 hour'
         order by cs.starts_at limit 1) as yusuf_next;
do $$ begin
  assert (select aisha_next from qa) is not null and (select yusuf_next from qa) is not null, 'demo classes exist';
end $$;
-- R4-5: attendance is marked only once a class starts, so the attendance
-- probes use a class of Yusuf's that started three hours ago.
alter table qa add column yusuf_past uuid default gen_random_uuid();
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status)
select (select yusuf_past from qa), cs.enrollment_id, cs.team_id, now() - interval '3 hours', now() - interval '150 minutes', 'scheduled'
  from public.class_sessions cs where cs.id = (select yusuf_next from qa);
update public.class_sessions set meet_url = 'https://meet.google.com/abc-defg-hij'
 where id = (select aisha_next from qa);
-- A complaint about the QC (goes to the Coordinator, level 2), with a staff note.
insert into public.requests (id, family_id, student_id, type, details, category, level)
values ('d0000000-0000-4000-8000-00000000c0c0', 'd0000000-0000-4000-8000-0000000000fa',
        'd0000000-0000-4000-8000-0000000005a1', 'complaint', 'Sana is often late', 'qc', 2);
insert into public.request_events (request_id, actor_id, action, note, public)
values ('d0000000-0000-4000-8000-00000000c0c0', 'd0000000-0000-4000-8000-0000000000c1', 'note',
        'Staff only: second complaint about Sana this month', false);
-- A level-2 complaint about something else in Sana's families, with a staff note.
insert into public.requests (id, family_id, student_id, type, details, category, level)
values ('d0000000-0000-4000-8000-00000000c0c1', 'd0000000-0000-4000-8000-0000000000fa',
        'd0000000-0000-4000-8000-0000000005a2', 'complaint', 'Billing went wrong', 'billing', 2);
insert into public.request_events (request_id, actor_id, action, note, public)
values ('d0000000-0000-4000-8000-00000000c0c1', 'd0000000-0000-4000-8000-0000000000c1', 'note',
        'Staff only: refund being checked', false);
-- An unsent and a sent monthly report for Aisha.
insert into public.monthly_reports (student_id, month, summary)
values ('d0000000-0000-4000-8000-0000000005a1', date_trunc('month', now())::date, '{"draft": "not checked yet"}'),
       ('d0000000-0000-4000-8000-0000000005a1', (date_trunc('month', now()) - interval '1 month')::date, '{"ok": true}');
update public.monthly_reports set sent_at = now()
 where student_id = 'd0000000-0000-4000-8000-0000000005a1' and month < date_trunc('month', now())::date;
-- The Teacher's remarks for a class whose daily report the QC has not sent.
insert into public.lesson_logs (session_id, course, lesson, mistakes, teacher_notes)
values ((select yusuf_next from qa), 'nazra', 'Surah Al-Fatiha', 'Mixes up the letters', 'Not ready to move on (draft)');
grant select on qa to authenticated;

set local role authenticated;

-- ================================================================ Teacher (Ustadha Amina)
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true);
do $$ begin
  -- B-002: the team edits level and course only.
  begin
    update public.students set family_id = 'd0000000-0000-4000-8000-0000000000fb'
     where id = 'd0000000-0000-4000-8000-0000000005a1';
    raise exception 'HOLE 1: the Teacher moved Aisha into another family (students.family_id)';
  exception when insufficient_privilege then null; end;
  begin
    update public.students set full_name = 'Renamed' where id = 'd0000000-0000-4000-8000-0000000005a1';
    raise exception 'HOLE 1b: the Teacher renamed a learner';
  exception when insufficient_privilege then null; end;
  begin
    update public.students set gender = 'male', birth_year = 2001, status = 'inactive', category = 'adult'
     where id = 'd0000000-0000-4000-8000-0000000005a1';
    raise exception 'HOLE 1c: the Teacher changed a learner''s gender, age, status or category';
  exception when insufficient_privilege then null; end;
  update public.students set level = 'Lesson 5', course = 'nazra' where id = 'd0000000-0000-4000-8000-0000000005a1';
  assert found, 'the Teacher still updates level and course';

  -- B-003: attendance only through the QC.
  begin
    insert into public.attendance (session_id, attendee, mark) values ((select yusuf_past from qa), 'teacher', 'present')
    on conflict (session_id, attendee) do update set mark = 'present';
    raise exception 'HOLE 2: the Teacher wrote their own attendance mark (payroll uses it), bypassing record_attendance';
  exception when insufficient_privilege then null; end;
  begin
    perform public.mark_attendance((select yusuf_past from qa), 'teacher', 'present');
    raise exception 'HOLE 2b: the Teacher marked attendance through mark_attendance';
  exception when insufficient_privilege then null; end;
  begin
    perform public.record_attendance((select yusuf_past from qa), 'teacher', 'present');
    raise exception 'HOLE 2c: the Teacher marked attendance through record_attendance';
  exception when insufficient_privilege then null; end;

  -- B-004: no direct writes to classes or daily reports.
  update public.class_sessions set meet_url = 'https://meet.google.com/zzz-zzzz-zzz', status = 'cancelled',
                                   starts_at = starts_at + interval '1 hour', ends_at = ends_at + interval '1 hour'
   where id = (select yusuf_next from qa);
  if found then raise exception 'HOLE 3: the Teacher cancelled/moved a class and set its Meet link directly (class_sessions)'; end if;
  begin
    insert into public.daily_reports (session_id, qc_notes, sent_at) values ((select aisha_next from qa), 'sent by the teacher', now());
    raise exception 'HOLE 4: the Teacher sent a daily report to the family (daily_reports.sent_at)';
  exception when insufficient_privilege then null; end;
  -- The Teacher's own RPCs still work.
  assert public.accept_class((select yusuf_next from qa)) is not null, 'accept_class still works';
  perform public.save_lesson_log((select yusuf_next from qa), 'Surah Al-Fatiha', '1', '7', 'Mixes up the letters', 'Revise', 'Draft');

  -- B-007: the Teacher does not read a prepared link from the table.
  begin
    perform meet_url from public.class_sessions where id = (select aisha_next from qa);
    raise exception 'HOLE 8b: the Teacher reads class_sessions.meet_url directly';
  exception when insufficient_privilege then null; end;
  assert (select meet_url from public.class_join_info((select aisha_next from qa))) is null,
    'the Teacher gets the link only 10 minutes before the start';
end $$;

-- ================================================================ Coordinator (Nadia): the office edits learners
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
do $$ begin
  begin
    update public.students set gender = 'female', category = 'adult', status = 'paused'
     where id = 'd0000000-0000-4000-8000-0000000005a2';
    assert found, 'the Coordinator edits every learner field';
    raise exception 'rollback';
  exception when raise_exception then
    if sqlerrm <> 'rollback' then raise; end if;
  end;
end $$;

-- ================================================================ QC (Sana)
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
do $$ begin
  -- B-003: no direct attendance writes, the RPCs work.
  begin
    insert into public.attendance (session_id, attendee, mark) values ((select yusuf_past from qa), 'student', 'present');
    raise exception 'HOLE 2d: the QC wrote attendance directly';
  exception when insufficient_privilege then null; end;
  perform public.record_attendance((select yusuf_past from qa), 'teacher', 'present');
  perform public.mark_attendance((select yusuf_past from qa), 'student', 'late');
  assert (select mark from public.attendance where session_id = (select yusuf_past from qa) and attendee = 'student') = 'late',
    'the QC marks attendance through the RPCs';
  begin
    update public.attendance set mark = 'absent' where session_id = (select yusuf_past from qa);
    if found then raise exception 'HOLE 2e: the QC changed attendance directly'; end if;
  exception when insufficient_privilege then null; end;

  -- B-004: no direct writes to classes or daily reports; the RPCs work.
  update public.class_sessions set status = 'cancelled' where id = (select yusuf_next from qa);
  if found then raise exception 'HOLE 3b: the QC updated a class directly'; end if;
  begin
    insert into public.daily_reports (session_id, qc_notes, sent_at) values ((select aisha_next from qa), 'x', now());
    raise exception 'HOLE 4b: the QC wrote a daily report directly';
  exception when insufficient_privilege then null; end;
  begin
    perform public.send_class_report((select aisha_next from qa), 'No attendance yet', 30);
    raise exception 'HOLE 4c: a report was sent without attendance';
  exception when invalid_parameter_value then null; end;
  assert public.set_class_link((select yusuf_next from qa), 'meet.google.com/yus-ufro-omx') = 'https://meet.google.com/yus-ufro-omx',
    'set_class_link still works';
  perform public.clear_class_link((select yusuf_next from qa));

  -- B-007: the QC reads a prepared link at once (through the RPCs).
  assert (select meet_url from public.class_join_info((select aisha_next from qa))) = 'https://meet.google.com/abc-defg-hij',
    'the QC reads the link at once';
  assert (select meet_url from public.upcoming_class_links(31) where session_id = (select aisha_next from qa))
         = 'https://meet.google.com/abc-defg-hij', 'the QC sees prepared links';

  -- B-006: complaints only through the RPCs; nothing about herself.
  if exists (select 1 from public.requests where id = 'd0000000-0000-4000-8000-00000000c0c0') then
    raise exception 'HOLE 5: the QC sees a complaint about herself';
  end if;
  if exists (select 1 from public.request_inbox where id = 'd0000000-0000-4000-8000-00000000c0c0') then
    raise exception 'HOLE 5b: the QC sees a complaint about herself in her inbox';
  end if;
  if exists (select 1 from public.request_events where request_id = 'd0000000-0000-4000-8000-00000000c0c0') then
    raise exception 'HOLE 5c: the QC reads the timeline of a complaint about herself';
  end if;
  if exists (select 1 from public.request_events where request_id = 'd0000000-0000-4000-8000-00000000c0c1' and not public) then
    raise exception 'HOLE 5d: the QC reads staff-only notes on a level-2 complaint';
  end if;
  assert exists (select 1 from public.request_events where request_id = 'd0000000-0000-4000-8000-00000000c0c1'),
    'the QC still sees the public timeline of a level-2 complaint in her families';
  update public.requests set level = 1, status = 'resolved', resolution = 'all fine', resolved_at = now()
   where id in ('d0000000-0000-4000-8000-00000000c0c0', 'd0000000-0000-4000-8000-00000000c0c1');
  if found then raise exception 'HOLE 6: the QC closed (and de-escalated) a level-2 complaint with a direct UPDATE'; end if;
  begin
    perform public.request_action('d0000000-0000-4000-8000-00000000c0c0', 'reply', 'It was fine');
    raise exception 'HOLE 6b: the QC answered a complaint about herself';
  exception when insufficient_privilege then null; end;
  begin
    perform public.request_action('d0000000-0000-4000-8000-00000000c0c1', 'note', 'x');
    raise exception 'HOLE 6c: the QC acted on a level-2 complaint';
  exception when insufficient_privilege then null; end;
  begin
    perform public.handle_request('d0000000-0000-4000-8000-00000000c0c0', 'resolved', 'x');
    raise exception 'HOLE 6d: the QC closed a complaint about herself through handle_request';
  exception when insufficient_privilege then null; end;
end $$;

-- ================================================================ Learner (Aisha)
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a1', true);
do $$ begin
  if exists (select 1 from public.monthly_reports where sent_at is null) then
    raise exception 'HOLE 7: the learner reads an unsent (draft) monthly report';
  end if;
  assert exists (select 1 from public.monthly_reports where sent_at is not null), 'the learner reads a sent monthly report';
  if exists (select 1 from public.class_reports where session_id = (select aisha_next from qa)) then
    raise exception 'HOLE 12b: the learner reads the class report of a class with no sent daily report';
  end if;
  begin
    perform meet_url from public.class_sessions where id = (select aisha_next from qa);
    raise exception 'HOLE 8c: the learner reads class_sessions.meet_url directly';
  exception when insufficient_privilege then null; end;
  -- The class list still works without the link.
  assert exists (select id, starts_at, status from public.class_sessions where id = (select aisha_next from qa)),
    'the learner still reads her classes';
end $$;

-- ================================================================ Parent (Ahmed Khan)
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ begin
  -- B-007: no early link, no unsent remarks.
  begin
    perform meet_url from public.class_sessions where id = (select aisha_next from qa);
    raise exception 'HOLE 8: the parent reads a prepared Meet link straight from class_sessions before the 10-minute window';
  exception when insufficient_privilege then null; end;
  assert (select meet_url from public.class_join_info((select aisha_next from qa))) is null,
    'the parent gets the link only 10 minutes before the start';
  if exists (select 1 from public.lesson_logs where session_id = (select yusuf_next from qa)) then
    raise exception 'HOLE 12: the parent reads the Teacher''s remarks and mistakes before the QC has sent the daily report';
  end if;
  if exists (select 1 from public.class_reports where session_id = (select yusuf_next from qa)) then
    raise exception 'HOLE 12c: the parent reads the class report before the QC has sent it';
  end if;

  -- B-002: the parent edits name and age, not family, gender, category or status.
  update public.students set full_name = 'Aisha Khan', birth_year = 2018 where id = 'd0000000-0000-4000-8000-0000000005a1';
  assert found, 'the parent still edits name and age';
  begin
    update public.students set family_id = 'd0000000-0000-4000-8000-0000000000fb' where id = 'd0000000-0000-4000-8000-0000000005a1';
    raise exception 'HOLE 1d: the parent moved a learner to another family';
  exception when insufficient_privilege then null; end;
  begin
    update public.students set gender = 'male' where id = 'd0000000-0000-4000-8000-0000000005a1';
    raise exception 'HOLE 1e: the parent changed a learner''s gender';
  exception when insufficient_privilege then null; end;
  begin
    update public.students set category = 'adult' where id = 'd0000000-0000-4000-8000-0000000005a1';
    raise exception 'HOLE 1f: the parent changed a learner''s category (price)';
  exception when insufficient_privilege then null; end;
  begin
    update public.students set status = 'paused' where id = 'd0000000-0000-4000-8000-0000000005a1';
    raise exception 'HOLE 1g: the parent changed a learner''s status';
  exception when insufficient_privilege then null; end;

  -- B-006: complaints only through raise_complaint.
  begin
    insert into public.requests (family_id, student_id, type, details, due_at, level)
    values ('d0000000-0000-4000-8000-0000000000fa', 'd0000000-0000-4000-8000-0000000005a1', 'complaint', 'x', now() + interval '50 years', 3);
    raise exception 'HOLE 9: the parent raised a complaint directly (no notification, own level and a due date 50 years away)';
  exception when insufficient_privilege then null; end;
  assert public.raise_complaint('d0000000-0000-4000-8000-0000000005a1', 'The class started late', null, 'timing') is not null,
    'raise_complaint still works';
end $$;

-- ================================================================ Teacher: no direct requests
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true);
do $$ begin
  begin
    insert into public.requests (family_id, student_id, type, details)
    values ('d0000000-0000-4000-8000-0000000000fa', 'd0000000-0000-4000-8000-0000000005a1', 'complaint', 'x');
    raise exception 'HOLE 9b: the Teacher inserted a request directly';
  exception when insufficient_privilege then null; end;
end $$;

-- ================================================================ QC sends the report; then the family reads it
-- B-134: a report goes out after the class, so this class has just ended.
reset role;
update public.class_sessions set starts_at = now() - interval '40 minutes', ends_at = now() - interval '10 minutes'
 where id = (select yusuf_next from qa);
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
-- R4-5: the QC marks it now that it has happened.
select public.record_attendance((select yusuf_next from qa), 'teacher', 'present');
select public.mark_attendance((select yusuf_next from qa), 'student', 'late');
select public.send_class_report((select yusuf_next from qa), 'Good effort', 30, 4, 4, 5, 'done');
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ begin
  assert exists (select 1 from public.lesson_logs where session_id = (select yusuf_next from qa)),
    'the parent reads the lesson log once the report is sent';
  assert (select mistakes from public.class_reports where session_id = (select yusuf_next from qa)) is not null,
    'the parent reads the class report once it is sent';
end $$;

-- ================================================================ Coordinator (Nadia): the office still handles everything
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
do $$ begin
  assert exists (select 1 from public.requests where id = 'd0000000-0000-4000-8000-00000000c0c0'), 'the Coordinator sees the complaint about the QC';
  assert exists (select 1 from public.request_events where request_id = 'd0000000-0000-4000-8000-00000000c0c0' and not public),
    'the Coordinator reads its staff notes';
  perform public.request_action('d0000000-0000-4000-8000-00000000c0c0', 'resolve', 'We spoke to the QC.');
  assert (select status from public.requests where id = 'd0000000-0000-4000-8000-00000000c0c0') = 'resolved', 'the Coordinator resolves it';
  assert (select meet_url from public.class_join_info((select aisha_next from qa))) is not null, 'the office reads the link at once';

  -- B-005: a direct team change cannot drop the female-staff choice.
  begin
    -- Team Amina's learners asked for a female Teacher and QC; Ustadh Bilal and Usman are male.
    update public.teams set teacher_id = 'd0000000-0000-4000-8000-000000000021',
                            qc_id = 'd0000000-0000-4000-8000-000000000022'
     where id = 'd0000000-0000-4000-8000-0000000000f1';
    raise exception 'HOLE 10: the Coordinator put a male Teacher and QC on a team whose learners asked for female staff (direct UPDATE on teams)';
  exception when invalid_parameter_value then
    if sqlerrm <> 'A learner on this team asked for a female Teacher.' then raise; end if;
  end;
end $$;

-- ================================================================ Admin: admin_update_team checks the QC too
reset role;
update public.teams set teacher_id = 'd0000000-0000-4000-8000-000000000011', qc_id = 'd0000000-0000-4000-8000-000000000012'
 where id = 'd0000000-0000-4000-8000-0000000000f1';
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ begin
  begin
    perform public.admin_update_team('d0000000-0000-4000-8000-0000000000f1', null,
      'd0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000022');
    raise exception 'HOLE 11: admin_update_team put a male QC on a team whose learners asked for a female QC';
  exception when invalid_parameter_value then
    if sqlerrm <> 'A learner on this team asked for a female QC.' then raise; end if;
  end;
  begin
    perform public.admin_update_team('d0000000-0000-4000-8000-0000000000f1', null,
      'd0000000-0000-4000-8000-000000000021', 'd0000000-0000-4000-8000-000000000012');
    raise exception 'HOLE 11b: admin_update_team put a male Teacher on a team whose learners asked for a female Teacher';
  exception when invalid_parameter_value then
    if sqlerrm <> 'A learner on this team asked for a female Teacher.' then raise; end if;
  end;
  -- People of the right gender: still allowed.
  perform public.admin_update_team('d0000000-0000-4000-8000-0000000000f1', 'Team Amina',
    'd0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000012');
  -- Team Bilal's learner asked for male staff only: any change of gender is fine.
  perform public.admin_update_team('d0000000-0000-4000-8000-0000000000f2', null,
    'd0000000-0000-4000-8000-000000000021', 'd0000000-0000-4000-8000-000000000012');
end $$;

select 'QA ROUND 1 PROBES PASSED' as result;
rollback;
