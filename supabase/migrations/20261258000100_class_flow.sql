-- Batch 1, class flow (UX backlog B-124, B-130, B-038, B-133, B-131, B-134).
--
-- * learner_home_zones: the family's time zone for the staff's class cards.
-- * check_in: a Teacher who joins a class has accepted it.
-- * class_alerts: one row per class and alert, so a job or a reminder is
--   sent once (or once every 5 minutes for reminders).
-- * alert_late_classes: the Coordinator hears about a class the QC has not
--   started (late_start_minutes) and a Teacher who has not joined
--   (late_after_minutes). Runs every minute.
-- * remind_qc: a waiting Teacher reminds the QC (from the start time).
-- * remind_teacher_remarks: the QC asks the Teacher for missing remarks.
-- * send_daily_report: refuses a class that has not ended yet.

-- ---------------------------------------------------------------- B-124
create or replace function public.learner_home_zones(p_student_ids uuid[])
returns table (student_id uuid, timezone text)
language sql stable security definer set search_path = '' as $$
  select s.id, p.timezone
  from public.students s
  join public.families f on f.id = s.family_id
  join public.profiles p on p.id = f.parent_id
  where s.id = any (p_student_ids) and private.can_see_student(s.id)
$$;

-- ---------------------------------------------------------------- B-130
-- As in 20261222000200_teacher_workspace, and the Teacher's join accepts.
create or replace function public.check_in(p_session_id uuid)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare
  v_role text;
  v_at timestamptz;
  cs record;
begin
  if not private.can_see_session(p_session_id) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select c.starts_at, c.ends_at, t.teacher_id, t.qc_id, s.user_id as learner_id
    into cs
  from public.class_sessions c
  join public.teams t on t.id = c.team_id
  join public.enrollments e on e.id = c.enrollment_id
  join public.students s on s.id = e.student_id
  where c.id = p_session_id;
  if now() < cs.starts_at - interval '15 minutes' or now() > cs.ends_at + interval '30 minutes' then
    return null;
  end if;
  v_role := case
    when auth.uid() = cs.teacher_id then 'teacher'
    when auth.uid() = cs.qc_id then 'qc'
    when auth.uid() = cs.learner_id then 'learner'
    when private.is_office() then 'office'
    else 'parent' end;
  insert into public.class_checkins (session_id, user_id, role)
  values (p_session_id, auth.uid(), v_role)
  on conflict (session_id, user_id) do update set last_joined_at = now(), joins = public.class_checkins.joins + 1
  returning first_joined_at into v_at;
  if v_role = 'teacher' then
    update public.class_sessions set teacher_accepted_at = coalesce(teacher_accepted_at, now())
     where id = p_session_id and status not in ('cancelled', 'rescheduled');
  end if;
  return v_at;
end $$;

-- ---------------------------------------------------------------- alerts
create table public.class_alerts (
  session_id uuid not null references public.class_sessions (id) on delete cascade,
  kind text not null check (kind in ('late_start', 'teacher_not_joined', 'teacher_waiting', 'remarks_missing')),
  sent_at timestamptz not null default now(),
  primary key (session_id, kind)
);
alter table public.class_alerts enable row level security;
create policy "office and the class's staff see alerts" on public.class_alerts for select to authenticated
  using (private.works_session(session_id));
revoke all on public.class_alerts from anon;
grant select on public.class_alerts to authenticated;

-- B-133 and B-038: one notice per class to every Coordinator.
create or replace function public.alert_late_classes()
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_late interval := make_interval(mins => private.setting_int('late_start_minutes', 5));
  v_teacher interval := make_interval(mins => private.setting_int('late_after_minutes', 10));
  r record;
  n int := 0;
begin
  for r in
    select cs.id, cs.starts_at, s.full_name as student, t.name as team, qp.full_name as qc, tp.full_name as teacher, t.teacher_id,
           private.class_started_at(cs) as started_at,
           exists (select 1 from public.class_checkins c where c.session_id = cs.id and c.user_id = t.teacher_id) as teacher_in
    from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    join public.teams t on t.id = cs.team_id
    left join public.profiles qp on qp.id = t.qc_id
    left join public.profiles tp on tp.id = t.teacher_id
    where cs.status in ('scheduled', 'live')
      and cs.starts_at <= now() and cs.ends_at > now()
  loop
    if r.started_at is null and now() >= r.starts_at + v_late then
      insert into public.class_alerts (session_id, kind) values (r.id, 'late_start') on conflict do nothing;
      if found then
        perform private.notify(p.id, 'late_start', 'Late start: ' || r.student || '''s class',
                               coalesce(r.qc, 'The QC') || ' has not started it (' || r.team || ', '
                               || extract(epoch from now() - r.starts_at)::int / 60 || ' min). Send a cover QC.',
                               jsonb_build_object('session_id', r.id, 'route', '/coordinator'))
        from public.profiles p where p.role = 'coordinator';
        n := n + 1;
      end if;
    end if;
    if not r.teacher_in and r.teacher_id is not null and now() >= r.starts_at + v_teacher then
      insert into public.class_alerts (session_id, kind) values (r.id, 'teacher_not_joined') on conflict do nothing;
      if found then
        perform private.notify(p.id, 'teacher_not_joined', 'Teacher not in ' || r.student || '''s class',
                               coalesce(r.teacher, 'The Teacher') || ' has not joined (' || r.team || ').',
                               jsonb_build_object('session_id', r.id, 'route', '/coordinator'))
        from public.profiles p where p.role = 'coordinator';
        n := n + 1;
      end if;
    end if;
  end loop;
  return n;
