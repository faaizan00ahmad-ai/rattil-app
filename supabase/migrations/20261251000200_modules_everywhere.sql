-- QA verify round 2 (docs/team/qa_verify_r2.md): B-068 modules made real,
-- B-078 sections as modules, and the scholar findings QA-R2-06, -07, -13, -14.
--
-- 1. Scholars: one switch per feature. Settings, Scholars keeps the switch
--    for everyone (ask_scholar_enabled, book_scholar_enabled,
--    qa_library_enabled) and those keys become the gates of the
--    ask_scholar, book_scholar and qa_library modules, as the Read side,
--    donations and video are. Role and person settings narrow them. Every
--    scholar RPC checks its module (ask, follow-up, book, move, library;
--    the scholar's take/answer, profile, weekly times, Meet link, start in
--    the app). A scholar with "Answer questions" off is not given questions;
--    one with "Calls and availability" off has no free slots.
-- 2. Companion sections (prayer, qibla, hijri, zakat, names, hadith, guest)
--    are modules whose gate is their companion_*_enabled setting.
-- 3. Writes behind a module that did not check it: companion notes
--    (read_quran), attendance (qc_team), become_parent (reader_enroll), and
--    learner logins linked by the learner-login Edge Function as
--    service_role (parent_learner_logins, checked for the parent explicitly;
--    module_on_for() lets the function check before a PIN reset too).
-- 4. QA-R2-06: a switched-off scholar sees no questions or calls. Switching
--    them off puts their unanswered questions back in the queue and cancels
--    their booked calls (callers and the Admins are told).
-- 5. QA-R2-07: scholar calls follow per-person video settings: a way is
--    used only if the caller's and the scholar's modules allow it (if that
--    leaves none, the global switches decide, as for classes).
-- 6. QA-R2-14: the cancel notice gives the time in each person's own time
--    zone. QA-R2-13: when a caller deletes their account, the scholar is told
--    that the call is off (the slot is free again as the booking goes).

-- ---------------------------------------------------------------- catalogue changes
update public.modules set gate = 'ask_scholar_enabled', roles = '{reader,parent,learner,scholar}',
  description = 'Send a question to a scholar. The switch for everyone is in Settings, Scholars.'
 where key = 'ask_scholar';
update public.modules set gate = 'book_scholar_enabled', roles = '{reader,parent,learner,scholar}',
  description = 'Book a video call in a scholar''s free time. The switch for everyone is in Settings, Scholars.'
 where key = 'book_scholar';
update public.modules set gate = 'qa_library_enabled',
  description = 'Answered questions, published without names. The switch for everyone is in Settings, Scholars.'
 where key = 'qa_library';
-- Scholar calls use the video modules too (QA-R2-07).
update public.modules set roles = '{parent,learner,teacher,qc,reader,scholar}', description = 'Classes and scholar calls on Google Meet.'
 where key = 'video_meet';
update public.modules set roles = '{parent,learner,teacher,qc,reader,scholar}', description = 'Classes and scholar calls in the Rattil room.'
 where key = 'video_livekit';

insert into public.modules (key, area, name, description, roles, default_on, locked, gate, sort) values
  -- Guests have no account, so this one is only for everyone.
  ('companion_guest', 'Islamic companion', 'Explore without an account', '"Explore Islam free" on the start screen.',
   '{}', true, false, 'companion_guest_enabled', 650),
  ('companion_prayer', 'Islamic companion', 'Prayer times', 'Prayer times for a city or the phone''s place.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_prayer_enabled', 651),
  ('companion_qibla', 'Islamic companion', 'Qibla', 'The direction of the Kaaba.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_qibla_enabled', 652),
  ('companion_hijri', 'Islamic companion', 'Hijri calendar', 'Today''s Hijri date and the month.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_hijri_enabled', 653),
  ('companion_zakat', 'Islamic companion', 'Zakat calculator', 'Work out Zakat on savings, gold and silver.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_zakat_enabled', 654),
  ('companion_names', 'Islamic companion', '99 Names', 'The names of Allah.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_names_enabled', 655),
  ('companion_hadith', 'Islamic companion', 'Hadith', 'Hadith collections.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_hadith_enabled', 656)
