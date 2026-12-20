-- Phase 2: allotment and timetable.

-- ---------------------------------------------------------------- local-time slots
-- Families expect "5pm every weekday" to stay 5pm when the clocks change.
-- So a slot is a local time in its shift's time zone, and each class's UTC
-- start is worked out per date. Pakistan has no daylight saving, so the
-- teacher's local time moves instead, as the spec describes.
alter table public.shifts rename column starts_at_utc to starts_at;
alter table public.shifts rename column ends_at_utc to ends_at;
alter table public.shifts add column timezone text not null default 'Europe/London';
alter table public.slots rename column start_time_utc to start_time;
alter table public.schedule_patterns rename column start_time_utc to start_time;
alter table public.schedule_patterns add column timezone text not null default 'Europe/London';

-- Slots with their next weekday start as a real timestamp, for display.
create view public.slot_options with (security_invoker = true) as
select sl.id, sh.name as shift_name, sh.region, sh.timezone, sl.start_time,
       (select (d::date + sl.start_time) at time zone sh.timezone
          from generate_series(current_date - 1, current_date + 8, interval '1 day') d
         where extract(isodow from d) <= 5
           and (d::date + sl.start_time) at time zone sh.timezone > now()
         order by d limit 1) as next_start_at
from public.slots sl
join public.shifts sh on sh.id = sl.shift_id;

-- ---------------------------------------------------------------- holidays
create table public.academy_holidays (
  day date primary key,
  name text not null
);
alter table public.academy_holidays enable row level security;
create policy "read holidays" on public.academy_holidays for select to authenticated using (true);
create policy "admin writes holidays" on public.academy_holidays for all to authenticated
  using (private.is_admin()) with check (private.is_admin());

-- ---------------------------------------------------------------- integrity
-- A team teaches one learner per slot.
create unique index enrollments_one_learner_per_team_slot
  on public.enrollments (team_id, slot_id)
  where status in ('active', 'paused') and team_id is not null and slot_id is not null;
-- Session generation can run again without making duplicates.
create unique index class_sessions_one_per_start on public.class_sessions (enrollment_id, starts_at);

-- ---------------------------------------------------------------- queue
create view public.allotment_queue with (security_invoker = true) as
select e.id as enrollment_id, e.created_at, s.id as student_id, s.full_name, s.category, s.course,
       s.level, s.birth_year, e.teacher_gender, e.qc_gender, e.preferred_slot_id, e.recording_addon,
       p.class_minutes, f.country
from public.enrollments e
join public.students s on s.id = e.student_id
join public.families f on f.id = s.family_id
join public.plans p on p.id = e.plan_id
where e.status = 'awaiting_team';

-- Teams that can take this learner at this slot: right teacher and QC
-- gender, teacher teaches the course (or has no course list yet), slot free,
-- under capacity. Teams already teaching a sibling come first, then the
-- least loaded.
create or replace function public.suggest_teams(p_enrollment_id uuid, p_slot_id uuid default null)
returns table (team_id uuid, team_name text, teacher_name text, qc_name text, learners int, capacity int, has_sibling boolean)
language sql stable security invoker set search_path = '' as $$
  with e as (
    select en.id, en.teacher_gender, en.qc_gender, coalesce(p_slot_id, en.preferred_slot_id) as slot_id,
           s.course, s.family_id
    from public.enrollments en join public.students s on s.id = en.student_id
    where en.id = p_enrollment_id
  ), cap as (
    select coalesce((select (value)::int from public.app_settings where key = 'max_learners_per_team_shift'), 10) as n
  ), candidates as (
    select t.id, t.name, tp.full_name as teacher_name, qp.full_name as qc_name,
           (select count(*)::int from public.enrollments x
             where x.team_id = t.id and x.status in ('active', 'paused') and x.id <> e.id) as learners,
           exists (select 1 from public.enrollments x join public.students s2 on s2.id = x.student_id
                    where x.team_id = t.id and s2.family_id = e.family_id
                      and x.status in ('active', 'paused')) as has_sibling
    from e
    cross join public.teams t
    join public.staff_profiles ts on ts.user_id = t.teacher_id
    join public.staff_profiles qs on qs.user_id = t.qc_id
    join public.profiles tp on tp.id = t.teacher_id
    join public.profiles qp on qp.id = t.qc_id
    where t.active
      and ts.gender = e.teacher_gender
      and qs.gender = e.qc_gender
      and (cardinality(ts.courses) = 0 or e.course = any (ts.courses))
      and not exists (select 1 from public.enrollments x
                       where x.team_id = t.id and x.slot_id = e.slot_id and x.status in ('active', 'paused'))
  )
  select c.id, c.name, c.teacher_name, c.qc_name, c.learners, cap.n, c.has_sibling
  from candidates c, cap
  where c.learners < cap.n
  order by c.has_sibling desc, c.learners, c.name
