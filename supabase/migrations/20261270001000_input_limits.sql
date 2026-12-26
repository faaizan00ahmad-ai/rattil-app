-- R5-11 (B-404, B-377, B-402): the server checks what it is sent.
-- * Time zones: old names some phones send (US/Pacific, Canada/Pacific, GB,
--   Eire, Europe/Kiev ...) are stored as their real names. Before, a server
--   that did not know the old name stored the country's zone, so a family in
--   California got Eastern time. Profiles already stored through that
--   fallback cannot be told apart from a real choice, so they are left alone.
-- * Minutes taught: empty is null (not 0), the report takes 1 to 180, the
--   column 0 to 300. "Send after ..." is in the QC's own time, not UTC.
--   Data fix: reports with 0 minutes (sent from an empty field) or outside
--   0-300 get null, so families never read "0 minutes taught".
-- * Free text: names 120, refs 200, lesson 200, homework 2000, notes and
--   request text 4000, a concern's context under 8 KB. A trigger refuses a
--   longer text with a plain message (22023); the check constraints back it
--   up. Data fix: any longer value already stored is cut to the limit.

-- ---------------------------------------------------------------- time zones
-- The real name of a zone: an old name is mapped (when the real one is known
-- here), a known name is kept, anything else is null.
create or replace function private.canonical_tz(p text)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select m.real_name
       from (values ('US/Eastern', 'America/New_York'), ('US/Central', 'America/Chicago'),
                    ('US/Mountain', 'America/Denver'), ('US/Arizona', 'America/Phoenix'),
                    ('US/Pacific', 'America/Los_Angeles'), ('US/Alaska', 'America/Anchorage'),
                    ('US/Hawaii', 'Pacific/Honolulu'),
                    ('Canada/Newfoundland', 'America/St_Johns'), ('Canada/Atlantic', 'America/Halifax'),
                    ('Canada/Eastern', 'America/Toronto'), ('Canada/Central', 'America/Winnipeg'),
                    ('Canada/Saskatchewan', 'America/Regina'), ('Canada/Mountain', 'America/Edmonton'),
                    ('Canada/Pacific', 'America/Vancouver'),
                    ('GB', 'Europe/London'), ('GB-Eire', 'Europe/London'), ('Eire', 'Europe/Dublin'),
                    ('Europe/Kiev', 'Europe/Kyiv')) as m(old_name, real_name)
      where m.old_name = trim(p) and private.valid_tz(m.real_name)),
    case when private.valid_tz(p) then p end)
$$;

-- The profile maps an old name, then refuses a zone Postgres does not know.
create or replace function private.profiles_guard_timezone()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.timezone := coalesce(private.canonical_tz(new.timezone), new.timezone);
  if not private.valid_tz(new.timezone) then
    raise exception 'Unknown time zone.' using errcode = '22023';
  end if;
  return new;
end $$;

-- Onboarding: the latest body (20261270000100_family_timezone_guard.sql),
-- copied exactly; only the zone changes: canonical_tz(p_timezone) first,
-- else the country's zone.
create or replace function private.submit_onboarding_checked(p_country text, p_timezone text, p_phone text, p_learners jsonb, p_consents jsonb DEFAULT NULL::jsonb, p_app_version text DEFAULT NULL::text)
returns uuid language plpgsql set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_currency public.currency := public.currency_for_country(p_country);
  v_family uuid;
  v_learner jsonb;
  v_student uuid;
  v_plan uuid;
  v_age int;
  v_recording boolean;
  v_consents text[];
