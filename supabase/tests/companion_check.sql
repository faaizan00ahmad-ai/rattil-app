-- B-078: the public Islamic companion. Runs on top of supabase/demo_people.sql
-- inside a transaction, and rolls back.
--   Hamza  d...e1  the demo reading account
--   Admin  d...ad
begin;

do $$ begin
  assert (select value from public.app_settings where key = 'companion_guest_enabled') = 'true', 'guests may explore by default';
  assert (select value from public.app_settings where key = 'companion_prayer_enabled') = 'true', 'prayer times on by default';
  assert (select value from public.app_settings where key = 'companion_zakat_enabled') = 'false', 'Zakat off until prices are set';
  assert (select value from public.app_settings where key = 'hijri_adjust_days') = '0', 'no Hijri correction by default';
  assert has_function_privilege('anon', 'public.companion_settings()', 'execute'), 'guests can read the companion switches';
  assert has_function_privilege('authenticated', 'public.companion_settings()', 'execute'), 'signed-in people can too';
  assert not has_table_privilege('anon', 'public.companion_notes', 'select'), 'anon cannot read notes';
  assert not has_table_privilege('anon', 'public.companion_notes', 'insert'), 'anon cannot write notes';
  assert (select relrowsecurity from pg_class where oid = 'public.companion_notes'::regclass), 'notes have RLS';
end $$;

-- ---------------------------------------------------------------- guest
set local role anon;
do $$
declare s jsonb := public.companion_settings();
begin
  assert s ? 'companion_prayer_enabled' and s ? 'hijri_adjust_days' and s ? 'read_quran_enabled', 'the guest gets the switches';
  assert (select count(*) from jsonb_object_keys(s)) <= 21, 'only the listed keys';
  assert not exists (select 1 from jsonb_object_keys(s) k where k not like 'companion\_%' and k not in (
    'hijri_adjust_days', 'zakat_metal_prices', 'donations_enabled', 'read_quran_enabled', 'read_adhkar_enabled',
    'quran_audio_enabled', 'tasbeeh_enabled', 'content_reviewed_by', 'content_reviewed_at', 'quran_audio_sources', 'quran_mushaf_base_url', 'quran_audio_host_permission',
    'hadith_licence_on_file', 'hadith_base_url')),
    'nothing outside the list';
  assert (select count(*) from public.app_settings) = 0, 'a guest reads no settings rows directly';
  begin
    perform count(*) from public.companion_notes;
    raise exception 'FAIL: a guest read notes';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- ---------------------------------------------------------------- Admin settings
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  update public.app_settings set value = '1' where key = 'hijri_adjust_days';
  assert (public.companion_settings() ->> 'hijri_adjust_days') = '1', 'the Admin sets the Hijri correction';
  begin
    update public.app_settings set value = '3' where key = 'hijri_adjust_days';
    raise exception 'FAIL: a correction of 3 days was accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    update public.app_settings set value = '1.5' where key = 'hijri_adjust_days';
    raise exception 'FAIL: half a day was accepted';
  exception when invalid_parameter_value then null;
  end;
  update public.app_settings set value = '{"GBP": {"gold_per_gram": 85.2, "silver_per_gram": 0.95}}' where key = 'zakat_metal_prices';
  begin
    update public.app_settings set value = '{"GBP": {"gold_per_gram": -1, "silver_per_gram": 0.95}}' where key = 'zakat_metal_prices';
    raise exception 'FAIL: a negative price was accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    update public.app_settings set value = '{"pounds": {"gold_per_gram": 1, "silver_per_gram": 1}}' where key = 'zakat_metal_prices';
    raise exception 'FAIL: a bad currency code was accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    update public.app_settings set value = '"yes"' where key = 'companion_zakat_enabled';
    raise exception 'FAIL: a switch took a string';
  exception when invalid_parameter_value then null;
  end;
  update public.app_settings set value = 'true' where key = 'companion_zakat_enabled';
  -- Turn the Quran on (reviewed) so notes can be saved.
  perform public.set_content_review('Ustadha Amina');
  update public.app_settings set value = 'true' where key = 'read_quran_enabled';
end $$;

-- ---------------------------------------------------------------- a reader's notes
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  begin
    update public.app_settings set value = '2' where key = 'hijri_adjust_days';
    if found then raise exception 'FAIL: a reader changed the Hijri correction'; end if;
  end;
  insert into public.companion_notes (surah, ayah, note) values (2, 255, 'Learn this one by heart');
  update public.companion_notes set note = 'Learnt' where surah = 2 and ayah = 255;
  assert (select note from public.companion_notes where surah = 2 and ayah = 255) = 'Learnt', 'a reader keeps notes';
  begin
    insert into public.companion_notes (surah, ayah, note) values (1, 8, 'no such ayah');
    raise exception 'FAIL: a note on ayah 1:8';
  exception when check_violation then null;
  end;
  begin
    insert into public.companion_notes (surah, ayah, note) values (1, 1, '   ');
    raise exception 'FAIL: an empty note';
  exception when check_violation then null;
  end;
  begin
    insert into public.companion_notes (user_id, surah, ayah, note)
      values ('d0000000-0000-4000-8000-0000000000e2', 1, 1, 'for someone else');
    raise exception 'FAIL: a note for someone else';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert (select count(*) from public.companion_notes) = 0, 'even the Admin sees no one else''s notes';
  update public.app_settings set value = 'false' where key = 'read_quran_enabled';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  begin
    insert into public.companion_notes (surah, ayah, note) values (1, 1, 'while off');
    raise exception 'FAIL: a note while the Quran is off';
  exception when insufficient_privilege then null;
  end;
  delete from public.companion_notes where surah = 2 and ayah = 255;
  assert (select count(*) from public.companion_notes) = 0, 'a reader can still remove notes';
end $$;
rollback;
select 'COMPANION CHECKS PASSED';
