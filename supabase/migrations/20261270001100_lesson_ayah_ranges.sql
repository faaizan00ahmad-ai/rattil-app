-- R6-1: the lesson and the homework as ayah ranges (surah:ayah from and to,
-- e.g. 3:12 to 3:21, or across two surahs, 2:280 to 3:5).
--
-- The Teacher (lesson log) and the QC (daily report) record them so the
-- learner can listen to the ayahs and memorise them (R6-3). Numbers only:
-- the text and the audio come from the app's licensed sources.
--
-- * lesson_logs gains surah_from, ayah_from, surah_to, ayah_to (the lesson)
--   and hw_surah_from, hw_ayah_from, hw_surah_to, hw_ayah_to (the homework).
--   All four of a range are set, or none. Checked against each surah's
--   number of ayahs.
-- * A trigger refuses a bad range with a plain message ("Lesson ayahs:
--   Aal-i-Imraan has 200 ayahs.") and keeps the old text columns readable:
--   an empty from_ref / to_ref becomes "3:12" / "3:21", an empty homework
--   becomes "Ayahs 3:12–3:21".
-- * save_lesson_log and send_class_report take the ranges as new optional
--   parameters (default null). p_set_ayahs says the caller sends them: old
--   callers leave the ranges as they are.
-- * class_reports, student_progress and export_my_data ("Copy my data")
--   return them. RLS is unchanged.

-- ---------------------------------------------------------------- surahs
-- Ayahs in each surah (the standard Hafs count, 6,236 in all) and the
-- surah's transliterated name, generated from the app's bundled data
-- (app/assets/quran/quran_uthmani_v1.json, app/assets/quran/surah_names_en.json).
create or replace function private.surah_ayah_count(p_surah int)
returns int language sql immutable parallel safe set search_path = '' as $$
  select (array[
    7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98,
    135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88,
    75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29,
    22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52, 44, 28, 28, 20, 56, 40, 31,
    50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15, 21, 11, 8, 8,
    19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6
  ]::int[])[p_surah]
$$;

create or replace function private.surah_name(p_surah int)
returns text language sql immutable parallel safe set search_path = '' as $$
  select coalesce((array[
    'Al-Faatiha', 'Al-Baqara', 'Aal-i-Imraan', 'An-Nisaa', 'Al-Maaida', 'Al-An''aam', 'Al-A''raaf', 'Al-Anfaal',
    'At-Tawba', 'Yunus', 'Hud', 'Yusuf', 'Ar-Ra''d', 'Ibrahim', 'Al-Hijr', 'An-Nahl',
    'Al-Israa', 'Al-Kahf', 'Maryam', 'Taa-Haa', 'Al-Anbiyaa', 'Al-Hajj', 'Al-Muminoon', 'An-Noor',
    'Al-Furqaan', 'Ash-Shu''araa', 'An-Naml', 'Al-Qasas', 'Al-Ankaboot', 'Ar-Room', 'Luqman', 'As-Sajda',
    'Al-Ahzaab', 'Saba', 'Faatir', 'Yaseen', 'As-Saaffaat', 'Saad', 'Az-Zumar', 'Al-Ghaafir',
    'Fussilat', 'Ash-Shura', 'Az-Zukhruf', 'Ad-Dukhaan', 'Al-Jaathiya', 'Al-Ahqaf', 'Muhammad', 'Al-Fath',
    'Al-Hujuraat', 'Qaaf', 'Adh-Dhaariyat', 'At-Tur', 'An-Najm', 'Al-Qamar', 'Ar-Rahmaan', 'Al-Waaqia',
    'Al-Hadid', 'Al-Mujaadila', 'Al-Hashr', 'Al-Mumtahana', 'As-Saff', 'Al-Jumu''a', 'Al-Munaafiqoon', 'At-Taghaabun',
    'At-Talaaq', 'At-Tahrim', 'Al-Mulk', 'Al-Qalam', 'Al-Haaqqa', 'Al-Ma''aarij', 'Nooh', 'Al-Jinn',
    'Al-Muzzammil', 'Al-Muddaththir', 'Al-Qiyaama', 'Al-Insaan', 'Al-Mursalaat', 'An-Naba', 'An-Naazi''aat', 'Abasa',
    'At-Takwir', 'Al-Infitaar', 'Al-Mutaffifin', 'Al-Inshiqaaq', 'Al-Burooj', 'At-Taariq', 'Al-A''laa', 'Al-Ghaashiya',
    'Al-Fajr', 'Al-Balad', 'Ash-Shams', 'Al-Lail', 'Ad-Dhuhaa', 'Ash-Sharh', 'At-Tin', 'Al-Alaq',
    'Al-Qadr', 'Al-Bayyina', 'Az-Zalzala', 'Al-Aadiyaat', 'Al-Qaari''a', 'At-Takaathur', 'Al-Asr', 'Al-Humaza',
    'Al-Fil', 'Quraish', 'Al-Maa''un', 'Al-Kawthar', 'Al-Kaafiroon', 'An-Nasr', 'Al-Masad', 'Al-Ikhlaas',
    'Al-Falaq', 'An-Naas'
  ]::text[])[p_surah], 'Surah ' || p_surah)
$$;

-- "3:12–3:21", or "3:12" for one ayah.
create or replace function private.ayah_range_label(p_sf int, p_af int, p_st int, p_at int)
returns text language sql immutable parallel safe set search_path = '' as $$
  select case
    when num_nulls(p_sf, p_af, p_st, p_at) > 0 then null
    when p_sf = p_st and p_af = p_at then p_sf || ':' || p_af
    else p_sf || ':' || p_af || '–' || p_st || ':' || p_at end
$$;

-- What is wrong with a range, in plain words, or null when it is fine (or
-- all four are empty).
create or replace function private.ayah_range_problem(p_sf int, p_af int, p_st int, p_at int)
returns text language plpgsql immutable parallel safe set search_path = '' as $$
begin
  if num_nulls(p_sf, p_af, p_st, p_at) = 4 then
    return null;
  end if;
  if num_nulls(p_sf, p_af, p_st, p_at) > 0 then
    return 'choose the surah and both ayahs, or clear them';
  end if;
  if p_sf not between 1 and 114 or p_st not between 1 and 114 then
    return 'choose a surah from 1 to 114';
  end if;
  if p_af < 1 or p_at < 1 then
    return 'ayahs start at 1';
  end if;
  if p_af > private.surah_ayah_count(p_sf) then
    return private.surah_name(p_sf) || ' has ' || private.surah_ayah_count(p_sf) || ' ayahs';
  end if;
  if p_at > private.surah_ayah_count(p_st) then
    return private.surah_name(p_st) || ' has ' || private.surah_ayah_count(p_st) || ' ayahs';
  end if;
  if (p_sf, p_af) > (p_st, p_at) then
    return 'the range ends before it starts (' || p_st || ':' || p_at || ' comes before ' || p_sf || ':' || p_af || ')';
  end if;
  return null;
end $$;

-- ---------------------------------------------------------------- columns
alter table public.lesson_logs
  add column surah_from smallint,
  add column ayah_from smallint,
  add column surah_to smallint,
  add column ayah_to smallint,
  add column hw_surah_from smallint,
  add column hw_ayah_from smallint,
  add column hw_surah_to smallint,
  add column hw_ayah_to smallint;

alter table public.lesson_logs
  add constraint lesson_logs_lesson_ayahs_whole check (num_nulls(surah_from, ayah_from, surah_to, ayah_to) in (0, 4)),
  add constraint lesson_logs_lesson_ayahs_surah check (surah_from between 1 and 114 and surah_to between 1 and 114),
  add constraint lesson_logs_lesson_ayahs_ayah check (
    ayah_from between 1 and private.surah_ayah_count(surah_from) and ayah_to between 1 and private.surah_ayah_count(surah_to)),
  add constraint lesson_logs_lesson_ayahs_order check ((surah_from, ayah_from) <= (surah_to, ayah_to)),
  add constraint lesson_logs_homework_ayahs_whole check (num_nulls(hw_surah_from, hw_ayah_from, hw_surah_to, hw_ayah_to) in (0, 4)),
  add constraint lesson_logs_homework_ayahs_surah check (hw_surah_from between 1 and 114 and hw_surah_to between 1 and 114),
  add constraint lesson_logs_homework_ayahs_ayah check (
    hw_ayah_from between 1 and private.surah_ayah_count(hw_surah_from) and hw_ayah_to between 1 and private.surah_ayah_count(hw_surah_to)),
  add constraint lesson_logs_homework_ayahs_order check ((hw_surah_from, hw_ayah_from) <= (hw_surah_to, hw_ayah_to));

-- Plain messages for a bad range (before the constraints see it), and the
-- old text columns filled in so screens that read only them still read well.
-- Runs before lesson_logs_text_limits (triggers run in name order), so the
-- filled text is length-checked too.
create or replace function private.lesson_logs_ayah_ranges()
returns trigger language plpgsql set search_path = '' as $$
declare v text;
begin
  v := private.ayah_range_problem(new.surah_from, new.ayah_from, new.surah_to, new.ayah_to);
  if v is not null then
    raise exception 'Lesson ayahs: %.', v using errcode = '22023';
  end if;
  v := private.ayah_range_problem(new.hw_surah_from, new.hw_ayah_from, new.hw_surah_to, new.hw_ayah_to);
  if v is not null then
    raise exception 'Homework ayahs: %.', v using errcode = '22023';
  end if;
  if new.surah_from is not null then
    if coalesce(trim(new.from_ref), '') = '' then
      new.from_ref := new.surah_from || ':' || new.ayah_from;
    end if;
    if coalesce(trim(new.to_ref), '') = '' then
      new.to_ref := new.surah_to || ':' || new.ayah_to;
    end if;
  end if;
  if new.hw_surah_from is not null and coalesce(trim(new.homework), '') = '' then
    new.homework := 'Ayahs ' || private.ayah_range_label(new.hw_surah_from, new.hw_ayah_from, new.hw_surah_to, new.hw_ayah_to);
  end if;
  return new;
end $$;

drop trigger if exists lesson_logs_ayah_ranges on public.lesson_logs;
create trigger lesson_logs_ayah_ranges before insert or update on public.lesson_logs
  for each row execute function private.lesson_logs_ayah_ranges();

-- ---------------------------------------------------------------- writes
-- The Teacher (or QC) writes the lesson log. The body of
-- 20261220000200_class_day.sql, copied; the change: the two ranges. With
-- p_set_ayahs false (old callers) the ranges already saved are kept.
drop function if exists public.save_lesson_log(uuid, text, text, text, text, text, text);
create or replace function public.save_lesson_log(
  p_session_id uuid, p_lesson text, p_from_ref text, p_to_ref text,
  p_mistakes text, p_homework text, p_teacher_notes text,
  p_set_ayahs boolean default false,
  p_surah_from int default null, p_ayah_from int default null, p_surah_to int default null, p_ayah_to int default null,
  p_hw_surah_from int default null, p_hw_ayah_from int default null, p_hw_surah_to int default null, p_hw_ayah_to int default null
) returns void language plpgsql security invoker set search_path = '' as $$
declare
  v_course public.course;
  v_set boolean := coalesce(p_set_ayahs, false);
begin
  if not private.works_session(p_session_id) then
    raise exception 'only this class''s Teacher or QC can log the lesson' using errcode = '42501';
  end if;
  select s.course into v_course
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  where cs.id = p_session_id;

  insert into public.lesson_logs (session_id, course, lesson, from_ref, to_ref, mistakes, homework, teacher_notes, created_by,
                                  surah_from, ayah_from, surah_to, ayah_to,
                                  hw_surah_from, hw_ayah_from, hw_surah_to, hw_ayah_to)
  values (p_session_id, v_course, nullif(trim(p_lesson), ''), nullif(trim(p_from_ref), ''), nullif(trim(p_to_ref), ''),
          nullif(trim(p_mistakes), ''), nullif(trim(p_homework), ''), nullif(trim(p_teacher_notes), ''), auth.uid(),
          case when v_set then p_surah_from end, case when v_set then p_ayah_from end,
          case when v_set then p_surah_to end, case when v_set then p_ayah_to end,
          case when v_set then p_hw_surah_from end, case when v_set then p_hw_ayah_from end,
          case when v_set then p_hw_surah_to end, case when v_set then p_hw_ayah_to end)
  on conflict (session_id) do update set
    lesson = excluded.lesson, from_ref = excluded.from_ref, to_ref = excluded.to_ref,
    mistakes = excluded.mistakes, homework = excluded.homework,
    teacher_notes = excluded.teacher_notes, updated_at = now(),
    surah_from = case when v_set then excluded.surah_from else public.lesson_logs.surah_from end,
    ayah_from = case when v_set then excluded.ayah_from else public.lesson_logs.ayah_from end,
    surah_to = case when v_set then excluded.surah_to else public.lesson_logs.surah_to end,
    ayah_to = case when v_set then excluded.ayah_to else public.lesson_logs.ayah_to end,
    hw_surah_from = case when v_set then excluded.hw_surah_from else public.lesson_logs.hw_surah_from end,
    hw_ayah_from = case when v_set then excluded.hw_ayah_from else public.lesson_logs.hw_ayah_from end,
    hw_surah_to = case when v_set then excluded.hw_surah_to else public.lesson_logs.hw_surah_to end,
    hw_ayah_to = case when v_set then excluded.hw_ayah_to else public.lesson_logs.hw_ayah_to end;
end $$;

-- The QC's daily report. The body of 20261223000200_class_and_report_writes.sql,
-- copied; the change: with p_set_ayahs the QC sets (or corrects, or clears)
-- the lesson and homework ranges on the class's lesson log, creating the log
-- when the Teacher wrote none. The Teacher's text is kept.
drop function if exists public.send_class_report(uuid, text, int, int, int, int, text);
create or replace function public.send_class_report(
  p_session_id uuid, p_qc_notes text, p_minutes_taught int,
  p_recitation int default null, p_tajweed int default null, p_focus int default null,
  p_homework_status text default null,
  p_set_ayahs boolean default false,
  p_surah_from int default null, p_ayah_from int default null, p_surah_to int default null, p_ayah_to int default null,
  p_hw_surah_from int default null, p_hw_ayah_from int default null, p_hw_surah_to int default null, p_hw_ayah_to int default null
) returns void language plpgsql security definer set search_path = '' as $$
declare v text;
begin
  -- A bad range stops the report before anything is sent.
  if coalesce(p_set_ayahs, false) then
    v := private.ayah_range_problem(p_surah_from, p_ayah_from, p_surah_to, p_ayah_to);
    if v is not null then
      raise exception 'Lesson ayahs: %.', v using errcode = '22023';
    end if;
    v := private.ayah_range_problem(p_hw_surah_from, p_hw_ayah_from, p_hw_surah_to, p_hw_ayah_to);
    if v is not null then
      raise exception 'Homework ayahs: %.', v using errcode = '22023';
    end if;
  end if;

  -- Checks the caller is this class's QC (or the office).
  perform public.send_daily_report(p_session_id, p_qc_notes, p_minutes_taught);
  update public.daily_reports
     set recitation = p_recitation, tajweed = p_tajweed, focus = p_focus, homework_status = p_homework_status
   where session_id = p_session_id;

  if coalesce(p_set_ayahs, false) then
    insert into public.lesson_logs (session_id, course, created_by,
                                    surah_from, ayah_from, surah_to, ayah_to,
                                    hw_surah_from, hw_ayah_from, hw_surah_to, hw_ayah_to)
    select cs.id, s.course, auth.uid(),
           p_surah_from, p_ayah_from, p_surah_to, p_ayah_to,
           p_hw_surah_from, p_hw_ayah_from, p_hw_surah_to, p_hw_ayah_to
    from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    where cs.id = p_session_id
    on conflict (session_id) do update set
      surah_from = excluded.surah_from, ayah_from = excluded.ayah_from,
      surah_to = excluded.surah_to, ayah_to = excluded.ayah_to,
      hw_surah_from = excluded.hw_surah_from, hw_ayah_from = excluded.hw_ayah_from,
      hw_surah_to = excluded.hw_surah_to, hw_ayah_to = excluded.hw_ayah_to,
      updated_at = now();
  end if;
end $$;

-- ---------------------------------------------------------------- reads
-- As 20261253000200_class_people.sql, with the two ranges at the end.
create or replace view public.class_reports with (security_invoker = true) as
select cs.id as session_id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
       s.id as student_id, s.full_name as student_name, s.course,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_mark,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher') as teacher_mark,
       ll.lesson, ll.from_ref, ll.to_ref, ll.mistakes, ll.homework, ll.teacher_notes,
       dr.qc_notes, dr.minutes_taught, dr.sent_at, dr.read_at,
       (select a.joined_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_joined_at,
       (select a.left_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_left_at,
       dr.recitation, dr.tajweed, dr.focus, dr.homework_status,
       cs.team_id,
       (select p.full_name from public.profiles p
         where p.id = coalesce(cs.teacher_id, (select t.teacher_id from public.teams t where t.id = cs.team_id))) as teacher_name,
       (select p.full_name from public.profiles p
         where p.id = coalesce(cs.qc_id, (select t.qc_id from public.teams t where t.id = cs.team_id))) as qc_name,
       ll.surah_from, ll.ayah_from, ll.surah_to, ll.ayah_to,
       ll.hw_surah_from, ll.hw_ayah_from, ll.hw_surah_to, ll.hw_ayah_to
from public.class_sessions cs
join public.enrollments e on e.id = cs.enrollment_id
join public.students s on s.id = e.student_id
left join public.lesson_logs ll on ll.session_id = cs.id
left join public.daily_reports dr on dr.session_id = cs.id
where dr.sent_at is not null or private.works_session(cs.id);

-- As 20261220000200_class_day.sql, with the latest lesson's two ranges.
create or replace view public.student_progress with (security_invoker = true) as
select s.id as student_id, s.full_name, s.course, s.level, s.category, e.team_id,
       last.lesson, last.to_ref, last.homework, last.starts_at as last_class_at,
       last.surah_from, last.ayah_from, last.surah_to, last.ayah_to,
       last.hw_surah_from, last.hw_ayah_from, last.hw_surah_to, last.hw_ayah_to
from public.students s
join public.enrollments e on e.student_id = s.id and e.status in ('active', 'paused')
left join lateral (
  select ll.lesson, ll.to_ref, ll.homework, cs.starts_at,
         ll.surah_from, ll.ayah_from, ll.surah_to, ll.ayah_to,
         ll.hw_surah_from, ll.hw_ayah_from, ll.hw_surah_to, ll.hw_ayah_to
  from public.class_sessions cs
  join public.lesson_logs ll on ll.session_id = cs.id
  where cs.enrollment_id = e.id
  order by cs.starts_at desc limit 1
) last on true;

-- "Copy my data". The body of 20261254000100_qa_r3_fixes.sql, copied; the
-- change: each lesson log has its lesson and homework ayahs.
create or replace function public.export_my_data()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := auth.uid(); v_family uuid;
begin
  if v_uid is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select id into v_family from public.families where parent_id = v_uid;
  return jsonb_build_object(
    'exported_at', now(),
    'profile', (select to_jsonb(p) - 'id' from public.profiles p where p.id = v_uid),
    'family', (select to_jsonb(f) from public.families f where f.id = v_family),
    'learners', coalesce((select jsonb_agg(to_jsonb(s)) from public.students s where s.family_id = v_family), '[]'),
    'enrollments', coalesce((select jsonb_agg(to_jsonb(e)) from public.enrollments e
                              join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'consents', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'kind', c.kind,
                                  'policy_version', c.policy_version, 'app_version', c.app_version,
                                  'given_at', c.given_at, 'withdrawn_at', c.withdrawn_at) order by c.given_at)
                          from public.consents c join public.students s on s.id = c.student_id
                          where c.family_id = v_family), '[]'),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('starts_at', cs.starts_at, 'ends_at', cs.ends_at, 'status', cs.status,
                                  'learner', s.full_name) order by cs.starts_at)
                          from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
                          join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'daily_reports', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'class_start', cs.starts_at,
                                  'notes', r.qc_notes, 'minutes_taught', r.minutes_taught, 'sent_at', r.sent_at))
                                from public.daily_reports r join public.class_sessions cs on cs.id = r.session_id
                                join public.enrollments e on e.id = cs.enrollment_id
                                join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'lesson_logs', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'class_start', cs.starts_at,
                                  'lesson', l.lesson, 'from', l.from_ref, 'to', l.to_ref, 'mistakes', l.mistakes, 'homework', l.homework,
                                  'lesson_ayahs', private.ayah_range_label(l.surah_from, l.ayah_from, l.surah_to, l.ayah_to),
                                  'homework_ayahs', private.ayah_range_label(l.hw_surah_from, l.hw_ayah_from, l.hw_surah_to, l.hw_ayah_to)))
                                from public.lesson_logs l join public.class_sessions cs on cs.id = l.session_id
                                join public.enrollments e on e.id = cs.enrollment_id
                                join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'at', m.created_at,
                                  'from_me', m.sender_id = v_uid, 'body', m.body) order by m.created_at)
                          from public.chat_messages m join public.chat_threads th on th.id = m.thread_id
                          join public.students s on s.id = th.student_id where s.family_id = v_family), '[]'),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('type', r.type, 'status', r.status, 'details', r.details,
                                  'created_at', r.created_at)) from public.requests r where r.family_id = v_family), '[]'),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('amount_cents', pm.amount_cents, 'currency', pm.currency,
                                  'status', pm.status, 'paid_at', pm.paid_at))
                          from public.payments pm join public.subscriptions sub on sub.id = pm.subscription_id
                          where sub.family_id = v_family), '[]'),
    'notices', coalesce((select jsonb_agg(jsonb_build_object('kind', n.kind, 'title', n.title, 'body', n.body,
                                  'amount_cents', n.amount_cents, 'currency', n.currency, 'applies_on', n.applies_on,
                                  'created_at', n.created_at) order by n.created_at)
                         from public.notices n where n.family_id = v_family), '[]'),
    'refunds', coalesce((select jsonb_agg(jsonb_build_object('status', r.status, 'paid_cents', r.paid_cents,
                                  'charge_cents', r.charge_cents, 'amount_cents', r.amount_cents, 'currency', r.currency,
                                  'classes_taken', r.classes_taken, 'requested_at', r.requested_at, 'settled_at', r.settled_at)
                                  order by r.requested_at)
                         from public.refunds r where r.family_id = v_family), '[]')
  );
end $$;


-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'private.surah_ayah_count(int)',
    'private.surah_name(int)',
    'private.ayah_range_label(int, int, int, int)',
    'private.ayah_range_problem(int, int, int, int)',
    'private.lesson_logs_ayah_ranges()',
    'public.save_lesson_log(uuid, text, text, text, text, text, text, boolean, int, int, int, int, int, int, int, int)',
    'public.send_class_report(uuid, text, int, int, int, int, text, boolean, int, int, int, int, int, int, int, int)',
    'public.export_my_data()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
