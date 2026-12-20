-- Phase 4: time changes, cancellations and makeups, complaints.
-- These functions run with owner rights (security definer) because a parent
-- must find free teams without seeing staff records. Each one checks who is
-- calling before doing anything.

create or replace function private.owns_enrollment(p_enrollment_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.enrollments e join public.students s on s.id = e.student_id
                 where e.id = p_enrollment_id and s.family_id = private.my_family_id())
$$;

create or replace function private.notify_team(p_team_id uuid, p_kind text, p_title text, p_body text, p_data jsonb)
returns void language sql security definer set search_path = '' as $$
  select private.notify(u, p_kind, p_title, p_body, p_data)
  from public.teams t, unnest(array[t.teacher_id, t.qc_id]) u
  where t.id = p_team_id
$$;

create or replace function private.setting_int(p_key text, p_default int)
returns int language sql stable security definer set search_path = '' as $$
  select coalesce((select (value)::int from public.app_settings where key = p_key), p_default)
$$;

-- ---------------------------------------------------------------- time changes
-- Times this learner could move to: same shift region, a team with the right
-- staff free at that slot. The current team first.
create or replace function public.available_slots(p_enrollment_id uuid)
returns table (slot_id uuid, next_start_at timestamptz, team_id uuid, same_team boolean)
language plpgsql stable security definer set search_path = '' as $$
declare v_e public.enrollments; v_region text;
begin
  if not (private.is_office() or private.owns_enrollment(p_enrollment_id)) then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  select * into v_e from public.enrollments where id = p_enrollment_id;
  select sh.region into v_region from public.slots sl join public.shifts sh on sh.id = sl.shift_id
   where sl.id = coalesce(v_e.slot_id, v_e.preferred_slot_id);

  return query
  select so.id, so.next_start_at, pick.team_id, pick.team_id = v_e.team_id
  from public.slot_options so
  cross join lateral (
    select t.team_id from public.suggest_teams(p_enrollment_id, so.id) t
    order by (t.team_id = v_e.team_id) desc, t.has_sibling desc, t.learners
    limit 1
  ) pick
  where so.region = v_region and so.id is distinct from v_e.slot_id
  order by (pick.team_id = v_e.team_id) desc, so.next_start_at;
end $$;

create or replace function public.time_changes_left(p_enrollment_id uuid)
returns int language sql stable security definer set search_path = '' as $$
  select greatest(0, private.setting_int('time_changes_per_month', 2) - count(*)::int)
  from public.time_changes
  where enrollment_id = p_enrollment_id
    and month = date_trunc('month', current_date)::date
    and (private.is_office() or private.owns_enrollment(p_enrollment_id))
$$;