on conflict (key) do nothing;

-- ---------------------------------------------------------------- helpers
-- Is this module on for a person? For Edge Functions, which run as
-- service_role and so have no auth.uid() for private.require_module.
create or replace function public.module_on_for(p_person uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.module_on(p_person, p_key)
$$;
revoke execute on function public.module_on_for(uuid, text) from public, anon, authenticated;
grant execute on function public.module_on_for(uuid, text) to service_role;

-- A time as one person reads it: their own zone (a scholar's call zone,
-- else their profile's), e.g. "Mon 21 Dec 18:00 (Europe/London time)".
create or replace function private.time_for(p_user uuid, p_at timestamptz)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_tz text := coalesce((select timezone from public.scholar_profiles where user_id = p_user),
                              (select timezone from public.profiles where id = p_user), 'Europe/London');
begin
  return to_char(p_at at time zone v_tz, 'Dy DD Mon HH24:MI') || ' (' || replace(v_tz, '_', ' ') || ' time)';
exception when others then
  return to_char(p_at at time zone 'Europe/London', 'Dy DD Mon HH24:MI') || ' (UK time)';
end $$;

-- ---------------------------------------------------------------- notes, attendance, become_parent, learner logins
create trigger module_companion_notes before insert or update on public.companion_notes
  for each row execute function private.enforce_module('read_quran');
create trigger module_attendance before insert or update on public.attendance
  for each row execute function private.enforce_module('qc_team');

create or replace function public.become_parent()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or private.my_role() is distinct from 'reader' then
    raise exception 'only a free reading account can become a parent account' using errcode = '42501';
  end if;
  perform private.require_module('reader_enroll');
  update public.profiles set role = 'parent' where id = auth.uid();
end $$;

-- Called by the learner-login Edge Function (service_role, no auth.uid()),
-- so the parent's module is checked here by id.
create or replace function public.link_learner_login(p_parent_id uuid, p_student_id uuid, p_user_id uuid, p_username text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_student public.students;
begin
  select s.* into v_student from public.students s
  join public.families f on f.id = s.family_id
  where s.id = p_student_id and f.parent_id = p_parent_id;
  if v_student.id is null then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  if not private.module_on(p_parent_id, 'parent_learner_logins') then
    raise exception 'This feature is turned off for your account' using errcode = '42501', hint = 'parent_learner_logins';
  end if;
  if v_student.user_id is not null and v_student.user_id <> p_user_id then
    raise exception 'this learner already has a login' using errcode = '23505';
  end if;
  update public.profiles
     set role = 'learner', full_name = v_student.full_name,
         timezone = (select p.timezone from public.profiles p where p.id = p_parent_id),
         country = (select p.country from public.profiles p where p.id = p_parent_id)
   where id = p_user_id;
  update public.students set user_id = p_user_id, login_username = p_username where id = p_student_id;
end $$;

-- ---------------------------------------------------------------- scholars: who sees what (QA-R2-06)
-- The question's own scholar sees it only while they are an active scholar.
create or replace function private.can_see_question(q public.scholar_questions)
returns boolean language sql stable security definer set search_path = '' as $$
  select q.asker_id = auth.uid()
      or private.is_office()
      or (private.is_scholar() and (
            q.scholar_id = auth.uid()
         or private.is_lead_scholar()
         or (q.status = 'open' and private.module_on(auth.uid(), 'scholar_questions')
             and (not q.prefer_female or private.my_scholar_gender() = 'female'))))
$$;

create or replace function private.is_my_call_as_scholar(b public.scholar_bookings)
returns boolean language sql stable security definer set search_path = '' as $$
  select b.scholar_id = auth.uid() and private.is_scholar()
$$;
grant execute on function private.is_my_call_as_scholar(public.scholar_bookings) to authenticated, service_role;

drop policy "caller, scholar or office" on public.scholar_bookings;
create policy "caller, active scholar or office" on public.scholar_bookings for select to authenticated
  using (booker_id = (select auth.uid()) or private.is_my_call_as_scholar(scholar_bookings) or private.is_office());

-- A scholar given questions must be active and have "Answer questions" on.
create or replace function private.check_scholar_for(q public.scholar_questions, p_scholar_id uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
declare sp public.scholar_profiles;
begin
  select * into sp from public.scholar_profiles where user_id = p_scholar_id;
  if sp.user_id is null or not sp.active or (select role from public.profiles where id = p_scholar_id) <> 'scholar' then
    raise exception 'Pick an active scholar' using errcode = '22023';
  end if;
  if not private.module_on(p_scholar_id, 'scholar_questions') then
    raise exception 'This scholar is not taking questions' using errcode = '22023';
  end if;
  if q.prefer_female and sp.gender <> 'female' then
    raise exception 'The asker asked for a female scholar' using errcode = '22023';
  end if;
end $$;

-- Switching a scholar off hands their work back: unanswered questions to
-- the queue, booked calls cancelled with a notice to the caller, and one
-- notice to the Admins (and the lead scholars for the questions).
create or replace function public.admin_save_scholar(p_user_id uuid, p_active boolean, p_is_lead boolean, p_gender public.gender)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_was boolean;
  v_questions int := 0;
  v_calls int := 0;
  b public.scholar_bookings;
begin
  if not private.is_admin() then
    raise exception 'only the Admin manages scholars' using errcode = '42501';
  end if;
  select active into v_was from public.scholar_profiles where user_id = p_user_id;
  update public.scholar_profiles
     set active = coalesce(p_active, active), is_lead = coalesce(p_is_lead, is_lead), gender = coalesce(p_gender, gender)
   where user_id = p_user_id;
  if not found then
    raise exception 'no such scholar' using errcode = 'P0002';
  end if;
  if v_was and p_active is false then
    update public.scholar_questions set status = 'open', scholar_id = null, assigned_at = null
     where scholar_id = p_user_id and status = 'assigned';
    get diagnostics v_questions = row_count;
    for b in select * from public.scholar_bookings
              where scholar_id = p_user_id and status = 'booked' and ends_at > now() for update loop
      update public.scholar_bookings
         set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(),
             cancel_reason = 'The scholar is no longer available. Please book another time.'
       where id = b.id;
      perform private.notify(b.booker_id, 'scholar_call', 'Call cancelled',
                             'Your call on ' || private.time_for(b.booker_id, b.starts_at)
                             || ' was cancelled: the scholar is no longer available. Please book another time.',
                             jsonb_build_object('booking_id', b.id));
      v_calls := v_calls + 1;
    end loop;
    if v_questions + v_calls > 0 then
      perform private.notify(p.id, 'scholar_question', 'A scholar was switched off',
                             private.person_name(p_user_id) || ': ' || v_questions || ' question(s) back in the queue, '
                             || v_calls || ' booked call(s) cancelled and the callers told.',
                             jsonb_build_object('scholar_id', p_user_id, 'route', '/' || p.role::text))
      from public.profiles p
      where (p.role = 'admin' and p.status = 'active')
         or (v_questions > 0 and p.id <> p_user_id
             and exists (select 1 from public.scholar_profiles sp where sp.user_id = p.id and sp.active and sp.is_lead));
    end if;
  end if;
end $$;

-- ---------------------------------------------------------------- scholars: questions
create or replace function public.ask_scholar(p_category text, p_body text, p_keep_private boolean default false,
                                              p_prefer_female boolean default false, p_allow_publish boolean default false,
                                              p_adult boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not private.setting_on('ask_scholar_enabled') then
    raise exception 'Ask a scholar is turned off' using errcode = '42501';
  end if;
  perform private.require_module('ask_scholar');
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
  perform private.notify(sp.user_id, 'scholar_question', 'New question for the scholars',
                         'A new question is waiting in the queue.', jsonb_build_object('question_id', v_id, 'route', '/scholar'))
  from public.scholar_profiles sp where sp.active and sp.is_lead;
  return v_id;
end $$;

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
  perform private.require_module('ask_scholar');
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
  v_scholar_on := exists (select 1 from public.scholar_profiles where user_id = q.scholar_id and active)
                  and private.module_on(q.scholar_id, 'scholar_questions');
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

create or replace function public.claim_scholar_question(p_question_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar takes questions' using errcode = '42501';
  end if;
  perform private.require_module('scholar_questions');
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

create or replace function public.answer_scholar_question(p_question_id uuid, p_body text)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar answers questions' using errcode = '42501';
  end if;
  perform private.require_module('scholar_questions');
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

-- The library: the qa_library module (its gate is qa_library_enabled) for
-- this person; the office always (to review).
create or replace function public.qa_library(p_category text default null, p_search text default null)
returns table (id uuid, category text, question text, answer text, approved_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select l.id, l.category, l.question, l.answer, l.approved_at
  from public.scholar_qa_library l
  where auth.uid() is not null
    and (private.is_office() or private.module_on(auth.uid(), 'qa_library'))
    and (p_category is null or l.category = p_category)
    and (coalesce(trim(p_search), '') = '' or l.question ilike '%' || trim(p_search) || '%' or l.answer ilike '%' || trim(p_search) || '%')
  order by l.approved_at desc
  limit 200
$$;

-- ---------------------------------------------------------------- scholars: profile and times
create or replace function public.save_my_scholar_profile(p_bio text, p_languages text[], p_specialities text[],
                                                          p_slot_minutes int, p_timezone text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.scholar_profiles where user_id = auth.uid()) or private.my_role() <> 'scholar' then
    raise exception 'only a scholar has a scholar profile' using errcode = '42501';
  end if;
  perform private.require_module('scholar_calls');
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

create or replace function public.set_my_scholar_availability(p_rows jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare r jsonb; n int := 0;
begin
  if not exists (select 1 from public.scholar_profiles where user_id = auth.uid()) or private.my_role() <> 'scholar' then
    raise exception 'only a scholar sets call times' using errcode = '42501';
  end if;
  perform private.require_module('scholar_calls');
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

-- ---------------------------------------------------------------- scholars: slots and booking
-- Bookable only while the scholar is active with "Calls and availability" on.
create or replace function private.scholar_takes_calls(p_scholar_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.scholar_profiles where user_id = p_scholar_id and active)
     and private.module_on(p_scholar_id, 'scholar_calls')
$$;

create or replace function private.scholar_slot_open(p_scholar_id uuid, p_starts_at timestamptz, p_ignore uuid default null)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.scholar_takes_calls(p_scholar_id)
     and p_starts_at >= now() + interval '1 hour'
     and p_starts_at < now() + interval '29 days'
     and exists (select 1 from private.scholar_slots(p_scholar_id, p_starts_at - interval '1 minute', p_starts_at + interval '1 minute') s
                 where s.starts_at = p_starts_at)
     and not exists (select 1 from public.scholar_bookings b
                     where b.scholar_id = p_scholar_id and b.status = 'booked' and b.id is distinct from p_ignore
                       and tstzrange(b.starts_at, b.ends_at) && tstzrange(p_starts_at,
                             p_starts_at + make_interval(mins => (select slot_minutes from public.scholar_profiles where user_id = p_scholar_id))))
$$;

create or replace function public.scholar_open_slots(p_scholar_id uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.starts_at, s.ends_at
  from private.scholar_slots(p_scholar_id, greatest(p_from, now() + interval '1 hour'), least(p_to, now() + interval '29 days')) s
  where auth.uid() is not null
    and private.scholar_takes_calls(p_scholar_id)
    and not exists (select 1 from public.scholar_bookings b
                    where b.scholar_id = p_scholar_id and b.status = 'booked'
                      and tstzrange(b.starts_at, b.ends_at) && tstzrange(s.starts_at, s.ends_at))
  order by 1
$$;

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
  perform private.require_module('book_scholar');
  perform private.check_scholar_user(p_adult, 'book a call');
  if p_student_id is not null then
    if private.my_role() <> 'parent' or not exists (select 1 from public.students s
                                                    where s.id = p_student_id and s.family_id = private.my_family_id()) then
      raise exception 'You can book only for your own learners' using errcode = '42501';
    end if;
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
                         private.person_name(auth.uid()) || ' booked a call with you for '
                         || private.time_for(p_scholar_id, p_starts_at) || '.',
                         jsonb_build_object('booking_id', v_id, 'route', '/scholar'));
  return v_id;
end $$;

create or replace function public.reschedule_scholar_call(p_booking_id uuid, p_starts_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or b.booker_id is distinct from auth.uid() then
    raise exception 'not your call' using errcode = '42501';
  end if;
  perform private.require_module('book_scholar');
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
                         private.person_name(auth.uid()) || ' moved their call to ' || private.time_for(b.scholar_id, p_starts_at) || '.',
                         jsonb_build_object('booking_id', b.id, 'route', '/scholar'));
end $$;

-- QA-R2-14: each person reads the time in their own zone.
create or replace function public.cancel_scholar_call(p_booking_id uuid, p_reason text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or private.is_my_call_as_scholar(b) or private.is_office()) then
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
                         'The call on ' || private.time_for(who, b.starts_at) || ' was cancelled.',
                         jsonb_build_object('booking_id', b.id))
  from unnest(array[b.booker_id, b.scholar_id]) who where who <> auth.uid();
end $$;

-- QA-R2-13: a booking goes with the caller's (or scholar's) account. Tell
-- the other person; the slot is free again as the row is gone.
create or replace function private.tell_when_booking_goes()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'booked' and old.ends_at > now() then
    if not exists (select 1 from public.profiles where id = old.booker_id)
       and exists (select 1 from public.profiles where id = old.scholar_id) then
      perform private.notify(old.scholar_id, 'scholar_call', 'Call cancelled',
                             'The caller deleted their account, so the call on ' || private.time_for(old.scholar_id, old.starts_at)
                             || ' is cancelled. The time is free again.', jsonb_build_object('route', '/scholar'));
    elsif not exists (select 1 from public.profiles where id = old.scholar_id)
       and exists (select 1 from public.profiles where id = old.booker_id) then
      perform private.notify(old.booker_id, 'scholar_call', 'Call cancelled',
                             'Your call on ' || private.time_for(old.booker_id, old.starts_at)
                             || ' is cancelled: the scholar is no longer with the academy. Please book another time.', '{}');
    end if;
  end if;
  return old;
end $$;
create trigger tell_when_booking_goes before delete on public.scholar_bookings
  for each row execute function private.tell_when_booking_goes();

-- ---------------------------------------------------------------- scholars: video per person (QA-R2-07)
-- The people's side: the caller's and the scholar's modules both allow it.
create or replace function private.call_video_people(b public.scholar_bookings, p_provider text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.module_choice(b.booker_id, k) and private.module_choice(b.scholar_id, k)
  from (select case p_provider when 'google_meet' then 'video_meet' else 'video_livekit' end as k) x
$$;

-- A way is on for this call: switched on for everyone and allowed by both
-- people; if the people allow no way that is on, the global switches decide.
create or replace function private.call_video_on(b public.scholar_bookings, p_provider text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.video_on(p_provider)
     and (private.call_video_people(b, p_provider)
          or not ((private.video_on('google_meet') and private.call_video_people(b, 'google_meet'))
               or (private.video_on('livekit') and private.call_video_people(b, 'livekit'))))
$$;

create or replace function private.call_provider(b public.scholar_bookings)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when b.video_provider is not null and private.call_video_on(b, b.video_provider) then b.video_provider
    when private.call_video_on(b, private.video_default()) then private.video_default()
    when private.call_video_on(b, 'google_meet') then 'google_meet'
    when private.call_video_on(b, 'livekit') then 'livekit'
    else private.video_default() end
$$;

create or replace function public.set_scholar_call_link(p_booking_id uuid, p_url text)
returns text language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings; v_url text;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (private.is_my_call_as_scholar(b) or private.is_office()) then
    raise exception 'only the call''s scholar sets its link' using errcode = '42501';
  end if;
  perform private.require_module('scholar_calls');
  if not private.call_video_on(b, 'google_meet') then
    raise exception 'Google Meet is switched off for this call. Start it in the app instead.' using errcode = '22023';
  end if;
  if b.status <> 'booked' or now() > b.ends_at then
    raise exception 'This call is cancelled or over' using errcode = '22023';
  end if;
  v_url := private.clean_meet_url(p_url);
  update public.scholar_bookings set meet_url = v_url, meet_url_set_at = now(), video_provider = 'google_meet' where id = b.id;
  return v_url;
end $$;

create or replace function public.start_scholar_call_in_app(p_booking_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (private.is_my_call_as_scholar(b) or private.is_office()) then
    raise exception 'only the call''s scholar starts it' using errcode = '42501';
  end if;
  perform private.require_module('scholar_calls');
  if not private.call_video_on(b, 'livekit') then
    raise exception 'In-app video is switched off for this call. Use Google Meet instead.' using errcode = '22023';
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

create or replace function public.scholar_call_join_info(p_booking_id uuid)
returns table (booking_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz,
               can_join boolean, provider text, meet_url text, started boolean)
language plpgsql stable security definer set search_path = '' as $$
declare b public.scholar_bookings; v_role text; v_provider text; v_url text; v_open boolean; v_name text;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or private.is_my_call_as_scholar(b) or private.is_office()) then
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

-- Now also says which ways this call may use (meet_on, in_app_on), for the
-- scholar's buttons.
drop function public.scholar_calls_list(timestamptz, timestamptz);
create function public.scholar_calls_list(p_from timestamptz, p_to timestamptz)
returns table (id uuid, scholar_id uuid, scholar_name text, booker_name text, student_name text, starts_at timestamptz,
               ends_at timestamptz, status text, topic text, parent_present boolean, provider text, started boolean,
               mine boolean, i_am_scholar boolean, can_change boolean, cancel_reason text, meet_on boolean, in_app_on boolean)
language sql stable security definer set search_path = '' as $$
  select b.id, b.scholar_id, private.person_name(b.scholar_id), private.person_name(b.booker_id),
         (select s.full_name from public.students s where s.id = b.student_id),
         b.starts_at, b.ends_at, b.status, b.topic, b.parent_present, private.call_provider(b),
         case when private.call_provider(b) = 'google_meet' then b.meet_url is not null else b.in_app_started_at is not null end,
         b.booker_id = auth.uid(), b.scholar_id = auth.uid(), private.caller_may_change(b), b.cancel_reason,
         private.call_video_on(b, 'google_meet'), private.call_video_on(b, 'livekit')
  from public.scholar_bookings b
  where (b.booker_id = auth.uid() or private.is_my_call_as_scholar(b) or private.is_office())
    and b.ends_at >= p_from and b.starts_at < p_to
  order by b.starts_at
  limit 500
$$;

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'public.become_parent()',
    'public.admin_save_scholar(uuid, boolean, boolean, public.gender)',
    'public.ask_scholar(text, text, boolean, boolean, boolean, boolean)',
    'public.ask_scholar_follow_up(uuid, text)',
    'public.claim_scholar_question(uuid)',
    'public.answer_scholar_question(uuid, text)',
    'public.qa_library(text, text)',
    'public.save_my_scholar_profile(text, text[], text[], int, text)',
    'public.set_my_scholar_availability(jsonb)',
    'public.scholar_open_slots(uuid, timestamptz, timestamptz)',
    'public.book_scholar_call(uuid, timestamptz, text, uuid, boolean, boolean)',
    'public.reschedule_scholar_call(uuid, timestamptz)',
    'public.cancel_scholar_call(uuid, text)',
    'public.set_scholar_call_link(uuid, text)',
    'public.start_scholar_call_in_app(uuid)',
    'public.scholar_call_join_info(uuid)',
    'public.scholar_calls_list(timestamptz, timestamptz)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function public.link_learner_login(uuid, uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.link_learner_login(uuid, uuid, uuid, text) to service_role;

revoke execute on function private.time_for(uuid, timestamptz), private.check_scholar_for(public.scholar_questions, uuid),
  private.scholar_takes_calls(uuid), private.scholar_slot_open(uuid, timestamptz, uuid),
  private.tell_when_booking_goes(), private.call_video_people(public.scholar_bookings, text),
  private.call_video_on(public.scholar_bookings, text), private.call_provider(public.scholar_bookings)
  from public, anon;
revoke execute on function private.is_my_call_as_scholar(public.scholar_bookings) from public, anon;
