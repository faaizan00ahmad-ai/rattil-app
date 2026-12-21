-- B-007: families and learners can't read unsent reports or early Meet links.
--
-- * lesson_logs (the Teacher's remarks and mistakes) reach the family and
--   the learner only once the QC has sent that class's daily report. The
--   class_reports view shows them a class only once its report is sent.
-- * Draft monthly reports are hidden from learners too (the old rule only
--   named parents).
-- * class_sessions.meet_url is no longer readable from the table by anyone
--   signed in. Everyone gets the link through class_join_info, which keeps
--   the Join class rule: the QC and the office at once, the Teacher and the
--   family from 10 minutes before the start, and never for a paused family.
--   The QC also reads it through upcoming_class_links and last_class_link,
--   the office through class_monitor. A new column on class_sessions must be
--   granted to authenticated explicitly (see the grant below).

-- ---------------------------------------------------------------- lesson logs
drop policy "see lesson log" on public.lesson_logs;
create policy "see lesson log" on public.lesson_logs for select to authenticated
  using (private.works_session(session_id)
         or (private.can_see_session(session_id)
             and exists (select 1 from public.daily_reports d
                         where d.session_id = lesson_logs.session_id and d.sent_at is not null)));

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
left join public.daily_reports dr on dr.session_id = cs.id
-- The team and the office see every class; the family only sent reports.
where dr.sent_at is not null or private.works_session(cs.id);

-- ---------------------------------------------------------------- monthly reports
drop policy "see sent monthly report" on public.monthly_reports;
create policy "see sent monthly report" on public.monthly_reports for select to authenticated
  using (private.can_see_student(student_id)
         and (sent_at is not null or private.my_role() not in ('parent', 'learner')));

-- ---------------------------------------------------------------- Meet links
revoke select on public.class_sessions from anon, authenticated;
do $$
declare c text;
begin
  for c in select column_name from information_schema.columns
           where table_schema = 'public' and table_name = 'class_sessions' and column_name <> 'meet_url' loop
    execute format('grant select (%I) on public.class_sessions to authenticated', c);
  end loop;
end $$;

-- Join info: a prepared link reaches the Teacher and family from 10 minutes
-- before the start; the QC and office see it straight away. Security definer
-- now (the link is not readable from the table), so it checks who may see
-- the class itself.
create or replace function public.class_join_info(p_session_id uuid)
returns table (session_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz,
               can_join boolean, provider text, meet_url text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_role text;
  v_name text;
  v_paused boolean;
  v_provider text := private.video_provider();
  v_open boolean;
  v_url text;
begin
  if not private.can_see_session(p_session_id) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_role := case
    when auth.uid() = v_team.qc_id then 'qc'
    when auth.uid() = v_team.teacher_id then 'teacher'
    when private.is_office() then 'observer'
    else 'family' end;
  select case when v_role = 'family' then s.full_name else p.full_name end into v_name
  from public.enrollments e join public.students s on s.id = e.student_id, public.profiles p
  where e.id = v_cs.enrollment_id and p.id = auth.uid();
  select e.status = 'paused' into v_paused from public.enrollments e where e.id = v_cs.enrollment_id;

  v_open := v_cs.status in ('scheduled', 'live') and not coalesce(v_paused, false);
  v_url := case when v_open and (v_role in ('qc', 'observer') or now() >= v_cs.starts_at - interval '10 minutes')
                then v_cs.meet_url end;

  return query select v_cs.id, 'session-' || v_cs.id::text, v_role, v_name,
    v_cs.starts_at - interval '10 minutes', v_cs.ends_at,
    v_open and now() <= v_cs.ends_at
      and case when v_provider = 'google_meet' then v_url is not null
               else now() >= v_cs.starts_at - interval '10 minutes' end,
    v_provider,
    v_url;
end $$;

-- The link this team used last, so the QC can reuse one Meet room. For the
-- class's QC and the office only.
create or replace function public.last_class_link(p_session_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_class_qc(p_session_id) then
    return null;
  end if;
  return (select cs.meet_url from public.class_sessions cs
          where cs.team_id = (select team_id from public.class_sessions where id = p_session_id)
            and cs.meet_url is not null and cs.id <> p_session_id
          order by cs.meet_url_set_at desc nulls last
          limit 1);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.class_join_info(uuid)', 'public.last_class_link(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
