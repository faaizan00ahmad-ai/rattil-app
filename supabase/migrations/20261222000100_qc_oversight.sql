-- Admin and Coordinator oversight of the QCs: a live class monitor, a QC
-- scorecard, reminders to a QC, and payroll that waits for every team's
-- attendance sheet.

insert into public.app_settings (key, value) values
  ('report_due_hours', '12'),
  ('late_start_minutes', '5')
on conflict (key) do nothing;

-- Every class in a time range, across all teams, with what the QC has done
-- for it so far. Office only.
create or replace function public.class_monitor(p_from timestamptz, p_to timestamptz)
returns table (
  session_id uuid, starts_at timestamptz, ends_at timestamptz, status public.session_status, is_assessment boolean,
  student_id uuid, student_name text, course public.course,
  team_id uuid, team_name text, teacher_name text, qc_id uuid, qc_name text,
  meet_url text, meet_url_set_at timestamptz, student_mark public.attendance_mark, teacher_mark public.attendance_mark,
  report_sent_at timestamptz, assessment_sent_at timestamptz
) language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office sees every class' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
         s.id, s.full_name, s.course,
         t.id, t.name, tp.full_name, t.qc_id, qp.full_name,
         cs.meet_url, cs.meet_url_set_at,
         (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student'),
         (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher'),
         dr.sent_at, asm.sent_at
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.teams t on t.id = cs.team_id
  left join public.profiles tp on tp.id = t.teacher_id
  left join public.profiles qp on qp.id = t.qc_id
  left join public.daily_reports dr on dr.session_id = cs.id
  left join public.assessments asm on asm.session_id = cs.id
  where cs.starts_at >= p_from and cs.starts_at < p_to
    and cs.status not in ('cancelled', 'rescheduled')
  order by cs.starts_at, t.name;
end $$;

-- One row per team (its QC) for a period: how the QC is doing.
--   started_on_time: Meet link set no later than late_start_minutes after the start
--   reports_on_time: daily report sent within report_due_hours of the end
--   reports_overdue: past that deadline and still not sent
create or replace function public.qc_scorecard(p_from date, p_to date)
returns table (
  team_id uuid, team_name text, qc_id uuid, qc_name text,
  classes int, started_on_time int, started_late int, not_started int,
  attendance_marked int, reports_sent int, reports_on_time int, reports_overdue int,
  assessments_pending int, learners int, weekly_sent int,
  complaints_open int, complaints_overdue int, sheet_submitted_at timestamptz
) language plpgsql stable security definer set search_path = '' as $$
declare
  v_late interval := make_interval(mins => private.setting_int('late_start_minutes', 5));
  v_due interval := make_interval(hours => private.setting_int('report_due_hours', 12));
  v_from timestamptz := p_from::timestamp at time zone 'UTC';
  v_to timestamptz := (p_to + 1)::timestamp at time zone 'UTC';
begin
  if not private.is_office() then
    raise exception 'only the office sees QC scorecards' using errcode = '42501';
  end if;
  return query
  with c as (
    select cs.team_id, cs.id, cs.starts_at, cs.ends_at, cs.is_assessment, cs.meet_url_set_at,
           (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as mark,
           dr.sent_at as report_at, asm.sent_at as assessment_at
    from public.class_sessions cs
    left join public.daily_reports dr on dr.session_id = cs.id
    left join public.assessments asm on asm.session_id = cs.id
    where cs.starts_at >= v_from and cs.starts_at < v_to and cs.starts_at < now()
      and cs.status not in ('cancelled', 'rescheduled')
  )
  select t.id, t.name, t.qc_id, qp.full_name,
         (select count(*) from c where c.team_id = t.id)::int,
         (select count(*) from c where c.team_id = t.id and c.meet_url_set_at <= c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id and c.meet_url_set_at > c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id and c.meet_url_set_at is null)::int,
         (select count(*) from c where c.team_id = t.id and c.mark is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at <= c.ends_at + v_due)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is null
                                    and c.ends_at + v_due < now())::int,
         (select count(*) from c where c.team_id = t.id and c.is_assessment and c.assessment_at is null and c.ends_at < now())::int,
         (select count(*) from public.enrollments e where e.team_id = t.id and e.status in ('active', 'paused'))::int,
         (select count(*) from public.weekly_reports w
           join public.enrollments e on e.student_id = w.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where w.week_start between p_from - 6 and p_to and w.sent_at is not null)::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected'))::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected') and r.due_at < now())::int,
         (select am.submitted_at from public.attendance_months am
           where am.team_id = t.id and am.month = date_trunc('month', p_from)::date)
  from public.teams t
  left join public.profiles qp on qp.id = t.qc_id
  order by t.name;
end $$;

-- The office reminds a team's QC (late start, report overdue, sheet missing).
create or replace function public.nudge_qc(p_team_id uuid, p_message text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_qc uuid;
begin
  if not private.is_office() then
    raise exception 'only the office sends reminders' using errcode = '42501';
  end if;
  if coalesce(trim(p_message), '') = '' then
    raise exception 'write the reminder' using errcode = '22023';
  end if;
  select qc_id into v_qc from public.teams where id = p_team_id;
  if v_qc is null then
    raise exception 'team not found' using errcode = 'P0002';
  end if;
  perform private.notify(v_qc, 'reminder', 'Reminder from the office', trim(p_message),
                         jsonb_build_object('team_id', p_team_id, 'from', auth.uid()));
end $$;

-- Payroll is approved once every team with classes that month has submitted
-- its attendance sheet. The Admin can approve anyway (p_force).
drop function public.approve_payroll(date);
create function public.approve_payroll(p_month date, p_force boolean default false)
returns void language plpgsql security invoker set search_path = '' as $$
declare v_missing text;
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  select string_agg(team_name, ', ' order by team_name) into v_missing
  from public.attendance_month_status(p_month) where classes > 0 and submitted_at is null;
  if v_missing is not null and not p_force then
    raise exception 'attendance not submitted yet: %', v_missing using errcode = '22023';
  end if;
  update public.payroll_runs set status = 'approved', approved_by = auth.uid(), approved_at = now()
   where month = date_trunc('month', p_month)::date and status = 'draft';
  if not found then
    raise exception 'no draft payroll for that month' using errcode = 'P0002';
  end if;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.class_monitor(timestamptz, timestamptz)', 'public.qc_scorecard(date, date)',
    'public.nudge_qc(uuid, text)', 'public.approve_payroll(date, boolean)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
