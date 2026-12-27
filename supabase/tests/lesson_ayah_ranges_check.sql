-- R6-1: the lesson and homework as ayah ranges (3:12 to 3:21).
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a
-- transaction that rolls back. Ends with "LESSON AYAH RANGES CHECK PASSED";
-- raises an exception on any failure.
begin;

-- ---------------------------------------------------------------- helpers
do $$ begin
  assert private.surah_ayah_count(1) = 7, 'FAIL: Al-Faatiha has 7 ayahs';
  assert private.surah_ayah_count(2) = 286, 'FAIL: Al-Baqara has 286 ayahs';
  assert private.surah_ayah_count(3) = 200, 'FAIL: Aal-i-Imraan has 200 ayahs';
  assert private.surah_ayah_count(114) = 6, 'FAIL: surah 114 has 6 ayahs';
  assert private.surah_ayah_count(0) is null and private.surah_ayah_count(115) is null, 'FAIL: no surah 0 or 115';
  assert (select sum(private.surah_ayah_count(i)) from generate_series(1, 114) i) = 6236, 'FAIL: 6,236 ayahs in all';
  assert private.surah_name(3) = 'Aal-i-Imraan', 'FAIL: the name of surah 3';
  assert private.ayah_range_label(3, 12, 3, 21) = '3:12–3:21', 'FAIL: label of a range';
  assert private.ayah_range_label(3, 12, 3, 12) = '3:12', 'FAIL: label of one ayah';
  assert private.ayah_range_label(2, 280, 3, 5) = '2:280–3:5', 'FAIL: label across surahs';
  assert private.ayah_range_label(null, null, null, null) is null, 'FAIL: no label for no range';

  assert private.ayah_range_problem(null, null, null, null) is null, 'FAIL: no range is fine';
  assert private.ayah_range_problem(3, 12, 3, 21) is null, 'FAIL: 3:12-3:21 is fine';
  assert private.ayah_range_problem(2, 280, 3, 5) is null, 'FAIL: 2:280-3:5 is fine';
  assert private.ayah_range_problem(3, 200, 3, 200) is null, 'FAIL: 3:200 is fine';
  assert private.ayah_range_problem(3, 12, null, 21) = 'choose the surah and both ayahs, or clear them', 'FAIL: part of a range';
  assert private.ayah_range_problem(0, 1, 0, 2) = 'choose a surah from 1 to 114', 'FAIL: surah 0';
  assert private.ayah_range_problem(115, 1, 115, 2) = 'choose a surah from 1 to 114', 'FAIL: surah 115';
  assert private.ayah_range_problem(3, 0, 3, 2) = 'ayahs start at 1', 'FAIL: ayah 0';
  assert private.ayah_range_problem(3, 12, 3, 201) = 'Aal-i-Imraan has 200 ayahs', 'FAIL: ayah 201 of surah 3';
  assert private.ayah_range_problem(1, 8, 2, 1) = 'Al-Faatiha has 7 ayahs', 'FAIL: ayah 8 of surah 1';
  assert private.ayah_range_problem(3, 21, 3, 12) like 'the range ends before it starts%', 'FAIL: a range back to front';
  assert private.ayah_range_problem(3, 5, 2, 280) like 'the range ends before it starts%', 'FAIL: surahs back to front';

  assert (select count(*) from pg_constraint where conrelid = 'public.lesson_logs'::regclass
           and conname like 'lesson_logs_%_ayahs_%' and convalidated) = 8, 'FAIL: the eight range checks are in place';

  assert not has_function_privilege('anon', 'public.save_lesson_log(uuid, text, text, text, text, text, text, boolean, int, int, int, int, int, int, int, int)', 'execute'),
    'FAIL: anon can run save_lesson_log';
  assert not has_function_privilege('anon', 'public.send_class_report(uuid, text, int, int, int, int, text, boolean, int, int, int, int, int, int, int, int)', 'execute'),
    'FAIL: anon can run send_class_report';
  assert not has_function_privilege('anon', 'private.ayah_range_problem(int, int, int, int)', 'execute'),
    'FAIL: anon can run ayah_range_problem';
  assert has_function_privilege('authenticated', 'public.save_lesson_log(uuid, text, text, text, text, text, text, boolean, int, int, int, int, int, int, int, int)', 'execute'),
    'FAIL: a signed-in Teacher can run save_lesson_log';
  assert has_function_privilege('authenticated', 'private.surah_ayah_count(int)', 'execute'),
    'FAIL: signed-in people can run the range checks';
  assert (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname in ('save_lesson_log', 'send_class_report')) = 2,
    'FAIL: one save_lesson_log and one send_class_report (the old ones are gone)';
