-- B-078: the public Islamic companion (prayer times, Qibla, Hijri calendar,
-- Zakat, 99 Names, Hadith, plus the B-069 Quran and Adhkar) for guests and
-- signed-in people.
--
-- Prayer times, the Qibla and the Hijri date are worked out on the phone; the
-- server only keeps the Admin's switches, the Hijri day correction and the
-- metal prices for the Zakat nisab, and each signed-in person's ayah notes.
--
-- Guests have no account, so they cannot read app_settings. One function,
-- companion_settings(), gives anyone (anon included) a fixed list of
-- non-secret keys. This is the one deliberate exception to "no function for
-- anon": it reads nothing else and writes nothing.

-- ---------------------------------------------------------------- settings
insert into public.app_settings (key, value) values
  ('companion_guest_enabled', 'true'),
  ('companion_prayer_enabled', 'true'),
  ('companion_qibla_enabled', 'true'),
  ('companion_hijri_enabled', 'true'),
  ('companion_zakat_enabled', 'false'),
  ('companion_names_enabled', 'false'),
  ('companion_hadith_enabled', 'false'),
  ('hijri_adjust_days', '0'),
  ('zakat_metal_prices', '{}')
on conflict (key) do nothing;

-- Values must have the right shape (the Admin writes them directly).
create or replace function private.guard_companion_settings()
returns trigger language plpgsql set search_path = '' as $$
declare cur text; v jsonb;
begin
  if new.key like 'companion\_%\_enabled' and jsonb_typeof(new.value) <> 'boolean' then
    raise exception '% must be true or false', new.key using errcode = '22023';
  end if;
  if new.key = 'hijri_adjust_days' and (jsonb_typeof(new.value) <> 'number'
      or (new.value #>> '{}')::numeric not in (-2, -1, 0, 1, 2)) then
    raise exception 'The Hijri correction must be a whole number of days from -2 to 2.' using errcode = '22023';
  end if;
  if new.key = 'zakat_metal_prices' then
    if jsonb_typeof(new.value) <> 'object' then
      raise exception 'Metal prices must be an object of currencies.' using errcode = '22023';
    end if;
    for cur, v in select * from jsonb_each(new.value) loop
      if cur !~ '^[A-Z]{3}$' or jsonb_typeof(v) <> 'object'
         or jsonb_typeof(v -> 'gold_per_gram') <> 'number' or jsonb_typeof(v -> 'silver_per_gram') <> 'number'
         or (v ->> 'gold_per_gram')::numeric <= 0 or (v ->> 'silver_per_gram')::numeric <= 0 then
        raise exception 'Metal prices for % need positive gold_per_gram and silver_per_gram.', cur using errcode = '22023';
      end if;
    end loop;
  end if;
  return new;
end $$;

create trigger app_settings_guard_companion
  before insert or update on public.app_settings
  for each row execute function private.guard_companion_settings();

-- The switches the companion needs, for anyone (guests included). Never a
-- secret: only these keys.
create or replace function public.companion_settings()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
  from public.app_settings
  where key in (
    'companion_guest_enabled', 'companion_prayer_enabled', 'companion_qibla_enabled', 'companion_hijri_enabled',
    'companion_zakat_enabled', 'companion_names_enabled', 'companion_hadith_enabled',
    'hijri_adjust_days', 'zakat_metal_prices', 'donations_enabled',
    'read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled', 'tasbeeh_enabled',
    'content_reviewed_by', 'content_reviewed_at', 'quran_audio_sources')
$$;

revoke execute on function public.companion_settings() from public;
grant execute on function public.companion_settings() to anon, authenticated, service_role;

-- ---------------------------------------------------------------- notes
-- A private note on an ayah, one per ayah per person.
create table public.companion_notes (
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  surah int not null check (surah between 1 and 114),
  ayah int not null,
  note text not null check (char_length(btrim(note)) between 1 and 2000),
  updated_at timestamptz not null default now(),
  primary key (user_id, surah, ayah),
  check (ayah between 1 and private.surah_ayahs(surah))
);

alter table public.companion_notes enable row level security;
revoke all on public.companion_notes from anon;
grant select, insert, update, delete on public.companion_notes to authenticated;

create policy "own notes" on public.companion_notes for select to authenticated
  using (user_id = auth.uid());
create policy "add own note" on public.companion_notes for insert to authenticated
  with check (user_id = auth.uid() and private.read_side_on('quran'));
create policy "edit own note" on public.companion_notes for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and private.read_side_on('quran'));
create policy "remove own note" on public.companion_notes for delete to authenticated
  using (user_id = auth.uid());
