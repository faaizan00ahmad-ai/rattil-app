-- The Quran Teacher's side of a class: accept it, join it (which records
-- when they joined), teach and write their own remarks (lesson log). The QC
-- still marks attendance, which payroll uses; the self check-in is the
-- second side the QC and the office can compare it with.
-- Also: a learner with their own login can chat with their Teacher and QC
-- in their own learner's thread (the parent, QC and office see it too).

-- ---------------------------------------------------------------- accept
alter table public.class_sessions add column if not exists teacher_accepted_at timestamptz;

create or replace function public.accept_class(p_session_id uuid)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare v_at timestamptz;
begin
  if not exists (select 1 from public.class_sessions cs join public.teams t on t.id = cs.team_id
                 where cs.id = p_session_id and t.teacher_id = auth.uid()) then
    raise exception 'only this class''s Teacher accepts it' using errcode = '42501';
  end if;
  update public.class_sessions set teacher_accepted_at = coalesce(teacher_accepted_at, now())
   where id = p_session_id and status not in ('cancelled', 'rescheduled')
  returning teacher_accepted_at into v_at;
  if v_at is null then
    raise exception 'this class was cancelled or moved' using errcode = '22023';
  end if;
  return v_at;
end $$;

-- ---------------------------------------------------------------- check-ins
-- Who tapped Join class, and when. Written only by check_in().
create table if not exists public.class_checkins (
  session_id uuid not null references public.class_sessions (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null check (role in ('teacher', 'qc', 'learner', 'parent', 'office')),
  first_joined_at timestamptz not null default now(),
  last_joined_at timestamptz not null default now(),
  joins int not null default 1,
  primary key (session_id, user_id)
);
alter table public.class_checkins enable row level security;
create policy "see check-ins of visible classes" on public.class_checkins for select to authenticated
  using (private.can_see_session(session_id));

-- Records that the caller joined the class. Joins from 15 minutes before
-- the start to 30 minutes after the end count; others are ignored.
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
  return v_at;
end $$;

-- ---------------------------------------------------------------- monitor
-- The office's class monitor also shows the Teacher's accept and both
-- check-ins.
drop function if exists public.class_monitor(timestamptz, timestamptz);
create function public.class_monitor(p_from timestamptz, p_to timestamptz)
returns table (
  session_id uuid, starts_at timestamptz, ends_at timestamptz, status public.session_status, is_assessment boolean,
  student_id uuid, student_name text, course public.course,
  team_id uuid, team_name text, teacher_name text, qc_id uuid, qc_name text,
  meet_url text, meet_url_set_at timestamptz, student_mark public.attendance_mark, teacher_mark public.attendance_mark,
  report_sent_at timestamptz, assessment_sent_at timestamptz,
  teacher_accepted_at timestamptz, teacher_checkin_at timestamptz, student_checkin_at timestamptz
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
         (select min(ci.first_joined_at) from public.class_checkins ci where ci.session_id = cs.id and ci.role in ('learner', 'parent'))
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

-- ---------------------------------------------------------------- chat with learners
-- A learner sees and writes in their own learner's thread only. The parent,
-- the team's Teacher and QC, and the office are in the same thread, so no
-- adult talks to a child alone.
create or replace function private.can_see_thread(p_thread_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.chat_threads t
    where t.id = p_thread_id
      and (private.is_office()
           or t.family_id = private.my_family_id()
           or (t.student_id is not null and private.can_see_student(t.student_id))))
$$;

drop policy "see thread row" on public.chat_threads;
create policy "see thread row" on public.chat_threads for select to authenticated
  using (private.is_office() or family_id = private.my_family_id()
         or (student_id is not null and private.can_see_student(student_id)));

drop policy "open thread" on public.chat_threads;
create policy "open thread" on public.chat_threads for insert to authenticated
  with check (student_id is not null and private.can_see_student(student_id)
              and family_id = (select s.family_id from public.students s where s.id = student_id)
              and (private.can_see_family(family_id) or student_id = private.my_student_id()));

-- Everyone in a thread except the sender gets a notification: now the
-- learner too, if they have a login.
create or replace function private.notify_chat()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_student text;
begin
  select s.full_name into v_student from public.chat_threads t
  join public.students s on s.id = t.student_id where t.id = new.thread_id;
  perform private.notify(p, 'chat', 'New message about ' || coalesce(v_student, 'your learner'),
                         left(new.body, 120), jsonb_build_object('thread_id', new.thread_id))
  from (
    select f.parent_id as p from public.chat_threads t join public.families f on f.id = t.family_id where t.id = new.thread_id
    union
    select s.user_id from public.chat_threads t join public.students s on s.id = t.student_id
     where t.id = new.thread_id and s.user_id is not null
    union
    select unnest(array[tm.teacher_id, tm.qc_id]) from public.chat_threads t
    join public.enrollments e on e.student_id = t.student_id and e.status in ('active', 'paused')
    join public.teams tm on tm.id = e.team_id where t.id = new.thread_id
  ) people
  where p is not null and p <> new.sender_id;
  return new;
end $$;

create or replace function public.chat_participants(p_thread_id uuid)
returns table (user_id uuid, full_name text, role public.app_role)
language sql stable security definer set search_path = '' as $$
  select p.id, p.full_name, p.role
  from public.profiles p
  where private.can_see_thread(p_thread_id)
    and p.id in (
      select f.parent_id from public.chat_threads t join public.families f on f.id = t.family_id where t.id = p_thread_id
      union
      select s.user_id from public.chat_threads t join public.students s on s.id = t.student_id where t.id = p_thread_id
      union
      select unnest(array[tm.teacher_id, tm.qc_id]) from public.chat_threads t
      join public.enrollments e on e.student_id = t.student_id and e.status in ('active', 'paused')
      join public.teams tm on tm.id = e.team_id where t.id = p_thread_id
      union
      select m.sender_id from public.chat_messages m where m.thread_id = p_thread_id
    )
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.accept_class(uuid)', 'public.check_in(uuid)', 'public.class_monitor(timestamptz, timestamptz)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
grant select on public.class_checkins to authenticated;
