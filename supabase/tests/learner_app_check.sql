-- Checks the learner app's homework sync, on top of supabase/demo_people.sql.
-- Runs in a transaction and rolls back.
begin;
-- Ustadha Amina gave Yusuf and Aisha homework in their first classes.
insert into public.lesson_logs (session_id, course, lesson, homework)
select distinct on (s.full_name) cs.id, s.course, 'Lesson 1', 'Read page 3 twice'
from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id join public.students s on s.id = e.student_id
where s.full_name in ('Yusuf', 'Aisha') order by s.full_name, cs.starts_at;

create temp table ids as
select (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
          join public.students s on s.id = e.student_id join public.lesson_logs l on l.session_id = cs.id
         where s.full_name = 'Yusuf') as yusuf_hw,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
          join public.students s on s.id = e.student_id join public.lesson_logs l on l.session_id = cs.id
         where s.full_name = 'Aisha') as aisha_hw,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
          join public.students s on s.id = e.student_id
         where s.full_name = 'Yusuf' and not exists (select 1 from public.lesson_logs l where l.session_id = cs.id)
         order by cs.starts_at limit 1) as yusuf_none;
grant select on ids to authenticated;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a2', true); -- Yusuf
do $$ begin
  assert public.set_homework_done((select yusuf_hw from ids), true, 'Read it to my mum') is not null, 'Yusuf marks his homework done';
  assert (select count(*) from public.homework_checks) = 1, 'Yusuf sees his check';
  begin
    perform public.set_homework_done((select aisha_hw from ids), true);
    raise exception 'FAIL: Yusuf marked his sister''s homework';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.set_homework_done((select yusuf_none from ids), true);
    raise exception 'FAIL: marked a class with no homework';
  exception when invalid_parameter_value then null;
  end;
  begin
    insert into public.homework_checks (session_id) values ((select aisha_hw from ids));
    raise exception 'FAIL: wrote a homework check directly';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC)
do $$ begin
  assert (select count(*) from public.homework_checks) = 1, 'the QC sees it';
  assert (select count(*) from public.notifications where kind = 'homework') = 1, 'the QC is told';
  begin
    perform public.set_homework_done((select aisha_hw from ids), true);
    raise exception 'FAIL: the QC marked homework';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$ begin
  assert (select count(*) from public.notifications where kind = 'homework') = 1, 'the Teacher is told';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed Khan
do $$ begin
  assert (select count(*) from public.notifications where kind = 'homework') = 1, 'the parent is told';
  assert (select count(*) from public.homework_checks) = 1, 'the parent sees it';
  -- The parent can mark Aisha's too (and is not told about their own tap).
  perform public.set_homework_done((select aisha_hw from ids), true);
  assert (select count(*) from public.homework_checks) = 2, 'parent marked Aisha''s';
  assert (select count(*) from public.notifications where kind = 'homework') = 1, 'no notice to the parent for their own tap';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima Rahman
do $$ begin
  assert (select count(*) from public.homework_checks) = 0, 'another family sees nothing';
  begin
    perform public.set_homework_done((select yusuf_hw from ids), false);
    raise exception 'FAIL: another parent undid Yusuf''s homework';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000022', true); -- Usman
do $$ begin
  assert (select count(*) from public.homework_checks) = 0, 'another team sees nothing';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a2', true); -- Yusuf undoes it
do $$ begin
  assert public.set_homework_done((select yusuf_hw from ids), false) is null, 'undo returns null';
  assert (select count(*) from public.homework_checks) = 0, 'undone';
end $$;
rollback;
select 'LEARNER APP CHECKS PASSED';