begin
  if v_uid is null or private.my_role() is distinct from 'parent' then
    raise exception 'only a parent account can do onboarding' using errcode = '42501';
  end if;
  if v_currency is null then
    raise exception 'country must be GB, IE, US or CA' using errcode = '22023';
  end if;
  if jsonb_typeof(p_learners) <> 'array' or jsonb_array_length(p_learners) not between 1 and 10 then
    raise exception 'add between 1 and 10 learners' using errcode = '22023';
  end if;
  v_consents := case when jsonb_typeof(p_consents) = 'array'
                     then array(select jsonb_array_elements_text(p_consents)) else '{}' end;
  if not ('data_processing' = any (v_consents)) then
    raise exception 'Tick the consent box to agree to the terms and privacy policy' using errcode = '22023';
  end if;

  -- Check every learner before anything is saved.
  for v_learner in select * from jsonb_array_elements(p_learners) loop
    if coalesce(trim(v_learner ->> 'full_name'), '') = '' then
      raise exception 'every learner needs a name' using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'gender', '') not in ('male', 'female') then
      raise exception 'Choose %''s gender', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'teacher_gender', '') not in ('male', 'female')
       or coalesce(v_learner ->> 'qc_gender', '') not in ('male', 'female') then
      raise exception 'Choose a female or male Teacher and QC for %', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
  end loop;

  update public.profiles
     set country = upper(p_country),
         timezone = coalesce(private.canonical_tz(p_timezone), private.country_timezone(p_country))
   where id = v_uid;

  if nullif(trim(p_phone), '') is not null then
    insert into public.private_contacts (user_id, phone) values (v_uid, trim(p_phone))
    on conflict (user_id) do update set phone = excluded.phone, updated_at = now();
  end if;

  select id into v_family from public.families where parent_id = v_uid;
  if v_family is null then
    insert into public.families (parent_id, country, currency)
    values (v_uid, upper(p_country), v_currency)
    returning id into v_family;
  end if;

  for v_learner in select * from jsonb_array_elements(p_learners) loop
    v_age := (v_learner ->> 'age')::int;
    if v_age is not null and v_age not between 3 and 100 then
      raise exception 'age must be between 3 and 100' using errcode = '22023';
    end if;
    -- B-008: the add-on is taken only while recordings are on.
    v_recording := coalesce((v_learner ->> 'recording_addon')::boolean, false) and private.recording_charged(v_family);
    if v_recording and not ('recording' = any (v_consents)) then
      raise exception 'Tick the recording consent box, or turn Record classes off' using errcode = '22023';
    end if;

    select id into v_plan from public.plans
     where active and not is_family_package
       and category = (v_learner ->> 'category')::public.learner_category
       and class_minutes = (v_learner ->> 'class_minutes')::smallint
     limit 1;
    if v_plan is null then
      raise exception 'no plan for % / % min', v_learner ->> 'category', v_learner ->> 'class_minutes'
        using errcode = '22023';
    end if;

    insert into public.students (family_id, full_name, category, birth_year, gender, course, level)
    values (v_family,
            trim(v_learner ->> 'full_name'),
            (v_learner ->> 'category')::public.learner_category,
            case when v_age is not null then extract(year from now())::int - v_age end,
            (v_learner ->> 'gender')::public.gender,
            (v_learner ->> 'course')::public.course,
            nullif(v_learner ->> 'level', ''))
    returning id into v_student;

    insert into public.enrollments (student_id, plan_id, preferred_slot_id, teacher_gender, qc_gender,
                                    recording_addon, start_date, status)
    values (v_student, v_plan,
            nullif(v_learner ->> 'preferred_slot_id', '')::uuid,
            (v_learner ->> 'teacher_gender')::public.gender,
            (v_learner ->> 'qc_gender')::public.gender,
            v_recording,
            current_date, 'awaiting_team');

    perform private.give_consent(v_student, 'data_processing', p_app_version);
    if v_recording then
      perform private.give_consent(v_student, 'recording', p_app_version);
    end if;
  end loop;

  return v_family;
end $$;

-- ---------------------------------------------------------------- minutes taught
update public.daily_reports set minutes_taught = null
 where minutes_taught = 0 or minutes_taught not between 0 and 300;
update public.daily_report_versions set minutes_taught = null
 where minutes_taught = 0 or minutes_taught not between 0 and 300;
alter table public.daily_reports add constraint daily_reports_minutes_range
  check (minutes_taught is null or minutes_taught between 0 and 300) not valid;
alter table public.daily_reports validate constraint daily_reports_minutes_range;

