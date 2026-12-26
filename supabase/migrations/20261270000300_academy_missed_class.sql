-- R4-11 (B-037): a class the academy misses gives a makeup and tells the family.
--
-- When the academy fails to run a class the family paid for, they now get one
-- makeup credit (a Coordinator books it within 7 days) and a plain apology:
-- 1. cancel_by_academy: the office (Coordinator or Admin) cancels a class
--    that has not ended. Reason academy_cancelled.
-- 2. mark_academy_missed (every 10 minutes, beside mark_no_shows): a class
--    still scheduled after its end that was never started (no Meet link, not
--    started in the app) becomes missed. Reason academy_missed. The
--    Coordinators get one notice.
-- 3. record_attendance / mark_attendance: the QC marks the Teacher absent or
--    excused. Reason academy_teacher_absent. The Teacher's pay rule does not
--    change (the mark still counts as an absence or an excused class).
-- No new session_status value (dist/rattil_database.sql installs in one
-- transaction): an office cancel is 'cancelled' and a never-started class is
-- 'missed'; the credit's reason (academy_*) tells them apart.
-- class_cancel_outcomes returns 'academy' for these classes; payroll does not
-- count them as taught and the cooling-off refund does not count them as
-- taken. The late-start alert no longer says "Send a cover QC" (there is no
-- cover yet: B-036).

-- ---------------------------------------------------------------- one academy credit per class
create unique index if not exists makeup_credits_one_academy
  on public.makeup_credits (source_session_id) where starts_with(reason, 'academy_');

-- True when the academy owes the family a makeup for this class.
create or replace function private.academy_missed(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.makeup_credits mc
                  where mc.source_session_id = p_session_id and starts_with(mc.reason, 'academy_'))
$$;

