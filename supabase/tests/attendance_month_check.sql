-- R4-5 (B-278): the QC's attendance month rules (QC › Team).
-- 1. A class cannot be marked more than 15 minutes before it starts (it
--    counts for pay); from 15 minutes before it can.
-- 2. The current (or a later) month cannot be submitted, so the rest of the
--    month is never locked early; a past month with every class marked still
--    submits.
-- 3. After the Admin moves a team to a new QC mid-month, the new QC can mark
--    the team's past unmarked classes (and so submit the month once it ends);
--    a class that already has a learner mark stays with the old QC.
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a transaction
-- that rolls back. Prints each open hole and then raises; prints
-- "ATTENDANCE MONTH CHECK PASSED" when all rules hold.
begin;

create temp table zz_holes (n text, what text);
grant all on zz_holes to public;

-- Team Amina: QC Sana (…12). Its next class is in the future.
create temp table zz_future as
  select cs.id from public.class_sessions cs
   where cs.team_id = 'd0000000-0000-4000-8000-0000000000f1' and cs.starts_at > now() + interval '1 hour'
     and cs.status = 'scheduled'
   order by cs.starts_at limit 1;
grant all on zz_future to public;
do $$ begin
  if not exists (select 1 from zz_future) then
    raise exception 'ATTENDANCE MONTH CHECK: Team Amina has no future class to test with';
  end if;
end $$;

-- A class of Team Amina that starts in 10 minutes.
create temp table zz_soon as select gen_random_uuid() as id;
grant all on zz_soon to public;
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status)
select (select id from zz_soon), cs.enrollment_id, cs.team_id,
       now() + interval '10 minutes', now() + interval '40 minutes', 'scheduled'
  from public.class_sessions cs where cs.id = (select id from zz_future);

-- ---------------------------------------------------------------- 1. marking a class that has not happened
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- QC Sana
do $$ begin
  begin
    perform public.record_attendance((select id from zz_future), 'student', 'present');
    insert into zz_holes values ('1', 'record_attendance: the QC can mark a learner present for a class that has not started yet');
  exception when others then
    if sqlstate <> '22023' or sqlerrm <> 'Mark attendance once the class starts.' then
      insert into zz_holes values ('1', 'record_attendance on a future class: wrong error ' || sqlstate || ' ' || sqlerrm);
    end if;
  end;
  begin
    perform public.mark_attendance((select id from zz_future), 'teacher', 'present');
    insert into zz_holes values ('1', 'mark_attendance: the QC can mark the Teacher present for a class that has not started yet');
  exception when others then
    if sqlstate <> '22023' or sqlerrm <> 'Mark attendance once the class starts.' then
      insert into zz_holes values ('1', 'mark_attendance on a future class: wrong error ' || sqlstate || ' ' || sqlerrm);
    end if;
  end;
  -- From 15 minutes before the class it works as before.
  begin
    perform public.record_attendance((select id from zz_soon), 'student', 'present');
    perform public.mark_attendance((select id from zz_soon), 'teacher', 'present');
  exception when others then
    insert into zz_holes values ('1', 'a class starting in 10 minutes cannot be marked: ' || sqlerrm);
  end;
end $$;
reset role;
do $$ begin
  if (select count(*) from public.attendance where session_id = (select id from zz_soon)) <> 2 then
    insert into zz_holes values ('1', 'the marks for the class starting in 10 minutes were not saved');
  end if;
  if exists (select 1 from public.attendance where session_id = (select id from zz_future)) then
    insert into zz_holes values ('1', 'a mark was saved for the future class');
  end if;
end $$;
delete from public.attendance where session_id in ((select id from zz_future), (select id from zz_soon));
delete from public.class_sessions where id = (select id from zz_soon);

-- ---------------------------------------------------------------- 2. submitting a month that has not ended
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- QC Sana
do $$
declare
  v_this date := date_trunc('month', now() at time zone 'UTC')::date;
  v_month date;
  v_expect text;
begin
  foreach v_month in array array[v_this, (v_this + interval '1 month')::date] loop
    v_expect := 'This month can be submitted from '
             || to_char(v_month + interval '1 month', 'FMDD FMMonth') || '.';
    begin
      perform public.submit_attendance_month('d0000000-0000-4000-8000-0000000000f1', v_month);
      insert into zz_holes values ('2', format('the QC can submit (and lock) %s before it has ended', v_month));
      -- 2b. once locked, the rest of the month cannot be marked by the QC.
      begin
        perform public.record_attendance((select id from zz_future), 'student', 'present');
      exception when insufficient_privilege then
        insert into zz_holes values ('2b', '... and then the classes still to come this month cannot be marked: '
                                           || 'the payroll month needs the Admin to reopen it');
      when others then null;
      end;
    exception when others then
      if sqlstate <> '22023' or sqlerrm <> v_expect then
        insert into zz_holes values ('2', format('submitting %s: expected "%s", got %s %s', v_month, v_expect, sqlstate, sqlerrm));
      end if;
    end;
  end loop;
end $$;
reset role;
do $$ begin
  if exists (select 1 from public.attendance_months
              where team_id = 'd0000000-0000-4000-8000-0000000000f1'
                and month >= date_trunc('month', now() at time zone 'UTC')::date) then
    insert into zz_holes values ('2', 'a sheet for the current or a later month was saved');
  end if;