-- The latest body (20261258000100_class_flow.sql), copied; changes: minutes
-- may be null, else 1 to 180; "send after" is in the caller's own time.
create or replace function public.send_daily_report(p_session_id uuid, p_qc_notes text, p_minutes_taught int)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_mark public.attendance_mark;
  v_parent uuid;
  v_student text;
  v_ends timestamptz;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC can send the report' using errcode = '42501';
  end if;
  if p_minutes_taught is not null and p_minutes_taught not between 1 and 180 then
    raise exception 'Minutes taught must be between 1 and 180.' using errcode = '22023';
  end if;
  select ends_at into v_ends from public.class_sessions where id = p_session_id;
  if v_ends > now() then
    raise exception 'the class has not ended yet: send the report after %', private.time_for(auth.uid(), v_ends)
      using errcode = '22023';
  end if;
  select mark into v_mark from public.attendance where session_id = p_session_id and attendee = 'student';
  if v_mark is null then
    raise exception 'mark the learner''s attendance first' using errcode = '22023';
  end if;

  insert into public.daily_reports (session_id, qc_notes, minutes_taught, sent_at)
  values (p_session_id, nullif(trim(p_qc_notes), ''), p_minutes_taught, now())
  on conflict (session_id) do update set
    qc_notes = excluded.qc_notes, minutes_taught = excluded.minutes_taught, sent_at = now();

  update public.class_sessions
     set status = case when v_mark = 'absent' then 'missed'::public.session_status else 'done'::public.session_status end
   where id = p_session_id;

  select f.parent_id, s.full_name into v_parent, v_student
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where cs.id = p_session_id;
  perform private.notify(v_parent, 'daily_report', 'Daily report for ' || v_student,
                         'Today''s class report is ready.', jsonb_build_object('session_id', p_session_id));
end $$;

