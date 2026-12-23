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


-- ================================================================ B-233 / B-236 scholar answers
reset role;
do $$ begin
  assert not has_function_privilege('anon', 'public.answer_scholar_question(uuid, text, text)', 'execute'), 'anon cannot answer';
  assert not has_function_privilege('anon', 'public.queue_scholar_missing_link_notices()', 'execute'), 'anon cannot run the job';
end $$;
set local role authenticated;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima Rahman
do $$
declare v uuid;
begin
  v := public.ask_scholar('salah', 'Can I combine prayers when travelling?', false, true, false, false);
  perform set_config('test.q_female', v::text, true);
  v := public.ask_scholar('fasting', 'Can a nursing mother fast?', false, false, false, false);
  perform set_config('test.q_plain', v::text, true);
end $$;

reset role;
do $$ begin
  -- Only Shaykh Hamza (male) is a scholar: the Admin is told about the female-only question, once.
  assert (select count(*) from public.notifications
          where user_id = 'd0000000-0000-4000-8000-0000000000ad' and title = 'No female scholar for a question') = 1,
    'B-236: the Admin is told no female scholar is active';
end $$;
set local role authenticated;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true); -- Shaykh Hamza
do $$ begin
  begin
    perform public.claim_scholar_question(current_setting('test.q_female')::uuid);
    raise exception 'FAIL: a male scholar took a female-only question';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  begin
    perform public.answer_scholar_question(current_setting('test.q_plain')::uuid, 'Yes.', repeat('x', 1001));
    raise exception 'FAIL: references over 1000 characters';
  exception when invalid_parameter_value then null;
  end;
  perform public.answer_scholar_question(current_setting('test.q_plain')::uuid,
    'Yes, if it does not harm her or the baby. If it does, she makes up the days later.', 'Quran 2:184; Sunan Abi Dawud 2408');
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima Rahman
do $$ begin
  assert (select answer_references from public.scholar_questions_list() where id = current_setting('test.q_plain')::uuid)
         = 'Quran 2:184; Sunan Abi Dawud 2408', 'B-233: the asker sees the references';
end $$;

-- ================================================================ B-235 no Meet link yet
reset role;
select set_config('request.jwt.claim.sub', '', true); -- the cron job: nobody signed in
insert into public.scholar_bookings (id, scholar_id, booker_id, starts_at, ends_at, video_provider)
values ('d0000000-0000-4000-8000-00000000ca11', 'd0000000-0000-4000-8000-0000000000d1', 'd0000000-0000-4000-8000-0000000000b0',
        date_trunc('minute', now()) + interval '5 hours', date_trunc('minute', now()) + interval '5 hours 30 minutes', 'google_meet');
do $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = 'd0000000-0000-4000-8000-00000000ca11';
  assert private.call_provider(b) = 'google_meet', 'the call runs on Google Meet';
  assert public.queue_scholar_missing_link_notices() = 1, '24 hours before: the scholar is told';
  assert public.queue_scholar_missing_link_notices() = 0, 'only once';
  assert (select count(*) from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000d1'
          and title = 'No Meet link yet') = 1, 'one notice for Shaykh Hamza';
  -- Moved to 40 minutes away: the 1-hour notice goes.
  update public.scholar_bookings set starts_at = now() + interval '40 minutes', ends_at = now() + interval '70 minutes'
   where id = b.id;
  assert public.queue_scholar_missing_link_notices() = 1, '1 hour before: told again';
  assert public.queue_scholar_missing_link_notices() = 0, 'and then not again';
  assert (select no_link_1h_sent_at is not null and no_link_24h_sent_at is not null from public.scholar_bookings where id = b.id),
    'both notices marked sent';
  -- With a link, nothing is sent.
  update public.scholar_bookings set starts_at = now() + interval '20 hours', ends_at = now() + interval '20 hours 30 minutes',
         meet_url = 'https://meet.google.com/abc-defg-hij' where id = b.id;
  assert public.queue_scholar_missing_link_notices() = 0, 'a call with a link is not flagged';
end $$;

-- ================================================================ B-086 stop a monthly gift
-- The donor stops it through the stop-monthly-gift function (service role);
-- nobody signed in changes a gift or marks the series ended directly.
do $$ begin
  assert not has_table_privilege('authenticated', 'public.donations', 'update'), 'B-086: no direct updates to gifts';
  assert not has_function_privilege('authenticated', 'public.stripe_donation_subscription_ended(text)', 'execute'),
    'B-086: only the server ends a monthly gift';
  assert has_function_privilege('service_role', 'public.stripe_donation_subscription_ended(text)', 'execute'),
    'B-086: the function may end it';
end $$;

reset role;
rollback;
select 'UX BATCH 1 CHECKS PASSED';
