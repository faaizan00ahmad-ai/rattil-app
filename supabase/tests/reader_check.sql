-- B-069: the free Read side. Runs on top of supabase/demo_people.sql (so there
-- are families, classes and staff to hide) inside a transaction, and rolls back.
--   Hamza   d...e1  the demo reading account (reader@rattil.demo)
--   Layla   d...e2  a second reader, signed up here
begin;

-- ---------------------------------------------------------------- sign-up (as owner)
insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-4000-8000-0000000000e2', 'layla@test', '{"full_name":"Layla","account_type":"reader"}'),
  ('d0000000-0000-4000-8000-0000000000e3', 'omar@test', '{"full_name":"Omar"}'),
  ('d0000000-0000-4000-8000-0000000000e4', 'sneaky@test', '{"full_name":"Sneaky","account_type":"admin"}');

do $$ begin
  assert (select role from public.profiles where full_name = 'Hamza') = 'reader', 'the demo reader is a reader';
  assert (select role from public.profiles where full_name = 'Layla') = 'reader', 'a reading sign-up becomes a reader';
  assert (select role from public.profiles where full_name = 'Omar') = 'parent', 'any other sign-up is still a parent';
  assert (select role from public.profiles where full_name = 'Sneaky') = 'parent', 'sign-up data cannot ask for a staff role';
  assert (select value from public.app_settings where key = 'read_quran_enabled') = 'false', 'Quran is off until reviewed';
  assert (select value from public.app_settings where key = 'read_adhkar_enabled') = 'false', 'Adhkar is off until reviewed';
  assert not has_function_privilege('anon', 'public.become_parent()', 'execute'), 'anon cannot call become_parent';
  assert not has_function_privilege('anon', 'public.set_content_review(text)', 'execute'), 'anon cannot call set_content_review';
  assert has_function_privilege('authenticated', 'public.become_parent()', 'execute'), 'signed-in people can';
  assert not has_table_privilege('anon', 'public.reader_bookmarks', 'select'), 'anon cannot read bookmarks';
end $$;

set local role authenticated;

