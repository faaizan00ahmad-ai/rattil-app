-- The printed mushaf files: a public-read bucket only the service role
-- writes, and the Admin's download address. Runs on top of
-- supabase/demo_people.sql inside a transaction, and rolls back.
--   Hamza  d...e1  the demo reading account
--   Admin  d...ad
begin;

do $$ begin
  assert (select public from storage.buckets where id = 'quran-mushaf'), 'the bucket exists and is public-read';
  assert (select value from public.app_settings where key = 'quran_mushaf_base_url') = '""', 'empty address: this project''s bucket';
  assert not exists (select 1 from pg_policies where schemaname = 'storage' and (qual like '%quran-mushaf%' or with_check like '%quran-mushaf%')),
    'no policy opens the bucket to writes';
  assert not has_function_privilege('anon', 'private.guard_quran_mushaf_url()', 'execute'), 'the guard is not callable by anon';
end $$;

-- ---------------------------------------------------------------- guests and readers cannot upload
set local role anon;
do $$ begin
  assert (public.companion_settings() ->> 'quran_mushaf_base_url') = '', 'guests get the address';
  begin
    insert into storage.objects (bucket_id, name) values ('quran-mushaf', 'v2/fonts/QCF2001.ttf');
    raise exception 'FAIL: a guest uploaded a page';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  begin
    insert into storage.objects (bucket_id, name) values ('quran-mushaf', 'v2/pages/page-001.json');
    raise exception 'FAIL: a reader uploaded a page';
  exception when insufficient_privilege then null;
  end;
  update public.app_settings set value = '"https://example.org/x"' where key = 'quran_mushaf_base_url';
  assert (select value from public.app_settings where key = 'quran_mushaf_base_url') = '""', 'a reader cannot change the address';
  update public.app_settings set value = 'true' where key = 'quran_audio_host_permission';
  assert (select value from public.app_settings where key = 'quran_audio_host_permission') = 'false'::jsonb, 'a reader cannot tick the permission';
end $$;
reset role;

-- ---------------------------------------------------------------- the Admin sets the address
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  update public.app_settings set value = '"https://cdn.example.org/quran-mushaf"' where key = 'quran_mushaf_base_url';
  assert (public.companion_settings() ->> 'quran_mushaf_base_url') = 'https://cdn.example.org/quran-mushaf', 'the Admin sets it';
  begin
    update public.app_settings set value = '"http://cdn.example.org"' where key = 'quran_mushaf_base_url';
    raise exception 'FAIL: a plain http address was accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    update public.app_settings set value = '"https://a b"' where key = 'quran_mushaf_base_url';
    raise exception 'FAIL: an address with a space was accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    update public.app_settings set value = '42' where key = 'quran_mushaf_base_url';
    raise exception 'FAIL: a number was accepted';
  exception when invalid_parameter_value then null;
  end;
  update public.app_settings set value = '""' where key = 'quran_mushaf_base_url';
  assert (public.companion_settings() ->> 'quran_mushaf_base_url') = '', 'empty again: the default';
  -- B-249: listening needs the recitation host's permission ticked.
  assert (public.companion_settings() -> 'quran_audio_host_permission') = 'false'::jsonb, 'off until ticked';
  update public.app_settings set value = 'true' where key = 'quran_audio_host_permission';
  assert (public.companion_settings() -> 'quran_audio_host_permission') = 'true'::jsonb, 'the Admin ticks it';
  begin
    update public.app_settings set value = '"yes"' where key = 'quran_audio_host_permission';
    raise exception 'FAIL: the permission took text';
  exception when invalid_parameter_value then null;
  end;
end $$;
reset role;

-- The service role uploads (the script).
set local role service_role;
insert into storage.objects (bucket_id, name) values ('quran-mushaf', 'v2/fonts/QCF2001.ttf');
reset role;

select 'QURAN MUSHAF CHECKS PASSED' as result;
rollback;
