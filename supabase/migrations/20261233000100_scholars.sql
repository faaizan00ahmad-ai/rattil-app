-- B-071: Scholars. "Ask a scholar" (questions and answers, one follow-up, an
-- anonymised Q&A library the Admin approves) and "Book a call with a
-- scholar" (weekly availability in the scholar's own time zone, slots shown
-- in the caller's, no double booking, reminders, cancel and reschedule).
--
-- Calls use the B-067 video system: a call runs on Google Meet (the scholar
-- pastes the link, checked like a class link) or in the app (LiveKit room
-- 'scholar-<booking id>'), following the Admin's switches: the call's own
-- way while it is still on, else the default (as for classes).
--
-- Who may ask or book: parents, readers who confirm they are 18 or over,
-- and adult learners. Learners under 18 can't; their parent asks or books,
-- and a call for a child needs the parent to be present. Female askers can
-- ask for a female scholar. Calls are not recorded.
--
-- Switches (app_settings, off on a new server; Admin, Settings, Scholars):
--   ask_scholar_enabled, book_scholar_enabled, qa_library_enabled
--   scholar_answer_due_hours (72), scholar_cancel_hours (12),
--   scholar_call_prices ({"GBP": 0, ...}: 0 = free). Paid calls are not built
--   yet: while a price above 0 is set for the caller's currency, booking is
--   refused with a plain message. These become modules in B-068.
--
-- Every table has row level security and no direct writes: everything goes
-- through the functions below. Readers (and anyone else) read scholars, open
-- slots and the library through functions, never the tables.

-- ---------------------------------------------------------------- settings
insert into public.app_settings (key, value) values
  ('ask_scholar_enabled', 'false'),
  ('book_scholar_enabled', 'false'),
  ('qa_library_enabled', 'false'),
  ('scholar_answer_due_hours', '72'),
  ('scholar_cancel_hours', '12'),
  ('scholar_call_prices', '{"GBP": 0, "EUR": 0, "USD": 0, "CAD": 0}')
on conflict (key) do nothing;

create or replace function private.setting_on(p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select (value #>> '{}') = 'true' from public.app_settings where key = p_key), false)
$$;

create or replace function private.person_name(p_user_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select nullif(trim(full_name), '') from public.profiles where id = p_user_id), 'Someone')
$$;

-- An adult learner signed in with their own login.
create or replace function private.is_adult_learner()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select s.category = 'adult' and (s.date_of_birth is null or s.date_of_birth <= current_date - interval '18 years')
                   from public.students s where s.user_id = auth.uid() and private.my_role() = 'learner'), false)
$$;

-- A Google Meet link as people paste it, cleaned up; the same rule as
-- set_class_link and the app's cleanMeetLink.
create or replace function private.clean_meet_url(p_url text)
returns text language plpgsql immutable set search_path = '' as $$
declare v_url text := trim(coalesce(p_url, ''));
begin
  if v_url !~* '^https?://' then
    v_url := 'https://' || v_url;
  end if;
  v_url := regexp_replace(v_url, '^http://', 'https://', 'i');
  if v_url !~ '^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$' then
    raise exception 'paste a Google Meet link, like https://meet.google.com/abc-defg-hij' using errcode = '22023';
  end if;
  return v_url;
end $$;

