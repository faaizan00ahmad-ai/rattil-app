-- Phase 7: video classes (LiveKit).
-- The livekit-token Edge Function asks class_join_info whether the caller may
-- join; LiveKit's webhook reports joins and leaves to record_video_presence.

-- Who is joining, as what, and whether the room is open (10 minutes before
-- the start until the end). Runs as the caller, so row level security
-- decides whether the class is theirs at all.
create or replace function public.class_join_info(p_session_id uuid)
returns table (session_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz, can_join boolean)
language plpgsql stable security invoker set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_role text;
  v_name text;
  v_paused boolean;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;   -- RLS: null if not theirs
  if v_cs.id is null then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_role := case
    when auth.uid() = v_team.teacher_id then 'teacher'
    when auth.uid() = v_team.qc_id then 'qc'
    when private.is_office() then 'observer'
    else 'family' end;
  select case when v_role = 'family' then s.full_name else p.full_name end into v_name
  from public.enrollments e join public.students s on s.id = e.student_id, public.profiles p
  where e.id = v_cs.enrollment_id and p.id = auth.uid();
  select e.status = 'paused' into v_paused from public.enrollments e where e.id = v_cs.enrollment_id;

  return query select v_cs.id, 'session-' || v_cs.id::text, v_role, v_name,
    v_cs.starts_at - interval '10 minutes', v_cs.ends_at,
    v_cs.status in ('scheduled', 'live') and not v_paused
      and now() between v_cs.starts_at - interval '10 minutes' and v_cs.ends_at;
end $$;

-- LiveKit webhook (service role): a person joined or left a class room.
-- Fills attendance join and leave times. The first join marks attendance
-- automatically (learner late after the setting's minutes); a QC's manual
-- mark is never overwritten.
create or replace function public.record_video_presence(p_session_id uuid, p_user_id uuid, p_event text, p_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_attendee public.attendee_type;
  v_mark public.attendance_mark;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then return; end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_attendee := case
    when p_user_id = v_team.teacher_id then 'teacher'
    when p_user_id = v_team.qc_id then 'qc'
    when exists (select 1 from public.enrollments e join public.students s on s.id = e.student_id
                 join public.families f on f.id = s.family_id
                 where e.id = v_cs.enrollment_id and f.parent_id = p_user_id) then 'student'
    end::public.attendee_type;
  if v_attendee is null then return; end if;   -- office observers are not counted

  if p_event = 'participant_joined' then
    v_mark := case
      when v_attendee = 'student' and p_at > v_cs.starts_at + make_interval(mins => private.setting_int('late_after_minutes', 15))
        then 'late' else 'present' end;
    insert into public.attendance (session_id, attendee, person_id, joined_at, mark)
    values (p_session_id, v_attendee, p_user_id, p_at, v_mark)
    on conflict (session_id, attendee) do update set
      joined_at = coalesce(public.attendance.joined_at, excluded.joined_at),
      person_id = coalesce(public.attendance.person_id, excluded.person_id),
      mark = coalesce(public.attendance.mark, excluded.mark);
    update public.class_sessions set status = 'live', video_room = 'session-' || p_session_id
     where id = p_session_id and status = 'scheduled';
  elsif p_event = 'participant_left' then
    update public.attendance set left_at = p_at where session_id = p_session_id and attendee = v_attendee;
  end if;
end $$;

-- Ten-minute job: anyone missing 20 minutes after the start is absent;
-- a class nobody from the family joined is missed.
create or replace function public.mark_no_shows()
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark)
  select cs.id, a.attendee, 'absent'
  from public.class_sessions cs
  cross join unnest(array['student', 'teacher', 'qc']::public.attendee_type[]) a(attendee)
  where cs.status in ('scheduled', 'live')
    and now() > cs.starts_at + make_interval(mins => private.setting_int('absent_after_minutes', 20))
    and cs.starts_at > now() - interval '1 day'
  on conflict (session_id, attendee) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

revoke execute on function public.record_video_presence(uuid, uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function public.record_video_presence(uuid, uuid, text, timestamptz) to service_role;
revoke execute on function public.class_join_info(uuid) from anon;
revoke execute on function public.mark_no_shows() from anon;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('mark-no-shows', '*/10 * * * *', $job$select public.mark_no_shows()$job$);
  end if;
end $$;