$$;

-- ---------------------------------------------------------------- sessions
-- Creates class sessions for one enrollment on dates in [p_from, p_to).
-- Skips weekends (per schedule pattern), holidays, the past and dates after
-- the enrollment ends. Safe to run again.
create or replace function private.create_sessions(p_enrollment_id uuid, p_from date, p_to date)
returns int language plpgsql security invoker set search_path = '' as $$
declare n int;
begin
  insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at)
  select e.id, e.team_id,
         (d::date + sp.start_time) at time zone sp.timezone,
         ((d::date + sp.start_time) at time zone sp.timezone) + make_interval(mins => sp.minutes)
  from public.enrollments e
  join public.schedule_patterns sp on sp.enrollment_id = e.id
  cross join generate_series(p_from, p_to - 1, interval '1 day') d
  where e.id = p_enrollment_id
    and e.status = 'active'
    and extract(isodow from d) = sp.weekday
    and (d::date + sp.start_time) at time zone sp.timezone > now()
    and (e.end_date is null or d::date <= e.end_date)
    and not exists (select 1 from public.academy_holidays h where h.day = d::date)
  on conflict (enrollment_id, starts_at) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- Coordinator confirms a team and slot. Writes the Monday-Friday pattern,
-- creates classes for the rest of this month (and next month once the
-- monthly job has run on the 25th), and marks the first class as the
-- assessment class. Returns the number of classes created.
create or replace function public.confirm_allotment(p_enrollment_id uuid, p_team_id uuid, p_slot_id uuid)
returns int language plpgsql security invoker set search_path = '' as $$
declare
  v_e public.enrollments;
  v_start time;
  v_tz text;
  v_minutes int;
  v_until date;
  v_count int;
begin
  if not private.is_office() then
    raise exception 'only a coordinator or admin can allot learners' using errcode = '42501';
  end if;

  select * into v_e from public.enrollments where id = p_enrollment_id for update;
  if v_e.id is null then
    raise exception 'enrollment not found' using errcode = 'P0002';
  end if;
  if v_e.status <> 'awaiting_team' then
    raise exception 'this learner is already allotted' using errcode = '22023';
  end if;
  if not exists (select 1 from public.suggest_teams(p_enrollment_id, p_slot_id) t where t.team_id = p_team_id) then
    raise exception 'that team cannot take this learner at that time' using errcode = '22023';
  end if;

  select sl.start_time, sh.timezone into v_start, v_tz
  from public.slots sl join public.shifts sh on sh.id = sl.shift_id where sl.id = p_slot_id;
  select class_minutes into v_minutes from public.plans where id = v_e.plan_id;

  update public.enrollments
     set team_id = p_team_id, slot_id = p_slot_id, status = 'active',
         start_date = greatest(start_date, current_date)
   where id = p_enrollment_id;

  delete from public.schedule_patterns where enrollment_id = p_enrollment_id;
  insert into public.schedule_patterns (enrollment_id, weekday, start_time, timezone, minutes)
  select p_enrollment_id, d, v_start, v_tz, v_minutes from generate_series(1, 5) d;

  v_until := (date_trunc('month', current_date) + interval '1 month')::date;
  if extract(day from current_date) >= 25 then
    v_until := (v_until + interval '1 month')::date;
  end if;
  v_count := private.create_sessions(p_enrollment_id, greatest(v_e.start_date, current_date), v_until);

  update public.class_sessions set is_assessment = true
   where id = (select id from public.class_sessions
                where enrollment_id = p_enrollment_id order by starts_at limit 1);
  return v_count;
end $$;

-- Monthly job: classes for every active enrollment in the given month.
create or replace function public.generate_sessions(p_month date)
returns int language plpgsql security invoker set search_path = '' as $$
declare
  v_from date := date_trunc('month', p_month)::date;
  v_to date := (date_trunc('month', p_month) + interval '1 month')::date;
  v_total int := 0;
  v_id uuid;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'only a coordinator or admin can generate classes' using errcode = '42501';
  end if;
  for v_id in select id from public.enrollments where status = 'active' loop
    v_total := v_total + private.create_sessions(v_id, v_from, v_to);
  end loop;
  return v_total;
end $$;

revoke execute on function public.confirm_allotment(uuid, uuid, uuid) from anon;
revoke execute on function public.generate_sessions(date) from anon;
revoke execute on function public.suggest_teams(uuid, uuid) from anon;

-- On the 25th, create next month's classes (only where pg_cron is enabled).
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('generate-next-month-sessions', '0 2 25 * *',
      $job$select public.generate_sessions((date_trunc('month', now()) + interval '1 month')::date)$job$);
  end if;
end $$;
