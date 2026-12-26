-- R4-5 (B-278): attendance month rules on the server.
--
-- The QC marks attendance and submits each month's sheet to the Admin for
-- payroll. Three rules were missing:
-- 1. record_attendance and mark_attendance took a mark for a class that had
--    not happened (it counted for pay). Now a mark is refused until 15
--    minutes before the class starts (when the app's Attendance button opens).
-- 2. submit_attendance_month took the current month before it ended, which
--    locked the rest of the month. Now only a month that has ended submits.
-- 3. After a QC change mid-month the new QC could never submit the month:
--    the old QC's unmarked past classes still counted and the new QC could not
--    mark them. Now the team's past classes in months not yet submitted that
--    have no learner mark move to the new QC too. Classes with a learner mark
--    stay with the old QC; Teacher ids of past classes do not change (B-015).
--
-- Each body is copied from its latest version (20261223000100_attendance_qc_only,
-- 20261222000000_qc_workspace, 20261253000200_class_people) with only the new
-- check added. create or replace keeps every grant and revoke.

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
end $$;

-- Months are UTC months, as the lock (private.attendance_locked) uses.
create or replace function public.submit_attendance_month(p_team_id uuid, p_month date)
returns void language plpgsql security definer set search_path = '' as $$
declare v_missing int; v_team text;
begin
  if not (private.is_office() or exists (select 1 from public.teams where id = p_team_id and qc_id = auth.uid())) then
    raise exception 'only this team''s QC submits attendance' using errcode = '42501';
  end if;
  if date_trunc('month', p_month)::date >= date_trunc('month', now() at time zone 'UTC')::date then
    raise exception '%', 'This month can be submitted from '
      || to_char(date_trunc('month', p_month::timestamp) + interval '1 month', 'FMDD FMMonth') || '.'
      using errcode = '22023';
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

-- A team's new Teacher or QC takes its classes from now on; past ones stay,
-- except that the new QC also takes the past classes of months not yet
-- submitted that have no learner mark, so they can mark them and submit.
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
    update public.class_sessions cs set qc_id = new.qc_id
     where cs.team_id = new.id and cs.starts_at <= now() and cs.qc_id is distinct from new.qc_id
       and not private.attendance_locked(cs.id)
       and not exists (select 1 from public.attendance a where a.session_id = cs.id and a.attendee = 'student');
  end if;
  return new;
end $$;
