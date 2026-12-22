-- B-015 (R1-15): payroll and class history follow the Teacher and QC who
-- actually taught each class, not the team's current members.
--
-- * class_sessions.teacher_id and qc_id: a snapshot per class, filled from the
--   team when the class is made (trigger), and kept for past classes.
-- * When a team's Teacher or QC changes (admin_update_team or a direct
--   update), only classes that have not started yet move to the new person.
--   A class that moves to another team (change of time) takes that team's
--   people if it has not started.
-- * staff_month_activity (payroll), attendance_evidence_flags and the
--   class_reports names use the per-class people, so a mid-month change
--   splits pay at the change.
-- * Who may see and work a class (works_session, can_see_session,
--   is_class_qc) is the class's own Teacher and QC. So a Teacher who left a
--   team still sees the classes she taught (and their reports), and does not
--   see the team's future classes. can_see_student also lets her see the
--   learners of classes she taught since the start of last month (names in
--   her history), not later.

alter table public.class_sessions
  add column teacher_id uuid references public.profiles (id),
  add column qc_id uuid references public.profiles (id);
grant select (teacher_id, qc_id) on public.class_sessions to authenticated;
create index class_sessions_teacher on public.class_sessions (teacher_id, starts_at);
create index class_sessions_qc on public.class_sessions (qc_id, starts_at);

update public.class_sessions cs set teacher_id = t.teacher_id, qc_id = t.qc_id
from public.teams t where t.id = cs.team_id;

-- New classes take the team's people; a class moved to another team before
-- it starts takes the new team's people.
create or replace function private.class_people_fill()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if new.teacher_id is null or new.qc_id is null then
      select coalesce(new.teacher_id, t.teacher_id), coalesce(new.qc_id, t.qc_id)
        into new.teacher_id, new.qc_id
      from public.teams t where t.id = new.team_id;
    end if;
  elsif new.team_id is distinct from old.team_id and new.starts_at > now() then
    select t.teacher_id, t.qc_id into new.teacher_id, new.qc_id from public.teams t where t.id = new.team_id;
  end if;
  return new;
end $$;
create trigger class_sessions_people before insert or update of team_id on public.class_sessions
  for each row execute function private.class_people_fill();

-- A team's new Teacher or QC takes its classes from now on; past ones stay.
create or replace function private.team_people_follow()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.teacher_id is distinct from old.teacher_id then
    update public.class_sessions set teacher_id = new.teacher_id
     where team_id = new.id and starts_at > now() and teacher_id is distinct from new.teacher_id;
  end if;
  if new.qc_id is distinct from old.qc_id then
    update public.class_sessions set qc_id = new.qc_id
     where team_id = new.id and starts_at > now() and qc_id is distinct from new.qc_id;
  end if;
  return new;
end $$;
create trigger teams_people_follow after update of teacher_id, qc_id on public.teams
  for each row execute function private.team_people_follow();

revoke execute on function private.class_people_fill() from public, anon;
revoke execute on function private.team_people_follow() from public, anon;

-- ---------------------------------------------------------------- who may see and work a class
create or replace function private.works_session(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs
                 where cs.id = p_session_id and auth.uid() in (cs.teacher_id, cs.qc_id))
$$;

-- As 20261221000100_learners (family and learner), with the class's own people.
create or replace function private.can_see_session(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs
                 where cs.id = p_session_id and auth.uid() in (cs.teacher_id, cs.qc_id))
      or exists (select 1 from public.class_sessions cs
                 join public.enrollments e on e.id = cs.enrollment_id
                 join public.students s on s.id = e.student_id
                 where cs.id = p_session_id
                   and (s.family_id = private.my_family_id() or s.id = private.my_student_id()))
$$;

create or replace function private.is_class_qc(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs where cs.id = p_session_id and cs.qc_id = auth.uid())
$$;

-- As 20261221000100_learners, plus learners of classes the person taught
-- since the start of last month.
create or replace function private.can_see_student(p_student_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.students s
                 where s.id = p_student_id and s.family_id = private.my_family_id())
      or p_student_id = private.my_student_id()
      or exists (select 1 from public.enrollments e
                 where e.student_id = p_student_id
                   and e.status in ('active', 'paused')
                   and e.team_id in (select private.my_team_ids()))
      or exists (select 1 from public.class_sessions cs
                 join public.enrollments e on e.id = cs.enrollment_id
                 where e.student_id = p_student_id
                   and auth.uid() in (cs.teacher_id, cs.qc_id)
                   and cs.starts_at <= now()
                   and cs.starts_at >= date_trunc('month', now()) - interval '1 month')
$$;

-- ---------------------------------------------------------------- payroll
create or replace view public.staff_month_activity with (security_invoker = true) as
select date_trunc('month', cs.starts_at)::date as month, x.staff_id,
       count(*) filter (where a.mark in ('present', 'late')) as classes_taken,
       count(*) filter (where a.mark = 'absent') as absences,
       count(*) filter (where a.mark in ('present', 'late') and cs.is_makeup) as makeups
from public.class_sessions cs
cross join lateral (values (cs.teacher_id, 'teacher'::public.attendee_type), (cs.qc_id, 'qc'::public.attendee_type)) x(staff_id, kind)
join public.attendance a on a.session_id = cs.id and a.attendee = x.kind
where cs.status not in ('cancelled', 'rescheduled')
  and x.staff_id is not null
  and (x.staff_id = auth.uid() or private.is_office())
group by 1, 2;

-- As 20261252000400_attendance_evidence, with the class's own people.
create or replace function public.attendance_evidence_flags(p_month date)
returns table (session_id uuid, starts_at timestamptz, team_name text, learner text, attendee text, person_name text, mark text)
language plpgsql stable security definer set search_path = '' as $$
declare v_from timestamptz := date_trunc('month', p_month)::date;
begin
  if not private.is_office() then
    raise exception 'only the office sees payroll checks' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, t.name, s.full_name, a.attendee::text,
         case a.attendee when 'teacher' then tp.full_name when 'qc' then qp.full_name else s.full_name end,
         a.mark::text
  from public.attendance a
  join public.class_sessions cs on cs.id = a.session_id
  join public.teams t on t.id = cs.team_id
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  left join public.profiles tp on tp.id = coalesce(cs.teacher_id, t.teacher_id)
  left join public.profiles qp on qp.id = coalesce(cs.qc_id, t.qc_id)
  where cs.starts_at >= v_from and cs.starts_at < (v_from::date + interval '1 month')
    and a.mark in ('present', 'late')
    and cs.meet_url is null
    and not (a.joined_at is not null and a.marked_by is null)
    and not exists (
      select 1 from public.class_checkins ci
      where ci.session_id = cs.id
        and case a.attendee
              when 'teacher' then ci.user_id = coalesce(cs.teacher_id, t.teacher_id)
              when 'qc' then ci.user_id = coalesce(cs.qc_id, t.qc_id)
              else ci.user_id = s.user_id or ci.user_id = f.parent_id end)
  order by cs.starts_at, t.name, a.attendee;
end $$;

-- As 20261223000500_report_and_link_reads, with the names of who taught.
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
         where p.id = coalesce(cs.qc_id, (select t.qc_id from public.teams t where t.id = cs.team_id))) as qc_name
from public.class_sessions cs
join public.enrollments e on e.id = cs.enrollment_id
join public.students s on s.id = e.student_id
left join public.lesson_logs ll on ll.session_id = cs.id
left join public.daily_reports dr on dr.session_id = cs.id
where dr.sent_at is not null or private.works_session(cs.id);