-- ---------------------------------------------------------------- free text
-- Refuses a text longer than its limit, with a plain message. Arguments come
-- in threes: column, limit, the words for it ("Keep the QC notes to 4,000
-- characters or fewer.").
create or replace function private.guard_text_lengths()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_row jsonb := to_jsonb(new);
  v_max int;
  i int := 0;
begin
  while i + 2 < tg_nargs loop
    v_max := tg_argv[i + 1]::int;
    if char_length(v_row ->> tg_argv[i]) > v_max then
      raise exception 'Keep the % to % characters or fewer.', tg_argv[i + 2], to_char(v_max, 'FM9,999')
        using errcode = '22023';
    end if;
    i := i + 3;
  end loop;
  return new;
end $$;

-- A new account's name (from sign-up) is cut to 120, so sign-up never fails.
create or replace function private.profiles_clip_name()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.full_name := left(new.full_name, 120);
  return new;
end $$;

-- Data fix: values already longer than the limit are cut to it.
update public.profiles set full_name = left(full_name, 120) where char_length(full_name) > 120;
update public.students set full_name = left(full_name, 120) where char_length(full_name) > 120;
update public.lesson_logs set lesson = left(lesson, 200) where char_length(lesson) > 200;
update public.lesson_logs set from_ref = left(from_ref, 200) where char_length(from_ref) > 200;
update public.lesson_logs set to_ref = left(to_ref, 200) where char_length(to_ref) > 200;
update public.lesson_logs set mistakes = left(mistakes, 4000) where char_length(mistakes) > 4000;
update public.lesson_logs set homework = left(homework, 2000) where char_length(homework) > 2000;
update public.lesson_logs set teacher_notes = left(teacher_notes, 4000) where char_length(teacher_notes) > 4000;
update public.daily_reports set qc_notes = left(qc_notes, 4000) where char_length(qc_notes) > 4000;
update public.requests set details = left(details, 4000) where char_length(details) > 4000;
update public.requests set resolution = left(resolution, 4000) where char_length(resolution) > 4000;
update public.request_events set note = left(note, 4000) where char_length(note) > 4000;

alter table public.profiles add constraint profiles_full_name_length check (char_length(full_name) <= 120) not valid;
alter table public.students add constraint students_full_name_length check (char_length(full_name) <= 120) not valid;
alter table public.lesson_logs add constraint lesson_logs_text_length check (
  char_length(lesson) <= 200 and char_length(from_ref) <= 200 and char_length(to_ref) <= 200
  and char_length(mistakes) <= 4000 and char_length(homework) <= 2000 and char_length(teacher_notes) <= 4000) not valid;
alter table public.daily_reports add constraint daily_reports_qc_notes_length check (char_length(qc_notes) <= 4000) not valid;
alter table public.requests add constraint requests_text_length check (
  char_length(details) <= 4000 and char_length(resolution) <= 4000) not valid;
alter table public.request_events add constraint request_events_note_length check (char_length(note) <= 4000) not valid;

alter table public.profiles validate constraint profiles_full_name_length;
alter table public.students validate constraint students_full_name_length;
alter table public.lesson_logs validate constraint lesson_logs_text_length;
alter table public.daily_reports validate constraint daily_reports_qc_notes_length;
alter table public.requests validate constraint requests_text_length;
alter table public.request_events validate constraint request_events_note_length;

drop trigger if exists profiles_clip_name on public.profiles;
create trigger profiles_clip_name before insert on public.profiles
  for each row execute function private.profiles_clip_name();
drop trigger if exists profiles_text_limits on public.profiles;
create trigger profiles_text_limits before insert or update of full_name on public.profiles
  for each row execute function private.guard_text_lengths('full_name', '120', 'name');
drop trigger if exists students_text_limits on public.students;
create trigger students_text_limits before insert or update of full_name on public.students
  for each row execute function private.guard_text_lengths('full_name', '120', 'learner''s name');
drop trigger if exists lesson_logs_text_limits on public.lesson_logs;
create trigger lesson_logs_text_limits before insert or update on public.lesson_logs
  for each row execute function private.guard_text_lengths(
    'lesson', '200', 'lesson', 'from_ref', '200', '"from" place', 'to_ref', '200', '"to" place',
    'mistakes', '4000', 'mistakes', 'homework', '2000', 'homework', 'teacher_notes', '4000', 'Teacher''s notes');
drop trigger if exists daily_reports_text_limits on public.daily_reports;
create trigger daily_reports_text_limits before insert or update of qc_notes on public.daily_reports
  for each row execute function private.guard_text_lengths('qc_notes', '4000', 'QC notes');
drop trigger if exists requests_text_limits on public.requests;
create trigger requests_text_limits before insert or update of details, resolution on public.requests
  for each row execute function private.guard_text_lengths('details', '4000', 'details', 'resolution', '4000', 'reply');
drop trigger if exists request_events_text_limits on public.request_events;
create trigger request_events_text_limits before insert or update of note on public.request_events
  for each row execute function private.guard_text_lengths('note', '4000', 'note');

-- A safeguarding concern: the latest body (20261269000100_safeguarding.sql),
-- copied; the change: its context must stay under 8 KB.
create or replace function public.report_concern(
  p_what text, p_happened text default '', p_student_id uuid default null, p_learner_name text default null,
  p_source text default 'app', p_context jsonb default '{}'
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_student public.students;
  v_name text := nullif(trim(coalesce(p_learner_name, '')), '');
  v_leads uuid[] := private.safeguarding_lead_ids();
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_what, ''))) = 0 or length(p_what) > 4000 then
    raise exception 'Write what you saw or heard (up to 4000 characters)' using errcode = '22023';
  end if;
  if length(coalesce(p_happened, '')) > 200 then
    raise exception 'Keep "when" short (up to 200 characters)' using errcode = '22023';
  end if;
  if pg_column_size(p_context) >= 8192 then
    raise exception 'Please keep this under 8,000 characters.' using errcode = '22023';
  end if;
  if p_student_id is not null then
    select * into v_student from public.students where id = p_student_id;
    -- Only a learner the reporter may see is linked; otherwise the name typed is kept.
    if v_student.id is not null and private.can_see_student(v_student.id) then
      v_name := coalesce(v_name, v_student.full_name);
    else
      v_student := null;
    end if;
  end if;
  insert into public.safeguarding_concerns (reporter_id, reporter_name, reporter_role, student_id, family_id, learner_name,
                                            what, happened, source, context)
  values (auth.uid(), coalesce(private.person_name(auth.uid()), ''), coalesce(private.my_role()::text, ''),
          v_student.id, v_student.family_id, left(v_name, 200), trim(p_what), trim(coalesce(p_happened, '')),
          case when coalesce(p_source, '') ~ '^[a-z_]{1,40}$' then p_source else 'app' end,
          case when jsonb_typeof(p_context) = 'object' then p_context else '{}'::jsonb end)
  returning id into v_id;

  if cardinality(v_leads) > 0 then
    perform private.notify(x.id, 'safeguarding', 'New safeguarding concern', 'Open Safeguarding in Rattil to read it.',
                           jsonb_build_object('concern_id', v_id))
    from unnest(v_leads) x(id);
  else
    perform private.notify(p.id, 'safeguarding', 'A concern was reported. Name a safeguarding lead in Settings.',
                           'Only the named lead and deputy can read concerns.', jsonb_build_object('route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
  return v_id;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'private.canonical_tz(text)', 'private.profiles_guard_timezone()',
    'private.submit_onboarding_checked(text, text, text, jsonb, jsonb, text)',
    'public.send_daily_report(uuid, text, int)',
    'private.guard_text_lengths()', 'private.profiles_clip_name()',
    'public.report_concern(text, text, uuid, text, text, jsonb)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
