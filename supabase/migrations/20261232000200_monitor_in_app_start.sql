-- B-067 follow-up: the office's class monitor and QC scorecard count an
-- in-app class as started. Before, "started" meant "has a Meet link", so a
-- class the QC started in the app showed as a late start.
--
-- class_sessions.in_app_started_at: when the QC first started the class in
-- the app (start_in_app_class). Not granted to families or staff: only the
-- office reads it, through the security-definer functions below.

alter table public.class_sessions add column in_app_started_at timestamptz;

-- In-app classes already live before this migration: started at their start.
update public.class_sessions set in_app_started_at = starts_at
 where video_provider = 'livekit' and status = 'live' and in_app_started_at is null;

-- When a class was started, whichever way: the in-app start for an in-app
-- class, else the time the Meet link was set.
create or replace function private.class_started_at(cs public.class_sessions)
returns timestamptz language sql stable security definer set search_path = '' as $$
  select case when cs.video_provider = 'livekit' and cs.in_app_started_at is not null
              then cs.in_app_started_at else cs.meet_url_set_at end
$$;
revoke execute on function private.class_started_at(public.class_sessions) from public, anon;

-- ---------------------------------------------------------------- start in the app
-- As in 20261232000100_video_options, and the first start time is kept.
create or replace function public.start_in_app_class(p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then
    raise exception 'no such class' using errcode = 'P0002';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  if auth.uid() is distinct from v_team.qc_id and not private.is_office() then
    raise exception 'only the class''s QC can start the class' using errcode = '42501';
  end if;
  if not private.video_on('livekit') then
    raise exception 'In-app video is switched off. Start the class on Google Meet instead.' using errcode = '22023';
  end if;
  if v_cs.status not in ('scheduled', 'live') then
    raise exception 'this class is %', v_cs.status using errcode = '22023';
  end if;
  if now() > v_cs.ends_at then
    raise exception 'this class has ended' using errcode = '22023';
  end if;
  if now() < v_cs.starts_at - interval '30 minutes' then
    raise exception 'the class room can be started from 30 minutes before the class' using errcode = '22023';
  end if;

  update public.class_sessions
     set video_provider = 'livekit', status = 'live', video_room = 'session-' || p_session_id,
         in_app_started_at = coalesce(in_app_started_at, now())
   where id = p_session_id;

  perform private.notify(who.user_id, 'class_link', s.full_name || '''s class has started',
                         'Tap Join class to open the class room in the app.',
                         jsonb_build_object('session_id', p_session_id, 'route', '/' || who.area))
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  cross join lateral (values (f.parent_id, 'parent'), (s.user_id, 'learner'), (v_team.teacher_id, 'teacher')) as who(user_id, area)
  where e.id = v_cs.enrollment_id and who.user_id is not null;
end $$;

-- ---------------------------------------------------------------- monitor
-- As in 20261222000200_teacher_workspace, plus how the class runs
-- (provider), whether it was started (a Meet link for a Meet class; started
-- in the app for an in-app class) and when.
drop function if exists public.class_monitor(timestamptz, timestamptz);
create function public.class_monitor(p_from timestamptz, p_to timestamptz)
returns table (
  session_id uuid, starts_at timestamptz, ends_at timestamptz, status public.session_status, is_assessment boolean,
  student_id uuid, student_name text, course public.course,
  team_id uuid, team_name text, teacher_name text, qc_id uuid, qc_name text,
  meet_url text, meet_url_set_at timestamptz, student_mark public.attendance_mark, teacher_mark public.attendance_mark,
  report_sent_at timestamptz, assessment_sent_at timestamptz,
  teacher_accepted_at timestamptz, teacher_checkin_at timestamptz, student_checkin_at timestamptz,
  provider text, started boolean, started_at timestamptz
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
         dr.sent_at, asm.sent_at,
         cs.teacher_accepted_at,
         (select min(ci.first_joined_at) from public.class_checkins ci where ci.session_id = cs.id and ci.role = 'teacher'),
         (select min(ci.first_joined_at) from public.class_checkins ci where ci.session_id = cs.id and ci.role in ('learner', 'parent')),
         p.provider,
         case when p.provider = 'livekit' then cs.status = 'live' or cs.in_app_started_at is not null
              else cs.meet_url is not null end,
         private.class_started_at(cs)
  from public.class_sessions cs
  cross join lateral (select private.class_provider(cs.id) as provider) p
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

-- ---------------------------------------------------------------- scorecard
-- As in 20261222000100_qc_oversight, with the start time from either way.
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
    select cs.team_id, cs.id, cs.starts_at, cs.ends_at, cs.is_assessment,
           private.class_started_at(cs) as started_at,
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
         (select count(*) from c where c.team_id = t.id and c.started_at <= c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id and c.started_at > c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id and c.started_at is null)::int,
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

do $$
declare f text;
begin
  foreach f in array array['public.class_monitor(timestamptz, timestamptz)', 'public.qc_scorecard(date, date)',
                           'public.start_in_app_class(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
