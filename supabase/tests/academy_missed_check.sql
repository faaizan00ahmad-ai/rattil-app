-- R4-11 (B-037): a class the academy misses gives a makeup and tells the family.
-- 1. cancel_by_academy: only the office (Coordinator, Admin); a Teacher, QC,
--    parent and learner get 42501. One credit (academy_cancelled, 7 days),
--    the family and the class's Teacher and QC are told.
-- 2. mark_academy_missed: an ended class that never started becomes missed
--    with one credit and notices, once; a started class is left alone.
-- 3. The QC marks the Teacher excused (then absent): one credit, one notice.
-- 4. Payroll does not count these classes as taught; the cooling-off refund
--    does not count them as held.
-- 5. The late alert says "Remind the QC, or cancel by the academy."
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a transaction
-- that rolls back. Prints each open hole and then raises; prints
-- "ACADEMY MISSED CHECK PASSED" when all rules hold.
begin;

create temp table zz_holes (n text, what text);
grant all on zz_holes to public;

-- Aisha (Team Amina: Teacher Amina …11, QC Sana …12; parent Ahmed …a0,
-- learner login …a1). Each test class has its own group_id, so it never
-- clashes with the demo timetable whatever the time of day.
create temp table zz_c (name text primary key, id uuid);
grant all on zz_c to public;
insert into zz_c values ('now', gen_random_uuid()), ('ended', gen_random_uuid()), ('started', gen_random_uuid()),
                        ('absent', gen_random_uuid()), ('over', gen_random_uuid());
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status, group_id, video_provider, in_app_started_at)
select c.id, e.id, e.team_id, now() + x.s, now() + x.e, 'scheduled', gen_random_uuid(), x.provider, now() + x.started
  from zz_c c
  join (values ('now', interval '-10 minutes', interval '20 minutes', null, null),
               ('ended', interval '-60 minutes', interval '-30 minutes', null, null),
               ('started', interval '-61 minutes', interval '-31 minutes', 'livekit', interval '-60 minutes'),
               ('absent', interval '-20 minutes', interval '10 minutes', null, null),
               ('over', interval '-90 minutes', interval '-60 minutes', null, null))
       x(name, s, e, provider, started) on x.name = c.name
  cross join lateral (select e.id, e.team_id from public.enrollments e
                       where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' limit 1) e;
-- 'over' already ended and was marked by its QC (not part of the job test).
update public.class_sessions set status = 'done' where id = (select id from zz_c where name = 'over');
-- Other demo classes that would be candidates for the job are set aside, so
-- the payroll figures below change only by the test classes.
update public.class_sessions set status = 'done'
 where status = 'scheduled' and ends_at <= now() and ends_at > now() - interval '1 day'
   and id not in (select id from zz_c);

do $$ begin
  if (select count(*) from public.class_sessions where id in (select id from zz_c)) <> 5 then
    raise exception 'ACADEMY MISSED CHECK: the test classes were not made';
  end if;
  if (select teacher_id from public.class_sessions where id = (select id from zz_c where name = 'now'))
       is distinct from 'd0000000-0000-4000-8000-000000000011' then
    raise exception 'ACADEMY MISSED CHECK: the test class did not take Team Amina''s Teacher';
  end if;
end $$;

-- ---------------------------------------------------------------- grants
do $$ begin
  if has_function_privilege('anon', 'public.cancel_by_academy(uuid, text)', 'execute') then
    insert into zz_holes values ('0', 'anon may run cancel_by_academy');
  end if;
  if not has_function_privilege('authenticated', 'public.cancel_by_academy(uuid, text)', 'execute') then
    insert into zz_holes values ('0', 'authenticated may not run cancel_by_academy');
  end if;
  if has_function_privilege('anon', 'public.mark_academy_missed()', 'execute') then
    insert into zz_holes values ('0', 'anon may run mark_academy_missed');
  end if;
  if has_function_privilege('anon', 'private.give_academy_makeup(uuid, text)', 'execute')
     or has_function_privilege('authenticated', 'private.give_academy_makeup(uuid, text)', 'execute') then
    insert into zz_holes values ('0', 'give_academy_makeup can be run by a client');
  end if;
end $$;

-- ---------------------------------------------------------------- 1. only the office cancels
set local role authenticated;
do $$
declare v_who text[] := array['d0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000012',
                              'd0000000-0000-4000-8000-0000000000a0', 'd0000000-0000-4000-8000-0000000000a1'];
        v uuid;
begin
  foreach v in array v_who loop
    perform set_config('request.jwt.claim.sub', v::text, true);
    begin
      perform public.cancel_by_academy((select id from zz_c where name = 'now'), 'test');
      insert into zz_holes values ('1', v || ' (not office) cancelled a class by the academy');
    exception when others then
      if sqlstate <> '42501' then
        insert into zz_holes values ('1', v || ': wrong error ' || sqlstate || ' ' || sqlerrm);
      end if;
    end;
  end loop;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator Nadia
do $$ begin
  perform public.cancel_by_academy((select id from zz_c where name = 'now'), 'The QC is ill');
exception when others then
  insert into zz_holes values ('1', 'the Coordinator could not cancel by the academy: ' || sqlstate || ' ' || sqlerrm);
end $$;
do $$ begin
  -- A second cancel, and a class that already ended, are refused.
  begin
    perform public.cancel_by_academy((select id from zz_c where name = 'now'), 'again');
    insert into zz_holes values ('1', 'a class was cancelled by the academy twice');
  exception when others then
    if sqlstate <> '22023' then insert into zz_holes values ('1', 'second cancel: wrong error ' || sqlstate); end if;
  end;
  begin
    perform public.cancel_by_academy((select id from zz_c where name = 'over'), 'late');
    insert into zz_holes values ('1', 'a class that ended was cancelled by the academy');
  exception when others then
    if sqlstate <> '22023' then insert into zz_holes values ('1', 'ended class: wrong error ' || sqlstate); end if;
  end;
end $$;
reset role;

do $$
declare v_id uuid := (select id from zz_c where name = 'now');
        v_body text;
begin
  if (select status from public.class_sessions where id = v_id) <> 'cancelled' then
    insert into zz_holes values ('1', 'the class is not cancelled');
  end if;
  if (select count(*) from public.makeup_credits where source_session_id = v_id and reason = 'academy_cancelled') <> 1 then
    insert into zz_holes values ('1', 'not exactly one academy_cancelled credit');
  end if;
  if not exists (select 1 from public.makeup_credits where source_session_id = v_id
                  and expires_at between now() + interval '7 days' - interval '1 minute' and now() + interval '7 days' + interval '1 minute') then
    insert into zz_holes values ('1', 'the credit does not expire 7 days later');
  end if;
  select body into v_body from public.notifications
   where user_id = 'd0000000-0000-4000-8000-0000000000a0' and data->>'session_id' = v_id::text
     and title = 'Class cancelled by the academy';
  if v_body is null or v_body !~ '^Aisha''s class on \w{3} \d{1,2} \w{3}, \d{1,2}:\d{2} [AP]M is cancelled by the academy\. We''re sorry\. A coordinator will book a free makeup class within 7 days\.$' then
    insert into zz_holes values ('1', 'the parent''s notice is missing or wrong: ' || coalesce(v_body, '(none)'));
  end if;
  if not exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000a1'
                  and data->>'session_id' = v_id::text and title = 'Class cancelled by the academy') then
    insert into zz_holes values ('1', 'the learner''s login was not told');
  end if;
  if (select count(*) from public.notifications
       where user_id in ('d0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000012')
         and data->>'session_id' = v_id::text and title = 'Class cancelled by the academy'
         and body like 'Aisha''s class on % is cancelled by the academy.') <> 2 then
    insert into zz_holes values ('1', 'the Teacher and the QC did not each get one notice');
  end if;
