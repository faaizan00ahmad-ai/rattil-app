-- R5-5 (B-290, closes B-167): approving payroll before every attendance sheet
-- is in needs a short reason, which is stored and shown to the Admin (Q-20,
-- 2026-12-23). Staff never see it.

alter table public.payroll_runs
  add column approve_reason text check (approve_reason is null or char_length(approve_reason) between 3 and 200);

-- Staff read their own runs (for the payslip status). The reason is the
-- Admin's note, so clients read every column but it; the Admin reads it
-- through payroll_sheet below.
revoke select on public.payroll_runs from anon, authenticated;
do $$
declare c text;
begin
  for c in select column_name from information_schema.columns
           where table_schema = 'public' and table_name = 'payroll_runs' and column_name <> 'approve_reason' loop
    execute format('grant select (%I) on public.payroll_runs to authenticated', c);
  end loop;
end $$;

-- The reason for a run, for the Admin only (null for everyone else).
create or replace function private.payroll_approve_reason(p_run_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select r.approve_reason from public.payroll_runs r where r.id = p_run_id and private.is_admin()
$$;

-- As in 20261264000100_office_ux, with the approval reason at the end.
create or replace view public.payroll_sheet with (security_invoker = true) as
select r.month, r.status as run_status, pi.staff_id, p.full_name, p.role,
       pi.classes_taken, pi.absences, pi.makeups, pi.amount_cents, sp.pay_type, sp.pay_rate_cents,
       pi.base_cents, pi.deduction_cents, pi.adjustment_cents, pi.classes,
       r.built_at, r.approved_at,
       private.payroll_approve_reason(r.id) as approve_reason
from public.payroll_items pi
join public.payroll_runs r on r.id = pi.run_id
join public.profiles p on p.id = pi.staff_id
join public.staff_profiles sp on sp.user_id = pi.staff_id;

-- Payroll is approved once every team with classes that month has submitted
-- its attendance sheet. Before that the Admin can approve with a reason.
drop function public.approve_payroll(date, boolean);
create function public.approve_payroll(p_month date, p_reason text default null)
returns void language plpgsql security invoker set search_path = '' as $$
declare
  v_missing text;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if v_reason is not null and char_length(v_reason) > 200 then
    raise exception 'Keep the reason under 200 characters.' using errcode = '22023';
  end if;
  select string_agg(team_name, ', ' order by team_name) into v_missing
  from public.attendance_month_status(p_month) where classes > 0 and submitted_at is null;
  if v_missing is not null and coalesce(char_length(v_reason), 0) < 3 then
    raise exception 'Give a reason to approve before every sheet is in.' using errcode = '22023';
  end if;
  update public.payroll_runs
     set status = 'approved', approved_by = auth.uid(), approved_at = now(),
         approve_reason = case when char_length(v_reason) >= 3 then v_reason end
   where month = date_trunc('month', p_month)::date and status = 'draft';
  if not found then
    raise exception 'no draft payroll for that month' using errcode = 'P0002';
  end if;
end $$;

revoke execute on function public.approve_payroll(date, text) from public, anon;
grant execute on function public.approve_payroll(date, text) to authenticated, service_role;
revoke execute on function private.payroll_approve_reason(uuid) from public, anon;
grant execute on function private.payroll_approve_reason(uuid) to authenticated, service_role;
