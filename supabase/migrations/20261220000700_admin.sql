-- Phase 8: admin dashboard, staff and teams, payroll.

-- ---------------------------------------------------------------- dashboard
create or replace function public.admin_dashboard()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  if not private.is_office() then
    raise exception 'office staff only' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'active_learners', (select count(*) from public.enrollments where status = 'active'),
    'awaiting_team', (select count(*) from public.enrollments where status = 'awaiting_team'),
    'paused_learners', (select count(*) from public.enrollments where status = 'paused'),
    'classes_today', (select count(*) from public.class_sessions
                       where starts_at >= date_trunc('day', now()) and starts_at < date_trunc('day', now()) + interval '1 day'
                         and status not in ('cancelled', 'rescheduled')),
    'attendance_pct_30d', (select round(100.0 * count(*) filter (where a.mark in ('present', 'late')) / nullif(count(*), 0), 1)
                            from public.attendance a join public.class_sessions cs on cs.id = a.session_id
                            where a.attendee = 'student' and cs.starts_at > now() - interval '30 days'),
    'overdue_families', (select count(*) from public.subscriptions where status = 'past_due'),
    'open_complaints', (select count(*) from public.requests where type = 'complaint' and status in ('open', 'in_progress', 'escalated')),
    'revenue_this_month', coalesce((select jsonb_object_agg(currency, cents) from (
                            select currency::text, sum(amount_cents) as cents from public.payments
                            where status = 'paid' and paid_at >= date_trunc('month', now()) group by currency) r), '{}'),
    -- Free seats per shift and teacher gender: team slots not yet taken.
    'free_capacity', coalesce((select jsonb_agg(row_to_json(c)) from (
        select sh.name as shift, sp.gender::text as teacher_gender,
               count(*) filter (where not exists (
                 select 1 from public.enrollments e where e.team_id = t.id and e.slot_id = sl.id and e.status in ('active', 'paused'))) as free_slots,
               count(*) as total_slots
        from public.teams t
        join public.staff_profiles sp on sp.user_id = t.teacher_id
        cross join public.slots sl
        join public.shifts sh on sh.id = sl.shift_id
        where t.active
        group by sh.name, sp.gender
        order by sh.name, sp.gender) c), '[]')
  ) into v;
  return v;
end $$;

-- ---------------------------------------------------------------- staff and teams
-- Staff list for the office (names, role, gender, team). No contact details.
create view public.staff_directory with (security_invoker = true) as
select p.id, p.full_name, p.role, p.status, sp.gender, sp.pay_type, sp.pay_rate_cents, sp.courses,
       (select t.name from public.teams t where t.active and p.id in (t.teacher_id, t.qc_id) limit 1) as team_name
from public.profiles p
join public.staff_profiles sp on sp.user_id = p.id
where p.role in ('teacher', 'qc', 'coordinator', 'admin');

create view public.team_overview with (security_invoker = true) as
select t.id, t.name, t.active, t.max_classes_per_day,
       tp.full_name as teacher_name, ts.gender as teacher_gender,
       qp.full_name as qc_name, qs.gender as qc_gender,
       (select count(*)::int from public.enrollments e where e.team_id = t.id and e.status in ('active', 'paused')) as learners
from public.teams t
join public.profiles tp on tp.id = t.teacher_id
join public.staff_profiles ts on ts.user_id = t.teacher_id
join public.profiles qp on qp.id = t.qc_id
join public.staff_profiles qs on qs.user_id = t.qc_id;

-- Called by the invite-staff Edge Function after it creates the login.
create or replace function public.setup_staff(p_user_id uuid, p_full_name text, p_role public.app_role,
                                              p_gender public.gender, p_pay_type public.pay_type, p_pay_rate_cents int)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_role = 'parent' then
    raise exception 'staff role required' using errcode = '22023';
  end if;
  update public.profiles set role = p_role, full_name = p_full_name where id = p_user_id;
  insert into public.staff_profiles (user_id, gender, pay_type, pay_rate_cents)
  values (p_user_id, p_gender, p_pay_type, p_pay_rate_cents)
  on conflict (user_id) do update set gender = excluded.gender, pay_type = excluded.pay_type, pay_rate_cents = excluded.pay_rate_cents;
end $$;
revoke execute on function public.setup_staff(uuid, text, public.app_role, public.gender, public.pay_type, int) from public, anon, authenticated;
grant execute on function public.setup_staff(uuid, text, public.app_role, public.gender, public.pay_type, int) to service_role;

