-- B-069: the free "Read" side. Anyone can sign up for a free reading account
-- (role `reader`) to read the Quran and Adhkar, keep bookmarks and carry on
-- where they stopped. A reader sees no family, class or staff data. "Learn
-- with a teacher" turns the account into a parent account (become_parent),
-- keeping their bookmarks and reading place, and runs the normal onboarding.
--
-- The Quran and Adhkar text ships inside the app (app/assets/quran,
-- app/assets/adhkar); only each person's bookmarks and place are stored here.
--
-- Switches (app_settings), until the Modules system (B-068) replaces them:
--   read_quran_enabled, read_adhkar_enabled  reading the Quran / the Adhkar
--   quran_audio_enabled                      listening to recitations
--   tasbeeh_enabled                          the tasbeeh counter
--   content_reviewed_by, content_reviewed_at who checked the text, and when
--   quran_audio_sources                      the reciters: [{id, name, url_pattern}]
-- All are off by default. The Quran, Adhkar and audio switches cannot be
-- turned on until a qualified Teacher's name is recorded in
-- content_reviewed_by (set_content_review). The tasbeeh counter has no
-- religious text (transliterated labels only), so it needs no review. The
-- app's demo mode has no server and shows everything.
--
-- url_pattern placeholders: {sss} surah as 3 digits, {aaa} ayah as 3 digits,
-- {surah}, {ayah}, and {n} the ayah's number in the whole Quran (1-6236).
-- The seeded reciters stream from everyayah.com; its terms of use must be
-- confirmed by the academy before launch (see app/assets/quran/SOURCE.md).

-- ---------------------------------------------------------------- settings
insert into public.app_settings (key, value) values
  ('read_quran_enabled', 'false'),
  ('read_adhkar_enabled', 'false'),
  ('quran_audio_enabled', 'false'),
  ('tasbeeh_enabled', 'false'),
  ('quran_audio_sources', '[
     {"id": "alafasy", "name": "Mishary Rashid Alafasy", "url_pattern": "https://everyayah.com/data/Alafasy_128kbps/{sss}{aaa}.mp3"},
     {"id": "husary", "name": "Mahmoud Khalil Al-Husary", "url_pattern": "https://everyayah.com/data/Husary_128kbps/{sss}{aaa}.mp3"},
     {"id": "abdulbasit", "name": "Abdul Basit Abdus Samad (Murattal)", "url_pattern": "https://everyayah.com/data/Abdul_Basit_Murattal_192kbps/{sss}{aaa}.mp3"}
   ]'),
  ('content_reviewed_by', '""'),
  ('content_reviewed_at', '""')
on conflict (key) do nothing;