-- Adds the class's one academy credit (7 days) and tells the family (the
-- parent and the learner's own login), with the time in the family's zone.
-- Returns false when the class already has one (nothing is sent again).
create or replace function private.give_academy_makeup(p_session_id uuid, p_reason text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_id uuid;
  v_name text;
  v_family uuid;
  v_parent uuid;
  v_learner uuid;
  v_when text;
begin
  select * into v_s from public.class_sessions where id = p_session_id;
  if v_s.id is null then
    return false;
  end if;
  insert into public.makeup_credits (enrollment_id, source_session_id, reason, expires_at)
  values (v_s.enrollment_id, p_session_id, p_reason, now() + interval '7 days')
  on conflict (source_session_id) where starts_with(reason, 'academy_') do nothing
  returning id into v_id;
  if v_id is null then
    return false;
  end if;

  select s.full_name, s.family_id, f.parent_id, s.user_id into v_name, v_family, v_parent, v_learner
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where e.id = v_s.enrollment_id;
  v_when := to_char(v_s.starts_at at time zone coalesce(private.family_timezone(v_family), 'Europe/London'),
                    'Dy FMDD Mon, FMHH12:MI AM');
  perform private.notify(u, 'academy_makeup',
    case when p_reason = 'academy_cancelled' then 'Class cancelled by the academy' else 'Class missed by the academy' end,
    v_name || '''s class on ' || v_when
      || case when p_reason = 'academy_cancelled' then ' is cancelled by the academy.' else ' did not run.' end
      || ' We''re sorry. A coordinator will book a free makeup class within 7 days.',
    jsonb_build_object('session_id', p_session_id, 'credit_id', v_id))
  from unnest(array[v_parent, v_learner]) u
  where u is not null;
  return true;
end $$;

revoke execute on function private.academy_missed(uuid), private.give_academy_makeup(uuid, text) from public, anon;
-- staff_month_activity runs as the caller (security_invoker), so staff need it.
grant execute on function private.academy_missed(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------- 1. the office cancels a class
create or replace function public.cancel_by_academy(p_session_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_name text;
  v_staff uuid;
begin
  if not private.is_office() then
    raise exception 'only the office cancels a class for the academy' using errcode = '42501';
  end if;
  select * into v_s from public.class_sessions where id = p_session_id for update;
  if v_s.id is null then
    raise exception 'class not found' using errcode = '22023';
  end if;
  if v_s.status not in ('scheduled', 'live') or v_s.ends_at <= now() then
    raise exception 'Only a class that has not ended can be cancelled.' using errcode = '22023';
  end if;

  update public.class_sessions set status = 'cancelled' where id = p_session_id;
  perform private.give_academy_makeup(p_session_id, 'academy_cancelled');

  select s.full_name into v_name
  from public.enrollments e join public.students s on s.id = e.student_id where e.id = v_s.enrollment_id;
  -- The class's own Teacher and QC, each with the time as they read it.
  for v_staff in
    select distinct u from unnest(array[v_s.teacher_id, v_s.qc_id]) u where u is not null
  loop
    perform private.notify(v_staff, 'class_cancelled', 'Class cancelled by the academy',
      v_name || '''s class on ' || private.time_for(v_staff, v_s.starts_at) || ' is cancelled by the academy.',
      jsonb_build_object('session_id', p_session_id, 'reason', nullif(trim(coalesce(p_reason, '')), '')));
  end loop;
end $$;

revoke execute on function public.cancel_by_academy(uuid, text) from public, anon;
grant execute on function public.cancel_by_academy(uuid, text) to authenticated, service_role;

-- ---------------------------------------------------------------- 2. a class that never started
-- Classes that ended in the last day, still scheduled, never started (no
-- Meet link, not started in the app) and with nobody marked present or
-- late. A class that started is never touched; a second run adds nothing.
create or replace function public.mark_academy_missed()
returns int language plpgsql security definer set search_path = '' as $$
declare
  r record;
  n int := 0;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  for r in
    select cs.id, s.full_name as student, t.name as team, qp.full_name as qc
    from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    join public.teams t on t.id = cs.team_id
    left join public.profiles qp on qp.id = cs.qc_id
    where cs.status = 'scheduled'
      and cs.ends_at <= now() and cs.ends_at > now() - interval '1 day'
      and cs.meet_url is null
      and private.class_started_at(cs) is null
      and not exists (select 1 from public.attendance a
                       where a.session_id = cs.id and a.mark in ('present', 'late'))
    for update of cs skip locked
  loop
    update public.class_sessions set status = 'missed' where id = r.id;
    if private.give_academy_makeup(r.id, 'academy_missed') then
      perform private.notify(p.id, 'academy_missed', 'Class did not run: ' || r.student || '''s class',
                             coalesce(r.qc, 'The QC') || ' did not start it (' || r.team || '). '
                             || 'The family has a free makeup class to book within 7 days.',
                             jsonb_build_object('session_id', r.id, 'route', '/coordinator'))
      from public.profiles p where p.role = 'coordinator';
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

revoke execute on function public.mark_academy_missed() from public, anon;
grant execute on function public.mark_academy_missed() to authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('mark-academy-missed', '*/10 * * * *', $job$select public.mark_academy_missed()$job$);
  end if;
end $$;

-- ---------------------------------------------------------------- 3. the Teacher was absent or excused
-- As in 20261270000200_attendance_month_rules, plus the family's makeup when
-- the QC marks the Teacher absent or excused (once per class).
create or replace function public.mark_attendance(p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.class_sessions cs
             where cs.id = p_session_id and now() < cs.starts_at - interval '15 minutes') then
    raise exception 'Mark attendance once the class starts.' using errcode = '22023';
  end if;
  if not private.is_class_qc(p_session_id) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark, marked_by)
  values (p_session_id, p_attendee, p_mark, auth.uid())
  on conflict (session_id, attendee) do update set mark = excluded.mark, marked_by = excluded.marked_by;
  if p_attendee = 'teacher' and p_mark in ('absent', 'excused')
     and exists (select 1 from public.class_sessions cs
                  where cs.id = p_session_id and cs.status not in ('cancelled', 'rescheduled')) then
    perform private.give_academy_makeup(p_session_id, 'academy_teacher_absent');
  end if;
end $$;

create or replace function public.record_attendance(
  p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark,
  p_joined_at timestamptz default null, p_left_at timestamptz default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.class_sessions cs
             where cs.id = p_session_id and now() < cs.starts_at - interval '15 minutes') then
    raise exception 'Mark attendance once the class starts.' using errcode = '22023';
  end if;
  if not private.is_class_qc(p_session_id) then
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
  if p_attendee = 'teacher' and p_mark in ('absent', 'excused')
     and exists (select 1 from public.class_sessions cs
                  where cs.id = p_session_id and cs.status not in ('cancelled', 'rescheduled')) then
    perform private.give_academy_makeup(p_session_id, 'academy_teacher_absent');
  end if;
end $$;

-- ---------------------------------------------------------------- the outcome staff and families see
-- As in 20261263000100_teaching_fixes, plus 'academy' for a class with an
-- academy credit (it comes first).
create or replace function public.class_cancel_outcomes(p_session_ids uuid[])
returns table (session_id uuid, outcome text)
language sql stable security definer set search_path = '' as $$
  select distinct on (x.session_id) x.session_id, x.outcome
    from (
      select mc.source_session_id as session_id, 'academy'::text as outcome, 0 as rank, mc.created_at
        from public.makeup_credits mc
       where mc.source_session_id = any(p_session_ids) and starts_with(mc.reason, 'academy_')
      union all
      select r.session_id, r.resolution, 1, r.created_at
        from public.requests r
       where r.session_id = any(p_session_ids)
         and r.type = 'cancel_class'
         and r.resolution in ('makeup_credit', 'counts_as_taken')
    ) x
   where private.can_see_session(x.session_id)
   order by x.session_id, x.rank, x.created_at desc
$$;

-- ---------------------------------------------------------------- payroll
-- As in 20261259000100_office_batch1. A class the academy owes a makeup for
-- is not taught: it is not in classes_taken or makeups. Absent and excused
-- marks count as before (the Teacher's pay rule is unchanged), so classes =
-- taken + absences + excused still holds.
create or replace view public.staff_month_activity with (security_invoker = true) as
select date_trunc('month', cs.starts_at at time zone 'UTC')::date as month, x.staff_id,
       count(*) filter (where (a.mark is null or a.mark in ('present', 'late')) and not z.academy) as classes_taken,
       count(*) filter (where a.mark = 'absent') as absences,
       count(*) filter (where (a.mark is null or a.mark in ('present', 'late')) and cs.is_makeup and not z.academy) as makeups,
       count(*) filter (where not z.academy or a.mark in ('absent', 'excused')) as classes,
       count(*) filter (where a.mark = 'excused') as excused
from public.class_sessions cs
cross join lateral (values (cs.teacher_id, 'teacher'::public.attendee_type), (cs.qc_id, 'qc'::public.attendee_type)) x(staff_id, kind)
cross join lateral (select private.academy_missed(cs.id) as academy) z
left join public.attendance a on a.session_id = cs.id and a.attendee = x.kind
where cs.status not in ('cancelled', 'rescheduled')
  and cs.starts_at < now()
  and x.staff_id is not null
  and (x.staff_id = auth.uid() or private.is_office())
group by 1, 2;

-- ---------------------------------------------------------------- cooling-off refund
-- As in 20261254000100_qa_r3_fixes: a class that was held. A class the
-- academy owes a makeup for was not held, so it is not charged.
create or replace function private.class_held(p_session_id uuid, p_status public.session_status)
returns boolean language sql stable security definer set search_path = '' as $$
  select not private.academy_missed(p_session_id)
     and (p_status = 'done'
          or (p_status in ('scheduled', 'live')
              and exists (select 1 from public.attendance a where a.session_id = p_session_id
                            and a.attendee = 'student' and a.mark in ('present', 'late'))))
$$;

-- ---------------------------------------------------------------- the late alert
-- As in 20261258000100_class_flow; only the late-start text changes.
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
                               || extract(epoch from now() - r.starts_at)::int / 60 || ' min). Remind the QC, or cancel by the academy.',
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