-- ---------------------------------------------------------------- payroll
-- Classes count toward pay when the staff member was there, even if the
-- learner did not come. Absences do not count; makeups taught do.
-- Per-class pay: classes x rate. Monthly pay: rate, less a share for each absence.
create view public.staff_month_activity with (security_invoker = true) as
select date_trunc('month', cs.starts_at)::date as month, sp.user_id as staff_id,
       count(*) filter (where a.mark in ('present', 'late')) as classes_taken,
       count(*) filter (where a.mark = 'absent') as absences,
       count(*) filter (where a.mark in ('present', 'late') and cs.is_makeup) as makeups
from public.class_sessions cs
join public.teams t on t.id = cs.team_id
join public.staff_profiles sp on sp.user_id in (t.teacher_id, t.qc_id)
join public.attendance a on a.session_id = cs.id
  and a.attendee = case when sp.user_id = t.teacher_id then 'teacher' else 'qc' end::public.attendee_type
where cs.status not in ('cancelled', 'rescheduled')
  and (sp.user_id = auth.uid() or private.is_office())
group by 1, 2;

create or replace function public.build_payroll(p_month date)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare v_run uuid; v_month date := date_trunc('month', p_month)::date;
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if exists (select 1 from public.payroll_runs where month = v_month and status <> 'draft') then
    raise exception 'payroll for this month is already approved' using errcode = '22023';
  end if;
  insert into public.payroll_runs (month) values (v_month)
  on conflict (month) do update set month = excluded.month
  returning id into v_run;
  delete from public.payroll_items where run_id = v_run;
  insert into public.payroll_items (run_id, staff_id, classes_taken, absences, makeups, amount_cents)
  select v_run, sp.user_id, coalesce(m.classes_taken, 0), coalesce(m.absences, 0), coalesce(m.makeups, 0),
         case sp.pay_type
           when 'per_class' then coalesce(m.classes_taken, 0) * sp.pay_rate_cents
           -- monthly salary less salary / classes_per_month for each absence not made up;
           -- learner no-shows are still paid (the staff member was there)
           else greatest(sp.pay_rate_cents - round(sp.pay_rate_cents::numeric
                  * greatest(coalesce(m.absences, 0) - coalesce(m.makeups, 0), 0)
                  / private.setting_int('payroll_classes_per_month', 220))::int, 0)
         end
  from public.staff_profiles sp
  join public.profiles p on p.id = sp.user_id and p.role in ('teacher', 'qc')
  left join public.staff_month_activity m on m.staff_id = sp.user_id and m.month = v_month;
  return v_run;
end $$;

create or replace function public.approve_payroll(p_month date)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  update public.payroll_runs set status = 'approved', approved_by = auth.uid(), approved_at = now()
   where month = date_trunc('month', p_month)::date and status = 'draft';
  if not found then
    raise exception 'no draft payroll for that month' using errcode = 'P0002';
  end if;
end $$;

create view public.payroll_sheet with (security_invoker = true) as
select r.month, r.status as run_status, pi.staff_id, p.full_name, p.role,
       pi.classes_taken, pi.absences, pi.makeups, pi.amount_cents, sp.pay_type, sp.pay_rate_cents
from public.payroll_items pi
join public.payroll_runs r on r.id = pi.run_id
join public.profiles p on p.id = pi.staff_id
join public.staff_profiles sp on sp.user_id = pi.staff_id;

-- Staff need to read the run status of their own pay lines.
create policy "staff see runs with their pay" on public.payroll_runs for select to authenticated
  using (exists (select 1 from public.payroll_items pi where pi.run_id = payroll_runs.id and pi.staff_id = auth.uid()));
-- Staff see their own pay rate (in staff_directory and payroll_sheet).
create policy "staff see own profile name" on public.profiles for select to authenticated
  using (id = auth.uid());

revoke execute on function public.admin_dashboard() from anon;
revoke execute on function public.build_payroll(date) from anon;
revoke execute on function public.approve_payroll(date) from anon;

-- Coordinator's overdue list: families in the grace period or paused.
create view public.overdue_families with (security_invoker = true) as
select f.id as family_id, p.full_name as parent_name, f.country, sub.status, sub.grace_until,
       (select string_agg(s.full_name, ', ' order by s.full_name) from public.students s where s.family_id = f.id) as learners
from public.subscriptions sub
join public.families f on f.id = sub.family_id
join public.profiles p on p.id = f.parent_id
where sub.status = 'past_due' and private.is_office();
