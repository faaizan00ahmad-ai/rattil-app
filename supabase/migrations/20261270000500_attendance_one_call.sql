-- R5-1 (B-378, B-403, B-405): the QC's attendance is saved in one call, and an
-- assessment class the academy misses is booked again, not given a makeup.
--
-- 1. record_class_attendance: the learner's mark (with when they joined and
--    left) and the Teacher's mark in one call, so both save or neither does.
--    It runs record_attendance for each, so every rule still applies: the
--    class must have started, only the class's QC, the month lock, and the
--    academy's makeup when the Teacher is absent or excused.
-- 2. give_academy_makeup: an assessment class gets no makeup credit (there
--    is nothing to make up: a new assessment time is booked). The family and
--    every Coordinator are told once (kind assessment_missed). The miss is
--    kept in public.assessment_misses (one row per class), and
--    private.academy_missed() reads it as well as the academy credit, so
--    payroll does not count the class as taught and the cooling-off refund
--    does not count it as held, as for any class the academy misses.
-- 3. cancel_by_academy refuses an assessment (it is moved by booking a new
--    time). mark_academy_missed is unchanged: an assessment that never
--    started still becomes missed, and now gets the notices above.

-- ---------------------------------------------------------------- 1. one call
create or replace function public.record_class_attendance(
  p_session_id uuid, p_student_mark public.attendance_mark,
  p_joined_at timestamptz, p_left_at timestamptz,
  p_teacher_mark public.attendance_mark default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_student_mark is null then
    raise exception 'Mark the learner first' using errcode = '22023';
  end if;
  -- One function call is one transaction: if the Teacher's mark fails, the
  -- learner's mark is undone with it.
  perform public.record_attendance(p_session_id, 'student', p_student_mark, p_joined_at, p_left_at);
  if p_teacher_mark is not null then
    perform public.record_attendance(p_session_id, 'teacher', p_teacher_mark);
  end if;
end $$;

revoke execute on function public.record_class_attendance(uuid, public.attendance_mark, timestamptz, timestamptz, public.attendance_mark)
  from public, anon;
grant execute on function public.record_class_attendance(uuid, public.attendance_mark, timestamptz, timestamptz, public.attendance_mark)
  to authenticated, service_role;

-- ---------------------------------------------------------------- 2. an assessment that did not run
-- One row per assessment class the academy missed (never started, or the
-- Teacher absent or excused). Written only by the functions below.
create table if not exists public.assessment_misses (
  session_id uuid primary key references public.class_sessions (id) on delete cascade,
  reason text not null check (reason in ('academy_missed', 'academy_teacher_absent', 'academy_cancelled')),
  created_at timestamptz not null default now()
);
alter table public.assessment_misses enable row level security;
create policy "office sees assessment misses" on public.assessment_misses for select to authenticated
  using (private.is_office());
revoke all on public.assessment_misses from anon;
revoke insert, update, delete, truncate on public.assessment_misses from authenticated;

-- True when the academy missed this class: an academy makeup credit, or a
-- missed assessment (which has no credit). Payroll and the cooling-off
-- refund read this.
create or replace function private.academy_missed(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.makeup_credits mc
                  where mc.source_session_id = p_session_id and starts_with(mc.reason, 'academy_'))
      or exists (select 1 from public.assessment_misses am where am.session_id = p_session_id)
$$;

-- Records the missed assessment and tells the family (the parent and the
-- learner's own login) and every Coordinator, once per class. Returns false
-- when it was already recorded (nothing is sent again).
create or replace function private.tell_assessment_missed(p_session_id uuid, p_reason text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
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
  -- The primary key makes this once per class, even for two calls at once.
  insert into public.assessment_misses (session_id, reason) values (p_session_id, p_reason)
  on conflict (session_id) do nothing;
  if not found then
    return false;
  end if;

  select s.full_name, s.family_id, f.parent_id, s.user_id into v_name, v_family, v_parent, v_learner
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where e.id = v_s.enrollment_id;
  v_when := to_char(v_s.starts_at at time zone coalesce(private.family_timezone(v_family), 'Europe/London'),
                    'Dy FMDD Mon, FMHH12:MI AM');
  perform private.notify(u, 'assessment_missed', 'Assessment class did not run',
    v_name || '''s assessment class on ' || v_when
      || ' did not run. We''re sorry. A coordinator will book a new time with you.',
    jsonb_build_object('session_id', p_session_id))
  from (select distinct u from unnest(array[v_parent, v_learner]) u where u is not null) x;
  perform private.notify(p.id, 'assessment_missed', 'Book a new assessment time',
    v_name || '''s assessment class on ' || private.time_for(p.id, v_s.starts_at)
      || ' did not run. Book a new assessment time.',
    jsonb_build_object('session_id', p_session_id, 'route', '/coordinator'))
  from public.profiles p where p.role = 'coordinator';
  return true;
end $$;

-- As in 20261270000300_academy_missed_class, except an assessment class: no
-- credit, the family and the Coordinators are told to book a new time.
-- Returns false for an assessment, so callers send no makeup notice.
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
  if v_s.is_assessment then
    perform private.tell_assessment_missed(p_session_id, p_reason);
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

revoke execute on function private.tell_assessment_missed(uuid, text), private.give_academy_makeup(uuid, text) from public, anon;
-- staff_month_activity runs as the caller (security_invoker), so staff need it.
revoke execute on function private.academy_missed(uuid) from public, anon;
grant execute on function private.academy_missed(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------- 3. the office cancels a class
-- As in 20261270000300_academy_missed_class, except an assessment.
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
  if v_s.is_assessment then
    raise exception 'An assessment is moved by booking a new time, not cancelled by the academy.' using errcode = '22023';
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
