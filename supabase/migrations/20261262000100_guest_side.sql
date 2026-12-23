-- The free Islamic side without a sign-in (owner request, welcome screen).
--
-- * Quran, Dhikr, Hadith and Qibla need no account (kept on the phone).
-- * Scholars: a guest browses the scholars and their free times, and writes
--   the question or picks the time; sign-in comes only at "Send question" or
--   "Book call". So the scholar list, the free times and the switches are
--   open to signed-out callers, and asking or booking still needs a real
--   (not anonymous) account.
-- * Donate: a guest gives through Supabase's anonymous sign-in (the app does
--   it in the background). Such a login is a reader with no email: it sees
--   only its own gifts, never academy data, and cannot become a parent or
--   ask a scholar. Turn on "Anonymous sign-ins" in the Supabase dashboard.

-- ---------------------------------------------------------------- anonymous logins
create or replace function private.is_anonymous_user(p_user uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select u.is_anonymous from auth.users u where u.id = p_user), false)
$$;
revoke execute on function private.is_anonymous_user(uuid) from public, anon, authenticated;

-- A new login: anonymous ones are readers (never parents), as are reading
-- sign-ups; every other sign-up is a parent, as before.
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''),
          case when coalesce(new.is_anonymous, false) or new.raw_user_meta_data ->> 'account_type' = 'reader'
               then 'reader'::public.app_role else 'parent'::public.app_role end);
  return new;
end $$;

-- An anonymous login keeps the reader role: it cannot enrol (become a
-- parent) or be given a staff role. It signs up properly first.
create or replace function private.keep_anonymous_reader()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.role is distinct from old.role and private.is_anonymous_user(new.id) then
    raise exception 'Create an account first' using errcode = '42501';
  end if;
  return new;
end $$;
revoke execute on function private.keep_anonymous_reader() from public, anon, authenticated;

create trigger keep_anonymous_reader before update of role on public.profiles
  for each row execute function private.keep_anonymous_reader();

-- Asking a scholar and booking a call need a real account (the asker is
-- told when the answer comes; the scholar knows who they speak to).
create or replace function private.check_scholar_user(p_adult boolean, p_what text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_role public.app_role := private.my_role();
begin
  if private.is_anonymous_user(auth.uid()) then
    raise exception 'Sign in to % with a scholar', p_what using errcode = '42501';
  end if;
  if v_role = 'learner' and not private.is_adult_learner() then
    raise exception 'Learners under 18 can''t % directly. Ask your parent to do it.', p_what using errcode = '42501';
  end if;
  if v_role is null or v_role not in ('parent', 'reader', 'learner') then
    raise exception 'Only families and readers can % here', p_what using errcode = '42501';
  end if;
  if v_role = 'reader' and not coalesce(p_adult, false) then
    raise exception 'Please confirm you are 18 or over. Under-18s: a parent can % for you.', p_what using errcode = '22023';
  end if;
end $$;

-- ---------------------------------------------------------------- scholars for guests
-- The switches (ask, book, library, answer time, prices) are not secret.
grant execute on function public.scholar_settings() to anon;

-- The active scholars who take calls, while booking is on: what a guest
-- needs to choose one. No email, no availability rows, no bookings.
create or replace function public.guest_scholars()
returns table (id uuid, full_name text, gender public.gender, languages text[], specialities text[], bio text,
               photo_url text, timezone text, slot_minutes int, is_lead boolean, active boolean)
language sql stable security definer set search_path = '' as $$
  select sp.user_id, p.full_name, sp.gender, sp.languages, sp.specialities, sp.bio, sp.photo_url, sp.timezone,
         sp.slot_minutes, sp.is_lead, sp.active
  from public.scholar_profiles sp join public.profiles p on p.id = sp.user_id
  where sp.active and private.setting_on('book_scholar_enabled') and private.scholar_takes_calls(sp.user_id)
  order by p.full_name
$$;

-- A scholar's free times (start and end only), while booking is on.
create or replace function public.guest_scholar_slots(p_scholar_id uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.starts_at, s.ends_at
  from private.scholar_slots(p_scholar_id, greatest(p_from, now() + interval '1 hour'), least(p_to, now() + interval '29 days')) s
  where private.setting_on('book_scholar_enabled')
    and private.scholar_takes_calls(p_scholar_id)
    and not exists (select 1 from public.scholar_bookings b
                    where b.scholar_id = p_scholar_id and b.status = 'booked'
                      and tstzrange(b.starts_at, b.ends_at) && tstzrange(s.starts_at, s.ends_at))
  order by 1
$$;

revoke execute on function public.guest_scholars() from public;
revoke execute on function public.guest_scholar_slots(uuid, timestamptz, timestamptz) from public;
grant execute on function public.guest_scholars() to anon, authenticated, service_role;
grant execute on function public.guest_scholar_slots(uuid, timestamptz, timestamptz) to anon, authenticated, service_role;
