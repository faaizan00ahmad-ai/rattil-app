-- Batch 1 class flow (UX backlog B-124, B-130, B-038, B-133, B-131, B-134,
-- B-138). Runs on top of supabase/demo_people.sql, in a transaction, and
-- rolls back.
begin;

-- Fixtures, as the database owner: Aisha's class started 6 minutes ago
-- (Team Amina), Ibrahim's 21 minutes ago (Team Bilal: past the Teacher's late setting), Maryam's in 2 hours.
-- Other classes of both teams near now are removed so nothing overlaps.
create temp table cf as
select (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' and cs.starts_at > now() + interval '1 day'
         order by cs.starts_at limit 1) as aisha,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005b1' and cs.starts_at > now() + interval '1 day'
         order by cs.starts_at limit 1) as ibrahim,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a3' and cs.starts_at > now() + interval '1 day'
         order by cs.starts_at limit 1) as maryam;
grant select on cf to authenticated;
do $$ begin
  assert (select aisha from cf) is not null and (select ibrahim from cf) is not null and (select maryam from cf) is not null,
    'FAIL: demo classes exist';
end $$;
delete from public.class_sessions
 where team_id in ('d0000000-0000-4000-8000-0000000000f1', 'd0000000-0000-4000-8000-0000000000f2')
   and starts_at > now() - interval '3 hours' and starts_at < now() + interval '1 day'
   and id not in (select aisha from cf union all select ibrahim from cf union all select maryam from cf);
update public.class_sessions set starts_at = now() - interval '6 minutes', ends_at = now() + interval '24 minutes',
       status = 'scheduled', meet_url = null, meet_url_set_at = null, teacher_accepted_at = null
 where id = (select aisha from cf);
update public.class_sessions set starts_at = now() - interval '21 minutes', ends_at = now() + interval '9 minutes',
       status = 'scheduled', meet_url = null, meet_url_set_at = null
 where id = (select ibrahim from cf);
update public.class_sessions set starts_at = now() + interval '2 hours', ends_at = now() + interval '2 hours 45 minutes',
       status = 'scheduled', meet_url = null, meet_url_set_at = null
 where id = (select maryam from cf);

-- ---------------------------------------------------------------- B-124
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$ begin
  assert (select timezone from public.learner_home_zones(array['d0000000-0000-4000-8000-0000000005a1'::uuid])) = 'Europe/London',
    'FAIL: the Teacher sees her learner''s home time zone';
  assert not exists (select 1 from public.learner_home_zones(array['d0000000-0000-4000-8000-0000000005b1'::uuid])),
    'FAIL: the Teacher saw another team''s family time zone';
end $$;

-- ---------------------------------------------------------------- B-130
select public.check_in((select aisha from cf));
do $$ begin
  assert (select teacher_accepted_at from public.class_sessions where id = (select aisha from cf)) is not null,
    'FAIL: joining did not accept the class';
end $$;

-- ---------------------------------------------------------------- B-131
do $$ begin
  assert public.remind_qc((select aisha from cf)), 'FAIL: the waiting Teacher could not remind the QC';
  assert not public.remind_qc((select aisha from cf)), 'FAIL: a second reminder within 5 minutes was sent';
  begin
    perform public.remind_qc((select maryam from cf));
    raise exception 'FAIL: reminded the QC before the start time';
  exception when invalid_parameter_value then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC)
do $$ begin
  begin
    perform public.remind_qc((select aisha from cf));
    raise exception 'FAIL: the QC used the Teacher''s reminder';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.notifications where user_id = 'd0000000-0000-4000-8000-000000000012'
            and kind = 'teacher_waiting' and data ->> 'session_id' = (select aisha from cf)::text) = 1,
    'FAIL: the QC got one "Teacher is waiting" notice';
  assert (select title from public.notifications where user_id = 'd0000000-0000-4000-8000-000000000012'
            and kind = 'teacher_waiting' limit 1) = 'Ustadha Amina is waiting for Aisha''s class',
    'FAIL: the notice names the Teacher and the learner';
end $$;

