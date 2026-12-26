-- R5-1 (B-378, B-405): the QC's attendance in one call, and assessment classes.
-- 1. record_class_attendance saves the learner's and the Teacher's marks in
--    one call; anon may not run it.
-- 2. When the Teacher's part fails, the learner's mark is not saved either.
-- 3. A Teacher, a parent and a learner get 42501.
-- 4. An assessment class that never started becomes missed with no makeup
--    credit; the family and each Coordinator are told once. An assessment
--    with an absent Teacher: no credit, one notice. A second run adds nothing.
-- 5. cancel_by_academy refuses an assessment with 22023.
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a transaction
-- that rolls back. Prints each open hole and then raises; prints
-- "ATTENDANCE ONE CALL CHECK PASSED" when all rules hold.
begin;

create temp table zz_holes (n text, what text);
grant all on zz_holes to public;

-- Aisha (Team Amina: Teacher Amina …11, QC Sana …12; parent Ahmed …a0,
-- learner login …a1). Each test class has its own group_id, so it never
-- clashes with the demo timetable whatever the time of day.
create temp table zz_c (name text primary key, id uuid, starts timestamptz);
grant all on zz_c to public;
insert into zz_c (name, id) values ('one', gen_random_uuid()), ('fail', gen_random_uuid()),
  ('assess', gen_random_uuid()), ('assess_absent', gen_random_uuid()), ('assess_cancel', gen_random_uuid());
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status, group_id, is_assessment)
select c.id, e.id, e.team_id, now() + x.s, now() + x.e, 'scheduled', gen_random_uuid(), x.assessment
  from zz_c c
  join (values ('one', interval '-20 minutes', interval '10 minutes', false),
               ('fail', interval '-21 minutes', interval '9 minutes', false),
               ('assess', interval '-60 minutes', interval '-30 minutes', true),
               ('assess_absent', interval '-22 minutes', interval '8 minutes', true),
               ('assess_cancel', interval '2 hours', interval '2 hours 30 minutes', true))
       x(name, s, e, assessment) on x.name = c.name
  cross join lateral (select e.id, e.team_id from public.enrollments e
                       where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' limit 1) e;
update zz_c set starts = cs.starts_at from public.class_sessions cs where cs.id = zz_c.id;
-- Other demo classes the never-started job would pick are set aside.
update public.class_sessions set status = 'done'
 where status = 'scheduled' and ends_at <= now() and ends_at > now() - interval '1 day'
   and id not in (select id from zz_c);

do $$ begin
  if (select count(*) from public.class_sessions where id in (select id from zz_c)) <> 5 then
    raise exception 'ATTENDANCE ONE CALL CHECK: the test classes were not made';
  end if;
  if (select qc_id from public.class_sessions where id = (select id from zz_c where name = 'one'))
       is distinct from 'd0000000-0000-4000-8000-000000000012' then
    raise exception 'ATTENDANCE ONE CALL CHECK: the test class did not take Team Amina''s QC';
  end if;
end $$;

-- ---------------------------------------------------------------- grants
do $$
declare f text := 'public.record_class_attendance(uuid, public.attendance_mark, timestamptz, timestamptz, public.attendance_mark)';
begin
  if has_function_privilege('anon', f, 'execute') then
    insert into zz_holes values ('0', 'anon may run record_class_attendance');
  end if;
  if not has_function_privilege('authenticated', f, 'execute') or not has_function_privilege('service_role', f, 'execute') then
    insert into zz_holes values ('0', 'authenticated or service_role may not run record_class_attendance');
  end if;
  if not (select prosecdef from pg_proc where oid = f::regprocedure) then
    insert into zz_holes values ('0', 'record_class_attendance is not security definer');
  end if;
  if has_function_privilege('anon', 'private.tell_assessment_missed(uuid, text)', 'execute')
     or has_function_privilege('authenticated', 'private.tell_assessment_missed(uuid, text)', 'execute') then
    insert into zz_holes values ('0', 'tell_assessment_missed can be run by a client');
  end if;
end $$;

-- assessment_misses: RLS on; clients cannot write it.
do $$ begin
  if not (select relrowsecurity from pg_class where oid = 'public.assessment_misses'::regclass) then
    insert into zz_holes values ('0', 'assessment_misses has no RLS');
  end if;
  if has_table_privilege('authenticated', 'public.assessment_misses', 'insert')
     or has_table_privilege('anon', 'public.assessment_misses', 'select') then
    insert into zz_holes values ('0', 'a client may write assessment_misses, or anon may read it');
  end if;
end $$;

-- ---------------------------------------------------------------- payroll before the assessments
create temp table zz_pay (who text primary key, taken bigint, classes bigint);
grant all on zz_pay to public;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
insert into zz_pay
select m.staff_id::text, sum(m.classes_taken), sum(m.classes) from public.staff_month_activity m
 where m.staff_id in ('d0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000012')
 group by m.staff_id;
reset role;

-- ---------------------------------------------------------------- 1. both marks in one call
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- QC Sana
do $$
declare c record;
begin
  select * into c from zz_c where name = 'one';
  perform public.record_class_attendance(c.id, 'present', c.starts + interval '2 minutes', c.starts + interval '30 minutes', 'late');
exception when others then
  insert into zz_holes values ('1', 'the QC could not save both marks: ' || sqlstate || ' ' || sqlerrm);
end $$;
reset role;

do $$
declare c record;
begin
  select * into c from zz_c where name = 'one';
  if not exists (select 1 from public.attendance a where a.session_id = c.id and a.attendee = 'student' and a.mark = 'present'
                    and a.joined_at = c.starts + interval '2 minutes' and a.left_at = c.starts + interval '30 minutes'
                    and a.marked_by = 'd0000000-0000-4000-8000-000000000012') then
    insert into zz_holes values ('1', 'the learner''s mark and times were not saved');
  end if;
  if not exists (select 1 from public.attendance a where a.session_id = c.id and a.attendee = 'teacher' and a.mark = 'late') then
    insert into zz_holes values ('1', 'the Teacher''s mark was not saved');
  end if;
end $$;

-- ---------------------------------------------------------------- 2. the Teacher's part fails: nothing is saved
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
select public.record_class_attendance((select id from zz_c where name = 'fail'), 'present',
  (select starts from zz_c where name = 'fail'), null, 'present');
reset role;
-- For this test only: the Teacher's row of this class cannot be written.
create function pg_temp.zz_refuse_teacher() returns trigger language plpgsql as $$
begin
  if new.attendee = 'teacher' and new.session_id = (select id from zz_c where name = 'fail') then
    raise exception 'test: the Teacher part fails' using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger zz_refuse_teacher before insert or update on public.attendance
  for each row execute function pg_temp.zz_refuse_teacher();
create temp table zz_before as
  select attendee, mark, joined_at, left_at from public.attendance where session_id = (select id from zz_c where name = 'fail');
grant all on zz_before to public;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
do $$ begin
  perform public.record_class_attendance((select id from zz_c where name = 'fail'), 'absent', null, null, 'absent');
  insert into zz_holes values ('2', 'the call succeeded although the Teacher part failed');
exception when others then
  if sqlerrm <> 'test: the Teacher part fails' then
    insert into zz_holes values ('2', 'wrong error: ' || sqlstate || ' ' || sqlerrm);
  end if;
end $$;
reset role;
drop trigger zz_refuse_teacher on public.attendance;

do $$
declare v_id uuid := (select id from zz_c where name = 'fail');
begin
  if (select count(*) from zz_before) <> 2 then
    insert into zz_holes values ('2', 'the first save of the class did not make two rows');
  end if;
  if exists (select attendee, mark, joined_at, left_at from public.attendance where session_id = v_id
             except select * from zz_before)
     or exists (select * from zz_before
                except select attendee, mark, joined_at, left_at from public.attendance where session_id = v_id) then
    insert into zz_holes values ('2', 'an attendance row changed although the Teacher part failed');
  end if;
  if exists (select 1 from public.makeup_credits where source_session_id = v_id) then
    insert into zz_holes values ('2', 'the failed call left a makeup credit');
  end if;
end $$;

-- ---------------------------------------------------------------- 3. only the class's QC
set local role authenticated;
do $$
declare v_who text[] := array['d0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-0000000000a0',
                              'd0000000-0000-4000-8000-0000000000a1'];
        v uuid;
begin
  foreach v in array v_who loop
    perform set_config('request.jwt.claim.sub', v::text, true);
    begin
      perform public.record_class_attendance((select id from zz_c where name = 'one'), 'absent', null, null, 'absent');
      insert into zz_holes values ('3', v || ' (not the QC) recorded attendance');
    exception when others then
      if sqlstate <> '42501' then
        insert into zz_holes values ('3', v || ': wrong error ' || sqlstate || ' ' || sqlerrm);
      end if;
    end;
  end loop;
end $$;
reset role;
do $$ begin
  if (select mark from public.attendance where session_id = (select id from zz_c where name = 'one') and attendee = 'student')
       is distinct from 'present' then
    insert into zz_holes values ('3', 'a refused call changed the learner''s mark');
  end if;
end $$;

-- ---------------------------------------------------------------- 4. assessments: no credit, told once
select set_config('request.jwt.claim.sub', '', true);
select public.mark_academy_missed();
select public.mark_academy_missed(); -- a second run adds nothing
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
select public.record_class_attendance((select id from zz_c where name = 'assess_absent'), 'excused', null, null, 'absent');
select public.record_class_attendance((select id from zz_c where name = 'assess_absent'), 'excused', null, null, 'excused');
reset role;

do $$
declare c record;
        v_body text;
        v_coords int := (select count(*) from public.profiles where role = 'coordinator');
begin
  if v_coords = 0 then
    insert into zz_holes values ('4', 'the demo has no Coordinator to tell');
  end if;
  if (select status from public.class_sessions where id = (select id from zz_c where name = 'assess')) <> 'missed' then
    insert into zz_holes values ('4', 'the never-started assessment is not missed');
  end if;
  for c in select * from zz_c where name in ('assess', 'assess_absent') loop
    if exists (select 1 from public.makeup_credits where source_session_id = c.id) then
      insert into zz_holes values ('4', c.name || ': an assessment got a makeup credit');
    end if;
    select string_agg(body, ' | ') into v_body from public.notifications
     where user_id = 'd0000000-0000-4000-8000-0000000000a0' and data->>'session_id' = c.id::text;
    if v_body is null or v_body !~ '^Aisha''s assessment class on \w{3} \d{1,2} \w{3}, \d{1,2}:\d{2} [AP]M did not run\. We''re sorry\. A coordinator will book a new time with you\.$' then
      insert into zz_holes values ('4', c.name || ': the parent''s notice is missing, doubled or wrong: ' || coalesce(v_body, '(none)'));
    end if;
    if (select count(*) from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000a1'
         and data->>'session_id' = c.id::text and title = 'Assessment class did not run') <> 1 then
      insert into zz_holes values ('4', c.name || ': the learner''s login did not get exactly one notice');
    end if;
    if exists (select 1 from public.profiles p where p.role = 'coordinator'
                and (select count(*) from public.notifications n where n.user_id = p.id
                      and n.data->>'session_id' = c.id::text and n.kind = 'assessment_missed'
                      and n.title = 'Book a new assessment time'
                      and n.body like 'Aisha''s assessment class on % did not run. Book a new assessment time.') <> 1) then
      insert into zz_holes values ('4', c.name || ': a Coordinator did not get exactly one notice');
    end if;
    if exists (select 1 from public.notifications where data->>'session_id' = c.id::text
                and (kind in ('academy_missed', 'academy_makeup') or body like '%free makeup%')) then
      insert into zz_holes values ('4', c.name || ': a makeup notice was sent for an assessment');
    end if;
  end loop;
  if (select mark from public.attendance where session_id = (select id from zz_c where name = 'assess_absent') and attendee = 'teacher')
       is distinct from 'excused' then
    insert into zz_holes values ('4', 'the Teacher''s mark on the assessment was not kept');
  end if;
end $$;

-- The misses are kept, and payroll and the refund see them as the academy's.
do $$ begin
  if (select count(*) from public.assessment_misses where session_id in (select id from zz_c where name in ('assess', 'assess_absent'))) <> 2
     or (select reason from public.assessment_misses where session_id = (select id from zz_c where name = 'assess')) <> 'academy_missed'
     or (select reason from public.assessment_misses where session_id = (select id from zz_c where name = 'assess_absent')) <> 'academy_teacher_absent' then
    insert into zz_holes values ('4', 'the missed assessments are not each recorded once with their reason');
  end if;
  if not private.academy_missed((select id from zz_c where name = 'assess'))
     or not private.academy_missed((select id from zz_c where name = 'assess_absent')) then
    insert into zz_holes values ('4', 'academy_missed() is false for a missed assessment');
  end if;
  if private.class_held((select id from zz_c where name = 'assess'), 'missed')
     or private.class_held((select id from zz_c where name = 'assess_absent'), 'scheduled') then
    insert into zz_holes values ('4', 'the refund counts a missed assessment as held');
  end if;
end $$;
-- The learner of 'assess_absent' was present once, to test the refund rule.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
select public.record_class_attendance((select id from zz_c where name = 'assess_absent'), 'present',
  (select starts from zz_c where name = 'assess_absent'), null, 'absent');
reset role;
do $$ begin
  if private.class_held((select id from zz_c where name = 'assess_absent'), 'scheduled') then
    insert into zz_holes values ('4', 'the refund counts an assessment with an absent Teacher and a present learner as held');
  end if;
  if (select count(*) from public.notifications where data->>'session_id' = (select id from zz_c where name = 'assess_absent')::text
       and user_id = 'd0000000-0000-4000-8000-0000000000a0') <> 1 then
    insert into zz_holes values ('4', 'marking the absent Teacher again told the family again');
  end if;
end $$;

-- Payroll: before the marks, the four started test classes had no marks and
-- counted as taught. Now 'one' and 'fail' still do, and the two missed
-- assessments do not (the Teacher's absent mark stays an absence). So each
-- of the Teacher and the QC has exactly 2 fewer classes taken. Without the
-- assessment marker the QC would have 0 fewer and the Teacher 1.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$
declare r record;
begin
  for r in
    select p.who, p.taken as before_taken, sum(m.classes_taken) as classes_taken
      from zz_pay p
      join public.staff_month_activity m on m.staff_id::text = p.who
     group by p.who, p.taken
  loop
    if r.classes_taken <> r.before_taken - 2 then
      insert into zz_holes values ('4', format('payroll %s: classes taken %s, expected %s (a missed assessment counted as taught?)',
                                               r.who, r.classes_taken, r.before_taken - 2));
    end if;
  end loop;
  if (select count(*) from zz_pay) <> 2 then
    insert into zz_holes values ('4', 'the payroll rows for the Teacher and QC were not found');
  end if;
end $$;
reset role;

-- ---------------------------------------------------------------- 5. the office cannot cancel an assessment
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator Nadia
do $$ begin
  perform public.cancel_by_academy((select id from zz_c where name = 'assess_cancel'), 'test');
  insert into zz_holes values ('5', 'an assessment was cancelled by the academy');
exception when others then
  if sqlstate <> '22023' or sqlerrm <> 'An assessment is moved by booking a new time, not cancelled by the academy.' then
    insert into zz_holes values ('5', 'wrong error: ' || sqlstate || ' ' || sqlerrm);
  end if;
end $$;
reset role;
do $$ begin
  if (select status from public.class_sessions where id = (select id from zz_c where name = 'assess_cancel')) <> 'scheduled' then
    insert into zz_holes values ('5', 'the assessment''s status changed');
  end if;
end $$;

-- ---------------------------------------------------------------- report
select n, what from zz_holes order by n;
do $$ begin
  if exists (select 1 from zz_holes) then
    raise exception 'ATTENDANCE ONE CALL CHECK: % hole(s) open', (select count(*) from zz_holes);
  end if;
end $$;
select 'ATTENDANCE ONE CALL CHECK PASSED';
rollback;