end $$;
delete from public.attendance_months
 where team_id = 'd0000000-0000-4000-8000-0000000000f1'
   and month >= date_trunc('month', now() at time zone 'UTC')::date;
delete from public.attendance where session_id = (select id from zz_future);

-- ---------------------------------------------------------------- 2c. a past month with every class marked still submits
-- Last month of Team Amina, with every class held marked (marked here as the
-- database owner, outside the QC's rules).
delete from public.attendance_months
 where team_id = 'd0000000-0000-4000-8000-0000000000f1'
   and month = (date_trunc('month', now() at time zone 'UTC') - interval '1 month')::date;
insert into public.attendance (session_id, attendee, mark)
select cs.id, 'student', 'present' from public.class_sessions cs
 where cs.team_id = 'd0000000-0000-4000-8000-0000000000f1'
   and cs.starts_at >= (date_trunc('month', now() at time zone 'UTC') - interval '1 month') at time zone 'UTC'
   and cs.starts_at < date_trunc('month', now() at time zone 'UTC') at time zone 'UTC'
   and cs.status not in ('cancelled', 'rescheduled')
on conflict (session_id, attendee) do nothing;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- QC Sana
do $$ begin
  begin
    perform public.submit_attendance_month('d0000000-0000-4000-8000-0000000000f1',
                                           (date_trunc('month', now() at time zone 'UTC') - interval '1 month')::date);
  exception when others then
    insert into zz_holes values ('2c', 'last month, all marked, does not submit: ' || sqlerrm);
  end;
end $$;
reset role;
do $$ begin
  if not exists (select 1 from public.attendance_months
                  where team_id = 'd0000000-0000-4000-8000-0000000000f1'
                    and month = (date_trunc('month', now() at time zone 'UTC') - interval '1 month')::date) then
    insert into zz_holes values ('2c', 'last month''s sheet was not saved');
  end if;
end $$;

-- ---------------------------------------------------------------- 3. a QC changed mid-month
-- Two classes of Team Amina earlier this month, run by Sana: one unmarked,
-- one with the learner marked. (Within the current UTC month and in the past
-- at any time of day.)
create temp table zz_past as select gen_random_uuid() as id, gen_random_uuid() as marked_id,
  greatest(date_trunc('month', now() at time zone 'UTC') at time zone 'UTC', now() - interval '1 hour') as at;
grant all on zz_past to public;
-- Back to back between zz_past.at and now, so they never overlap.
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status)
select x.id, cs.enrollment_id, cs.team_id, x.s, x.e, 'scheduled'
  from public.class_sessions cs, zz_past p,
       lateral (values (p.id, p.at, p.at + (now() - p.at) / 2),
                       (p.marked_id, p.at + (now() - p.at) / 2, now())) x(id, s, e)
 where cs.id = (select id from zz_future);
insert into public.attendance (session_id, attendee, mark) values ((select marked_id from zz_past), 'student', 'present');
-- The Admin moves Team Amina to QC Usman (…22) (Staff › Team; the gender
-- guard is set aside here only because the demo learners asked for a
-- female QC; it is not what is being tested).
alter table public.teams disable trigger teams_guard_genders;
update public.teams set qc_id = 'd0000000-0000-4000-8000-000000000022' where id = 'd0000000-0000-4000-8000-0000000000f1';
alter table public.teams enable trigger teams_guard_genders;

do $$ begin
  if (select qc_id from public.class_sessions where id = (select id from zz_past)) is distinct from 'd0000000-0000-4000-8000-000000000022' then
    insert into zz_holes values ('3', 'the unmarked past class did not move to the new QC');
  end if;
  if (select qc_id from public.class_sessions where id = (select marked_id from zz_past)) is distinct from 'd0000000-0000-4000-8000-000000000012' then
    insert into zz_holes values ('3', 'a past class with a learner mark moved away from the QC who marked it');
  end if;
  if exists (select 1 from public.class_sessions cs
              where cs.team_id = 'd0000000-0000-4000-8000-0000000000f1'
                and cs.starts_at < date_trunc('month', now() at time zone 'UTC') at time zone 'UTC'
                and cs.starts_at >= (date_trunc('month', now() at time zone 'UTC') - interval '1 month') at time zone 'UTC'
                and cs.qc_id = 'd0000000-0000-4000-8000-000000000022') then
    insert into zz_holes values ('3', 'a class of the submitted month moved to the new QC');
  end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000022', true); -- QC Usman, the team's QC now
do $$ declare v_unmarked int; begin
  select unmarked into v_unmarked from public.attendance_month_status(date_trunc('month', now() at time zone 'UTC')::date)
   where team_id = 'd0000000-0000-4000-8000-0000000000f1';
  begin
    perform public.record_attendance((select id from zz_past), 'student', 'present');
  exception when insufficient_privilege then
    insert into zz_holes values ('3', format('after a QC change the new QC sees %s unmarked class(es) on the team''s month but may '
                                             'not mark them, so the month can never be submitted by them', v_unmarked));
  end;
end $$;
reset role;

-- ---------------------------------------------------------------- report
select n, what from zz_holes order by n;
do $$ begin
  if exists (select 1 from zz_holes) then
    raise exception 'ATTENDANCE MONTH CHECK: % hole(s) open', (select count(*) from zz_holes);
  end if;
end $$;
select 'ATTENDANCE MONTH CHECK PASSED';
rollback;