create or replace function private.read_content_reviewed()
returns boolean language sql stable security definer set search_path = '' as $$
  select nullif(trim((select value #>> '{}' from public.app_settings where key = 'content_reviewed_by')), '') is not null
$$;

-- Is this part of the Read side on? p_part is 'quran' or 'adhkar'.
create or replace function private.read_side_on(p_part text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.read_content_reviewed()
     and coalesce((select (value #>> '{}') = 'true' from public.app_settings
                   where key = 'read_' || p_part || '_enabled'), false)
$$;

-- Switches that show religious text or recitation, so need the review.
create or replace function private.is_reviewed_switch(p_key text)
returns boolean language sql immutable set search_path = '' as $$
  select p_key in ('read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled')
$$;

-- A switch stays off until the text has been reviewed.
create or replace function private.guard_read_switches()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if private.is_reviewed_switch(new.key)
     and (new.value #>> '{}') = 'true'
     and not private.read_content_reviewed() then
    raise exception 'a qualified Teacher must review the Quran and Adhkar text before the Read side is turned on'
      using errcode = 'P0001';
  end if;
  if new.key = 'quran_audio_sources' and (
       jsonb_typeof(new.value) <> 'array'
       or exists (select 1 from jsonb_array_elements(new.value) r
                  where jsonb_typeof(r) <> 'object'
                     or coalesce(r ->> 'id', '') = '' or coalesce(r ->> 'name', '') = ''
                     or coalesce(r ->> 'url_pattern', '') !~ '^https://[^ ]+$')) then
    raise exception 'each reciter needs an id, a name and an https url_pattern' using errcode = '22023';
  end if;
  return new;
end $$;

create trigger app_settings_read_switches
  before insert or update on public.app_settings
  for each row execute function private.guard_read_switches();

-- Admin records who reviewed the text (empty clears it and turns the
-- reviewed switches off).
create or replace function public.set_content_review(p_reviewed_by text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_name text := nullif(trim(coalesce(p_reviewed_by, '')), '');
begin
  if not private.is_admin() then
    raise exception 'only an admin can record the content review' using errcode = '42501';
  end if;
  if v_name is null then
    update public.app_settings set value = 'false', updated_at = now()
     where private.is_reviewed_switch(key);
  end if;
  insert into public.app_settings (key, value, updated_at) values
    ('content_reviewed_by', to_jsonb(coalesce(v_name, '')), now()),
    ('content_reviewed_at', to_jsonb(case when v_name is null then '' else to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') end), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
end $$;

-- ---------------------------------------------------------------- sign-up
-- A sign-up that asks for a reading account (account_type = reader in the
-- sign-up data) becomes a reader; every other sign-up is still a parent.
-- Staff roles are still given only by an Admin.
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''),
          case when new.raw_user_meta_data ->> 'account_type' = 'reader'
               then 'reader'::public.app_role else 'parent'::public.app_role end);
  return new;
end $$;

-- "Learn with a teacher": a reader becomes a parent, once. Their bookmarks
-- and reading place stay (they belong to the same login).
create or replace function public.become_parent()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or private.my_role() is distinct from 'reader' then
    raise exception 'only a free reading account can become a parent account' using errcode = '42501';
  end if;
  update public.profiles set role = 'parent' where id = auth.uid();
end $$;

-- ---------------------------------------------------------------- reading data
-- Ayahs in each surah (Tanzil Quran Metadata 1.0, 6236 in all).
create or replace function private.surah_ayahs(p_surah int)
returns int language sql immutable set search_path = '' as $$
  select (array[7,286,200,176,120,165,206,75,129,109,123,111,43,52,99,128,111,110,98,135,112,78,118,64,77,227,93,88,69,60,
                34,30,73,54,45,83,182,88,75,85,54,53,89,59,37,35,38,29,18,45,60,49,62,55,78,96,29,22,24,13,14,11,11,18,12,12,
                30,52,52,44,28,28,20,56,40,31,50,40,46,42,29,19,36,25,22,17,19,26,30,20,15,21,11,8,8,19,5,8,8,11,11,8,3,9,5,
                4,7,3,6,3,5,4,5,6])[p_surah]
$$;

create table public.reader_bookmarks (
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  surah int not null check (surah between 1 and 114),
  ayah int not null,
  created_at timestamptz not null default now(),
  primary key (user_id, surah, ayah),
  check (ayah between 1 and private.surah_ayahs(surah))
);

create table public.reader_progress (
  user_id uuid primary key references public.profiles (id) on delete cascade default auth.uid(),
  surah int not null check (surah between 1 and 114),
  ayah int not null,
  updated_at timestamptz not null default now(),
  check (ayah between 1 and private.surah_ayahs(surah))
);

alter table public.reader_bookmarks enable row level security;
alter table public.reader_progress enable row level security;

revoke all on public.reader_bookmarks, public.reader_progress from anon;
grant select, insert, update, delete on public.reader_bookmarks, public.reader_progress to authenticated;

-- Each person sees and changes only their own. Saving needs the Quran part on.
create policy "own bookmarks" on public.reader_bookmarks for select to authenticated
  using (user_id = auth.uid());
create policy "add own bookmark" on public.reader_bookmarks for insert to authenticated
  with check (user_id = auth.uid() and private.read_side_on('quran'));
create policy "remove own bookmark" on public.reader_bookmarks for delete to authenticated
  using (user_id = auth.uid());

create policy "own place" on public.reader_progress for select to authenticated
  using (user_id = auth.uid());
create policy "save own place" on public.reader_progress for insert to authenticated
  with check (user_id = auth.uid() and private.read_side_on('quran'));
create policy "move own place" on public.reader_progress for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and private.read_side_on('quran'));

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array['public.become_parent()', 'public.set_content_review(text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
