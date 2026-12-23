-- UX batch 1, office part (Coordinator and Admin):
--
-- * "Late" is 10 minutes (docs/03): the default and the seed say 10. An
--   existing database keeps a value the Admin changed; a value still at the
--   old seed's 15 that was never saved since is moved to 10 (see below).
-- * B-162, B-242: pay lines count the same classes as the team's attendance
--   sheet. A class on the sheet (held or due, not cancelled or moved, already
--   started) counts for the class's Teacher and QC unless they are marked
--   absent (or excused, Q-27). payroll_items.classes is the sheet's number.
-- * B-163: the QC scorecard counts a class still not started past the
--   "QC started late" minutes as a late start (as the class monitor shows
--   it); "not started" is a class that ended without being started.
-- * B-176: one Quran Teacher teaches in one active team.
-- * B-173, B-125: makeup_slots lists the team's free slots before the
--   credit's use-by date (weekdays in the family's time, no past times, no
--   clashes with the team or the learner); book_makeup refuses past times
--   and clashes in words, and tells the family as well as the team.
-- * B-120: staff_accounts (Admin only) says who is Invited or Active and
--   gives the email for "Resend invite"; admin_set_staff_role changes a
--   role (not while the person is on a team), audited.

-- ---------------------------------------------------------------- late after 10 minutes
insert into public.app_settings (key, value) values ('late_after_minutes', '10')
on conflict (key) do nothing;

-- A database seeded before this change has 15. Change it only if nobody
-- saved it since: the row still has the timestamp of the seed insert, shared
-- by the other settings that the same insert wrote. The Admin's Save sets
-- updated_at, so a value the Admin chose (even 15) is kept.
update public.app_settings s set value = '10'
 where s.key = 'late_after_minutes' and s.value = '15'::jsonb
   and exists (select 1 from public.app_settings o
               where o.key in ('grace_days', 'time_changes_per_month', 'makeup_credits_per_month', 'cancel_notice_hours',
                               'absent_after_minutes', 'recording_retention_days', 'reminder_minutes_before',
                               'payroll_classes_per_month', 'max_learners_per_team_shift', 'sibling_discount_pct',
                               'recording_addon_prices')
                 and o.updated_at = s.updated_at);