-- ---------------------------------------------------------------- tables
create table public.scholar_profiles (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  gender public.gender not null,
  languages text[] not null default '{}',
  specialities text[] not null default '{}',
  bio text not null default '' check (length(bio) <= 600),
  photo_url text check (photo_url is null or photo_url ~ '^https://'),
  timezone text not null default 'Europe/London',
  slot_minutes int not null default 30 check (slot_minutes in (15, 30)),
  is_lead boolean not null default false,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Weekly times in the scholar's own time zone (1 = Monday ... 7 = Sunday).
create table public.scholar_availability (
  id uuid primary key default gen_random_uuid(),
  scholar_id uuid not null references public.scholar_profiles (user_id) on delete cascade,
  weekday int not null check (weekday between 1 and 7),
  start_time time not null,
  end_time time not null,
  check (end_time > start_time)
);
create index on public.scholar_availability (scholar_id, weekday);

create table public.scholar_questions (
  id uuid primary key default gen_random_uuid(),
  asker_id uuid not null references public.profiles (id) on delete cascade,
  -- A follow-up points at the question it follows (one each).
  parent_id uuid references public.scholar_questions (id) on delete cascade,
  category text not null check (category in ('quran_tajweed', 'salah', 'fasting', 'zakat', 'family', 'other')),
  body text not null check (length(trim(body)) between 1 and 2000),
  keep_private boolean not null default false,
  prefer_female boolean not null default false,
  allow_publish boolean not null default false,
  scholar_id uuid references public.profiles (id) on delete set null,
  status text not null default 'open' check (status in ('open', 'assigned', 'answered')),
  publish_status text not null default 'none' check (publish_status in ('none', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  assigned_at timestamptz,
  due_at timestamptz not null,
  answered_at timestamptz
);
create unique index scholar_questions_one_follow_up on public.scholar_questions (parent_id) where parent_id is not null;
create index on public.scholar_questions (asker_id, created_at desc);
create index on public.scholar_questions (scholar_id, status);
create index on public.scholar_questions (status, due_at);

create table public.scholar_answers (
  id uuid primary key default gen_random_uuid(),
  question_id uuid not null unique references public.scholar_questions (id) on delete cascade,
  scholar_id uuid references public.profiles (id) on delete set null,
  body text not null check (length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now()
);

-- The public Q&A library: an anonymised copy the Admin approved. It stays
-- when the asker deletes their account (question_id becomes null).
create table public.scholar_qa_library (
  id uuid primary key default gen_random_uuid(),
  question_id uuid unique references public.scholar_questions (id) on delete set null,
  category text not null check (category in ('quran_tajweed', 'salah', 'fasting', 'zakat', 'family', 'other')),
  question text not null check (length(trim(question)) between 1 and 2000),
  answer text not null check (length(trim(answer)) between 1 and 4000),
  approved_by uuid references public.profiles (id) on delete set null,
  approved_at timestamptz not null default now()
);

create table public.scholar_bookings (
  id uuid primary key default gen_random_uuid(),
  scholar_id uuid not null references public.profiles (id) on delete cascade,
  booker_id uuid not null references public.profiles (id) on delete cascade,
  -- A call for a child: the parent books it and is present.
  student_id uuid references public.students (id) on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'booked' check (status in ('booked', 'cancelled')),
  topic text not null default '' check (length(topic) <= 500),
  parent_present boolean not null default false,
  price_cents int not null default 0 check (price_cents >= 0),
  currency public.currency,
  video_provider text check (video_provider in ('google_meet', 'livekit')),
  meet_url text check (meet_url ~ '^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$'),
  meet_url_set_at timestamptz,
  in_app_started_at timestamptz,
  reminder_sent_at timestamptz,
  cancelled_at timestamptz,
  cancelled_by uuid references public.profiles (id) on delete set null,
  cancel_reason text check (cancel_reason is null or length(cancel_reason) <= 500),
  created_at timestamptz not null default now(),
  check (ends_at > starts_at),
  check (student_id is null or parent_present),
  -- No scholar is booked twice at the same time.
  constraint scholar_bookings_no_double_booking
    exclude using gist (scholar_id with =, tstzrange(starts_at, ends_at) with &&) where (status = 'booked')
);
create index on public.scholar_bookings (booker_id, starts_at);
create index on public.scholar_bookings (starts_at) where status = 'booked';

-- "Report a concern" after a call: goes to the Admin.
create table public.scholar_call_concerns (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid references public.scholar_bookings (id) on delete set null,
  reporter_id uuid references public.profiles (id) on delete set null,
  details text not null check (length(trim(details)) between 1 and 2000),
  created_at timestamptz not null default now(),
  handled_at timestamptz,
  handled_by uuid references public.profiles (id) on delete set null,
  outcome text check (outcome is null or length(outcome) <= 2000)
);

-- ---------------------------------------------------------------- access
alter table public.scholar_profiles enable row level security;
alter table public.scholar_availability enable row level security;
alter table public.scholar_questions enable row level security;
alter table public.scholar_answers enable row level security;
alter table public.scholar_qa_library enable row level security;
alter table public.scholar_bookings enable row level security;
alter table public.scholar_call_concerns enable row level security;

create or replace function private.is_scholar()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() = 'scholar', false)
     and exists (select 1 from public.scholar_profiles where user_id = auth.uid() and active)
$$;

create or replace function private.is_lead_scholar()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_scholar() and exists (select 1 from public.scholar_profiles where user_id = auth.uid() and is_lead)
$$;

create or replace function private.my_scholar_gender()
returns public.gender language sql stable security definer set search_path = '' as $$
  select gender from public.scholar_profiles where user_id = auth.uid()
$$;

-- Who sees a question: the asker, its scholar, the queue for active
-- scholars (a "female scholar please" question only for female scholars),
-- lead scholars and the office.
create or replace function private.can_see_question(q public.scholar_questions)
returns boolean language sql stable security definer set search_path = '' as $$
  select q.asker_id = auth.uid()
      or q.scholar_id = auth.uid()
      or private.is_office()
      or private.is_lead_scholar()
      or (private.is_scholar() and q.status = 'open' and (not q.prefer_female or private.my_scholar_gender() = 'female'))
$$;

create policy "own scholar profile or office" on public.scholar_profiles for select to authenticated
  using (user_id = (select auth.uid()) or private.is_office());
create policy "own availability or office" on public.scholar_availability for select to authenticated
  using (scholar_id = (select auth.uid()) or private.is_office());
create policy "see allowed questions" on public.scholar_questions for select to authenticated
  using (private.can_see_question(scholar_questions));
create policy "see answers to allowed questions" on public.scholar_answers for select to authenticated
  using (exists (select 1 from public.scholar_questions q where q.id = question_id and private.can_see_question(q)));
create policy "office reads the library table" on public.scholar_qa_library for select to authenticated
  using (private.is_office());
create policy "caller, scholar or office" on public.scholar_bookings for select to authenticated
  using (booker_id = (select auth.uid()) or scholar_id = (select auth.uid()) or private.is_office());
create policy "reporter or admin" on public.scholar_call_concerns for select to authenticated
  using (reporter_id = (select auth.uid()) or private.is_admin());

revoke insert, update, delete, truncate on public.scholar_profiles, public.scholar_availability, public.scholar_questions,
  public.scholar_answers, public.scholar_qa_library, public.scholar_bookings, public.scholar_call_concerns from authenticated;
revoke all on public.scholar_profiles, public.scholar_availability, public.scholar_questions, public.scholar_answers,
  public.scholar_qa_library, public.scholar_bookings, public.scholar_call_concerns from anon;

-- ---------------------------------------------------------------- settings for the app
create or replace function public.scholar_settings()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'ask_enabled', private.setting_on('ask_scholar_enabled'),
    'book_enabled', private.setting_on('book_scholar_enabled'),
    'library_enabled', private.setting_on('qa_library_enabled'),
    'answer_due_hours', private.setting_int('scholar_answer_due_hours', 72),
    'cancel_hours', private.setting_int('scholar_cancel_hours', 12),
    'call_prices', coalesce((select value from public.app_settings where key = 'scholar_call_prices'), '{}'::jsonb))
$$;

create or replace function public.admin_set_scholar_settings(
  p_ask boolean, p_book boolean, p_library boolean, p_due_hours int, p_cancel_hours int, p_prices jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare k text; v jsonb;
begin
  if not private.is_admin() then
    raise exception 'only the Admin changes the scholar settings' using errcode = '42501';
  end if;
  if p_due_hours is null or p_due_hours not between 1 and 336 then
    raise exception 'Answer within 1 to 336 hours' using errcode = '22023';
  end if;
  if p_cancel_hours is null or p_cancel_hours not between 0 and 168 then
    raise exception 'Cancel up to 0 to 168 hours before' using errcode = '22023';
  end if;
  if jsonb_typeof(coalesce(p_prices, '{}')) <> 'object' then
    raise exception 'Prices must be per currency' using errcode = '22023';
  end if;
  for k, v in select * from jsonb_each(coalesce(p_prices, '{}')) loop
    if k not in ('GBP', 'EUR', 'USD', 'CAD') or jsonb_typeof(v) <> 'number'
       or (v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric) or (v #>> '{}')::numeric not between 0 and 100000 then
      raise exception 'A call price is a whole number of cents from 0 to 100000 in GBP, EUR, USD or CAD' using errcode = '22023';
    end if;
  end loop;
  insert into public.app_settings (key, value, updated_at) values
    ('ask_scholar_enabled', to_jsonb(coalesce(p_ask, false)), now()),
    ('book_scholar_enabled', to_jsonb(coalesce(p_book, false)), now()),
    ('qa_library_enabled', to_jsonb(coalesce(p_library, false)), now()),
    ('scholar_answer_due_hours', to_jsonb(p_due_hours), now()),
    ('scholar_cancel_hours', to_jsonb(p_cancel_hours), now()),
    ('scholar_call_prices', coalesce(p_prices, '{}'), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
  return public.scholar_settings();
end $$;

-- The caller's currency: the family's, else from the country.
create or replace function private.my_currency()
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select f.currency::text from public.families f where f.id = private.my_family_id()),
    (select f.currency::text from public.families f join public.students s on s.family_id = f.id where s.user_id = auth.uid()),
    (select case upper(coalesce(country, '')) when 'IE' then 'EUR' when 'US' then 'USD' when 'CA' then 'CAD' else 'GBP' end
       from public.profiles where id = auth.uid()),
    'GBP')
$$;

create or replace function private.scholar_call_price(p_currency text)
returns int language sql stable security definer set search_path = '' as $$
  select coalesce((select (value ->> p_currency)::int from public.app_settings where key = 'scholar_call_prices'), 0)
$$;

-- ---------------------------------------------------------------- scholars
-- Called by the invite-staff Edge Function (as 20261220000700_admin), and a
-- scholar gets a scholar profile instead of a staff (payroll) one.
create or replace function public.setup_staff(p_user_id uuid, p_full_name text, p_role public.app_role,
                                              p_gender public.gender, p_pay_type public.pay_type, p_pay_rate_cents int)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_role in ('parent', 'learner', 'reader') then
    raise exception 'staff role required' using errcode = '22023';
  end if;
  update public.profiles set role = p_role, full_name = p_full_name where id = p_user_id;
  if p_role = 'scholar' then
    insert into public.scholar_profiles (user_id, gender) values (p_user_id, p_gender)
    on conflict (user_id) do update set gender = excluded.gender, active = true;
    return;
  end if;
  insert into public.staff_profiles (user_id, gender, pay_type, pay_rate_cents)
  values (p_user_id, p_gender, p_pay_type, p_pay_rate_cents)
  on conflict (user_id) do update set gender = excluded.gender, pay_type = excluded.pay_type, pay_rate_cents = excluded.pay_rate_cents;
end $$;
revoke execute on function public.setup_staff(uuid, text, public.app_role, public.gender, public.pay_type, int) from public, anon, authenticated;
grant execute on function public.setup_staff(uuid, text, public.app_role, public.gender, public.pay_type, int) to service_role;

-- Everyone signed in sees the active scholars; the office sees all.
create or replace function public.list_scholars()
returns table (id uuid, full_name text, gender public.gender, languages text[], specialities text[], bio text,
               photo_url text, timezone text, slot_minutes int, is_lead boolean, active boolean)
language sql stable security definer set search_path = '' as $$
  select sp.user_id, p.full_name, sp.gender, sp.languages, sp.specialities, sp.bio, sp.photo_url, sp.timezone,
         sp.slot_minutes, sp.is_lead, sp.active
  from public.scholar_profiles sp join public.profiles p on p.id = sp.user_id
  where auth.uid() is not null and (sp.active or private.is_office() or sp.user_id = auth.uid())
  order by p.full_name
$$;

create or replace function public.save_my_scholar_profile(p_bio text, p_languages text[], p_specialities text[],
                                                          p_slot_minutes int, p_timezone text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.scholar_profiles where user_id = auth.uid()) or private.my_role() <> 'scholar' then
    raise exception 'only a scholar has a scholar profile' using errcode = '42501';
  end if;
  if not exists (select 1 from pg_catalog.pg_timezone_names where name = p_timezone) then
    raise exception 'Pick a time zone, like Europe/London or Asia/Karachi' using errcode = '22023';
  end if;
  if p_slot_minutes not in (15, 30) then
    raise exception 'Calls are 15 or 30 minutes' using errcode = '22023';
  end if;
  update public.scholar_profiles
     set bio = left(trim(coalesce(p_bio, '')), 600), languages = coalesce(p_languages, '{}'),
         specialities = coalesce(p_specialities, '{}'), slot_minutes = p_slot_minutes, timezone = p_timezone
   where user_id = auth.uid();
end $$;

-- The scholar's weekly times: [{weekday, start, end}] replaces them all.
create or replace function public.set_my_scholar_availability(p_rows jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare r jsonb; n int := 0;
begin
  if not exists (select 1 from public.scholar_profiles where user_id = auth.uid()) or private.my_role() <> 'scholar' then
    raise exception 'only a scholar sets call times' using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_rows, '[]')) <> 'array' then
    raise exception 'times must be a list' using errcode = '22023';
  end if;
  delete from public.scholar_availability where scholar_id = auth.uid();
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    begin
      insert into public.scholar_availability (scholar_id, weekday, start_time, end_time)
      values (auth.uid(), (r ->> 'weekday')::int, (r ->> 'start')::time, (r ->> 'end')::time);
    exception when check_violation or invalid_datetime_format or invalid_text_representation or datetime_field_overflow then
      raise exception 'Each time needs a day and an end after its start' using errcode = '22023';
    end;
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function public.admin_save_scholar(p_user_id uuid, p_active boolean, p_is_lead boolean, p_gender public.gender)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin manages scholars' using errcode = '42501';
  end if;
  update public.scholar_profiles
     set active = coalesce(p_active, active), is_lead = coalesce(p_is_lead, is_lead), gender = coalesce(p_gender, gender)
   where user_id = p_user_id;
  if not found then
    raise exception 'no such scholar' using errcode = 'P0002';
  end if;
end $$;

-- ---------------------------------------------------------------- who may ask or book
-- Parents, readers who say they are 18 or over, and adult learners. Learners
-- under 18 and staff can't.
create or replace function private.check_scholar_user(p_adult boolean, p_what text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_role public.app_role := private.my_role();
begin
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

-- ---------------------------------------------------------------- questions
create or replace function public.ask_scholar(p_category text, p_body text, p_keep_private boolean default false,
                                              p_prefer_female boolean default false, p_allow_publish boolean default false,
                                              p_adult boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not private.setting_on('ask_scholar_enabled') then
    raise exception 'Ask a scholar is turned off' using errcode = '42501';
  end if;
  perform private.check_scholar_user(p_adult, 'ask a scholar');
  if length(trim(coalesce(p_body, ''))) = 0 then
    raise exception 'Write your question' using errcode = '22023';
  end if;
  if length(p_body) > 2000 then
    raise exception 'Keep the question under 2000 characters' using errcode = '22023';
  end if;
  if p_category is null or p_category not in ('quran_tajweed', 'salah', 'fasting', 'zakat', 'family', 'other') then
    raise exception 'Pick a topic' using errcode = '22023';
  end if;
  insert into public.scholar_questions (asker_id, category, body, keep_private, prefer_female, allow_publish, due_at)
  values (auth.uid(), p_category, trim(p_body), coalesce(p_keep_private, false), coalesce(p_prefer_female, false),
          coalesce(p_allow_publish, false), now() + make_interval(hours => private.setting_int('scholar_answer_due_hours', 72)))
  returning id into v_id;
  -- Lead scholars (who assign) are told; the queue shows it to every scholar.
  perform private.notify(sp.user_id, 'scholar_question', 'New question for the scholars',
                         'A new question is waiting in the queue.', jsonb_build_object('question_id', v_id, 'route', '/scholar'))
  from public.scholar_profiles sp where sp.active and sp.is_lead;
  return v_id;
end $$;

-- One follow-up per answered question, to the same scholar.
create or replace function public.ask_scholar_follow_up(p_question_id uuid, p_body text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions; v_id uuid; v_scholar_on boolean;
begin
  select * into q from public.scholar_questions where id = p_question_id;
  if q.id is null or q.asker_id is distinct from auth.uid() then
    raise exception 'not your question' using errcode = '42501';
  end if;
  if not private.setting_on('ask_scholar_enabled') then
    raise exception 'Ask a scholar is turned off' using errcode = '42501';
  end if;
  if q.parent_id is not null then
    raise exception 'A follow-up can''t have its own follow-up. Ask a new question instead.' using errcode = '22023';
  end if;
  if q.status <> 'answered' then
    raise exception 'Wait for the answer before asking a follow-up' using errcode = '22023';
  end if;
  if exists (select 1 from public.scholar_questions where parent_id = p_question_id) then
    raise exception 'You have already asked a follow-up to this question' using errcode = '22023';
  end if;
  if length(trim(coalesce(p_body, ''))) = 0 or length(p_body) > 2000 then
    raise exception 'Write your follow-up (up to 2000 characters)' using errcode = '22023';
  end if;
  v_scholar_on := exists (select 1 from public.scholar_profiles where user_id = q.scholar_id and active);
  insert into public.scholar_questions (asker_id, parent_id, category, body, keep_private, prefer_female, allow_publish,
                                        scholar_id, status, assigned_at, due_at)
  values (auth.uid(), q.id, q.category, trim(p_body), q.keep_private, q.prefer_female, false,
          case when v_scholar_on then q.scholar_id end, case when v_scholar_on then 'assigned' else 'open' end,
          case when v_scholar_on then now() end,
          now() + make_interval(hours => private.setting_int('scholar_answer_due_hours', 72)))
  returning id into v_id;
  if v_scholar_on then
    perform private.notify(q.scholar_id, 'scholar_question', 'A follow-up question',
                           'Someone you answered asked a follow-up.', jsonb_build_object('question_id', v_id, 'route', '/scholar'));
  end if;
  return v_id;
end $$;

create or replace function private.check_scholar_for(q public.scholar_questions, p_scholar_id uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
declare sp public.scholar_profiles;
begin
  select * into sp from public.scholar_profiles where user_id = p_scholar_id;
  if sp.user_id is null or not sp.active or (select role from public.profiles where id = p_scholar_id) <> 'scholar' then
    raise exception 'Pick an active scholar' using errcode = '22023';
  end if;
  if q.prefer_female and sp.gender <> 'female' then
    raise exception 'The asker asked for a female scholar' using errcode = '22023';
  end if;
end $$;

-- The office or a lead scholar gives a question to a scholar.
create or replace function public.assign_scholar_question(p_question_id uuid, p_scholar_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_office() and not private.is_lead_scholar() then
    raise exception 'only the office or a lead scholar assigns questions' using errcode = '42501';
  end if;
  select * into q from public.scholar_questions where id = p_question_id;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status = 'answered' then
    raise exception 'This question is already answered' using errcode = '22023';
  end if;
  perform private.check_scholar_for(q, p_scholar_id);
  update public.scholar_questions set scholar_id = p_scholar_id, status = 'assigned', assigned_at = now() where id = q.id;
  perform private.notify(p_scholar_id, 'scholar_question', 'A question for you',
                         'A question was given to you to answer.', jsonb_build_object('question_id', q.id, 'route', '/scholar'));
end $$;

-- A scholar takes a question from the queue.
create or replace function public.claim_scholar_question(p_question_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar takes questions' using errcode = '42501';
  end if;
  select * into q from public.scholar_questions where id = p_question_id for update;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status <> 'open' then
    raise exception 'Another scholar has this question' using errcode = '22023';
  end if;
  perform private.check_scholar_for(q, auth.uid());
  update public.scholar_questions set scholar_id = auth.uid(), status = 'assigned', assigned_at = now() where id = q.id;
end $$;

-- The scholar answers (taking it from the queue if nobody has it yet).
create or replace function public.answer_scholar_question(p_question_id uuid, p_body text)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar answers questions' using errcode = '42501';
  end if;
  select * into q from public.scholar_questions where id = p_question_id for update;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status = 'answered' then
    raise exception 'This question is already answered' using errcode = '22023';
  end if;
  if q.status = 'open' then
    perform private.check_scholar_for(q, auth.uid());
  elsif q.scholar_id is distinct from auth.uid() then
    raise exception 'This question is given to another scholar' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_body, ''))) = 0 or length(p_body) > 4000 then
    raise exception 'Write the answer (up to 4000 characters)' using errcode = '22023';
  end if;
  insert into public.scholar_answers (question_id, scholar_id, body) values (q.id, auth.uid(), trim(p_body));
  update public.scholar_questions
     set status = 'answered', answered_at = now(), scholar_id = auth.uid(), assigned_at = coalesce(assigned_at, now())
   where id = q.id;
  perform private.notify(q.asker_id, 'scholar_answer', 'Your question has an answer',
                         'A scholar answered your question. Open Scholars to read it.',
                         jsonb_build_object('question_id', q.id, 'route', '/' || (select role::text from public.profiles where id = q.asker_id)));
end $$;

-- The asker allows (or stops) an anonymised copy in the library. Stopping it
-- takes an approved copy out.
create or replace function public.set_question_publish(p_question_id uuid, p_allow boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.scholar_questions set allow_publish = coalesce(p_allow, false),
         publish_status = case when coalesce(p_allow, false) then publish_status else 'none' end
   where id = p_question_id and asker_id = auth.uid();
  if not found then
    raise exception 'not your question' using errcode = '42501';
  end if;
  if not coalesce(p_allow, false) then
    delete from public.scholar_qa_library where question_id = p_question_id;
  end if;
end $$;

-- The Admin approves an anonymised copy (with names and details taken out).
create or replace function public.approve_scholar_publish(p_question_id uuid, p_question text, p_answer text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions; v_id uuid;
begin
  if not private.is_admin() then
    raise exception 'only the Admin publishes to the library' using errcode = '42501';
  end if;
  select * into q from public.scholar_questions where id = p_question_id;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status <> 'answered' then
    raise exception 'Only answered questions can be published' using errcode = '22023';
  end if;
  if not q.allow_publish then
    raise exception 'The asker has not allowed publishing' using errcode = '22023';
  end if;
  if length(trim(coalesce(p_question, ''))) = 0 or length(trim(coalesce(p_answer, ''))) = 0 then
    raise exception 'Write the question and answer as they will appear' using errcode = '22023';
  end if;
  insert into public.scholar_qa_library (question_id, category, question, answer, approved_by, approved_at)
  values (q.id, q.category, trim(p_question), trim(p_answer), auth.uid(), now())
  on conflict (question_id) do update set question = excluded.question, answer = excluded.answer,
    approved_by = excluded.approved_by, approved_at = excluded.approved_at
  returning id into v_id;
  update public.scholar_questions set publish_status = 'approved' where id = q.id;
  return v_id;
end $$;

create or replace function public.reject_scholar_publish(p_question_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin publishes to the library' using errcode = '42501';
  end if;
  update public.scholar_questions set publish_status = 'rejected' where id = p_question_id;
  delete from public.scholar_qa_library where question_id = p_question_id;
end $$;

-- Questions the caller may see, with the names they may see. Scholars see
-- the asker's name only when the asker did not keep it private; the office
-- always does.
create or replace function public.scholar_questions_list()
returns table (id uuid, parent_id uuid, category text, body text, status text, asked_by_me boolean, asker_name text,
               scholar_id uuid, scholar_name text, keep_private boolean, prefer_female boolean, allow_publish boolean,
               publish_status text, answer text, answered_at timestamptz, created_at timestamptz, due_at timestamptz,
               overdue boolean, has_follow_up boolean)
language sql stable security definer set search_path = '' as $$
  select q.id, q.parent_id, q.category, q.body, q.status, q.asker_id = auth.uid(),
         case when q.asker_id = auth.uid() or private.is_office() or not q.keep_private then private.person_name(q.asker_id) end,
         q.scholar_id, case when q.scholar_id is not null then private.person_name(q.scholar_id) end,
         q.keep_private, q.prefer_female, q.allow_publish, q.publish_status,
         a.body, q.answered_at, q.created_at, q.due_at,
         q.status <> 'answered' and now() > q.due_at,
         exists (select 1 from public.scholar_questions f where f.parent_id = q.id)
  from public.scholar_questions q
  left join public.scholar_answers a on a.question_id = q.id
  where auth.uid() is not null and private.can_see_question(q)
  order by q.created_at desc
  limit 500
$$;

-- The library, for anyone signed in while it is on (and the office).
create or replace function public.qa_library(p_category text default null, p_search text default null)
returns table (id uuid, category text, question text, answer text, approved_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select l.id, l.category, l.question, l.answer, l.approved_at
  from public.scholar_qa_library l
  where auth.uid() is not null
    and (private.setting_on('qa_library_enabled') or private.is_office())
    and (p_category is null or l.category = p_category)
    and (coalesce(trim(p_search), '') = '' or l.question ilike '%' || trim(p_search) || '%' or l.answer ilike '%' || trim(p_search) || '%')
  order by l.approved_at desc
  limit 200
$$;

-- ---------------------------------------------------------------- call times
-- A scholar's slots from their weekly times, in their own time zone.
create or replace function private.scholar_slots(p_scholar_id uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.st, s.st + make_interval(mins => sp.slot_minutes)
  from public.scholar_profiles sp
  cross join lateral generate_series(((p_from at time zone sp.timezone)::date - 1)::timestamp,
                                     ((p_to at time zone sp.timezone)::date + 1)::timestamp, interval '1 day') d(day)
  join public.scholar_availability a on a.scholar_id = sp.user_id and a.weekday = extract(isodow from d.day)::int
  cross join lateral generate_series((d.day::date + a.start_time) at time zone sp.timezone,
                                     (d.day::date + a.end_time) at time zone sp.timezone - make_interval(mins => sp.slot_minutes),
                                     make_interval(mins => sp.slot_minutes)) s(st)
  where sp.user_id = p_scholar_id and s.st >= p_from and s.st < p_to
$$;

-- Is this slot free to book (ignoring one booking, when moving it)?
create or replace function private.scholar_slot_open(p_scholar_id uuid, p_starts_at timestamptz, p_ignore uuid default null)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.scholar_profiles where user_id = p_scholar_id and active)
     and p_starts_at >= now() + interval '1 hour'
     and p_starts_at < now() + interval '29 days'
     and exists (select 1 from private.scholar_slots(p_scholar_id, p_starts_at - interval '1 minute', p_starts_at + interval '1 minute') s
                 where s.starts_at = p_starts_at)
     and not exists (select 1 from public.scholar_bookings b
                     where b.scholar_id = p_scholar_id and b.status = 'booked' and b.id is distinct from p_ignore
                       and tstzrange(b.starts_at, b.ends_at) && tstzrange(p_starts_at,
                             p_starts_at + make_interval(mins => (select slot_minutes from public.scholar_profiles where user_id = p_scholar_id))))
$$;

-- Free slots (from an hour ahead, up to 4 weeks), shown in the caller's own
-- time zone by the app.
create or replace function public.scholar_open_slots(p_scholar_id uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.starts_at, s.ends_at
  from private.scholar_slots(p_scholar_id, greatest(p_from, now() + interval '1 hour'), least(p_to, now() + interval '29 days')) s
  where auth.uid() is not null
    and exists (select 1 from public.scholar_profiles where user_id = p_scholar_id and active)
    and not exists (select 1 from public.scholar_bookings b
                    where b.scholar_id = p_scholar_id and b.status = 'booked'
                      and tstzrange(b.starts_at, b.ends_at) && tstzrange(s.starts_at, s.ends_at))
  order by 1
$$;

-- ---------------------------------------------------------------- calls
create or replace function public.book_scholar_call(p_scholar_id uuid, p_starts_at timestamptz, p_topic text default '',
                                                    p_student_id uuid default null, p_parent_present boolean default false,
                                                    p_adult boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_minutes int;
  v_currency text := private.my_currency();
begin
  if not private.setting_on('book_scholar_enabled') then
    raise exception 'Booking a call with a scholar is turned off' using errcode = '42501';
  end if;
  perform private.check_scholar_user(p_adult, 'book a call');
  if p_student_id is not null then
    -- A call for a child: only their parent books it, and is present.
    if private.my_role() <> 'parent' or not exists (select 1 from public.students s
                                                    where s.id = p_student_id and s.family_id = private.my_family_id()) then
      raise exception 'You can book only for your own learners' using errcode = '42501';
    end if;
    -- Under-18s must have their parent there; a parent booking for any of
    -- their learners is there too (adult learners book for themselves).
    if not coalesce(p_parent_present, false) then
      raise exception 'A parent must be present for the whole call with a child' using errcode = '22023';
    end if;
  end if;
  if length(coalesce(p_topic, '')) > 500 then
    raise exception 'Keep the topic under 500 characters' using errcode = '22023';
  end if;
  if private.scholar_call_price(v_currency) > 0 then
    raise exception 'Paid calls are not open yet. Please check again later.' using errcode = '22023';
  end if;
  if not private.scholar_slot_open(p_scholar_id, p_starts_at) then
    raise exception 'That time is not free. Pick another time.' using errcode = '22023';
  end if;
  select slot_minutes into v_minutes from public.scholar_profiles where user_id = p_scholar_id;
  begin
    insert into public.scholar_bookings (scholar_id, booker_id, student_id, starts_at, ends_at, topic, parent_present,
                                         price_cents, currency)
    values (p_scholar_id, auth.uid(), p_student_id, p_starts_at, p_starts_at + make_interval(mins => v_minutes),
            trim(coalesce(p_topic, '')), p_student_id is not null,
            0, v_currency::public.currency)
    returning id into v_id;
  exception when exclusion_violation then
    raise exception 'That time was just taken. Pick another time.' using errcode = '22023';
  end;
  perform private.notify(p_scholar_id, 'scholar_call', 'New call booked',
                         private.person_name(auth.uid()) || ' booked a call with you.',
                         jsonb_build_object('booking_id', v_id, 'route', '/scholar'));
  return v_id;
end $$;

-- The caller may change or cancel up to scholar_cancel_hours before; the
-- scholar and the office may cancel any time before the end.
create or replace function private.caller_may_change(b public.scholar_bookings)
returns boolean language sql stable security definer set search_path = '' as $$
  select b.booker_id = auth.uid() and b.status = 'booked'
     and now() <= b.starts_at - make_interval(hours => private.setting_int('scholar_cancel_hours', 12))
$$;

create or replace function public.cancel_scholar_call(p_booking_id uuid, p_reason text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or b.scholar_id = auth.uid() or private.is_office()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  if b.status <> 'booked' then
    raise exception 'This call is already cancelled' using errcode = '22023';
  end if;
  if now() > b.ends_at then
    raise exception 'This call has ended' using errcode = '22023';
  end if;
  if b.booker_id = auth.uid() and b.scholar_id <> auth.uid() and not private.is_office() and not private.caller_may_change(b) then
    raise exception 'Calls can be cancelled up to % hours before. Contact the academy.',
      private.setting_int('scholar_cancel_hours', 12) using errcode = '22023';
  end if;
  update public.scholar_bookings
     set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason = nullif(trim(coalesce(p_reason, '')), '')
   where id = b.id;
  perform private.notify(who, 'scholar_call', 'Call cancelled',
                         'The call on ' || to_char(b.starts_at at time zone 'UTC', 'DD Mon HH24:MI') || ' UTC was cancelled.',
                         jsonb_build_object('booking_id', b.id))
  from unnest(array[b.booker_id, b.scholar_id]) who where who <> auth.uid();
end $$;

create or replace function public.reschedule_scholar_call(p_booking_id uuid, p_starts_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or b.booker_id is distinct from auth.uid() then
    raise exception 'not your call' using errcode = '42501';
  end if;
  if not private.caller_may_change(b) then
    raise exception 'Calls can be moved up to % hours before. Contact the academy.',
      private.setting_int('scholar_cancel_hours', 12) using errcode = '22023';
  end if;
  if not private.scholar_slot_open(b.scholar_id, p_starts_at, b.id) then
    raise exception 'That time is not free. Pick another time.' using errcode = '22023';
  end if;
  begin
    update public.scholar_bookings
       set starts_at = p_starts_at, ends_at = p_starts_at + (b.ends_at - b.starts_at), reminder_sent_at = null
     where id = b.id;
  exception when exclusion_violation then
    raise exception 'That time was just taken. Pick another time.' using errcode = '22023';
  end;
  perform private.notify(b.scholar_id, 'scholar_call', 'Call moved',
                         private.person_name(auth.uid()) || ' moved their call.', jsonb_build_object('booking_id', b.id, 'route', '/scholar'));
end $$;

-- How a call runs: its own way while that is still on, else the default.
create or replace function private.call_provider(b public.scholar_bookings)
returns text language sql stable security definer set search_path = '' as $$
  select case when b.video_provider is not null and private.video_on(b.video_provider) then b.video_provider
              else private.video_default() end
$$;

-- The scholar pastes the call's Google Meet link (any time before the end).
create or replace function public.set_scholar_call_link(p_booking_id uuid, p_url text)
returns text language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings; v_url text;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or (b.scholar_id is distinct from auth.uid() and not private.is_office()) then
    raise exception 'only the call''s scholar sets its link' using errcode = '42501';
  end if;
  if not private.video_on('google_meet') then
    raise exception 'Google Meet is switched off. Start the call in the app instead.' using errcode = '22023';
  end if;
  if b.status <> 'booked' or now() > b.ends_at then
    raise exception 'This call is cancelled or over' using errcode = '22023';
  end if;
  v_url := private.clean_meet_url(p_url);
  update public.scholar_bookings set meet_url = v_url, meet_url_set_at = now(), video_provider = 'google_meet' where id = b.id;
  return v_url;
end $$;

-- The scholar starts the call in the app (from 30 minutes before).
create or replace function public.start_scholar_call_in_app(p_booking_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or (b.scholar_id is distinct from auth.uid() and not private.is_office()) then
    raise exception 'only the call''s scholar starts it' using errcode = '42501';
  end if;
  if not private.video_on('livekit') then
    raise exception 'In-app video is switched off. Use Google Meet instead.' using errcode = '22023';
  end if;
  if b.status <> 'booked' or now() > b.ends_at then
    raise exception 'This call is cancelled or over' using errcode = '22023';
  end if;
  if now() < b.starts_at - interval '30 minutes' then
    raise exception 'The call can be started from 30 minutes before' using errcode = '22023';
  end if;
  update public.scholar_bookings set video_provider = 'livekit', in_app_started_at = coalesce(in_app_started_at, now()) where id = b.id;
  perform private.notify(b.booker_id, 'scholar_call', 'Your call has started', 'Tap Join call to open it in the app.',
                         jsonb_build_object('booking_id', b.id));
end $$;

-- Join, like class_join_info: Meet opens 10 minutes before once the scholar
-- pasted the link; in-app opens 10 minutes before or once the scholar
-- started it. The livekit-token function gives a room ticket only for an
-- in-app call the caller may join now.
create or replace function public.scholar_call_join_info(p_booking_id uuid)
returns table (booking_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz,
               can_join boolean, provider text, meet_url text, started boolean)
language plpgsql stable security definer set search_path = '' as $$
declare b public.scholar_bookings; v_role text; v_provider text; v_url text; v_open boolean; v_name text;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or b.scholar_id = auth.uid() or private.is_office()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  v_role := case when b.scholar_id = auth.uid() then 'scholar' when b.booker_id = auth.uid() then 'caller' else 'observer' end;
  v_provider := private.call_provider(b);
  v_open := b.status = 'booked' and now() <= b.ends_at;
  v_url := case when v_provider = 'google_meet' and v_open
                     and (v_role in ('scholar', 'observer') or now() >= b.starts_at - interval '10 minutes')
                then b.meet_url end;
  v_name := private.person_name(auth.uid());
  if v_role = 'caller' and b.student_id is not null then
    v_name := v_name || ' with ' || coalesce((select full_name from public.students where id = b.student_id), 'their child');
  end if;
  return query select b.id, 'scholar-' || b.id::text, v_role, v_name, b.starts_at - interval '10 minutes', b.ends_at,
    v_open and case when v_provider = 'google_meet' then v_url is not null
                    else b.in_app_started_at is not null or now() >= b.starts_at - interval '10 minutes' end,
    v_provider, v_url,
    case when v_provider = 'google_meet' then b.meet_url is not null else b.in_app_started_at is not null end;
end $$;

-- Calls the caller may see, with names.
create or replace function public.scholar_calls_list(p_from timestamptz, p_to timestamptz)
returns table (id uuid, scholar_id uuid, scholar_name text, booker_name text, student_name text, starts_at timestamptz,
               ends_at timestamptz, status text, topic text, parent_present boolean, provider text, started boolean,
               mine boolean, i_am_scholar boolean, can_change boolean, cancel_reason text)
language sql stable security definer set search_path = '' as $$
  select b.id, b.scholar_id, private.person_name(b.scholar_id), private.person_name(b.booker_id),
         (select s.full_name from public.students s where s.id = b.student_id),
         b.starts_at, b.ends_at, b.status, b.topic, b.parent_present, private.call_provider(b),
         case when private.call_provider(b) = 'google_meet' then b.meet_url is not null else b.in_app_started_at is not null end,
         b.booker_id = auth.uid(), b.scholar_id = auth.uid(), private.caller_may_change(b), b.cancel_reason
  from public.scholar_bookings b
  where (b.booker_id = auth.uid() or b.scholar_id = auth.uid() or private.is_office())
    and b.ends_at >= p_from and b.starts_at < p_to
  order by b.starts_at
  limit 500
$$;

-- Reminders 15 minutes before (every minute with pg_cron, like class reminders).
create or replace function public.queue_scholar_call_reminders()
returns int language plpgsql security definer set search_path = '' as $$
declare n int := 0; b public.scholar_bookings;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  for b in select * from public.scholar_bookings
           where status = 'booked' and reminder_sent_at is null
             and starts_at > now() and starts_at <= now() + interval '15 minutes' for update skip locked loop
    perform private.notify(who.user_id, 'scholar_call', 'Call in 15 minutes',
                           case when who.is_scholar then 'Your call with ' || private.person_name(b.booker_id) || ' starts soon.'
                                else 'Your call with ' || private.person_name(b.scholar_id) || ' starts soon. Tap Join call.' end,
                           jsonb_build_object('booking_id', b.id))
    from (values (b.booker_id, false), (b.scholar_id, true)) who(user_id, is_scholar);
    update public.scholar_bookings set reminder_sent_at = now() where id = b.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- "Report a concern" after a call: the caller or the scholar; the Admins are told.
create or replace function public.report_scholar_call_concern(p_booking_id uuid, p_details text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings; v_id uuid;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or b.scholar_id = auth.uid()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_details, ''))) = 0 or length(p_details) > 2000 then
    raise exception 'Tell us what happened (up to 2000 characters)' using errcode = '22023';
  end if;
  insert into public.scholar_call_concerns (booking_id, reporter_id, details) values (b.id, auth.uid(), trim(p_details))
  returning id into v_id;
  perform private.notify(p.id, 'concern', 'A concern about a scholar call', 'Open Scholars, Concerns, to read it.',
                         jsonb_build_object('concern_id', v_id, 'route', '/admin'))
  from public.profiles p where p.role = 'admin' and p.status = 'active';
  return v_id;
end $$;

create or replace function public.scholar_call_concerns_list()
returns table (id uuid, booking_id uuid, reporter_name text, scholar_name text, call_at timestamptz, details text,
               created_at timestamptz, handled_at timestamptz, outcome text)
language sql stable security definer set search_path = '' as $$
  select c.id, c.booking_id, case when c.reporter_id is not null then private.person_name(c.reporter_id) end,
         case when b.id is not null then private.person_name(b.scholar_id) end, b.starts_at, c.details, c.created_at,
         c.handled_at, c.outcome
  from public.scholar_call_concerns c left join public.scholar_bookings b on b.id = c.booking_id
  where private.is_admin() or c.reporter_id = auth.uid()
  order by c.created_at desc
$$;

create or replace function public.close_scholar_call_concern(p_concern_id uuid, p_outcome text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin handles concerns' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_outcome, ''))) = 0 then
    raise exception 'Write what was done' using errcode = '22023';
  end if;
  update public.scholar_call_concerns set handled_at = now(), handled_by = auth.uid(), outcome = trim(p_outcome)
   where id = p_concern_id;
end $$;

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'public.scholar_settings()',
    'public.admin_set_scholar_settings(boolean, boolean, boolean, int, int, jsonb)',
    'public.list_scholars()',
    'public.save_my_scholar_profile(text, text[], text[], int, text)',
    'public.set_my_scholar_availability(jsonb)',
    'public.admin_save_scholar(uuid, boolean, boolean, public.gender)',
    'public.ask_scholar(text, text, boolean, boolean, boolean, boolean)',
    'public.ask_scholar_follow_up(uuid, text)',
    'public.assign_scholar_question(uuid, uuid)',
    'public.claim_scholar_question(uuid)',
    'public.answer_scholar_question(uuid, text)',
    'public.set_question_publish(uuid, boolean)',
    'public.approve_scholar_publish(uuid, text, text)',
    'public.reject_scholar_publish(uuid)',
    'public.scholar_questions_list()',
    'public.qa_library(text, text)',
    'public.scholar_open_slots(uuid, timestamptz, timestamptz)',
    'public.book_scholar_call(uuid, timestamptz, text, uuid, boolean, boolean)',
    'public.cancel_scholar_call(uuid, text)',
    'public.reschedule_scholar_call(uuid, timestamptz)',
    'public.set_scholar_call_link(uuid, text)',
    'public.start_scholar_call_in_app(uuid)',
    'public.scholar_call_join_info(uuid)',
    'public.scholar_calls_list(timestamptz, timestamptz)',
    'public.queue_scholar_call_reminders()',
    'public.report_scholar_call_concern(uuid, text)',
    'public.scholar_call_concerns_list()',
    'public.close_scholar_call_concern(uuid, text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

revoke execute on function private.setting_on(text), private.person_name(uuid), private.is_adult_learner(),
  private.clean_meet_url(text), private.is_scholar(), private.is_lead_scholar(), private.my_scholar_gender(),
  private.can_see_question(public.scholar_questions), private.my_currency(), private.scholar_call_price(text),
  private.check_scholar_user(boolean, text), private.check_scholar_for(public.scholar_questions, uuid),
  private.scholar_slots(uuid, timestamptz, timestamptz), private.scholar_slot_open(uuid, timestamptz, uuid),
  private.caller_may_change(public.scholar_bookings), private.call_provider(public.scholar_bookings)
  from public, anon;
-- Used by the row level security policies above, so signed-in people run them.
grant execute on function private.is_scholar(), private.is_lead_scholar(), private.my_scholar_gender(),
  private.can_see_question(public.scholar_questions) to authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('scholar-call-reminders', '* * * * *', $job$select public.queue_scholar_call_reminders()$job$);
  end if;
end $$;