-- Moves a learner to a new weekday time from today on. Twice a month for
-- parents (the time_changes trigger refuses a third); office has no limit.
create or replace function public.change_class_time(p_enrollment_id uuid, p_slot_id uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_e public.enrollments;
  v_team uuid;
  v_start time;
  v_tz text;
  v_until date;
begin
  if not (private.is_office() or private.owns_enrollment(p_enrollment_id)) then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  select * into v_e from public.enrollments where id = p_enrollment_id for update;
  if v_e.status <> 'active' then
    raise exception 'only an active learner can change time' using errcode = '22023';
  end if;
  select a.team_id into v_team from public.available_slots(p_enrollment_id) a where a.slot_id = p_slot_id limit 1;
  if v_team is null then
    raise exception 'that time is not free' using errcode = '22023';
  end if;

  -- Counts toward the monthly limit; the trigger raises if it is used up.
  insert into public.time_changes (enrollment_id, from_slot_id, to_slot_id, to_team_id, month)
  values (p_enrollment_id, v_e.slot_id, p_slot_id, v_team, date_trunc('month', current_date)::date);

  select sl.start_time, sh.timezone into v_start, v_tz
  from public.slots sl join public.shifts sh on sh.id = sl.shift_id where sl.id = p_slot_id;

  update public.class_sessions set status = 'rescheduled'
   where enrollment_id = p_enrollment_id and status = 'scheduled' and starts_at > now();
  update public.enrollments set slot_id = p_slot_id, team_id = v_team where id = p_enrollment_id;
  update public.schedule_patterns set start_time = v_start, timezone = v_tz where enrollment_id = p_enrollment_id;

  v_until := (select coalesce(max(starts_at)::date + 1, (date_trunc('month', current_date) + interval '1 month')::date)
                from public.class_sessions where enrollment_id = p_enrollment_id);
  perform private.create_sessions(p_enrollment_id, current_date, greatest(v_until, (date_trunc('month', current_date) + interval '1 month')::date));

  perform private.notify_team(v_team, 'time_change', 'Class time changed',
                              'A learner''s class time has changed.', jsonb_build_object('enrollment_id', p_enrollment_id));
  if v_e.team_id is distinct from v_team then
    perform private.notify_team(v_e.team_id, 'time_change', 'Learner moved to another team',
                                'A learner has moved to another team.', jsonb_build_object('enrollment_id', p_enrollment_id));
  end if;
  return v_team;
end $$;

-- ---------------------------------------------------------------- cancellations
-- Parent cancels one class. With enough notice it becomes a makeup credit
-- (up to the monthly limit); otherwise it counts as taken.
-- Returns 'makeup_credit' or 'counts_as_taken'.
create or replace function public.cancel_class(p_session_id uuid, p_reason text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_family uuid;
  v_student uuid;
  v_credits int;
  v_result text;
begin
  select * into v_s from public.class_sessions where id = p_session_id for update;
  if v_s.id is null or not (private.is_office() or private.owns_enrollment(v_s.enrollment_id)) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  if v_s.status <> 'scheduled' or v_s.starts_at <= now() then
    raise exception 'only an upcoming class can be cancelled' using errcode = '22023';
  end if;

  select s.family_id, s.id into v_family, v_student
  from public.enrollments e join public.students s on s.id = e.student_id where e.id = v_s.enrollment_id;
  select count(*) into v_credits from public.makeup_credits
   where enrollment_id = v_s.enrollment_id and reason = 'parent_cancelled'
     and created_at >= date_trunc('month', now());

  if v_s.starts_at - now() >= make_interval(hours => private.setting_int('cancel_notice_hours', 12))
     and v_credits < private.setting_int('makeup_credits_per_month', 2) then
    update public.class_sessions set status = 'cancelled' where id = p_session_id;
    insert into public.makeup_credits (enrollment_id, source_session_id, reason, expires_at)
    values (v_s.enrollment_id, p_session_id, 'parent_cancelled', date_trunc('month', now()) + interval '1 month');
    v_result := 'makeup_credit';
  else
    -- Late notice, or no credits left: the class counts as taken and staff are paid.
    update public.class_sessions set status = 'missed' where id = p_session_id;
    insert into public.attendance (session_id, attendee, mark, marked_by)
    values (p_session_id, 'student', 'absent', auth.uid())
    on conflict (session_id, attendee) do update set mark = 'absent';
    v_result := 'counts_as_taken';
  end if;

  insert into public.requests (family_id, student_id, session_id, type, status, details, resolution, resolved_at)
  values (v_family, v_student, p_session_id, 'cancel_class', 'resolved', nullif(trim(p_reason), ''), v_result, now());
  perform private.notify_team(v_s.team_id, 'class_cancelled', 'Class cancelled by the family',
                              case v_result when 'makeup_credit' then 'A makeup class will be booked.'
                                            else 'Late cancellation: the class counts as taken.' end,
                              jsonb_build_object('session_id', p_session_id));
  return v_result;
end $$;

-- Coordinator books a makeup class with the same team.
create or replace function public.book_makeup(p_credit_id uuid, p_starts_at timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_c public.makeup_credits;
  v_team uuid;
  v_minutes int;
  v_id uuid;
begin
  if not private.is_office() then
    raise exception 'only a coordinator can book makeups' using errcode = '42501';
  end if;
  select * into v_c from public.makeup_credits where id = p_credit_id for update;
  if v_c.id is null or v_c.used_session_id is not null or v_c.expires_at < now() then
    raise exception 'this credit is used or expired' using errcode = '22023';
  end if;
  select e.team_id, p.class_minutes into v_team, v_minutes
  from public.enrollments e join public.plans p on p.id = e.plan_id where e.id = v_c.enrollment_id;

  insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, is_makeup)
  values (v_c.enrollment_id, v_team, p_starts_at, p_starts_at + make_interval(mins => v_minutes), true)
  returning id into v_id;   -- the overlap rule refuses a time the team is busy
  update public.makeup_credits set used_session_id = v_id where id = p_credit_id;
  perform private.notify_team(v_team, 'makeup_booked', 'Makeup class booked', 'A makeup class was added to your timetable.',
                              jsonb_build_object('session_id', v_id));
  return v_id;
end $$;

create view public.open_makeup_credits with (security_invoker = true) as
select mc.id, mc.enrollment_id, mc.reason, mc.expires_at, mc.created_at, s.full_name, e.team_id
from public.makeup_credits mc
join public.enrollments e on e.id = mc.enrollment_id
join public.students s on s.id = e.student_id
where mc.used_session_id is null and mc.expires_at > now();

-- ---------------------------------------------------------------- complaints
create or replace function public.raise_complaint(p_student_id uuid, p_details text, p_session_id uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_family uuid; v_team uuid; v_id uuid;
begin
  select s.family_id into v_family from public.students s where s.id = p_student_id;
  if v_family is null or v_family is distinct from private.my_family_id() then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  if coalesce(trim(p_details), '') = '' then
    raise exception 'describe the problem' using errcode = '22023';
  end if;
  insert into public.requests (family_id, student_id, session_id, type, details)
  values (v_family, p_student_id, p_session_id, 'complaint', trim(p_details))
  returning id into v_id;
  select team_id into v_team from public.enrollments where student_id = p_student_id and status in ('active', 'paused') limit 1;
  if v_team is not null then
    perform private.notify(t.qc_id, 'complaint', 'New complaint', 'A family raised a complaint.', jsonb_build_object('request_id', v_id))
    from public.teams t where t.id = v_team;
  end if;
  return v_id;
end $$;

-- QC, Coordinator or Admin resolves, rejects or escalates a request.
create or replace function public.handle_request(p_request_id uuid, p_status public.request_status, p_resolution text)
returns void language plpgsql security invoker set search_path = '' as $$
declare v_parent uuid;
begin
  if private.my_role() not in ('qc', 'coordinator', 'admin') then
    raise exception 'only QC or office staff handle requests' using errcode = '42501';
  end if;
  update public.requests
     set status = p_status, resolution = nullif(trim(p_resolution), ''), handled_by = auth.uid(),
         resolved_at = case when p_status in ('resolved', 'rejected') then now() end
   where id = p_request_id;
  if not found then
    raise exception 'request not found' using errcode = 'P0002';
  end if;
  select f.parent_id into v_parent from public.requests r join public.families f on f.id = r.family_id where r.id = p_request_id;
  perform private.notify(v_parent, 'request_update', 'Update on your request', coalesce(p_resolution, p_status::text),
                         jsonb_build_object('request_id', p_request_id));
end $$;

create view public.request_inbox with (security_invoker = true) as
select r.id, r.type, r.status, r.details, r.resolution, r.created_at, r.resolved_at,
       s.full_name as student_name, r.student_id, r.session_id
from public.requests r
left join public.students s on s.id = r.student_id;

-- A parent's learners with their class time and changes left this month.
create view public.my_learners with (security_invoker = true) as
select s.id as student_id, s.full_name, s.category, s.course, s.level,
       e.id as enrollment_id, e.status as enrollment_status, e.slot_id, e.preferred_slot_id,
       e.teacher_gender, e.qc_gender, e.recording_addon,
       (select so.next_start_at from public.slot_options so where so.id = coalesce(e.slot_id, e.preferred_slot_id)) as next_slot_start,
       public.time_changes_left(e.id) as time_changes_left
from public.students s
join public.enrollments e on e.student_id = s.id and e.status <> 'ended';

do $$
declare f text;
begin
  foreach f in array array[
    'public.available_slots(uuid)', 'public.time_changes_left(uuid)', 'public.change_class_time(uuid, uuid)',
    'public.cancel_class(uuid, text)', 'public.book_makeup(uuid, timestamptz)',
    'public.raise_complaint(uuid, text, uuid)', 'public.handle_request(uuid, public.request_status, text)'] loop
    execute format('revoke execute on function %s from anon', f);
  end loop;
end $$;
