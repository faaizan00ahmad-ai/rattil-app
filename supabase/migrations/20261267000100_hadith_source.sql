-- Hadith books: the Admin chooses where the app downloads them from.
--
-- The books are the open hadith-api dataset (app/assets/hadith/SOURCE.md),
-- downloaded by each phone from a pinned commit and checked against the
-- SHA-256 in the app's bundled index, so this address can only change where
-- the same files come from, never what they say. Signed-in people read it
-- through the existing "read settings" policy; guests use the app's default.
-- Only the Admin writes app_settings (existing policy).

-- hadith_licence_on_file: the Admin ticks it once the permission for the
-- hadith text and translations is on file (owner decision Q-12). Until then
-- a live build shows the books as "Coming soon".
insert into public.app_settings (key, value) values
  ('hadith_licence_on_file', 'false'),
  ('hadith_base_url', '"https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@df57907be35291c91ad6a6691180e22ca9920784"')
on conflict (key) do nothing;

-- The address must be an https URL with no spaces, at most 300 characters;
-- the licence flag true or false.
create or replace function private.guard_hadith_settings()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.key = 'hadith_base_url' and (
      jsonb_typeof(new.value) <> 'string'
      or (new.value #>> '{}') !~ '^https://[^\s/]+(/\S*)?$'
      or char_length(new.value #>> '{}') > 300) then
    raise exception 'The hadith books address must be an https address.' using errcode = '22023';
  end if;
  if new.key = 'hadith_licence_on_file' and jsonb_typeof(new.value) <> 'boolean' then
    raise exception 'hadith_licence_on_file must be true or false' using errcode = '22023';
  end if;
  return new;
end $$;

revoke execute on function private.guard_hadith_settings() from public, anon;

create trigger app_settings_guard_hadith
  before insert or update on public.app_settings
  for each row execute function private.guard_hadith_settings();
