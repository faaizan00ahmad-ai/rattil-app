-- UX backlog batch 2 (Dev A). Runs on top of supabase/demo_people.sql inside
-- a transaction, and rolls back.
begin;

do $$ begin
  assert not has_function_privilege('anon', 'public.cancel_class(uuid, text)', 'execute'), 'anon cannot cancel a class';
  assert has_function_privilege('authenticated', 'public.cancel_class(uuid, text)', 'execute'), 'a parent can cancel a class';
end $$;

-- ================================================================ B-158 the team is told
-- Ahmed cancels one of his learners' classes two days ahead: the Teacher and
-- the QC each get exactly one notice that names the learner and opens the class.
create temp table b158 as
select cs.id, cs.team_id, t.teacher_id, t.qc_id, s.full_name
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  join public.teams t on t.id = cs.team_id
 where f.parent_id = 'd0000000-0000-4000-8000-0000000000a0' and cs.status = 'scheduled'
   and cs.starts_at > now() + interval '2 days'
 order by cs.starts_at limit 1;
grant select on b158 to authenticated;

do $$ begin
  assert (select count(*) from b158) = 1, 'the demo has an upcoming class for Ahmed';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  assert public.cancel_class((select id from b158), 'travel') in ('makeup_credit', 'counts_as_taken'), 'cancelled';
end $$;
reset role;

do $$
declare b record;
begin
  select * into b from b158;
  assert (select count(*) from public.notifications n
           where n.user_id = b.teacher_id and n.kind = 'class_cancelled' and n.data ->> 'session_id' = b.id::text) = 1,
    'the Teacher gets one notice for the class';
  assert (select count(*) from public.notifications n
           where n.user_id = b.qc_id and n.kind = 'class_cancelled' and n.data ->> 'session_id' = b.id::text) = 1,
    'the QC gets one notice for the class';
  assert (select bool_and(n.body like b.full_name || '''s class on %') from public.notifications n
           where n.kind = 'class_cancelled' and n.data ->> 'session_id' = b.id::text),
    'the notice names the learner and the time';
  assert not exists (select 1 from public.notifications n
                      where n.kind = 'class_cancelled' and n.data ->> 'session_id' = b.id::text
                        and n.user_id not in (b.teacher_id, b.qc_id)),
    'nobody else is told';
end $$;

-- ================================================================ B-137 edit and resend keeps the earlier report
-- A class of Ahmed's learner three days ago, with Sana's report sent.
create temp table b137 as
with e as (
  select e.id, e.team_id from public.enrollments e
    join public.students s on s.id = e.student_id
    join public.families f on f.id = s.family_id
   where f.parent_id = 'd0000000-0000-4000-8000-0000000000a0' and e.team_id is not null
   order by s.full_name limit 1)
select e.id as enrollment_id, e.team_id, gen_random_uuid() as session_id from e;
grant select on b137 to authenticated;

insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at)
select session_id, enrollment_id, team_id,
       date_trunc('hour', now()) - interval '3 days' + interval '7 minutes',
       date_trunc('hour', now()) - interval '3 days' + interval '37 minutes'
  from b137;
insert into public.attendance (session_id, attendee, mark) select session_id, 'student', 'present' from b137;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana
select public.send_class_report((select session_id from b137), 'Read well.', 30, 4, 3, 5, 'done');
reset role;
-- The parent read it; it was sent an hour ago (the checks run in one
-- transaction, where now() does not move).
alter table public.daily_reports disable trigger keep_report_version;
update public.daily_reports set read_at = now(), sent_at = sent_at - interval '1 hour'
 where session_id = (select session_id from b137);
alter table public.daily_reports enable trigger keep_report_version;

do $$ begin
  assert not exists (select 1 from public.daily_report_versions where session_id = (select session_id from b137)),
    'a first send keeps no earlier version';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana edits and resends
select public.send_class_report((select session_id from b137), 'Read very well, revise page 15.', 30, 5, 3, 5, 'done');
reset role;

do $$
declare v record;
begin
  assert (select count(*) from public.daily_report_versions where session_id = (select session_id from b137)) = 1,
    'one earlier version is kept (not one per update inside the resend)';
  select * into v from public.daily_report_versions where session_id = (select session_id from b137);
  assert v.qc_notes = 'Read well.' and v.recitation = 4, 'the kept version is the first one as sent';
  assert (select qc_notes from public.daily_reports where session_id = (select session_id from b137)) = 'Read very well, revise page 15.',
    'the report is the latest';
  assert (select read_at from public.daily_reports where session_id = (select session_id from b137)) is null,
    'the family sees the update as new';
end $$;

-- The parent sees the history; another family does not; nobody can write it.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  assert (select count(*) from public.daily_report_versions where session_id = (select session_id from b137)) = 1,
    'the parent sees the earlier version';
  begin
    insert into public.daily_report_versions (session_id, sent_at) values ((select session_id from b137), now());
    raise exception 'FAIL: a parent wrote a report version';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima, another family
do $$ begin
  assert (select count(*) from public.daily_report_versions where session_id = (select session_id from b137)) = 0,
    'another family sees nothing';
end $$;
reset role;

select 'UX BATCH 2 CHECKS PASSED' as result;
rollback;
