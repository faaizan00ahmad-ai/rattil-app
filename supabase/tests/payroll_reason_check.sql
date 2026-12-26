-- R5-5 (B-290, closes B-167): approving payroll before every sheet is in
-- needs a reason, which is stored and only the Admin reads.
-- 1. approve_payroll(date, text): anon may not run it; authenticated and
--    service_role may. The old (date, boolean) form is gone.
-- 2. With a sheet missing: no reason or a blank reason raises 22023.
-- 3. A Coordinator gets 42501.
-- 4. With a reason, it approves and stores the reason, approved_by and
--    approved_at. The Admin reads the reason in payroll_sheet; the staff
--    member does not, nor from payroll_runs.
-- 5. With every sheet in, it approves with no reason.
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a transaction
-- that rolls back. Prints "PAYROLL REASON CHECK PASSED" when all rules hold.
begin;

-- Two past months far from the demo timetable, each with one class for
-- Team Amina (Teacher Amina …11, QC Sana …12). In 2025-01 the sheet is
-- missing; in 2025-02 it is in.
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status, group_id)
select gen_random_uuid(), e.id, e.team_id, x.s, x.s + interval '30 minutes', 'done', gen_random_uuid()
  from (values (timestamptz '2025-01-15 10:00+00'), (timestamptz '2025-02-15 10:00+00')) x(s)
  cross join lateral (select e.id, e.team_id from public.enrollments e
                       where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' limit 1) e;
insert into public.attendance_months (team_id, month, submitted_at)
values ('d0000000-0000-4000-8000-0000000000f1', '2025-02-01', now());

do $$ begin
  if has_function_privilege('anon', 'public.approve_payroll(date, text)', 'execute') then
    raise exception 'PAYROLL REASON CHECK: anon may run approve_payroll';
  end if;
  if not has_function_privilege('authenticated', 'public.approve_payroll(date, text)', 'execute')
     or not has_function_privilege('service_role', 'public.approve_payroll(date, text)', 'execute') then
    raise exception 'PAYROLL REASON CHECK: authenticated or service_role may not run approve_payroll';
  end if;
  if to_regprocedure('public.approve_payroll(date, boolean)') is not null then
    raise exception 'PAYROLL REASON CHECK: the old approve_payroll(date, boolean) is still there';
  end if;
  if has_column_privilege('authenticated', 'public.payroll_runs', 'approve_reason', 'select') then
    raise exception 'PAYROLL REASON CHECK: clients can read payroll_runs.approve_reason directly';
  end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.build_payroll('2025-01-01');
  perform public.build_payroll('2025-02-01');
  if not exists (select 1 from public.attendance_month_status('2025-01-01')
                  where team_name = 'Team Amina' and classes > 0 and submitted_at is null) then
    raise exception 'PAYROLL REASON CHECK: the test month has no missing sheet';
  end if;
  begin
    perform public.approve_payroll('2025-01-01');
    raise exception 'PAYROLL REASON CHECK: approved with a sheet missing and no reason';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.approve_payroll('2025-01-01', '  ');
    raise exception 'PAYROLL REASON CHECK: approved with a blank reason';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.approve_payroll('2025-01-01', ' ok ');
    raise exception 'PAYROLL REASON CHECK: approved with a two-letter reason';
  exception when invalid_parameter_value then null;
  end;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator
do $$ begin
  perform public.approve_payroll('2025-01-01', 'Sana is ill; paying on the plan');
  raise exception 'PAYROLL REASON CHECK: a Coordinator approved payroll';
exception when insufficient_privilege then null;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.approve_payroll('2025-01-01', '  Sana is ill; paying on the plan ');
  if (select distinct approve_reason from public.payroll_sheet where month = '2025-01-01')
       is distinct from 'Sana is ill; paying on the plan' then
    raise exception 'PAYROLL REASON CHECK: the Admin does not read the stored reason';
  end if;
  if (select distinct run_status from public.payroll_sheet where month = '2025-01-01') <> 'approved' then
    raise exception 'PAYROLL REASON CHECK: the month with a reason was not approved';
  end if;
  perform public.approve_payroll('2025-02-01');
  if (select distinct run_status from public.payroll_sheet where month = '2025-02-01') <> 'approved'
     or (select distinct approve_reason from public.payroll_sheet where month = '2025-02-01') is not null then
    raise exception 'PAYROLL REASON CHECK: with every sheet in it did not approve with no reason';
  end if;
end $$;
reset role;

do $$ begin
  if not exists (select 1 from public.payroll_runs
                  where month = '2025-01-01' and status = 'approved'
                    and approve_reason = 'Sana is ill; paying on the plan'
                    and approved_by = 'd0000000-0000-4000-8000-0000000000ad' and approved_at is not null) then
    raise exception 'PAYROLL REASON CHECK: the reason, approver or time was not stored';
  end if;
end $$;

-- The QC paid that month reads the status but not the reason.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- QC Sana
do $$ begin
  if not exists (select 1 from public.payroll_sheet where month = '2025-01-01' and run_status = 'approved') then
    raise exception 'PAYROLL REASON CHECK: the QC cannot see their approved pay line';
  end if;
  if exists (select 1 from public.payroll_sheet where month = '2025-01-01' and approve_reason is not null) then
    raise exception 'PAYROLL REASON CHECK: staff read the approval reason';
  end if;
  begin
    perform approve_reason from public.payroll_runs;
    raise exception 'PAYROLL REASON CHECK: staff read payroll_runs.approve_reason';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

select 'PAYROLL REASON CHECK PASSED';
rollback;