end $$;

-- ---------------------------------------------------------------- classes
-- Two of Yusuf's (Nazra) classes, moved to just ended.
create temp table ar as
select (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a2' and cs.starts_at > now() + interval '1 day'
         order by cs.starts_at limit 1) as one,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a2' and cs.starts_at > now() + interval '1 day'
         order by cs.starts_at offset 1 limit 1) as two;
grant select on ar to authenticated;
delete from public.class_sessions
 where team_id in ('d0000000-0000-4000-8000-0000000000f1', 'd0000000-0000-4000-8000-0000000000f2')
   and starts_at > now() - interval '1 day' and starts_at < now() + interval '1 day'
   and id not in (select one from ar union all select two from ar);
update public.class_sessions set starts_at = now() - interval '40 minutes', ends_at = now() - interval '10 minutes',
       status = 'scheduled'
 where id = (select one from ar);
update public.class_sessions set starts_at = now() - interval '23 hours', ends_at = now() - interval '22 hours 30 minutes',
       status = 'scheduled'
 where id = (select two from ar);
do $$ begin
  assert (select one from ar) is not null and (select two from ar) is not null, 'FAIL: Yusuf has demo classes';
end $$;

-- ---------------------------------------------------------------- the Teacher
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$
declare v_state text; v_msg text; l record;
begin
  -- A range with empty From / To: the text columns read "3:12" / "3:21".
  perform public.save_lesson_log((select one from ar), 'Surah Aal-i-Imraan', '', '', 'Madd in ayah 14', '', 'Good',
                                 true, 3, 12, 3, 21, 3, 12, 3, 21);
  select * into l from public.lesson_logs where session_id = (select one from ar);
  assert (l.surah_from, l.ayah_from, l.surah_to, l.ayah_to) = (3, 12, 3, 21), 'FAIL: the lesson range was saved';
  assert (l.hw_surah_from, l.hw_ayah_from, l.hw_surah_to, l.hw_ayah_to) = (3, 12, 3, 21), 'FAIL: the homework range was saved';
  assert l.from_ref = '3:12' and l.to_ref = '3:21', format('FAIL: from/to filled from the range, got %s / %s', l.from_ref, l.to_ref);
  assert l.homework = 'Ayahs 3:12–3:21', format('FAIL: homework filled from the range, got %s', l.homework);
  assert l.lesson = 'Surah Aal-i-Imraan' and l.mistakes = 'Madd in ayah 14', 'FAIL: the text was saved';

  -- Typed From / To and homework are kept.
  perform public.save_lesson_log((select one from ar), 'Surah Aal-i-Imraan', 'ayah 12', 'ayah 21', null, 'Listen five times', null,
                                 true, 3, 12, 3, 21, 3, 12, 3, 21);
  select * into l from public.lesson_logs where session_id = (select one from ar);
  assert l.from_ref = 'ayah 12' and l.to_ref = 'ayah 21' and l.homework = 'Listen five times', 'FAIL: typed text was replaced';

  -- An old caller (seven arguments) keeps the ranges.
  perform public.save_lesson_log((select one from ar), 'Surah Aal-i-Imraan', 'ayah 12', 'ayah 21', null, 'Listen five times', 'Edited');
  select * into l from public.lesson_logs where session_id = (select one from ar);
  assert l.surah_from = 3 and l.hw_ayah_to = 21 and l.teacher_notes = 'Edited', 'FAIL: an old caller cleared the ranges';

  -- Across two surahs; no homework range.
  perform public.save_lesson_log((select one from ar), 'Al-Baqara and Aal-i-Imraan', null, null, null, 'Listen', null,
                                 true, 2, 280, 3, 5, null, null, null, null);
  select * into l from public.lesson_logs where session_id = (select one from ar);
  assert (l.surah_from, l.ayah_from, l.surah_to, l.ayah_to) = (2, 280, 3, 5), 'FAIL: a range across surahs';
  assert l.hw_surah_from is null and l.hw_ayah_to is null, 'FAIL: the homework range was cleared';
  assert l.from_ref = '2:280' and l.to_ref = '3:5', 'FAIL: from/to across surahs';

  -- Bad ranges: plain messages, nothing saved.
  begin
    perform public.save_lesson_log((select one from ar), 'X', null, null, null, null, null, true, 3, 12, 3, 201, null, null, null, null);
    raise exception 'FAIL: 3:201 was accepted';
  exception when invalid_parameter_value then
    get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text;
  end;
  assert v_state = '22023' and v_msg = 'Lesson ayahs: Aal-i-Imraan has 200 ayahs.', format('FAIL: message for 3:201: %s', v_msg);
  begin
    perform public.save_lesson_log((select one from ar), 'X', null, null, null, null, null, true, null, null, null, null, 3, 21, 3, 12);
    raise exception 'FAIL: a homework range back to front was accepted';
  exception when invalid_parameter_value then
    get stacked diagnostics v_msg = message_text;
  end;
  assert v_msg like 'Homework ayahs: the range ends before it starts%', format('FAIL: message for 3:21-3:12: %s', v_msg);
  begin
    perform public.save_lesson_log((select one from ar), 'X', null, null, null, null, null, true, 3, 12, null, null, null, null, null, null);
    raise exception 'FAIL: half a range was accepted';
  exception when invalid_parameter_value then
    get stacked diagnostics v_msg = message_text;
  end;
  assert v_msg = 'Lesson ayahs: choose the surah and both ayahs, or clear them.', format('FAIL: message for half a range: %s', v_msg);
  begin
    perform public.save_lesson_log((select one from ar), 'X', null, null, null, null, null, true, 115, 1, 115, 1, null, null, null, null);
    raise exception 'FAIL: surah 115 was accepted';
  exception when invalid_parameter_value then
    get stacked diagnostics v_msg = message_text;
  end;
  assert v_msg = 'Lesson ayahs: choose a surah from 1 to 114.', format('FAIL: message for surah 115: %s', v_msg);
  -- A direct write (the Teacher may edit the log) gets the same check.
  begin
    update public.lesson_logs set ayah_to = 300 where session_id = (select one from ar);
    raise exception 'FAIL: a direct write of 3:300 was accepted';
  exception when invalid_parameter_value then
    get stacked diagnostics v_msg = message_text;
  end;
  assert v_msg = 'Lesson ayahs: Aal-i-Imraan has 200 ayahs.', format('FAIL: message for a direct write: %s', v_msg);
  select * into l from public.lesson_logs where session_id = (select one from ar);
  assert (l.surah_from, l.ayah_from, l.surah_to, l.ayah_to) = (2, 280, 3, 5), 'FAIL: a refused range changed the log';

  -- Back to the lesson used below.
  perform public.save_lesson_log((select one from ar), 'Surah Aal-i-Imraan', null, null, 'Madd in ayah 14', null, 'Good',
                                 true, 3, 12, 3, 21, 3, 12, 3, 21);