-- As in 20261221000100_learners, with 10 minutes when the setting is missing.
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
                 where e.id = v_cs.enrollment_id and (f.parent_id = p_user_id or s.user_id = p_user_id)) then 'student'
    end::public.attendee_type;
  if v_attendee is null then return; end if;   -- office observers are not counted

  if p_event = 'participant_joined' then
    v_mark := case
      when v_attendee = 'student' and p_at > v_cs.starts_at + make_interval(mins => private.setting_int('late_after_minutes', 10))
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
revoke execute on function public.record_video_presence(uuid, uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function public.record_video_presence(uuid, uuid, text, timestamptz) to service_role;

-- ---------------------------------------------------------------- pay = attendance sheet
alter table public.payroll_items add column classes integer not null default 0;

-- The month (UTC, as the attendance sheet) of every class on the sheet, for
-- the class's own Teacher and QC (B-015). classes: on the sheet;
-- classes_taken: not marked absent or excused (a learner no-show is still
-- taken: the staff member was there); classes = taken + absences + excused.
create or replace view public.staff_month_activity with (security_invoker = true) as
select date_trunc('month', cs.starts_at at time zone 'UTC')::date as month, x.staff_id,
       count(*) filter (where a.mark is null or a.mark in ('present', 'late')) as classes_taken,
       count(*) filter (where a.mark = 'absent') as absences,
       count(*) filter (where (a.mark is null or a.mark in ('present', 'late')) and cs.is_makeup) as makeups,
       count(*) as classes,
       count(*) filter (where a.mark = 'excused') as excused
from public.class_sessions cs
cross join lateral (values (cs.teacher_id, 'teacher'::public.attendee_type), (cs.qc_id, 'qc'::public.attendee_type)) x(staff_id, kind)
left join public.attendance a on a.session_id = cs.id and a.attendee = x.kind
where cs.status not in ('cancelled', 'rescheduled')
  and cs.starts_at < now()
  and x.staff_id is not null
  and (x.staff_id = auth.uid() or private.is_office())
group by 1, 2;

-- As in 20261220000900_custom_pay, and the sheet's class count is kept.
create or replace function public.build_payroll(p_month date)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare v_run uuid; v_month date := date_trunc('month', p_month)::date;
        v_default int := private.setting_int('payroll_classes_per_month', 220);
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if not private.month_is_open(v_month) then
    raise exception 'payroll for this month is already approved' using errcode = '22023';
  end if;
  insert into public.payroll_runs (month) values (v_month)
  on conflict (month) do update set month = excluded.month
  returning id into v_run;
  delete from public.payroll_items where run_id = v_run;

  insert into public.payroll_items (run_id, staff_id, classes, classes_taken, absences, makeups,
                                    base_cents, deduction_cents, adjustment_cents, amount_cents)
  select v_run, x.user_id, x.classes, x.taken, x.absences, x.makeups, x.base, x.deduction, x.adjustment,
         greatest(x.base - x.deduction + x.adjustment, 0)
  from (
    select sp.user_id, coalesce(m.classes, 0) as classes,
           coalesce(m.classes_taken, 0) as taken, coalesce(m.absences, 0) as absences, coalesce(m.makeups, 0) as makeups,
           case sp.pay_type when 'per_class' then coalesce(m.classes_taken, 0) * sp.pay_rate_cents
                            else sp.pay_rate_cents end as base,
           case sp.pay_type when 'per_class' then 0   -- per class: an absence is simply not paid
                else least(sp.pay_rate_cents,
                       greatest(coalesce(m.absences, 0) - coalesce(m.makeups, 0), 0)
                       * coalesce(sp.absence_deduction_cents,
                                  round(sp.pay_rate_cents::numeric / coalesce(sp.classes_per_month, v_default))::int))
           end as deduction,
           coalesce((select sum(a.amount_cents)::int from public.payroll_adjustments a
                      where a.staff_id = sp.user_id and a.month = v_month), 0) as adjustment
    from public.staff_profiles sp
    join public.profiles p on p.id = sp.user_id and p.role in ('teacher', 'qc')
    left join public.staff_month_activity m on m.staff_id = sp.user_id and m.month = v_month
  ) x;
  return v_run;
end $$;
revoke execute on function public.build_payroll(date) from public, anon;
grant execute on function public.build_payroll(date) to authenticated, service_role;

create or replace view public.payroll_sheet with (security_invoker = true) as
select r.month, r.status as run_status, pi.staff_id, p.full_name, p.role,
       pi.classes_taken, pi.absences, pi.makeups, pi.amount_cents, sp.pay_type, sp.pay_rate_cents,
       pi.base_cents, pi.deduction_cents, pi.adjustment_cents, pi.classes
from public.payroll_items pi
join public.payroll_runs r on r.id = pi.run_id
join public.profiles p on p.id = pi.staff_id
join public.staff_profiles sp on sp.user_id = pi.staff_id;

-- ---------------------------------------------------------------- QC scorecard (B-163)
-- As in 20261232000200_monitor_in_app_start. Late start: started after the
-- "QC started late" minutes, or still not started past them while the class
-- runs (the monitor's "Late start"). Not started: ended and never started.
-- A class in its first minutes, not started yet, is in neither.
create or replace function public.qc_scorecard(p_from date, p_to date)
returns table (
  team_id uuid, team_name text, qc_id uuid, qc_name text,
  classes int, started_on_time int, started_late int, not_started int,
  attendance_marked int, reports_sent int, reports_on_time int, reports_overdue int,
  assessments_pending int, learners int, weekly_sent int,
  complaints_open int, complaints_overdue int, sheet_submitted_at timestamptz
) language plpgsql stable security definer set search_path = '' as $$
declare
  v_late interval := make_interval(mins => private.setting_int('late_start_minutes', 5));
  v_due interval := make_interval(hours => private.setting_int('report_due_hours', 12));
  v_from timestamptz := p_from::timestamp at time zone 'UTC';
  v_to timestamptz := (p_to + 1)::timestamp at time zone 'UTC';
begin
  if not private.is_office() then
    raise exception 'only the office sees QC scorecards' using errcode = '42501';
  end if;
  return query
  with c as (
    select cs.team_id, cs.id, cs.starts_at, cs.ends_at, cs.is_assessment,
           private.class_started_at(cs) as started_at,
           (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as mark,
           dr.sent_at as report_at, asm.sent_at as assessment_at
    from public.class_sessions cs
    left join public.daily_reports dr on dr.session_id = cs.id
    left join public.assessments asm on asm.session_id = cs.id
    where cs.starts_at >= v_from and cs.starts_at < v_to and cs.starts_at < now()
      and cs.status not in ('cancelled', 'rescheduled')
  )
  select t.id, t.name, t.qc_id, qp.full_name,
         (select count(*) from c where c.team_id = t.id)::int,
         (select count(*) from c where c.team_id = t.id and c.started_at <= c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id
                                    and (c.started_at > c.starts_at + v_late
                                         or (c.started_at is null and now() >= c.starts_at + v_late and now() < c.ends_at)))::int,
         (select count(*) from c where c.team_id = t.id and c.started_at is null and c.ends_at <= now())::int,
         (select count(*) from c where c.team_id = t.id and c.mark is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at <= c.ends_at + v_due)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is null
                                    and c.ends_at + v_due < now())::int,
         (select count(*) from c where c.team_id = t.id and c.is_assessment and c.assessment_at is null and c.ends_at < now())::int,
         (select count(*) from public.enrollments e where e.team_id = t.id and e.status in ('active', 'paused'))::int,
         (select count(*) from public.weekly_reports w
           join public.enrollments e on e.student_id = w.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where w.week_start between p_from - 6 and p_to and w.sent_at is not null)::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected'))::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected') and r.due_at < now())::int,
         (select am.submitted_at from public.attendance_months am
           where am.team_id = t.id and am.month = date_trunc('month', p_from)::date)
  from public.teams t
  left join public.profiles qp on qp.id = t.qc_id
  order by t.name;