end $$;

-- The parent sees the outcome and the open credit.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ begin
  if (select outcome from public.class_cancel_outcomes(array[(select id from zz_c where name = 'now')])) is distinct from 'academy' then
    insert into zz_holes values ('1', 'class_cancel_outcomes does not say academy for the parent');
  end if;
  if not exists (select 1 from public.open_makeup_credits where reason = 'academy_cancelled' and full_name = 'Aisha') then
    insert into zz_holes values ('1', 'the parent cannot see the academy credit');
  end if;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- the Teacher too
do $$ begin
  if (select outcome from public.class_cancel_outcomes(array[(select id from zz_c where name = 'now')])) is distinct from 'academy' then
    insert into zz_holes values ('1', 'class_cancel_outcomes does not say academy for the Teacher');
  end if;
end $$;
reset role;

-- ---------------------------------------------------------------- payroll before the job
create temp table zz_pay (who text primary key, taken bigint, classes bigint);
grant all on zz_pay to public;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
insert into zz_pay
select m.staff_id::text, sum(m.classes_taken), sum(m.classes) from public.staff_month_activity m
 where m.staff_id in ('d0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000012')
 group by m.staff_id;
reset role;

-- ---------------------------------------------------------------- 2. the never-started job
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true);
do $$ begin
  perform public.mark_academy_missed();
  insert into zz_holes values ('2', 'a Teacher can run the never-started job');
exception when others then
  if sqlstate <> '42501' then insert into zz_holes values ('2', 'job as Teacher: wrong error ' || sqlstate); end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);

select public.mark_academy_missed();
select public.mark_academy_missed(); -- a second run adds nothing

do $$
declare v_id uuid := (select id from zz_c where name = 'ended');
        v_started uuid := (select id from zz_c where name = 'started');
        v_body text;
