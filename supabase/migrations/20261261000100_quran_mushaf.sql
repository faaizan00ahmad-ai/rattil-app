-- The printed mushaf (Page view) and the translations: files the app
-- downloads once and keeps on the phone (app/assets/quran/MUSHAF_SOURCE.md).
--
-- 1. A storage bucket, quran-mushaf, that anyone may read (the app and
--    signed-out guests download from it). No policy lets anon or
--    authenticated write to it: only the service role, used once by
--    scripts/upload_quran_mushaf.sh, uploads the files.
-- 2. app_settings.quran_mushaf_base_url: where the app downloads from. Empty
--    means this project's own bucket; the Admin can point it elsewhere
--    without a new release. It must be empty or an https:// address.
-- 3. app_settings.quran_audio_host_permission (B-249, Q-03): the Admin
--    ticks it once the recitation site has allowed streaming in the app.
--    Listening stays off until then. A plain true/false.
-- 4. companion_settings() also returns both keys, so guests use them too
--    (and the Hadith keys hadith_licence_on_file and hadith_base_url).

-- ---------------------------------------------------------------- bucket
insert into storage.buckets (id, name, public)
values ('quran-mushaf', 'quran-mushaf', true)
on conflict (id) do update set public = true;

-- ---------------------------------------------------------------- setting
insert into public.app_settings (key, value) values
  ('quran_mushaf_base_url', '""'),
  ('quran_audio_host_permission', 'false')
on conflict (key) do nothing;

create or replace function private.guard_quran_mushaf_url()
returns trigger language plpgsql set search_path = '' as $$
declare v text;
begin
  if new.key = 'quran_mushaf_base_url' then
    if jsonb_typeof(new.value) <> 'string' then
      raise exception 'The pages address must be text.' using errcode = '22023';
    end if;
    v := new.value #>> '{}';
    if v <> '' and (v !~ '^https://[^[:space:]]+$' or char_length(v) > 500) then
      raise exception 'The pages address must start with https:// and have no spaces.' using errcode = '22023';
    end if;
  elsif new.key = 'quran_audio_host_permission' and jsonb_typeof(new.value) <> 'boolean' then
    raise exception 'The recitation permission is on or off.' using errcode = '22023';
  end if;
  return new;
end $$;

revoke execute on function private.guard_quran_mushaf_url() from public, anon;

create trigger app_settings_guard_quran_mushaf
  before insert or update on public.app_settings
  for each row execute function private.guard_quran_mushaf_url();

-- ---------------------------------------------------------------- guests
-- Same list as before, plus quran_mushaf_base_url (not a secret: it is the
-- public address the files are read from).
create or replace function public.companion_settings()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
  from public.app_settings
  where key in (
    'companion_guest_enabled', 'companion_prayer_enabled', 'companion_qibla_enabled', 'companion_hijri_enabled',
    'companion_zakat_enabled', 'companion_names_enabled', 'companion_hadith_enabled',
    'hijri_adjust_days', 'zakat_metal_prices', 'donations_enabled',
    'read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled', 'tasbeeh_enabled',
    'content_reviewed_by', 'content_reviewed_at', 'quran_audio_sources',
    'quran_mushaf_base_url', 'quran_audio_host_permission',
    -- Added by the Hadith work (migration 20261267000100, which runs later and
    -- inserts the rows); listed here so this one definition serves both.
    'hadith_licence_on_file', 'hadith_base_url')
$$;

revoke execute on function public.companion_settings() from public;
grant execute on function public.companion_settings() to anon, authenticated, service_role;