end $$;

-- Another team's Teacher cannot log it.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true); -- Ustadh Bilal
do $$ begin
  begin
    perform public.save_lesson_log((select one from ar), 'X', null, null, null, null, null, true, 1, 1, 1, 7, null, null, null, null);
    raise exception 'FAIL: another team''s Teacher logged the lesson';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------- the QC
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC)
select public.mark_attendance((select one from ar), 'student', 'present');
select public.mark_attendance((select two from ar), 'student', 'present');
do $$
declare v_msg text; l record;
begin
  -- An old caller (seven arguments) leaves the Teacher's ranges.
  perform public.send_class_report((select one from ar), 'Read well', 30, 4, 4, 5, 'done');
  select * into l from public.lesson_logs where session_id = (select one from ar);
  assert (l.surah_from, l.ayah_to, l.hw_surah_from, l.hw_ayah_to) = (3, 21, 3, 21), 'FAIL: the report changed the ranges';

  -- A bad range: nothing is sent or changed.
  begin
    perform public.send_class_report((select one from ar), 'Changed', 30, 4, 4, 5, 'done',
                                     true, 3, 12, 3, 22, 3, 12, 3, 201);
    raise exception 'FAIL: the QC sent 3:201';
  exception when invalid_parameter_value then
    get stacked diagnostics v_msg = message_text;
  end;
  assert v_msg = 'Homework ayahs: Aal-i-Imraan has 200 ayahs.', format('FAIL: the QC''s message: %s', v_msg);
  assert (select qc_notes from public.daily_reports where session_id = (select one from ar)) = 'Read well',
    'FAIL: a refused report changed the notes';

  -- The QC corrects the lesson and clears the homework range; the Teacher's text stays.
  perform public.send_class_report((select one from ar), 'Read well', 30, 4, 4, 5, 'done',
                                   true, 3, 12, 3, 25, null, null, null, null);
  select * into l from public.lesson_logs where session_id = (select one from ar);
  assert (l.surah_from, l.ayah_from, l.surah_to, l.ayah_to) = (3, 12, 3, 25), 'FAIL: the QC corrected the lesson';
  assert l.hw_surah_from is null, 'FAIL: the QC cleared the homework range';
  assert l.lesson = 'Surah Aal-i-Imraan' and l.mistakes = 'Madd in ayah 14' and l.teacher_notes = 'Good',
    'FAIL: the QC''s ranges changed the Teacher''s text';

  -- No log from the Teacher: the QC's ranges make one.
  assert not exists (select 1 from public.lesson_logs where session_id = (select two from ar)), 'FAIL: class two has no log yet';
  perform public.send_class_report((select two from ar), 'Read well', 30, 4, 4, 5, 'done',
                                   true, 3, 12, 3, 21, 3, 12, 3, 21);
  select * into l from public.lesson_logs where session_id = (select two from ar);
  assert (l.surah_from, l.ayah_from, l.surah_to, l.ayah_to, l.course) = (3, 12, 3, 21, 'nazra'::public.course),
    'FAIL: the QC''s ranges made a log';
  assert l.from_ref = '3:12' and l.to_ref = '3:21' and l.homework = 'Ayahs 3:12–3:21', 'FAIL: the QC''s log reads well';
