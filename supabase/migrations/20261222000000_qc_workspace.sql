-- QC workspace: placement assessments, attendance with join and leave times,
-- monthly attendance sheets (QC acts as HR for the team), richer daily
-- reports, weekly reports, complaint escalation with deadlines, and chat
-- notifications cleared when the chat is read.

-- ---------------------------------------------------------------- chat
-- Reading a chat also clears its "New message" notifications, so the bell
-- does not keep showing a message the user has already seen.
create or replace function public.mark_chat_read(p_thread_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  insert into public.chat_reads (thread_id, user_id) values (p_thread_id, auth.uid())
  on conflict (thread_id, user_id) do update set last_read_at = now();
  update public.notifications set read_at = now()
   where user_id = auth.uid() and kind = 'chat' and read_at is null
     and data ->> 'thread_id' = p_thread_id::text;
end $$;

-- ---------------------------------------------------------------- settings
insert into public.app_settings (key, value) values
  ('complaint_ack_hours', '4'),
  ('complaint_resolve_hours', '48'),
  ('complaint_reopen_days', '7')
on conflict (key) do nothing;

create or replace function private.setting_int(p_key text, p_default int)
returns int language sql stable security definer set search_path = '' as $$
  select coalesce((select (value #>> '{}')::int from public.app_settings where key = p_key), p_default)
$$;

-- ---------------------------------------------------------------- attendance sheets
-- The QC submits each month's attendance for their team. A submitted month
-- is locked for everyone but the Admin, who can reopen it.
create table public.attendance_months (
  team_id uuid not null references public.teams (id) on delete cascade,
  month date not null check (month = date_trunc('month', month)::date),
  submitted_by uuid references public.profiles (id),
  submitted_at timestamptz not null default now(),
  primary key (team_id, month)
);
alter table public.attendance_months enable row level security;
create policy "team or office sees attendance sheets" on public.attendance_months for select to authenticated
  using (private.is_office() or team_id in (select private.my_team_ids()));

create or replace function private.attendance_locked(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.class_sessions cs
                 join public.attendance_months am
                   on am.team_id = cs.team_id and am.month = date_trunc('month', cs.starts_at at time zone 'UTC')::date
                 where cs.id = p_session_id)
$$;

create or replace function private.guard_attendance_lock()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and not private.is_admin() and private.attendance_locked(coalesce(new.session_id, old.session_id)) then
    raise exception 'this month''s attendance was submitted; ask the Admin to reopen it' using errcode = '42501';
  end if;
  return coalesce(new, old);
end $$;
create trigger attendance_lock before insert or update or delete on public.attendance
  for each row execute function private.guard_attendance_lock();

-- QC (the team's HR) marks attendance. For the learner it can also record
-- when they joined and left; for the Teacher only the mark.
create or replace function public.record_attendance(
  p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark,
  p_joined_at timestamptz default null, p_left_at timestamptz default null
) returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  if p_mark in ('absent', 'excused') then
    p_joined_at := null;
    p_left_at := null;
  end if;
  if p_joined_at is not null and p_left_at is not null and p_left_at < p_joined_at then
    raise exception 'left before joining' using errcode = '22023';
  end if;
  insert into public.attendance (session_id, attendee, mark, joined_at, left_at, marked_by)
  values (p_session_id, p_attendee, p_mark, p_joined_at, p_left_at, auth.uid())
  on conflict (session_id, attendee) do update set
    mark = excluded.mark, joined_at = excluded.joined_at, left_at = excluded.left_at, marked_by = excluded.marked_by;
end $$;

-- Teams the user works in (or every team for the office), with the month's
-- sheet: classes held so far, how many still need the learner's attendance,
-- and whether it was submitted.
create or replace function public.attendance_month_status(p_month date)
returns table (team_id uuid, team_name text, classes int, unmarked int, submitted_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select t.id, t.name,
         count(cs.id)::int,
         count(cs.id) filter (where a.mark is null)::int,
         am.submitted_at
  from public.teams t
  left join public.class_sessions cs
    on cs.team_id = t.id
   and cs.starts_at >= date_trunc('month', p_month)::timestamp at time zone 'UTC'
   and cs.starts_at < (date_trunc('month', p_month) + interval '1 month')::timestamp at time zone 'UTC'
   and cs.starts_at < now()
   and cs.status not in ('cancelled', 'rescheduled')
  left join public.attendance a on a.session_id = cs.id and a.attendee = 'student'
  left join public.attendance_months am on am.team_id = t.id and am.month = date_trunc('month', p_month)::date
  where private.is_office() or t.id in (select private.my_team_ids())
  group by t.id, t.name, am.submitted_at
  order by t.name
$$;

create or replace function public.submit_attendance_month(p_team_id uuid, p_month date)
returns void language plpgsql security definer set search_path = '' as $$
declare v_missing int; v_team text;
begin
  if not (private.is_office() or exists (select 1 from public.teams where id = p_team_id and qc_id = auth.uid())) then
    raise exception 'only this team''s QC submits attendance' using errcode = '42501';
  end if;
  select unmarked, team_name into v_missing, v_team from public.attendance_month_status(p_month) where team_id = p_team_id;
  if coalesce(v_missing, 0) > 0 then
    raise exception '% classes still need attendance', v_missing using errcode = '22023';
  end if;
  insert into public.attendance_months (team_id, month, submitted_by)
  values (p_team_id, date_trunc('month', p_month)::date, auth.uid())
  on conflict (team_id, month) do update set submitted_by = excluded.submitted_by, submitted_at = now();
  perform private.notify(p.id, 'attendance_submitted', 'Attendance submitted',
                         v_team || ' sent the attendance for ' || to_char(p_month, 'FMMonth YYYY') || '.',
                         jsonb_build_object('team_id', p_team_id, 'month', date_trunc('month', p_month)::date))
  from public.profiles p where p.role = 'admin';
end $$;

create or replace function public.reopen_attendance_month(p_team_id uuid, p_month date)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin reopens attendance' using errcode = '42501';
  end if;
  delete from public.attendance_months where team_id = p_team_id and month = date_trunc('month', p_month)::date;
end $$;

-- ---------------------------------------------------------------- daily reports
alter table public.daily_reports
  add column recitation smallint check (recitation between 1 and 5),
  add column tajweed smallint check (tajweed between 1 and 5),
  add column focus smallint check (focus between 1 and 5),
  add column homework_status text check (homework_status in ('done', 'partly', 'not_done', 'none'));

-- The daily report with the QC's ratings (1 to 5) and whether the last
-- homework was done.
create or replace function public.send_class_report(
  p_session_id uuid, p_qc_notes text, p_minutes_taught int,
  p_recitation int default null, p_tajweed int default null, p_focus int default null,
  p_homework_status text default null
) returns void language plpgsql security invoker set search_path = '' as $$
begin
  perform public.send_daily_report(p_session_id, p_qc_notes, p_minutes_taught);
  update public.daily_reports
     set recitation = p_recitation, tajweed = p_tajweed, focus = p_focus, homework_status = p_homework_status
   where session_id = p_session_id;
end $$;

-- The class report view gains join and leave times, ratings, the team and
-- the names of its Teacher and QC (for the PDF).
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
       (select p.full_name from public.teams t join public.profiles p on p.id = t.teacher_id where t.id = cs.team_id) as teacher_name,
       (select p.full_name from public.teams t join public.profiles p on p.id = t.qc_id where t.id = cs.team_id) as qc_name
from public.class_sessions cs
join public.enrollments e on e.id = cs.enrollment_id
join public.students s on s.id = e.student_id
left join public.lesson_logs ll on ll.session_id = cs.id
left join public.daily_reports dr on dr.session_id = cs.id;

-- ---------------------------------------------------------------- assessments
-- The first class is a placement assessment. The QC scores the learner 1 to 5
-- on each skill, recommends a course, level and starting point, and sends it
-- to the family.
create table public.assessments (
  session_id uuid primary key references public.class_sessions (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  scores jsonb not null default '{}',
  recommended_course public.course,
  recommended_level text,
  start_point text,
  strengths text,
  focus_areas text,
  notes text,
  assessed_by uuid references public.profiles (id),
  updated_at timestamptz not null default now(),
  sent_at timestamptz,
  read_at timestamptz
);
alter table public.assessments enable row level security;
create policy "team sees assessments, family sees sent" on public.assessments for select to authenticated
  using (private.can_see_session(session_id)
         and (sent_at is not null or private.my_role() not in ('parent', 'learner')));

create or replace function public.save_assessment(
  p_session_id uuid, p_scores jsonb, p_course public.course, p_level text, p_start_point text,
  p_strengths text, p_focus_areas text, p_notes text, p_send boolean default false
) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_student uuid; v_name text; v_parent uuid; v_learner uuid; v_is_assessment boolean; k text; v text;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC records the assessment' using errcode = '42501';
  end if;
  select s.id, s.full_name, f.parent_id, s.user_id, cs.is_assessment
    into v_student, v_name, v_parent, v_learner, v_is_assessment
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where cs.id = p_session_id;
  if not coalesce(v_is_assessment, false) then
    raise exception 'this class is not an assessment' using errcode = '22023';
  end if;
  for k, v in select * from jsonb_each_text(coalesce(p_scores, '{}')) loop
    if k not in ('letters', 'makharij', 'harakat', 'fluency', 'tajweed', 'memorisation')
       or v !~ '^[1-5]$' then
      raise exception 'score % must be 1 to 5', k using errcode = '22023';
    end if;
  end loop;
  if p_send and coalesce(trim(p_level), '') = '' then
    raise exception 'choose a level before sending' using errcode = '22023';
  end if;

  insert into public.assessments as a (session_id, student_id, scores, recommended_course, recommended_level,
                                       start_point, strengths, focus_areas, notes, assessed_by, sent_at)
  values (p_session_id, v_student, coalesce(p_scores, '{}'), p_course, nullif(trim(p_level), ''),
          nullif(trim(p_start_point), ''), nullif(trim(p_strengths), ''), nullif(trim(p_focus_areas), ''),
          nullif(trim(p_notes), ''), auth.uid(), case when p_send then now() end)
  on conflict (session_id) do update set
    scores = excluded.scores, recommended_course = excluded.recommended_course,
    recommended_level = excluded.recommended_level, start_point = excluded.start_point,
    strengths = excluded.strengths, focus_areas = excluded.focus_areas, notes = excluded.notes,
    assessed_by = excluded.assessed_by, updated_at = now(),
    sent_at = case when p_send then now() else a.sent_at end;

  if p_send then
    update public.students set level = trim(p_level), course = coalesce(p_course, course) where id = v_student;
    update public.class_sessions set status = 'done' where id = p_session_id and status in ('scheduled', 'live');
    perform private.notify(x, 'assessment', 'Assessment result for ' || v_name,
                           'The placement assessment is ready. Level: ' || trim(p_level) || '.',
                           jsonb_build_object('session_id', p_session_id))
    from unnest(array[v_parent, v_learner]) x where x is not null;
  end if;
end $$;

create or replace function public.mark_assessment_read(p_session_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.assessments set read_at = coalesce(read_at, now())
   where session_id = p_session_id and sent_at is not null
     and student_id in (select id from public.students
                        where family_id = private.my_family_id() or id = private.my_student_id())
$$;

create view public.assessment_list with (security_invoker = true) as
select a.session_id, a.student_id, s.full_name as student_name, s.course as current_course,
       cs.starts_at, a.scores, a.recommended_course, a.recommended_level, a.start_point,
       a.strengths, a.focus_areas, a.notes, a.updated_at, a.sent_at, a.read_at,
       (select p.full_name from public.profiles p where p.id = a.assessed_by) as assessed_by_name
from public.assessments a
join public.students s on s.id = a.student_id
join public.class_sessions cs on cs.id = a.session_id;

-- ---------------------------------------------------------------- weekly reports
create table public.weekly_reports (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  week_start date not null check (extract(isodow from week_start) = 1),
  classes_held smallint not null default 0,
  attended smallint not null default 0,
  late smallint not null default 0,
  absent smallint not null default 0,
  covered text[] not null default '{}',
  avg_recitation numeric(3, 1),
  avg_focus numeric(3, 1),
  summary text,
  next_target text,
  sent_by uuid references public.profiles (id),
  sent_at timestamptz,
  read_at timestamptz,
  unique (student_id, week_start)
);
alter table public.weekly_reports enable row level security;
create policy "team sees weekly reports, family sees sent" on public.weekly_reports for select to authenticated
  using (private.can_see_student(student_id)
         and (sent_at is not null or private.my_role() not in ('parent', 'learner')));

-- The week's numbers for one learner, worked out from classes, attendance,
-- lesson logs and daily ratings.
create or replace function public.weekly_report_stats(p_student_id uuid, p_week_start date)
returns table (classes_held int, attended int, late int, absent int, covered text[],
               avg_recitation numeric, avg_focus numeric)
language sql stable security invoker set search_path = '' as $$
  select count(*) filter (where cs.status in ('done', 'missed') or a.mark is not null)::int,
         count(*) filter (where a.mark in ('present', 'late'))::int,
         count(*) filter (where a.mark = 'late')::int,
         count(*) filter (where a.mark = 'absent')::int,
         coalesce(array_agg(ll.lesson || coalesce(', ' || ll.from_ref, '') || coalesce(' to ' || ll.to_ref, '')
                            order by cs.starts_at) filter (where ll.lesson is not null), '{}'),
         round(avg(dr.recitation), 1),
         round(avg(dr.focus), 1)
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  left join public.attendance a on a.session_id = cs.id and a.attendee = 'student'
  left join public.lesson_logs ll on ll.session_id = cs.id
  left join public.daily_reports dr on dr.session_id = cs.id
  where e.student_id = p_student_id
    and cs.starts_at >= p_week_start::timestamp at time zone 'UTC'
    and cs.starts_at < (p_week_start + 7)::timestamp at time zone 'UTC'
    and cs.starts_at < now()
    and cs.status not in ('cancelled', 'rescheduled')
$$;

create or replace function public.send_weekly_report(p_student_id uuid, p_week_start date, p_summary text, p_next_target text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_name text; v_parent uuid; v_learner uuid; st record;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and exists (
            select 1 from public.enrollments e join public.teams t on t.id = e.team_id
            where e.student_id = p_student_id and e.status in ('active', 'paused') and t.qc_id = auth.uid()))) then
    raise exception 'only the learner''s QC sends the weekly report' using errcode = '42501';
  end if;
  if extract(isodow from p_week_start) <> 1 then
    raise exception 'a week starts on Monday' using errcode = '22023';
  end if;
  if coalesce(trim(p_summary), '') = '' then
    raise exception 'write a short summary for the family' using errcode = '22023';
  end if;
  select * into st from public.weekly_report_stats(p_student_id, p_week_start);
  insert into public.weekly_reports (student_id, week_start, classes_held, attended, late, absent, covered,
                                     avg_recitation, avg_focus, summary, next_target, sent_by, sent_at)
  values (p_student_id, p_week_start, st.classes_held, st.attended, st.late, st.absent, st.covered,
          st.avg_recitation, st.avg_focus, trim(p_summary), nullif(trim(p_next_target), ''), auth.uid(), now())
  on conflict (student_id, week_start) do update set
    classes_held = excluded.classes_held, attended = excluded.attended, late = excluded.late,
    absent = excluded.absent, covered = excluded.covered, avg_recitation = excluded.avg_recitation,
    avg_focus = excluded.avg_focus, summary = excluded.summary, next_target = excluded.next_target,
    sent_by = excluded.sent_by, sent_at = now(), read_at = null
  returning id into v_id;

  select s.full_name, f.parent_id, s.user_id into v_name, v_parent, v_learner
  from public.students s join public.families f on f.id = s.family_id where s.id = p_student_id;
  perform private.notify(x, 'weekly_report', 'Weekly report for ' || v_name,
                         st.attended || ' of ' || st.classes_held || ' classes attended this week.',
                         jsonb_build_object('weekly_report_id', v_id))
  from unnest(array[v_parent, v_learner]) x where x is not null;
  return v_id;
end $$;

create or replace function public.mark_weekly_report_read(p_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.weekly_reports set read_at = coalesce(read_at, now())
   where id = p_id and sent_at is not null
     and student_id in (select id from public.students
                        where family_id = private.my_family_id() or id = private.my_student_id())
$$;

create view public.weekly_report_list with (security_invoker = true) as
select w.id, w.student_id, s.full_name as student_name, s.course, w.week_start, w.classes_held, w.attended,
       w.late, w.absent, w.covered, w.avg_recitation, w.avg_focus, w.summary, w.next_target, w.sent_at, w.read_at,
       (select p.full_name from public.profiles p where p.id = w.sent_by) as sent_by_name
from public.weekly_reports w
join public.students s on s.id = w.student_id;

-- ---------------------------------------------------------------- complaints
-- Three levels: 1 the team's QC, 2 a Coordinator, 3 the Admin. Each level has
-- a deadline; a complaint not resolved in time moves up a level by itself.
alter table public.requests
  add column category text not null default 'other'
    check (category in ('teacher', 'qc', 'timing', 'technical', 'billing', 'other')),
  add column priority text not null default 'normal' check (priority in ('low', 'normal', 'high', 'urgent')),
  add column level smallint not null default 1 check (level between 1 and 3),
  add column acknowledged_at timestamptz,
  add column due_at timestamptz,
  add column reopened_count smallint not null default 0;

create table public.request_events (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.requests (id) on delete cascade,
  actor_id uuid references public.profiles (id) on delete set null,
  action text not null check (action in ('raised', 'acknowledged', 'replied', 'note', 'priority',
                                         'escalated', 'auto_escalated', 'resolved', 'rejected', 'reopened')),
  note text,
  public boolean not null default false,
  created_at timestamptz not null default now()
);
create index on public.request_events (request_id, created_at);
alter table public.request_events enable row level security;
create policy "see request timeline" on public.request_events for select to authenticated
  using (exists (select 1 from public.requests r where r.id = request_id and private.can_see_family(r.family_id))
         and (public or private.my_role() not in ('parent', 'learner')));

create or replace function private.complaint_due(p_priority text)
returns timestamptz language sql stable security definer set search_path = '' as $$
  select now() + make_interval(hours => private.setting_int('complaint_resolve_hours', 48))
               * case p_priority when 'urgent' then 0.25 when 'high' then 0.5 when 'low' then 2 else 1 end
$$;

create or replace function private.request_raised()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_when = 'BEFORE' then
    if new.type = 'complaint' and new.due_at is null then
      new.due_at := private.complaint_due(new.priority);
    end if;
    return new;
  end if;
  insert into public.request_events (request_id, actor_id, action, note, public)
  values (new.id, auth.uid(), 'raised', new.details, true);
  return new;
end $$;
create trigger requests_due before insert on public.requests
  for each row execute function private.request_raised();
create trigger requests_raised after insert on public.requests
  for each row execute function private.request_raised();

-- Who works a complaint at each level.
create or replace function private.notify_level(p_request_id uuid, p_level int, p_title text, p_body text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_level = 1 then
    perform private.notify(t.qc_id, 'complaint', p_title, p_body, jsonb_build_object('request_id', p_request_id))
    from public.requests r
    join public.enrollments e on e.student_id = r.student_id and e.status in ('active', 'paused')
    join public.teams t on t.id = e.team_id
    where r.id = p_request_id;
  else
    perform private.notify(p.id, 'complaint', p_title, p_body, jsonb_build_object('request_id', p_request_id))
    from public.profiles p where p.role = case when p_level = 2 then 'coordinator'::public.app_role else 'admin'::public.app_role end;
  end if;
end $$;

create or replace function private.notify_family(p_request_id uuid, p_title text, p_body text)
returns void language sql security definer set search_path = '' as $$
  select private.notify(f.parent_id, 'request_update', p_title, p_body, jsonb_build_object('request_id', p_request_id))
  from public.requests r join public.families f on f.id = r.family_id where r.id = p_request_id
$$;

drop function public.raise_complaint(uuid, text, uuid);
create function public.raise_complaint(p_student_id uuid, p_details text, p_session_id uuid default null,
                                       p_category text default 'other')
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_family uuid; v_id uuid;
begin
  select s.family_id into v_family from public.students s where s.id = p_student_id;
  if v_family is null or v_family is distinct from private.my_family_id() then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  if coalesce(trim(p_details), '') = '' then
    raise exception 'describe the problem' using errcode = '22023';
  end if;
  -- A complaint about the QC goes straight to a Coordinator.
  insert into public.requests (family_id, student_id, session_id, type, details, category, level)
  values (v_family, p_student_id, p_session_id, 'complaint', trim(p_details), coalesce(p_category, 'other'),
          case when p_category = 'qc' then 2 else 1 end)
  returning id into v_id;
  perform private.notify_level(v_id, case when p_category = 'qc' then 2 else 1 end,
                               'New complaint', 'A family raised a complaint.');
  return v_id;
end $$;

-- One action on a complaint by QC, Coordinator or Admin:
--   acknowledge, reply (family sees it), note (staff only), priority,
--   escalate (reason needed), resolve or reject (answer needed).
create or replace function public.request_action(p_request_id uuid, p_action text, p_note text default null,
                                                 p_priority text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r public.requests;
  v_role public.app_role := private.my_role();
  v_rank int := case private.my_role() when 'qc' then 1 when 'coordinator' then 2 when 'admin' then 3 else 0 end;
  v_note text := nullif(trim(p_note), '');
begin
  select * into r from public.requests where id = p_request_id for update;
  if not found or v_rank = 0 or not private.can_see_family(r.family_id) then
    raise exception 'only QC or office staff handle complaints' using errcode = '42501';
  end if;
  if r.status in ('resolved', 'rejected') then
    raise exception 'this complaint is closed' using errcode = '22023';
  end if;
  if p_action in ('resolve', 'reject', 'escalate', 'priority', 'acknowledge') and v_rank < r.level then
    raise exception 'this complaint is with the % now', case r.level when 2 then 'Coordinator' else 'Admin' end
      using errcode = '42501';
  end if;

  case p_action
  when 'acknowledge' then
    update public.requests set status = 'in_progress', acknowledged_at = coalesce(acknowledged_at, now()), handled_by = auth.uid()
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), 'acknowledged', coalesce(v_note, 'We have received your complaint and are looking into it.'), true);
    perform private.notify_family(r.id, 'We are looking into it', coalesce(v_note, 'We have received your complaint.'));
  when 'reply' then
    if v_note is null then raise exception 'write a reply' using errcode = '22023'; end if;
    update public.requests set status = case when status = 'open' then 'in_progress' else status end,
                               acknowledged_at = coalesce(acknowledged_at, now())
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public) values (r.id, auth.uid(), 'replied', v_note, true);
    perform private.notify_family(r.id, 'Reply about your complaint', v_note);
  when 'note' then
    if v_note is null then raise exception 'write a note' using errcode = '22023'; end if;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'note', v_note);
  when 'priority' then
    if p_priority not in ('low', 'normal', 'high', 'urgent') then
      raise exception 'priority is low, normal, high or urgent' using errcode = '22023';
    end if;
    update public.requests set priority = p_priority, due_at = private.complaint_due(p_priority) where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'priority', p_priority);
  when 'escalate' then
    if v_note is null then raise exception 'say why it needs escalating' using errcode = '22023'; end if;
    if r.level >= 3 then raise exception 'already with the Admin' using errcode = '22023'; end if;
    update public.requests set level = r.level + 1, status = 'escalated', due_at = private.complaint_due(r.priority)
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'escalated', v_note);
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), 'escalated', 'Passed to our senior team.', true);
    perform private.notify_level(r.id, r.level + 1, 'Complaint escalated to you', v_note);
  when 'resolve', 'reject' then
    if v_note is null then raise exception 'write the answer for the family' using errcode = '22023'; end if;
    update public.requests
       set status = case when p_action = 'resolve' then 'resolved'::public.request_status else 'rejected'::public.request_status end,
           resolution = v_note, resolved_at = now(), handled_by = auth.uid(),
           acknowledged_at = coalesce(acknowledged_at, now())
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), case when p_action = 'resolve' then 'resolved' else 'rejected' end, v_note, true);
    perform private.notify_family(r.id, case when p_action = 'resolve' then 'Complaint resolved' else 'About your complaint' end, v_note);
  else
    raise exception 'unknown action %', p_action using errcode = '22023';
  end case;
