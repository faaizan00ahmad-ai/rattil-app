-- Office UX pass (Coordinator and Admin): payroll status time and payslip
-- detail, setting limits, "Reminder sent" on the monitor, complaints
-- resolved with what was done, the dashboard money cards, the facts the
-- team-change and price-change confirmations show, and ending a staff
-- member's employment (B-030, finishing B-120).

-- ---------------------------------------------------------------- payroll (B-166, B-168)
-- When the draft was last built, for "Draft, built 9:01 PM".
alter table public.payroll_runs add column built_at timestamptz;

create or replace function private.stamp_payroll_built()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.status = 'draft' then
    new.built_at := now();
  end if;
  return new;
end $$;

create trigger payroll_runs_built before insert or update on public.payroll_runs
  for each row execute function private.stamp_payroll_built();

-- As in 20261259000100_office_batch1, with when it was built and approved.
create or replace view public.payroll_sheet with (security_invoker = true) as
select r.month, r.status as run_status, pi.staff_id, p.full_name, p.role,
       pi.classes_taken, pi.absences, pi.makeups, pi.amount_cents, sp.pay_type, sp.pay_rate_cents,
       pi.base_cents, pi.deduction_cents, pi.adjustment_cents, pi.classes,
       r.built_at, r.approved_at
from public.payroll_items pi
join public.payroll_runs r on r.id = pi.run_id
join public.profiles p on p.id = pi.staff_id
join public.staff_profiles sp on sp.user_id = pi.staff_id;

