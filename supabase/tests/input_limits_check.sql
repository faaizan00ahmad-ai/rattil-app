-- R5-11 (B-404, B-377, B-402): the server checks what it is sent.
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a
-- transaction that rolls back. Ends with "INPUT LIMITS CHECK PASSED";
-- raises an exception on any failure.
begin;

-- ---------------------------------------------------------------- time zones
do $$ begin
  if private.canonical_tz('US/Pacific') is distinct from 'America/Los_Angeles' then
    raise exception 'canonical_tz(US/Pacific) gave %', private.canonical_tz('US/Pacific');
  end if;
  if private.canonical_tz('Canada/Pacific') is distinct from 'America/Vancouver' then
    raise exception 'canonical_tz(Canada/Pacific) gave %', private.canonical_tz('Canada/Pacific');
  end if;
  if private.canonical_tz('Not/AZone') is not null then raise exception 'canonical_tz(Not/AZone) should be null'; end if;
  if private.canonical_tz('') is not null or private.canonical_tz(null) is not null then
    raise exception 'canonical_tz of nothing should be null';
  end if;
  if private.canonical_tz('Europe/London') <> 'Europe/London' or private.canonical_tz('Asia/Karachi') <> 'Asia/Karachi' then
    raise exception 'canonical_tz should keep a real name';
  end if;
  if private.canonical_tz('US/Eastern') <> 'America/New_York' or private.canonical_tz('US/Hawaii') <> 'Pacific/Honolulu'
     or private.canonical_tz('Canada/Newfoundland') <> 'America/St_Johns' or private.canonical_tz('Canada/Saskatchewan') <> 'America/Regina'
     or private.canonical_tz('GB') <> 'Europe/London' or private.canonical_tz('GB-Eire') <> 'Europe/London'
     or private.canonical_tz('Eire') <> 'Europe/Dublin' then
    raise exception 'canonical_tz maps an old name wrongly';
  end if;
  if private.canonical_tz('Europe/Kiev') not in ('Europe/Kyiv', 'Europe/Kiev') then
    raise exception 'canonical_tz(Europe/Kiev) gave %', private.canonical_tz('Europe/Kiev');
  end if;
  if has_function_privilege('anon', 'private.canonical_tz(text)', 'execute') then
    raise exception 'anon can run canonical_tz';
  end if;
end $$;

-- The profile stores the real name of an old one.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Parent Ahmed
do $$ begin
  update public.profiles set timezone = 'US/Pacific' where id = auth.uid();
  if (select timezone from public.profiles where id = auth.uid()) <> 'America/Los_Angeles' then
    raise exception 'the profile kept the old zone name';
  end if;
  update public.profiles set timezone = 'Europe/London' where id = auth.uid();
end $$;

-- Onboarding: old names are stored as real ones; unknown still gives the country's zone.
do $$
declare
  v_learner jsonb := jsonb_build_object('full_name', 'Zone Test', 'gender', 'male', 'teacher_gender', 'male',
                                        'qc_gender', 'male', 'category', 'child', 'class_minutes', 30,
                                        'course', 'nazra');
  v_got text;
  r record;
begin
  for r in select * from (values ('US', 'US/Pacific', 'America/Los_Angeles'), ('CA', 'Canada/Pacific', 'America/Vancouver'),
                                 ('US', 'Not/AZone', 'America/New_York'), ('CA', 'Not/AZone', 'America/Toronto'),
                                 ('GB', 'GB', 'Europe/London'), ('IE', 'Eire', 'Europe/Dublin'),
                                 ('US', 'America/Chicago', 'America/Chicago'))
                         as t(country, sent, zone) loop
    begin
      perform public.submit_onboarding(r.country, r.sent, null, jsonb_build_array(v_learner), '["data_processing"]');
      v_got := (select timezone from public.profiles where id = auth.uid());
      raise exception 'zz_undo';
    exception when raise_exception then
      if sqlerrm <> 'zz_undo' then raise; end if;
    end;
    if v_got is distinct from r.zone then
      raise exception 'onboarding in % with zone "%" saved %, not %', r.country, r.sent, v_got, r.zone;
    end if;
  end loop;
end $$;

-- A learner's name over 120 characters is refused, with a plain message.
do $$
declare v_state text; v_msg text;
begin
  begin
    perform public.submit_onboarding('GB', 'Europe/London', null,
      jsonb_build_array(jsonb_build_object('full_name', repeat('a', 121), 'gender', 'male', 'teacher_gender', 'male',
                                           'qc_gender', 'male', 'category', 'child', 'class_minutes', 30, 'course', 'nazra')),
      '["data_processing"]');
    raise exception 'a 121-character learner name was saved';
  exception when invalid_parameter_value then
    get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text;
  end;
  if v_msg <> 'Keep the learner''s name to 120 characters or fewer.' then
    raise exception 'wrong message for a long learner name: %', v_msg;
  end if;
  begin
    update public.profiles set full_name = repeat('b', 121) where id = auth.uid();
    raise exception 'a 121-character profile name was saved';
  exception when invalid_parameter_value then null;
  end;