end $$;

-- The family is not happy with the answer: the complaint opens again, one
-- level higher, within the reopen window.
create or replace function public.reopen_request(p_request_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.requests; v_level int;
begin
  select * into r from public.requests where id = p_request_id for update;
  if not found or r.family_id is distinct from private.my_family_id() then
    raise exception 'not your complaint' using errcode = '42501';
  end if;
  if r.status not in ('resolved', 'rejected')
     or r.resolved_at < now() - make_interval(days => private.setting_int('complaint_reopen_days', 7)) then
    raise exception 'this complaint can no longer be reopened' using errcode = '22023';
  end if;
  if coalesce(trim(p_reason), '') = '' then
    raise exception 'say what is still wrong' using errcode = '22023';
  end if;
  v_level := least(r.level + 1, 3);
  update public.requests
     set status = 'escalated', level = v_level, resolved_at = null, reopened_count = reopened_count + 1,
         due_at = private.complaint_due(r.priority)
   where id = r.id;
  insert into public.request_events (request_id, actor_id, action, note, public)
  values (r.id, auth.uid(), 'reopened', trim(p_reason), true);
  perform private.notify_level(r.id, v_level, 'Complaint reopened by the family', trim(p_reason));
end $$;

-- Runs every 15 minutes: complaints past their deadline move up a level.
create or replace function public.escalate_overdue_requests()
returns int language plpgsql security definer set search_path = '' as $$
declare r record; n int := 0;
begin
  for r in select id, level, priority from public.requests
           where type = 'complaint' and status in ('open', 'in_progress', 'escalated')
             and level < 3 and due_at < now()
           for update skip locked loop
    update public.requests set level = r.level + 1, status = 'escalated', due_at = private.complaint_due(r.priority)
     where id = r.id;
    insert into public.request_events (request_id, action, note)
    values (r.id, 'auto_escalated', 'Not resolved in time, moved up a level.');
    perform private.notify_level(r.id, r.level + 1, 'Overdue complaint escalated to you', 'Not resolved in time.');
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace view public.request_inbox with (security_invoker = true) as
select r.id, r.type, r.status, r.details, r.resolution, r.created_at, r.resolved_at,
       s.full_name as student_name, r.student_id, r.session_id,
       r.category, r.priority, r.level, r.acknowledged_at, r.due_at, r.reopened_count
from public.requests r
left join public.students s on s.id = r.student_id;

-- ---------------------------------------------------------------- grants and jobs
do $$
declare f text;
begin
  foreach f in array array[
    'public.record_attendance(uuid, public.attendee_type, public.attendance_mark, timestamptz, timestamptz)',
    'public.attendance_month_status(date)', 'public.submit_attendance_month(uuid, date)',
    'public.reopen_attendance_month(uuid, date)',
    'public.send_class_report(uuid, text, int, int, int, int, text)',
    'public.save_assessment(uuid, jsonb, public.course, text, text, text, text, text, boolean)',
    'public.mark_assessment_read(uuid)',
    'public.weekly_report_stats(uuid, date)', 'public.send_weekly_report(uuid, date, text, text)',
    'public.mark_weekly_report_read(uuid)',
    'public.raise_complaint(uuid, text, uuid, text)', 'public.request_action(uuid, text, text, text)',
    'public.reopen_request(uuid, text)', 'public.mark_chat_read(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function public.escalate_overdue_requests() from public, anon, authenticated;
grant execute on function public.escalate_overdue_requests() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('escalate-overdue-complaints', '*/15 * * * *',
      $job$select public.escalate_overdue_requests()$job$);
  end if;
end $$;