begin
  if (select status from public.class_sessions where id = v_id) <> 'missed' then
    insert into zz_holes values ('2', 'the never-started class is not missed');
  end if;
  if (select count(*) from public.makeup_credits where source_session_id = v_id and reason = 'academy_missed') <> 1 then
    insert into zz_holes values ('2', 'not exactly one academy_missed credit after two runs');
  end if;
  select string_agg(body, ' | ') into v_body from public.notifications
   where user_id = 'd0000000-0000-4000-8000-0000000000a0' and data->>'session_id' = v_id::text;
  if v_body is null or v_body !~ '^Aisha''s class on \w{3} \d{1,2} \w{3}, \d{1,2}:\d{2} [AP]M did not run\. We''re sorry\. A coordinator will book a free makeup class within 7 days\.$' then
    insert into zz_holes values ('2', 'the parent''s notice is missing, doubled or wrong: ' || coalesce(v_body, '(none)'));
  end if;
  if (select count(*) from public.notifications
       where user_id = 'd0000000-0000-4000-8000-0000000000c1' and data->>'session_id' = v_id::text and kind = 'academy_missed') <> 1 then
    insert into zz_holes values ('2', 'the Coordinator did not get exactly one notice');
  end if;
  if (select status from public.class_sessions where id = v_started) <> 'scheduled'
     or exists (select 1 from public.makeup_credits where source_session_id = v_started) then
    insert into zz_holes values ('2', 'the job touched a class that was started in the app');
  end if;
end $$;

-- ---------------------------------------------------------------- 3. the Teacher is excused, then absent
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- QC Sana
select public.record_attendance((select id from zz_c where name = 'absent'), 'teacher', 'excused');
select public.mark_attendance((select id from zz_c where name = 'absent'), 'teacher', 'absent');
select public.record_attendance((select id from zz_c where name = 'absent'), 'student', 'present');
-- A learner absent mark is not the academy's miss.
select public.record_attendance((select id from zz_c where name = 'started'), 'student', 'present');
select public.record_attendance((select id from zz_c where name = 'started'), 'teacher', 'present');
reset role;

do $$
declare v_id uuid := (select id from zz_c where name = 'absent');
begin
  if (select count(*) from public.makeup_credits where source_session_id = v_id and reason = 'academy_teacher_absent') <> 1 then
    insert into zz_holes values ('3', 'not exactly one academy_teacher_absent credit');
  end if;
  if (select count(*) from public.notifications
       where user_id = 'd0000000-0000-4000-8000-0000000000a0' and data->>'session_id' = v_id::text
         and body like 'Aisha''s class on % did not run. We''re sorry. A coordinator will book a free makeup class within 7 days.') <> 1 then
    insert into zz_holes values ('3', 'the parent did not get exactly one notice for the absent Teacher');
  end if;
  if (select mark from public.attendance where session_id = v_id and attendee = 'teacher') <> 'absent' then
    insert into zz_holes values ('3', 'the Teacher''s mark was not kept');
  end if;
  if exists (select 1 from public.makeup_credits where source_session_id = (select id from zz_c where name = 'started')) then
    insert into zz_holes values ('3', 'a class with the Teacher present got a credit');
  end if;
end $$;

-- ---------------------------------------------------------------- 4. payroll and the refund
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
    -- 'ended' (never started, no marks) is no longer taught, and neither is
    -- 'absent' (the Teacher marked absent; the QC has no mark): 2 fewer each.
    if r.classes_taken <> r.before_taken - 2 then
      insert into zz_holes values ('4', format('%s: classes taken %s, expected %s', r.who, r.classes_taken, r.before_taken - 2));
    end if;
  end loop;
  if (select count(*) from zz_pay) <> 2 then
    insert into zz_holes values ('4', 'the payroll rows for the Teacher and QC were not found');
  end if;
end $$;
reset role;

do $$ begin
  if private.class_held((select id from zz_c where name = 'absent'), 'scheduled') then
    insert into zz_holes values ('4', 'the refund counts a class with an absent Teacher as held');
  end if;
  if not private.class_held((select id from zz_c where name = 'started'), 'scheduled') then
    insert into zz_holes values ('4', 'the refund no longer counts a class that ran as held');
  end if;
end $$;

-- ---------------------------------------------------------------- 5. the late alert
do $$
declare v text := pg_get_functiondef('public.alert_late_classes()'::regprocedure);
begin
  if v like '%Send a cover QC%' or v not like '%Remind the QC, or cancel by the academy.%' then
    insert into zz_holes values ('5', 'the late alert still says "Send a cover QC"');
  end if;
end $$;

-- ---------------------------------------------------------------- report
select n, what from zz_holes order by n;
do $$ begin
  if exists (select 1 from zz_holes) then
    raise exception 'ACADEMY MISSED CHECK: % hole(s) open', (select count(*) from zz_holes);
  end if;
end $$;
select 'ACADEMY MISSED CHECK PASSED';
rollback;