end $$;
reset role;

-- ---------------------------------------------------------------- minutes taught
create temp table il as
select (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' and cs.starts_at > now() + interval '1 day'
         order by cs.starts_at limit 1) as ended,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a3' and cs.starts_at > now() + interval '1 day'
         order by cs.starts_at limit 1) as later;
grant select on il to authenticated;
delete from public.class_sessions
 where team_id in ('d0000000-0000-4000-8000-0000000000f1', 'd0000000-0000-4000-8000-0000000000f2')
   and starts_at > now() - interval '3 hours' and starts_at < now() + interval '1 day'
   and id not in (select ended from il union all select later from il);
update public.class_sessions set starts_at = now() - interval '40 minutes', ends_at = now() - interval '10 minutes',
       status = 'scheduled'
 where id = (select ended from il);
update public.class_sessions set starts_at = now() + interval '2 hours', ends_at = now() + interval '2 hours 30 minutes',
       status = 'scheduled'
 where id = (select later from il);
update public.profiles set timezone = 'Asia/Karachi' where id = 'd0000000-0000-4000-8000-000000000012';

do $$ begin
  assert (select ended from il) is not null and (select later from il) is not null, 'FAIL: demo classes exist';
  assert exists (select 1 from pg_constraint where conname = 'daily_reports_minutes_range' and convalidated),
    'FAIL: daily_reports_minutes_range is in place and validated';
  assert (select count(*) from pg_constraint where convalidated and conname in (
           'profiles_full_name_length', 'students_full_name_length', 'lesson_logs_text_length',
           'daily_reports_qc_notes_length', 'requests_text_length', 'request_events_note_length')) = 6,
    'FAIL: the text length checks are in place and validated';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC)
select public.mark_attendance((select ended from il), 'student', 'present');
do $$
declare v_state text; v_msg text; m int;
begin
  -- Out of range: 0 and 400 are refused with the message.
  foreach m in array array[0, 400, 40000] loop
    begin
      perform public.send_class_report((select ended from il), 'Read well', m, 4, 4, 5, 'done');
      raise exception 'FAIL: % minutes were accepted', m;
    exception when invalid_parameter_value then
      get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text;
    end;
    if v_state <> '22023' or v_msg <> 'Minutes taught must be between 1 and 180.' then
      raise exception 'wrong error for % minutes: % %', m, v_state, v_msg;
    end if;
  end loop;

  -- Empty is stored as null.
  perform public.send_class_report((select ended from il), 'Read well', null, 4, 4, 5, 'done');
  if (select minutes_taught from public.daily_reports where session_id = (select ended from il)) is not null then
    raise exception 'empty minutes were not stored as null';
  end if;

  -- 45 works.
  perform public.send_class_report((select ended from il), 'Read well', 45, 4, 4, 5, 'done');
  if (select minutes_taught from public.daily_reports where session_id = (select ended from il)) is distinct from 45 then
    raise exception '45 minutes were not stored';
  end if;

  -- QC notes over 4000 characters are refused.
  begin
    perform public.send_class_report((select ended from il), repeat('n', 4001), 45, 4, 4, 5, 'done');
    raise exception 'FAIL: a 4001-character QC note was saved';
  exception when invalid_parameter_value then
    get stacked diagnostics v_msg = message_text;
  end;
  if v_msg <> 'Keep the QC notes to 4,000 characters or fewer.' then
    raise exception 'wrong message for long QC notes: %', v_msg;
  end if;
  perform public.send_class_report((select ended from il), repeat('n', 4000), 45, 4, 4, 5, 'done');

  -- "Send after" is in the QC's own time, not UTC.
  begin
    perform public.send_class_report((select later from il), 'Too early', 30, 4, 4, 5, 'done');
    raise exception 'FAIL: a report was sent before the class ended';
  exception when invalid_parameter_value then
    get stacked diagnostics v_msg = message_text;
  end;
  if v_msg not like 'the class has not ended yet: send the report after %' or v_msg like '%UTC%'
     or v_msg not like '%Asia/Karachi time)' then
    raise exception 'the "send after" message is not in the QC''s time: %', v_msg;
  end if;
end $$;
reset role;

-- ---------------------------------------------------------------- safeguarding context
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC)
do $$
declare v_state text; v_msg text; v_big jsonb;
begin
  v_big := jsonb_build_object('notes', (select string_agg(md5(i::text), '') from generate_series(1, 300) i));
  if pg_column_size(v_big) < 8192 then raise exception 'the test context is too small'; end if;
  begin
    perform public.report_concern('Something worried me', '', null, null, 'app', v_big);
    raise exception 'FAIL: an 8 KB concern context was saved';
  exception when invalid_parameter_value then
    get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text;
  end;
  if v_state <> '22023' or v_msg <> 'Please keep this under 8,000 characters.' then
    raise exception 'wrong error for a big concern context: % %', v_state, v_msg;
  end if;
  perform public.report_concern('Something worried me', '', null, null, 'app', '{"screen": "today"}');
end $$;
reset role;

select 'INPUT LIMITS CHECK PASSED';
rollback;