end $$;
revoke execute on function public.qc_scorecard(date, date) from public, anon;
grant execute on function public.qc_scorecard(date, date) to authenticated, service_role;

-- ---------------------------------------------------------------- one team per Teacher (B-176)
create or replace function private.guard_one_team_per_teacher()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_other text;
begin
  if not new.active then return new; end if;
  select t.name into v_other from public.teams t
   where t.active and t.id <> new.id and t.teacher_id = new.teacher_id
   limit 1;
  if v_other is not null then
    raise exception '% already teaches %. Move them off that team first.',
      coalesce((select full_name from public.profiles where id = new.teacher_id), 'This Teacher'), v_other
      using errcode = '22023';
  end if;
  return new;
end $$;
revoke execute on function private.guard_one_team_per_teacher() from public, anon;

-- Named after teams_guard_genders, so the gender rule (B-005) answers first.
create trigger teams_guard_one_team before insert or update of teacher_id, active on public.teams
  for each row execute function private.guard_one_team_per_teacher();

-- ---------------------------------------------------------------- makeups from free slots (B-173)
-- The family's home time zone (the parent's profile), else the shift's.
create or replace function private.enrollment_zone(p_enrollment_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(p.timezone, ''),
                  (select sh.timezone from public.slots sl join public.shifts sh on sh.id = sl.shift_id
                    where sl.id = coalesce(e.slot_id, e.preferred_slot_id)),
                  'Europe/London')
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  join public.profiles p on p.id = f.parent_id
  where e.id = p_enrollment_id
$$;
revoke execute on function private.enrollment_zone(uuid) from public, anon;

