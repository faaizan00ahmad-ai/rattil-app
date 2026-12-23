-- Hadith books address (20261267000100). Runs on top of
-- supabase/demo_people.sql inside a transaction, and rolls back.
--   Hamza  d...e1  the demo reading account
--   Admin  d...ad
begin;

do $$ begin
  assert (select value #>> '{}' from public.app_settings where key = 'hadith_base_url')
    = 'https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@df57907be35291c91ad6a6691180e22ca9920784',
    'the default address is the dataset''s CDN at the pinned commit';
  assert (select value from public.app_settings where key = 'hadith_licence_on_file') = 'false', 'no licence on file by default';
  assert not has_function_privilege('anon', 'private.guard_hadith_settings()', 'execute'), 'anon cannot run the guard';
end $$;

-- A guest reads no settings rows (the app uses its built-in default).
set local role anon;
do $$ begin
  assert (select count(*) from public.app_settings where key = 'hadith_base_url') = 0, 'a guest reads no settings rows';
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
do $$ begin
  assert (select count(*) from public.app_settings where key = 'hadith_base_url') = 1, 'a signed-in reader reads the address';
  update public.app_settings set value = '"https://evil.example"' where key = 'hadith_base_url';
  update public.app_settings set value = 'true' where key = 'hadith_licence_on_file';
  assert (select value from public.app_settings where key = 'hadith_licence_on_file') = 'false', 'a reader cannot tick the licence';
  assert (select value #>> '{}' from public.app_settings where key = 'hadith_base_url') like 'https://cdn.jsdelivr.net/%',
    'a reader cannot change the address';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  update public.app_settings set value = '"https://academy.example/storage/v1/object/public/hadith"' where key = 'hadith_base_url';
  assert (select value #>> '{}' from public.app_settings where key = 'hadith_base_url') = 'https://academy.example/storage/v1/object/public/hadith',
    'the Admin sets the address';
  begin
    update public.app_settings set value = '"http://plain.example"' where key = 'hadith_base_url';
    raise exception 'FAIL: an http address was accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    update public.app_settings set value = '"https://has space.example"' where key = 'hadith_base_url';
    raise exception 'FAIL: an address with a space was accepted';
  exception when invalid_parameter_value then null;
  end;
  update public.app_settings set value = 'true' where key = 'hadith_licence_on_file';
  begin
    update public.app_settings set value = '"yes"' where key = 'hadith_licence_on_file';
    raise exception 'FAIL: the licence flag took a string';
  exception when invalid_parameter_value then null;
  end;
  begin
    update public.app_settings set value = '42' where key = 'hadith_base_url';
    raise exception 'FAIL: a number was accepted';
  exception when invalid_parameter_value then null;
  end;
end $$;
rollback;
select 'HADITH CHECKS PASSED';
