-- Phase 3: lesson log, attendance, daily and monthly reports.

-- In-app notifications are written by trusted SQL only.
create or replace function private.notify(p_user_id uuid, p_kind text, p_title text, p_body text, p_data jsonb default '{}')
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, kind, title, body, data)
  values (p_user_id, p_kind, p_title, p_body, coalesce(p_data, '{}'))
$$;

-- Teacher (or QC) writes or updates the lesson log for a class.
create or replace function public.save_lesson_log(
  p_session_id uuid, p_lesson text, p_from_ref text, p_to_ref text,
  p_mistakes text, p_homework text, p_teacher_notes text
) returns void language plpgsql security invoker set search_path = '' as $$
declare v_course public.course;
begin
  if not private.works_session(p_session_id) then
    raise exception 'only this class''s Teacher or QC can log the lesson' using errcode = '42501';
  end if;
  select s.course into v_course
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  where cs.id = p_session_id;

  insert into public.lesson_logs (session_id, course, lesson, from_ref, to_ref, mistakes, homework, teacher_notes, created_by)
  values (p_session_id, v_course, nullif(trim(p_lesson), ''), nullif(trim(p_from_ref), ''), nullif(trim(p_to_ref), ''),
          nullif(trim(p_mistakes), ''), nullif(trim(p_homework), ''), nullif(trim(p_teacher_notes), ''), auth.uid())
  on conflict (session_id) do update set
    lesson = excluded.lesson, from_ref = excluded.from_ref, to_ref = excluded.to_ref,
    mistakes = excluded.mistakes, homework = excluded.homework,
    teacher_notes = excluded.teacher_notes, updated_at = now();
end $$;

-- QC (or office) marks attendance for the learner, the Teacher or the QC.
create or replace function public.mark_attendance(p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not private.works_session(p_session_id) then
    raise exception 'only this class''s team can mark attendance' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark, marked_by)
  values (p_session_id, p_attendee, p_mark, auth.uid())
  on conflict (session_id, attendee) do update set mark = excluded.mark, marked_by = excluded.marked_by;
end $$;

-- QC sends the daily report. Needs the learner's attendance; closes the class
-- (done, or missed when the learner was absent) and tells the parent.
create or replace function public.send_daily_report(p_session_id uuid, p_qc_notes text, p_minutes_taught int)
returns void language plpgsql security invoker set search_path = '' as $$
declare
  v_mark public.attendance_mark;
  v_parent uuid;
  v_student text;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC can send the report' using errcode = '42501';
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

-- One row per class with its report, log and attendance. Parents only see
-- rows whose report has been sent (daily_reports policy).
create view public.class_reports with (security_invoker = true) as
select cs.id as session_id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
       s.id as student_id, s.full_name as student_name, s.course,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_mark,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher') as teacher_mark,
       ll.lesson, ll.from_ref, ll.to_ref, ll.mistakes, ll.homework, ll.teacher_notes,
       dr.qc_notes, dr.minutes_taught, dr.sent_at, dr.read_at
from public.class_sessions cs
join public.enrollments e on e.id = cs.enrollment_id
join public.students s on s.id = e.student_id
left join public.lesson_logs ll on ll.session_id = cs.id
left join public.daily_reports dr on dr.session_id = cs.id;

-- A teacher's learners with their latest lesson.
create view public.student_progress with (security_invoker = true) as
select s.id as student_id, s.full_name, s.course, s.level, s.category, e.team_id,
       last.lesson, last.to_ref, last.homework, last.starts_at as last_class_at
from public.students s
join public.enrollments e on e.student_id = s.id and e.status in ('active', 'paused')
left join lateral (
  select ll.lesson, ll.to_ref, ll.homework, cs.starts_at
  from public.class_sessions cs
  join public.lesson_logs ll on ll.session_id = cs.id
  where cs.enrollment_id = e.id
  order by cs.starts_at desc limit 1
) last on true;

-- Month-end report per learner: attendance %, classes, lessons covered.
create or replace function public.build_monthly_reports(p_month date)
returns int language plpgsql security invoker set search_path = '' as $$
declare
  v_from timestamptz := date_trunc('month', p_month);
  v_to timestamptz := date_trunc('month', p_month) + interval '1 month';
  n int;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'only a coordinator or admin can build monthly reports' using errcode = '42501';
  end if;
  insert into public.monthly_reports (student_id, month, attendance_pct, summary, sent_at)
  select e.student_id, v_from::date,
         round(100.0 * count(*) filter (where a.mark in ('present', 'late'))
               / nullif(count(*) filter (where cs.status in ('done', 'missed')), 0), 2),
         jsonb_build_object(
           'classes_held', count(*) filter (where cs.status in ('done', 'missed')),
           'attended', count(*) filter (where a.mark in ('present', 'late')),
           'late', count(*) filter (where a.mark = 'late'),
           'first_lesson', (array_agg(ll.lesson order by cs.starts_at) filter (where ll.lesson is not null))[1],
           'last_lesson', (array_agg(ll.lesson || coalesce(' to ' || ll.to_ref, '') order by cs.starts_at desc)
                           filter (where ll.lesson is not null))[1]),
         now()
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  left join public.attendance a on a.session_id = cs.id and a.attendee = 'student'
  left join public.lesson_logs ll on ll.session_id = cs.id
  where cs.starts_at >= v_from and cs.starts_at < v_to
    and cs.status not in ('cancelled', 'rescheduled')
  group by e.student_id
  on conflict (student_id, month) do update set
    attendance_pct = excluded.attendance_pct, summary = excluded.summary, sent_at = excluded.sent_at;
  get diagnostics n = row_count;
  return n;
end $$;

revoke execute on function public.save_lesson_log(uuid, text, text, text, text, text, text) from anon;
revoke execute on function public.mark_attendance(uuid, public.attendee_type, public.attendance_mark) from anon;
revoke execute on function public.send_daily_report(uuid, text, int) from anon;
revoke execute on function public.build_monthly_reports(date) from anon;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('build-monthly-reports', '0 3 1 * *',
      $job$select public.build_monthly_reports((date_trunc('month', now()) - interval '1 month')::date)$job$);
  end if;
end $$;