-- ---------------------------------------------------------------- off until reviewed
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  begin
    insert into public.reader_bookmarks (surah, ayah) values (1, 1);
    raise exception 'FAIL: bookmarked while the Read side is off';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.app_settings set value = 'true' where key = 'read_quran_enabled';
    if found then raise exception 'FAIL: a reader changed a setting'; end if;
  end;
  begin
    perform public.set_content_review('Hamza');
    raise exception 'FAIL: a reader recorded the content review';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  begin
    update public.app_settings set value = 'true' where key = 'read_quran_enabled';
    raise exception 'FAIL: turned the Quran on before review';
  exception when raise_exception then null;
  end;
  begin
    update public.app_settings set value = 'true' where key = 'quran_audio_enabled';
    raise exception 'FAIL: turned recitations on before review';
  exception when raise_exception then null;
  end;
  update public.app_settings set value = 'true' where key = 'tasbeeh_enabled';
  assert (select value from public.app_settings where key = 'tasbeeh_enabled') = 'true', 'the tasbeeh counter needs no review';
  assert (select jsonb_array_length(value) from public.app_settings where key = 'quran_audio_sources') = 3, 'three reciters seeded';
  begin
    update public.app_settings set value = '[{"id":"x","name":"X","url_pattern":"http://insecure/{sss}{aaa}.mp3"}]'
     where key = 'quran_audio_sources';
    raise exception 'FAIL: saved a reciter without https';
  exception when invalid_parameter_value then null;
  end;
  perform public.set_content_review('  Ustadha Amina ');
  assert (select value #>> '{}' from public.app_settings where key = 'content_reviewed_by') = 'Ustadha Amina', 'reviewer recorded';
  assert (select value #>> '{}' from public.app_settings where key = 'content_reviewed_at') <> '', 'review date recorded';
  update public.app_settings set value = 'true' where key in ('read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled');
  assert (select count(*) from public.app_settings
          where key in ('read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled', 'tasbeeh_enabled') and value = 'true') = 4,
         'all on after review';
end $$;

-- ---------------------------------------------------------------- own bookmarks and place
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  insert into public.reader_bookmarks (surah, ayah) values (1, 1), (2, 255);
  insert into public.reader_progress (surah, ayah) values (1, 7)
    on conflict (user_id) do update set surah = excluded.surah, ayah = excluded.ayah, updated_at = now();
  insert into public.reader_progress (surah, ayah) values (112, 4)
    on conflict (user_id) do update set surah = excluded.surah, ayah = excluded.ayah, updated_at = now();
  assert (select count(*) from public.reader_bookmarks) = 2, 'Hamza sees his two bookmarks';
  assert (select (surah, ayah) = (112, 4) from public.reader_progress), 'place moved to 112:4';
  begin
    insert into public.reader_bookmarks (surah, ayah) values (1, 8);
    raise exception 'FAIL: bookmarked an ayah that does not exist';
  exception when check_violation then null;
  end;
  begin
    insert into public.reader_bookmarks (surah, ayah) values (115, 1);
    raise exception 'FAIL: bookmarked surah 115';
  exception when check_violation then null;
  end;
  begin
    insert into public.reader_bookmarks (user_id, surah, ayah) values ('d0000000-0000-4000-8000-0000000000e2', 1, 2);
    raise exception 'FAIL: bookmarked for someone else';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e2', true); -- Layla
do $$ begin
  assert (select count(*) from public.reader_bookmarks) = 0, 'Layla sees none of Hamza''s bookmarks';
  assert (select count(*) from public.reader_progress) = 0, 'or his place';
  update public.reader_progress set ayah = 1;
  delete from public.reader_bookmarks;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed Khan (parent)
do $$ begin
  assert (select count(*) from public.reader_bookmarks) = 0, 'a parent does not see a reader''s bookmarks';
  insert into public.reader_bookmarks (surah, ayah) values (18, 10);
  assert (select count(*) from public.reader_bookmarks) = 1, 'a parent keeps their own bookmarks too';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert (select count(*) from public.reader_bookmarks) = 0, 'even the Admin sees no one else''s bookmarks';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  assert (select count(*) from public.reader_bookmarks) = 2, 'Layla could not delete Hamza''s bookmarks';
  assert (select ayah from public.reader_progress) = 4, 'or move his place';
end $$;

-- ---------------------------------------------------------------- a reader sees nothing else
-- Every table and view in public: a reader sees only reference data (plans,
-- shifts, slots, holidays, settings), their own profile and their own reading.
create function pg_temp.reader_sees(p_name text) returns bigint language plpgsql as $$
declare n bigint;
begin
  execute format('select count(*) from public.%I', p_name) into n;
  return n;
exception when insufficient_privilege then return 0;
end $$;

do $$
declare r record; n bigint;
begin
  for r in select c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace
           where s.nspname = 'public' and c.relkind in ('r', 'v', 'm') order by 1 loop
    n := pg_temp.reader_sees(r.relname);
    -- modules and the global/role module settings are reference data (B-068).
    if r.relname in ('plans', 'shifts', 'slots', 'slot_options', 'academy_holidays', 'app_settings', 'modules', 'module_settings') then
      continue;
    elsif r.relname = 'profiles' then
      assert n = 1, 'a reader sees only their own profile';
    elsif r.relname = 'reader_bookmarks' then
      assert n = 2, 'own bookmarks';
    elsif r.relname = 'reader_progress' then
      assert n = 1, 'own place';
    elsif n <> 0 then
      raise exception 'FAIL: a reader sees % row(s) of %', n, r.relname;
    end if;
  end loop;
  assert (select id from public.profiles) = 'd0000000-0000-4000-8000-0000000000e1', 'that profile is Hamza''s';
end $$;

-- Functions that show classes, people or money give a reader nothing.
do $$
declare v jsonb;
begin
  assert (select count(*) from public.upcoming_class_links(30)) = 0, 'no class links';
  assert (select count(*) from public.chat_participants((select gen_random_uuid()))) = 0, 'no chat people';
  begin
    assert (select count(*) from public.class_monitor(now() - interval '30 days', now() + interval '30 days')) = 0, 'no classes';
  exception when insufficient_privilege then null;
  end;
  begin
    assert (select count(*) from public.qc_scorecard(current_date - 30, current_date)) = 0, 'no scorecards';
  exception when insufficient_privilege then null;
  end;
  begin
    v := public.admin_dashboard();
    raise exception 'FAIL: a reader opened the admin dashboard';
  exception when insufficient_privilege then null;
  end;
  v := public.export_my_data();
  assert coalesce(v -> 'family', 'null'::jsonb) = 'null'::jsonb, 'no family in the reader''s own data';
  -- B-118: a reader may send the onboarding (it makes them a parent), but
  -- a refused one changes nothing: still a reader.
  begin
    perform public.submit_onboarding('GB', 'Europe/London', '', '[{"full_name":"X","category":"child","class_minutes":30}]');
    raise exception 'FAIL: a reader ran an incomplete onboarding';
  exception when invalid_parameter_value then null;
  end;
  assert (select role from public.profiles where id = auth.uid()) = 'reader', 'a refused onboarding leaves a reader';
end $$;

-- ---------------------------------------------------------------- Learn with a teacher
do $$ begin
  perform public.become_parent();
  assert (select role from public.profiles where id = auth.uid()) = 'parent', 'Hamza is a parent now';
  begin
    perform public.become_parent();
    raise exception 'FAIL: become_parent worked twice';
  exception when insufficient_privilege then null;
  end;
  assert (select count(*) from public.reader_bookmarks) = 2, 'his bookmarks are kept';
  assert (select (surah, ayah) = (112, 4) from public.reader_progress), 'and his place';
  -- The normal onboarding now works: Hamza enrols himself as an adult learner.
  perform public.submit_onboarding('GB', 'Europe/London', '', jsonb_build_array(jsonb_build_object(
    'full_name', 'Hamza', 'category', 'adult', 'age', 30, 'gender', 'male', 'course', 'nazra',
    'level', 'Reads slowly', 'class_minutes', 30, 'teacher_gender', 'male', 'qc_gender', 'male')), '["data_processing"]');
  assert (select count(*) from public.students) = 1, 'Hamza sees his own learner record';
  assert (select count(*) from public.enrollments where status = 'awaiting_team') = 1, 'waiting for a team';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed Khan
do $$ begin
  begin
    perform public.become_parent();
    raise exception 'FAIL: a parent called become_parent';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------- review cleared
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.set_content_review('');
  assert (select count(*) from public.app_settings
           where key in ('read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled') and value = 'true') = 0,
    'clearing the review turns reading and listening off';
  assert (select value from public.app_settings where key = 'tasbeeh_enabled') = 'true', 'the tasbeeh counter stays as it was';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e2', true); -- Layla
do $$ begin
  begin
    insert into public.reader_bookmarks (surah, ayah) values (36, 1);
    raise exception 'FAIL: bookmarked after the Read side was turned off';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;
select 'READER CHECKS PASSED';