-- The classes a staff member was marked absent for in a month (UTC, as the
-- attendance sheet), with the learner's name: the payslip's deductions.
-- Staff see their own; the office anyone's.
create or replace function public.pay_absences(p_month date, p_staff_id uuid default null)
returns table (session_id uuid, starts_at timestamptz, learner text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_staff uuid := coalesce(p_staff_id, auth.uid());
  v_from timestamptz := date_trunc('month', p_month)::timestamp at time zone 'UTC';
begin
  if v_staff is distinct from auth.uid() and not private.is_office() then
    raise exception 'you can only see your own pay' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, s.full_name
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.attendance a on a.session_id = cs.id
   and a.attendee = case when cs.teacher_id = v_staff then 'teacher'::public.attendee_type else 'qc'::public.attendee_type end
  where v_staff in (cs.teacher_id, cs.qc_id)
    and cs.starts_at >= v_from and cs.starts_at < v_from + interval '1 month'
    and cs.status not in ('cancelled', 'rescheduled')
    and a.mark = 'absent'
  order by cs.starts_at;
end $$;

-- ---------------------------------------------------------------- setting limits (B-111)
-- Each number rule has a range; the app shows it under the field.
create or replace function private.setting_range(p_key text)
returns int[] language sql immutable set search_path = '' as $$
  select case p_key
    when 'cancel_notice_hours' then array[0, 72]
    when 'grace_days' then array[0, 30]
    when 'late_after_minutes' then array[1, 60]
    when 'absent_after_minutes' then array[1, 120]
    when 'makeup_credits_per_month' then array[0, 10]
    when 'time_changes_per_month' then array[0, 10]
    when 'sibling_discount_pct' then array[0, 100]
    when 'reminder_minutes_before' then array[0, 240]
    when 'recording_retention_days' then array[1, 365]
    when 'max_learners_per_team_shift' then array[1, 50]
    when 'payroll_classes_per_month' then array[1, 1000]
    when 'max_learners_per_family' then array[1, 20]
    when 'complaint_ack_hours' then array[1, 168]
    when 'complaint_resolve_hours' then array[1, 336]
    when 'complaint_reopen_days' then array[0, 90]
    when 'report_due_hours' then array[1, 72]
    when 'late_start_minutes' then array[1, 60]
    when 'team_hold_hours' then array[1, 168]
    when 'team_wait_days' then array[1, 60]
  end
$$;

create or replace function private.check_setting_range()
returns trigger language plpgsql set search_path = '' as $$
declare v_range int[] := private.setting_range(new.key); v numeric;
begin
  if v_range is null then return new; end if;
  if jsonb_typeof(new.value) <> 'number' then
    raise exception 'Enter a whole number for this setting.' using errcode = '22023';
  end if;
  v := (new.value #>> '{}')::numeric;
  if v <> trunc(v) or v < v_range[1] or v > v_range[2] then
    raise exception 'Enter a whole number from % to %.', v_range[1], v_range[2] using errcode = '22023';
  end if;
  return new;
end $$;

create trigger app_settings_range before insert or update on public.app_settings
  for each row execute function private.check_setting_range();

-- ---------------------------------------------------------------- "Reminder sent" (B-159)
-- Every reminder the office sends a QC, so every office screen shows it.
create table public.office_nudges (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  session_id uuid references public.class_sessions (id) on delete cascade,
  sent_by uuid references public.profiles (id) on delete set null,
  message text not null,
  sent_at timestamptz not null default now()
);
create index on public.office_nudges (session_id, sent_at);
alter table public.office_nudges enable row level security;
create policy "office sees reminders" on public.office_nudges for select to authenticated using (private.is_office());

-- As in 20261222000100_qc_oversight, and the class it is about is kept.
drop function public.nudge_qc(uuid, text);
create function public.nudge_qc(p_team_id uuid, p_message text, p_session_id uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_qc uuid;
begin
  if not private.is_office() then
    raise exception 'only the office sends reminders' using errcode = '42501';
  end if;
  if coalesce(trim(p_message), '') = '' then
    raise exception 'write the reminder' using errcode = '22023';
  end if;
  select qc_id into v_qc from public.teams where id = p_team_id;
  if v_qc is null then
    raise exception 'team not found' using errcode = 'P0002';
  end if;
  if p_session_id is not null
     and not exists (select 1 from public.class_sessions where id = p_session_id and team_id = p_team_id) then
    raise exception 'that class is not this team''s' using errcode = '22023';
  end if;
  insert into public.office_nudges (team_id, session_id, sent_by, message)
  values (p_team_id, p_session_id, auth.uid(), trim(p_message));
  perform private.notify(v_qc, 'reminder', 'Reminder from the office', trim(p_message),
                         jsonb_build_object('team_id', p_team_id, 'from', auth.uid(), 'session_id', p_session_id));
end $$;

-- The last reminder for each class starting in [p_from, p_to), and who sent it.
create or replace function public.class_nudges(p_from timestamptz, p_to timestamptz)
returns table (session_id uuid, sent_at timestamptz, sent_by_name text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'office staff only' using errcode = '42501';
  end if;
  return query
  select distinct on (n.session_id) n.session_id, n.sent_at, p.full_name
  from public.office_nudges n
  join public.class_sessions cs on cs.id = n.session_id
  left join public.profiles p on p.id = n.sent_by
  where cs.starts_at >= p_from and cs.starts_at < p_to
  order by n.session_id, n.sent_at desc;
end $$;

-- ---------------------------------------------------------------- a complaint is resolved with what was done (B-180)
create or replace function private.complaint_resolution_needed()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.type = 'complaint' and new.status = 'resolved' and old.status is distinct from 'resolved'
     and coalesce(trim(new.resolution), '') = '' then
    raise exception 'Write what was done before resolving.' using errcode = '22023';
  end if;
  return new;
end $$;

create trigger requests_resolution_needed before update of status on public.requests
  for each row execute function private.complaint_resolution_needed();

-- ---------------------------------------------------------------- dashboard money (B-181)
-- Per currency: paid this month and last month (less refunds), and
-- payments that failed this month.
create or replace function public.admin_money_summary()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_this timestamptz := date_trunc('month', now());
  v_last timestamptz := date_trunc('month', now()) - interval '1 month';
  v jsonb;
begin
  if not private.is_office() then
    raise exception 'office staff only' using errcode = '42501';
  end if;
  select coalesce(jsonb_object_agg(currency, jsonb_build_object('this_month', this_month, 'last_month', last_month,
                                                                'failed', failed)), '{}')
  into v
  from (
    select m.currency,
           coalesce(sum(m.cents) filter (where m.at >= v_this), 0)::int as this_month,
           coalesce(sum(m.cents) filter (where m.at >= v_last and m.at < v_this), 0)::int as last_month,
           coalesce(sum(m.failed), 0)::int as failed
    from (
      select currency::text, amount_cents as cents, paid_at as at, 0 as failed
        from public.payments where status = 'paid' and paid_at >= v_last
      union all
      select currency::text, -amount_cents, settled_at, 0
        from public.refunds where status = 'succeeded' and settled_at >= v_last
      union all
      select currency::text, 0, created_at, 1
        from public.payments where status in ('open', 'uncollectible', 'failed') and created_at >= v_this
    ) m
    group by m.currency
  ) x;
  return v;
end $$;

-- ---------------------------------------------------------------- confirmation facts (B-171)
-- What changing a team's Teacher or QC touches: its learners and the
-- families who asked for a female Teacher or QC.
create or replace function public.team_change_impact(p_team_id uuid)
returns table (learners int, families_female_teacher int, families_female_qc int)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  return query
  select count(*)::int,
         count(distinct s.family_id) filter (where e.teacher_gender = 'female')::int,
         count(distinct s.family_id) filter (where e.qc_gender = 'female')::int
  from public.enrollments e
  join public.students s on s.id = e.student_id
  where e.team_id = p_team_id and e.status in ('awaiting_team', 'active', 'paused');
end $$;

-- How many families pay for a plan now (they get the price-change notice).
create or replace function public.plan_families(p_plan_id uuid)
returns int language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  return (select count(distinct s.family_id)::int
          from public.enrollments e join public.students s on s.id = e.student_id
          where e.plan_id = p_plan_id and e.status in ('active', 'paused'));
end $$;

-- ---------------------------------------------------------------- end employment (B-030, B-120)
-- An ended staff member's profile is 'inactive'. Their role no longer
-- counts (so every role check refuses), and a restrictive policy on every
-- table hides all rows from them. The deactivate-staff function also bans
-- the login and deletes their device tokens. History stays.
create or replace function private.account_active()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select status <> 'inactive' from public.profiles where id = auth.uid()), true)
$$;

create or replace function private.my_role()
returns public.app_role language sql stable security definer set search_path = '' as $$
  select role from public.profiles where id = auth.uid() and status <> 'inactive'
$$;

do $$
declare t text;
begin
  for t in select tablename from pg_tables
           where schemaname = 'public' and rowsecurity and tablename <> 'profiles' loop
    execute format('create policy "ended accounts see nothing" on public.%I as restrictive for all to authenticated '
                   'using ((select private.account_active())) with check ((select private.account_active()))', t);
  end loop;
end $$;

create or replace function public.admin_set_staff_active(p_user_id uuid, p_active boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_role public.app_role; v_old public.record_status; v_team text;
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  select p.role, p.status into v_role, v_old from public.profiles p where p.id = p_user_id;
  if v_role is null or v_role not in ('teacher', 'qc', 'coordinator', 'admin') then
    raise exception 'not a staff member' using errcode = 'P0002';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'you cannot end your own employment' using errcode = '22023';
  end if;
  if not p_active then
    select t.name into v_team from public.teams t where t.active and p_user_id in (t.teacher_id, t.qc_id) limit 1;
    if v_team is not null then
      raise exception 'Move them off % first.', v_team using errcode = '22023';
    end if;
  end if;
  update public.profiles set status = case when p_active then 'active' else 'inactive' end::public.record_status
   where id = p_user_id;
  if not p_active then
    delete from public.device_tokens where user_id = p_user_id;
  end if;
  insert into public.audit_log (actor_id, table_name, row_id, action, old_data, new_data)
  values (auth.uid(), 'profiles', p_user_id::text, case when p_active then 'reactivate' else 'end_employment' end,
          jsonb_build_object('status', v_old), jsonb_build_object('status', case when p_active then 'active' else 'inactive' end));
end $$;

-- As in 20261259000100_office_batch1: someone whose employment ended gets a
-- pay line only for a month they still had classes in.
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
    where p.status <> 'inactive' or coalesce(m.classes, 0) > 0
  ) x;
  return v_run;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.pay_absences(date, uuid)', 'public.nudge_qc(uuid, text, uuid)', 'public.class_nudges(timestamptz, timestamptz)',
    'public.admin_money_summary()', 'public.team_change_impact(uuid)', 'public.plan_families(uuid)',
    'public.admin_set_staff_active(uuid, boolean)', 'public.build_payroll(date)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