-- ---------------------------------------------------------------- B-133 and B-038
select public.alert_late_classes();
select public.alert_late_classes(); -- a second run sends nothing new
do $$ begin
  assert (select count(*) from public.notifications n join public.profiles p on p.id = n.user_id
          where p.role = 'coordinator' and n.kind = 'late_start' and n.data ->> 'session_id' = (select aisha from cf)::text)
       = (select count(*) from public.profiles where role = 'coordinator'),
    'FAIL: each Coordinator got exactly one late-start notice for the class';
  assert (select count(*) from public.notifications where kind = 'teacher_not_joined'
            and data ->> 'session_id' = (select aisha from cf)::text) = 0,
    'FAIL: a Teacher who joined was reported as not joined';
  assert (select count(*) from public.notifications n join public.profiles p on p.id = n.user_id
          where p.role = 'coordinator' and n.kind = 'teacher_not_joined' and n.data ->> 'session_id' = (select ibrahim from cf)::text)
       = (select count(*) from public.profiles where role = 'coordinator'),
    'FAIL: each Coordinator got one notice that the Teacher has not joined';
  assert not exists (select 1 from public.notifications where data ->> 'session_id' = (select maryam from cf)::text
                       and kind in ('late_start', 'teacher_not_joined')),
    'FAIL: a class that has not started yet raised an alert';
end $$;

-- ---------------------------------------------------------------- B-134
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC)
select public.mark_attendance((select aisha from cf), 'student', 'present');
do $$ begin
  begin
    perform public.send_class_report((select aisha from cf), 'Read well', 30, 4, 4, 5, 'done');
    raise exception 'FAIL: a report was sent before the class ended';
  exception when invalid_parameter_value then
    if sqlerrm not like 'the class has not ended yet%' then raise; end if;
  end;
  assert public.remind_teacher_remarks((select aisha from cf)), 'FAIL: the QC could not remind the Teacher';
  assert not public.remind_teacher_remarks((select aisha from cf)), 'FAIL: a second remarks reminder within 5 minutes';
end $$;
reset role;
update public.class_sessions set starts_at = now() - interval '40 minutes', ends_at = now() - interval '10 minutes'
 where id = (select aisha from cf);
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
select public.send_class_report((select aisha from cf), 'Read well', 30, 4, 4, 5, 'done');
reset role;
do $$ begin
  assert (select sent_at from public.daily_reports where session_id = (select aisha from cf)) is not null,
    'FAIL: the report goes out once the class has ended';
  assert exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-000000000011'
                   and kind = 'remarks_missing'), 'FAIL: the Teacher got the remarks reminder';
end $$;

-- ---------------------------------------------------------------- B-138
-- Sana's team room goes on every class of hers tonight that has not ended.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true);
insert into public.meeting_rooms (label, url, team_room) values ('Team Amina room', 'https://meet.google.com/tea-mami-nar', true);
do $$
declare n int;
begin
  begin
    insert into public.meeting_rooms (label, url, team_room) values ('Second', 'https://meet.google.com/sec-ondr-oom', true);
    raise exception 'FAIL: two team rooms for one QC';
  exception when unique_violation then null; end;
  select count(*) into n from public.use_room_for_classes('meet.google.com/tea-mami-nar', now() - interval '1 hour', now() + interval '23 hours')
   where attached;
  assert n >= 1, 'FAIL: the team room was attached to tonight''s classes';
  begin
    perform public.use_room_for_classes('meet.google.com/tea-mami-nar', now(), now() + interval '3 days');
    raise exception 'FAIL: attached a room for more than one shift';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$ begin
  assert (select meet_url from public.class_sessions where id = (select maryam from cf)) = 'https://meet.google.com/tea-mami-nar',
    'FAIL: Maryam''s class tonight has the team room';
  assert (select meet_url from public.class_sessions where id = (select aisha from cf)) is null,
    'FAIL: a class that has ended got the room';
end $$;
-- B-009 still holds: Usman (Team Bilal, another family) cannot use that room.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000022', true); -- Usman (QC)
do $$
declare r record;
begin
  select * into r from public.use_room_for_classes('https://meet.google.com/tea-mami-nar', now() - interval '1 hour', now() + interval '23 hours')
   where session_id = (select ibrahim from cf);
  assert r.session_id is not null and not r.attached and r.reason = 'This room belongs to another family. Make a new meeting.',
    'FAIL: another family''s class got the room (B-009)';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- a Teacher
do $$ begin
  begin
    perform public.use_room_for_classes('https://meet.google.com/tea-mami-nar', now(), now() + interval '1 hour');
    raise exception 'FAIL: a Teacher attached a room';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- B-156: where Supabase Realtime exists, the live tables are published.
do $$
begin
  if exists (select 1 from pg_catalog.pg_publication where pubname = 'supabase_realtime') then
    assert (select count(*) from pg_catalog.pg_publication_tables
            where pubname = 'supabase_realtime' and schemaname = 'public'
              and tablename in ('class_sessions', 'requests', 'notifications')) = 3,
      'class_sessions, requests and notifications are in supabase_realtime';
  end if;
end $$;

select 'CLASS FLOW CHECK PASSED';
rollback;