end $$;

-- ---------------------------------------------------------------- reads
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed (parent)
do $$
declare r record; v jsonb;
begin
  select * into r from public.class_reports where session_id = (select one from ar);
  assert (r.surah_from, r.ayah_from, r.surah_to, r.ayah_to) = (3, 12, 3, 25), 'FAIL: the parent reads the lesson range';
  select * into r from public.class_reports where session_id = (select two from ar);
  assert (r.hw_surah_from, r.hw_ayah_from, r.hw_surah_to, r.hw_ayah_to) = (3, 12, 3, 21), 'FAIL: the parent reads the homework range';
  v := public.export_my_data();
  assert exists (select 1 from jsonb_array_elements(v -> 'lesson_logs') x
                  where x ->> 'lesson_ayahs' = '3:12–3:25'), 'FAIL: Copy my data has the lesson ayahs';
  assert exists (select 1 from jsonb_array_elements(v -> 'lesson_logs') x
                  where x ->> 'homework_ayahs' = '3:12–3:21'), 'FAIL: Copy my data has the homework ayahs';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a2', true); -- Yusuf (learner)
do $$
declare r record;
begin
  select * into r from public.class_reports where session_id = (select one from ar);
  assert r.surah_from = 3 and r.ayah_to = 25, 'FAIL: the learner reads the lesson range';
  select * into r from public.student_progress where student_id = 'd0000000-0000-4000-8000-0000000005a2';
  assert (r.surah_from, r.ayah_from, r.surah_to, r.ayah_to) = (3, 12, 3, 25),
    format('FAIL: student_progress has the latest lesson range, got %s:%s-%s:%s', r.surah_from, r.ayah_from, r.surah_to, r.ayah_to);
  assert r.hw_surah_from is null, 'FAIL: student_progress has the latest homework range';
end $$;

-- Another family sees nothing of it.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b1', true); -- Ibrahim (learner)
do $$ begin
  assert not exists (select 1 from public.class_reports where session_id in ((select one from ar), (select two from ar))),
    'FAIL: another family reads the ranges';
  assert not exists (select 1 from public.lesson_logs where session_id in ((select one from ar), (select two from ar))),
    'FAIL: another family reads the lesson logs';
end $$;
reset role;

select 'LESSON AYAH RANGES CHECK PASSED';
rollback;
