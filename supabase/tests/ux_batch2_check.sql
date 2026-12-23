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

select 'UX BATCH 2 CHECKS PASSED' as result;
rollback;
