-- UX backlog batch 1 (accounts, scholars, donations). Runs on top of
-- supabase/demo_people.sql inside a transaction, and rolls back.
--   Layla  d...f1  a reader who enrols (B-118)
--   Omar   d...f2  a reader who stops, then has the module off
begin;

insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-4000-8000-0000000000f1', 'layla@test', '{"full_name":"Layla","account_type":"reader"}'),
  ('d0000000-0000-4000-8000-0000000000f2', 'omar@test', '{"full_name":"Omar","account_type":"reader"}');

do $$ begin
  assert not has_function_privilege('anon', 'public.submit_onboarding(text, text, text, jsonb, jsonb, text)', 'execute'),
    'anon cannot call submit_onboarding';
  assert not has_function_privilege('anon', 'private.enrol_reader_as_parent()', 'execute'), 'anon cannot enrol';
  assert has_function_privilege('authenticated', 'public.submit_onboarding(text, text, text, jsonb, jsonb, text)', 'execute'),
    'signed-in people can send the onboarding';
end $$;

-- ================================================================ B-118 enrol keeps the reader
set local role authenticated;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000f1', true); -- Layla
do $$
declare v_learner jsonb := jsonb_build_array(jsonb_build_object(
  'full_name', 'Sara', 'category', 'child', 'age', 9, 'gender', 'female', 'course', 'noorani_qaida',
  'level', 'Complete beginner', 'class_minutes', 30, 'teacher_gender', 'female', 'qc_gender', 'female'));
begin
  -- Opening the onboarding changes nothing on the server.
  assert (select role from public.profiles where id = auth.uid()) = 'reader', 'before submit the profile role is still reader';
  -- A refused onboarding (no consent) leaves her a reader.
  begin
    perform public.submit_onboarding('GB', 'Europe/London', '', v_learner, '[]');
    raise exception 'FAIL: onboarding without consent';
  exception when invalid_parameter_value then null;
  end;
  assert (select role from public.profiles where id = auth.uid()) = 'reader', 'still a reader after a refused onboarding';
  assert not exists (select 1 from public.families where parent_id = auth.uid()), 'no family yet';

  perform public.submit_onboarding('GB', 'Europe/London', '', v_learner, '["data_processing"]');
  assert (select role from public.profiles where id = auth.uid()) = 'parent', 'sending the onboarding makes her a parent';
  assert exists (select 1 from public.families where parent_id = auth.uid()), 'with a family';
  assert (select count(*) from public.enrollments where status = 'awaiting_team') = 1, 'Sara waits for a team';
end $$;

-- The reader_enroll module off for Omar: sending is refused and he stays a reader.
reset role;
insert into public.module_settings (module_key, scope, person_id, enabled)
values ('reader_enroll', 'person', 'd0000000-0000-4000-8000-0000000000f2', false);
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000f2', true); -- Omar
do $$ begin
  begin
    perform public.submit_onboarding('GB', 'Europe/London', '', jsonb_build_array(jsonb_build_object(
      'full_name', 'Omar', 'category', 'adult', 'age', 30, 'gender', 'male', 'course', 'nazra',
      'level', 'Reads slowly', 'class_minutes', 30, 'teacher_gender', 'male', 'qc_gender', 'male')), '["data_processing"]');
    raise exception 'FAIL: enrolled with Learn with a teacher off';
  exception when insufficient_privilege then null;
  end;
  assert (select role from public.profiles where id = auth.uid()) = 'reader', 'Omar is still a reader';
end $$;

reset role;
rollback;
select 'UX BATCH 1 CHECKS PASSED';