-- The team's free slots for a makeup credit: each slot time of the learner's
-- shift (or every shift, if the learner has none), on weekdays in the
-- family's time, from now to the use-by date, where neither the team nor the
-- learner has a class. timezone is the family's, for "Wed 23 Dec, 5:30 PM UK".
create or replace function public.makeup_slots(p_credit_id uuid)
returns table (starts_at timestamptz, ends_at timestamptz, timezone text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_c public.makeup_credits;
  v_team uuid;
  v_student uuid;
  v_minutes int;
  v_shift uuid;
  v_zone text;
begin
  if not private.is_office() then
    raise exception 'only the office books makeups' using errcode = '42501';
  end if;
  select * into v_c from public.makeup_credits where id = p_credit_id;
  if v_c.id is null or v_c.used_session_id is not null or v_c.expires_at < now() then
    raise exception 'this credit is used or expired' using errcode = '22023';
  end if;
  select e.team_id, e.student_id, p.class_minutes, sl.shift_id
    into v_team, v_student, v_minutes, v_shift
  from public.enrollments e
  join public.plans p on p.id = e.plan_id
  left join public.slots sl on sl.id = coalesce(e.slot_id, e.preferred_slot_id)
  where e.id = v_c.enrollment_id;
  v_zone := private.enrollment_zone(v_c.enrollment_id);

  return query
  select distinct x.s, x.s + make_interval(mins => v_minutes), v_zone
  from (
    select ((d::date + sl.start_time)::timestamp at time zone sh.timezone) as s
    from public.slots sl
    join public.shifts sh on sh.id = sl.shift_id
    cross join generate_series((now() at time zone 'UTC')::date - 1, (v_c.expires_at at time zone 'UTC')::date, interval '1 day') d
    where v_shift is null or sl.shift_id = v_shift
  ) x
  where x.s > now()
    and x.s + make_interval(mins => v_minutes) <= v_c.expires_at
    and extract(isodow from x.s at time zone v_zone) <= 5
    and not exists (select 1 from public.class_sessions cs
                    where cs.team_id = v_team and cs.status not in ('cancelled', 'rescheduled')
                      and tstzrange(cs.starts_at, cs.ends_at) && tstzrange(x.s, x.s + make_interval(mins => v_minutes)))
    and not exists (select 1 from public.class_sessions cs
                    join public.enrollments e2 on e2.id = cs.enrollment_id
                    where e2.student_id = v_student and cs.status not in ('cancelled', 'rescheduled')
                      and tstzrange(cs.starts_at, cs.ends_at) && tstzrange(x.s, x.s + make_interval(mins => v_minutes)))
  order by 1
  limit 60;
end $$;

-- As in 20261220000300_requests: refuses a past time and a clash (the
-- team's, or the learner's own class) in words, and tells the family too.
create or replace function public.book_makeup(p_credit_id uuid, p_starts_at timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_c public.makeup_credits;
  v_team uuid;
  v_student uuid;
  v_name text;
  v_parent uuid;
  v_learner uuid;
  v_minutes int;
  v_zone text;
  v_id uuid;
begin
  if not private.is_office() then
    raise exception 'only a coordinator can book makeups' using errcode = '42501';
  end if;
  select * into v_c from public.makeup_credits where id = p_credit_id for update;
  if v_c.id is null or v_c.used_session_id is not null or v_c.expires_at < now() then
    raise exception 'this credit is used or expired' using errcode = '22023';
  end if;
  if p_starts_at <= now() then
    raise exception 'pick a time that has not passed' using errcode = '22023';
  end if;
  select e.team_id, e.student_id, s.full_name, f.parent_id, s.user_id, p.class_minutes
    into v_team, v_student, v_name, v_parent, v_learner, v_minutes
  from public.enrollments e
  join public.plans p on p.id = e.plan_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where e.id = v_c.enrollment_id;
  if exists (select 1 from public.class_sessions cs
             where cs.team_id = v_team and cs.status not in ('cancelled', 'rescheduled')
               and tstzrange(cs.starts_at, cs.ends_at) && tstzrange(p_starts_at, p_starts_at + make_interval(mins => v_minutes))) then
    raise exception 'The team has another class at that time. Pick another slot.' using errcode = '23P01';
  end if;
  if exists (select 1 from public.class_sessions cs
             join public.enrollments e2 on e2.id = cs.enrollment_id
             where e2.student_id = v_student and cs.status not in ('cancelled', 'rescheduled')
               and tstzrange(cs.starts_at, cs.ends_at) && tstzrange(p_starts_at, p_starts_at + make_interval(mins => v_minutes))) then
    raise exception '% has another class at that time. Pick another slot.', v_name using errcode = '23P01';
  end if;

  insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, is_makeup)
  values (v_c.enrollment_id, v_team, p_starts_at, p_starts_at + make_interval(mins => v_minutes), true)
  returning id into v_id;
  update public.makeup_credits set used_session_id = v_id where id = p_credit_id;
  perform private.notify_team(v_team, 'makeup_booked', 'Makeup class booked', 'A makeup class was added to your timetable.',
                              jsonb_build_object('session_id', v_id));
  v_zone := private.enrollment_zone(v_c.enrollment_id);
  perform private.notify(u, 'makeup_booked', 'Makeup class booked',
                         v_name || '''s makeup class is on ' || to_char(p_starts_at at time zone v_zone, 'Dy FMDD Mon, FMHH12:MI AM') || '.',
                         jsonb_build_object('session_id', v_id))
  from unnest(array[v_parent, v_learner]) u
  where u is not null;
  return v_id;
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.makeup_slots(uuid)', 'public.book_makeup(uuid, timestamptz)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- staff lifecycle (B-120)
-- Admin only: each staff member's sign-in email and whether they ever
-- signed in. Invited: never signed in and the email not confirmed. Ended:
-- the profile is inactive. Read through to_jsonb so the columns this reads
-- need not exist on a test database.
create or replace function public.staff_accounts()
returns table (user_id uuid, email text, state text, invited_at timestamptz, last_sign_in_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  return query
  select p.id, u.email,
         case when p.status = 'inactive' then 'ended'
              when coalesce(to_jsonb(u) ->> 'last_sign_in_at', to_jsonb(u) ->> 'email_confirmed_at') is null then 'invited'
              else 'active' end,
         coalesce((to_jsonb(u) ->> 'invited_at')::timestamptz, (to_jsonb(u) ->> 'created_at')::timestamptz),
         (to_jsonb(u) ->> 'last_sign_in_at')::timestamptz
  from public.profiles p
  left join auth.users u on u.id = p.id
  where p.role in ('teacher', 'qc', 'coordinator', 'admin');
end $$;

-- Admin changes a staff member's role (Teacher, QC, Coordinator, Admin).
-- Someone on a team keeps their role until they are moved off it.
create or replace function public.admin_set_staff_role(p_user_id uuid, p_role public.app_role)
returns void language plpgsql security definer set search_path = '' as $$
declare v_old public.app_role; v_team text;
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if p_role not in ('teacher', 'qc', 'coordinator', 'admin') then
    raise exception 'pick Teacher, QC, Coordinator or Admin' using errcode = '22023';
  end if;
  select p.role into v_old from public.profiles p where p.id = p_user_id;
  if v_old is null or v_old not in ('teacher', 'qc', 'coordinator', 'admin') then
    raise exception 'not a staff member' using errcode = 'P0002';
  end if;
  if v_old = p_role then return; end if;
  if p_user_id = auth.uid() then
    raise exception 'you cannot change your own role' using errcode = '22023';
  end if;
  select t.name into v_team from public.teams t where t.active and p_user_id in (t.teacher_id, t.qc_id) limit 1;
  if v_team is not null then
    raise exception 'Move them off % first.', v_team using errcode = '22023';
  end if;
  update public.profiles set role = p_role where id = p_user_id;
  insert into public.audit_log (actor_id, table_name, row_id, action, old_data, new_data)
  values (auth.uid(), 'profiles', p_user_id::text, 'change_role',
          jsonb_build_object('role', v_old), jsonb_build_object('role', p_role));
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.staff_accounts()', 'public.admin_set_staff_role(uuid, public.app_role)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- allot sheet: payment trouble (B-174)
-- As in 20261253000100_team_first_then_pay, plus the family, so the allot
-- sheet can show that the family is on the Overdue list, and the family's
-- time zone, so time chips show the family's time and Pakistan time (B-125).
create or replace view public.allotment_queue with (security_invoker = true) as
select e.id as enrollment_id, e.created_at, s.id as student_id, s.full_name, s.category, s.course,
       s.level, s.birth_year, e.teacher_gender, e.qc_gender, e.preferred_slot_id, e.recording_addon,
       p.class_minutes, f.country,
       coalesce(sub.status = 'active', false) as paid,
       f.id as family_id,
       (select pr.timezone from public.profiles pr where pr.id = f.parent_id) as family_timezone
from public.enrollments e
join public.students s on s.id = e.student_id
join public.families f on f.id = s.family_id
join public.plans p on p.id = e.plan_id
left join public.subscriptions sub on sub.family_id = f.id
where e.status = 'awaiting_team'
  and not (e.team_id is not null and coalesce(e.team_held_until > now(), false));
