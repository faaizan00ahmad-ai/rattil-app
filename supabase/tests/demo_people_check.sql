-- Checks supabase/demo_people.sql: the people, their passwords and what each
-- one can see. Runs in a transaction and rolls back.
begin;
do $$ begin
  assert (select count(*) from auth.users where id::text like 'd0000000-%') = 15, '15 demo logins';
  assert (select count(*) from auth.identities where user_id::text like 'd0000000-%') = 15, 'each has an email identity';
  assert (select encrypted_password = extensions.crypt('Rattil@123', encrypted_password) from auth.users where email = 'sana@rattil.demo'),
    'staff password works';
  assert (select encrypted_password = extensions.crypt('123456', encrypted_password) from auth.users where email = 'yusuf@learners.rattil.app'),
    'learner PIN works';
  assert (select encrypted_password <> extensions.crypt('wrong', encrypted_password) from auth.users where email = 'sana@rattil.demo'),
    'a wrong password does not';
  assert (select role from public.profiles where full_name = 'Nadia') = 'coordinator', 'Nadia coordinates';
  assert (select role from public.profiles where id = 'd0000000-0000-4000-8000-0000000000d1') = 'scholar', 'Shaykh Hamza is a scholar';
  assert (select encrypted_password = extensions.crypt('Rattil@123', encrypted_password) from auth.users where email = 'scholar@rattil.demo'),
    'scholar password works';
  assert (select count(*) from public.scholar_qa_library) = 2, 'two answers in the Q&A library';
  assert (select count(*) from public.enrollments where status = 'active') = 4, 'four learners allotted';
  assert (select e.status from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Zaid') = 'awaiting_team',
    'Zaid waits for a team';
  assert (select count(*) from public.class_sessions) > 0, 'classes were created';
  assert (select count(*) from public.class_sessions where is_assessment) = 4, 'each first class is the assessment';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima Rahman
do $$ begin
  assert (select count(*) from public.students) = 2, 'Fatima sees Ibrahim and Zaid only';
  assert (select count(*) from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
          join public.students s on s.id = e.student_id where s.full_name <> 'Ibrahim') = 0, 'only Ibrahim has classes';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a2', true); -- Yusuf
do $$ begin
  assert (select count(*) from public.students) = 1, 'Yusuf sees himself only';
  assert (select count(distinct enrollment_id) from public.class_sessions) = 1, 'Yusuf sees only his classes';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000022', true); -- Usman
do $$ begin
  assert (select count(*) from public.students) = 1, 'Usman sees Team Bilal''s learner only';
  assert (select full_name from public.students) = 'Ibrahim', 'that is Ibrahim';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana
do $$ begin
  assert (select count(*) from public.students) = 3, 'Sana sees the three Khan children';
end $$;
rollback;

-- The removal steps at the end of demo_people.sql work.
begin;
delete from public.scholar_qa_library where question_id::text like 'd0000000-0000-4000-8000-%';
delete from public.families where id::text like 'd0000000-0000-4000-8000-%';
delete from public.teams where id::text like 'd0000000-0000-4000-8000-%';
delete from auth.users where id::text like 'd0000000-0000-4000-8000-%';
do $$ begin
  assert (select count(*) from public.profiles where id::text like 'd0000000-%') = 0, 'demo people removed';
  assert (select count(*) from public.scholar_qa_library) = 0, 'demo Q&A removed';
end $$;
rollback;
select 'DEMO PEOPLE CHECKS PASSED';