end $$;
revoke execute on function public.alert_late_classes() from public, anon, authenticated;
grant execute on function public.alert_late_classes() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('alert-late-classes', '* * * * *', $job$select public.alert_late_classes()$job$);
  end if;
end $$;

-- Sends a reminder at most once every 5 minutes per class and kind.
-- Returns false when one was sent less than 5 minutes ago.
create or replace function private.claim_reminder(p_session_id uuid, p_kind text)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  insert into public.class_alerts (session_id, kind) values (p_session_id, p_kind)
  on conflict (session_id, kind) do update set sent_at = now()
   where public.class_alerts.sent_at < now() - interval '5 minutes';
  return found;
end $$;
revoke execute on function private.claim_reminder(uuid, text) from public, anon;

-- ---------------------------------------------------------------- B-131
create or replace function public.remind_qc(p_session_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  select cs.starts_at, cs.ends_at, cs.status, t.teacher_id, t.qc_id, tp.full_name as teacher, s.full_name as student,
         private.class_started_at(cs) as started_at
    into r
  from public.class_sessions cs
  join public.teams t on t.id = cs.team_id
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  left join public.profiles tp on tp.id = t.teacher_id
  where cs.id = p_session_id;
  if r.teacher_id is distinct from auth.uid() then
    raise exception 'only this class''s Teacher can remind the QC' using errcode = '42501';
  end if;
  if r.status not in ('scheduled', 'live') or now() > r.ends_at then
    raise exception 'this class is over' using errcode = '22023';
  end if;
  if now() < r.starts_at then
    raise exception 'you can remind the QC from the start time' using errcode = '22023';
  end if;
  if r.started_at is not null then
    raise exception 'the QC has started this class: tap Join class' using errcode = '22023';
  end if;
  if not private.claim_reminder(p_session_id, 'teacher_waiting') then
    return false;
  end if;
  perform private.notify(r.qc_id, 'teacher_waiting', coalesce(r.teacher, 'Your Teacher') || ' is waiting for ' || r.student || '''s class',
                         'Start the class so everyone can join.', jsonb_build_object('session_id', p_session_id, 'route', '/qc'));
  return true;
end $$;

-- ---------------------------------------------------------------- B-134
create or replace function public.remind_teacher_remarks(p_session_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  select t.teacher_id, t.qc_id, s.full_name as student
    into r
  from public.class_sessions cs
  join public.teams t on t.id = cs.team_id
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  where cs.id = p_session_id;
  if r.qc_id is distinct from auth.uid() and not private.is_office() then
    raise exception 'only this class''s QC can remind the Teacher' using errcode = '42501';
  end if;
  if r.teacher_id is null then
    raise exception 'this class has no Teacher' using errcode = '22023';
  end if;
  if not private.claim_reminder(p_session_id, 'remarks_missing') then
    return false;
  end if;
  perform private.notify(r.teacher_id, 'remarks_missing', 'Please write remarks for ' || r.student || '''s class',
                         'The QC is waiting for them to send the daily report.',
                         jsonb_build_object('session_id', p_session_id, 'route', '/teacher'));
  return true;
end $$;

-- As in 20261223000200_class_and_report_writes, and only after the class.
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
  select ends_at into v_ends from public.class_sessions where id = p_session_id;
  if v_ends > now() then
    raise exception 'the class has not ended yet: send the report after %', to_char(v_ends, 'HH24:MI "UTC"')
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

do $$
declare f text;
begin
  foreach f in array array[
    'public.learner_home_zones(uuid[])', 'public.check_in(uuid)', 'public.remind_qc(uuid)',
    'public.remind_teacher_remarks(uuid)', 'public.send_daily_report(uuid, text, int)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
