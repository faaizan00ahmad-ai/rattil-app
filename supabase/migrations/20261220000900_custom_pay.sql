-- Pay is set per person, not by one fixed formula. For each Teacher or QC
-- the admin chooses: monthly salary or per class, the rate, how an absence
-- is deducted (a fixed amount, or salary / N classes with N per person or
-- the academy default), and one-off adjustments (bonus or deduction) for a
-- month, each with a note. Only the admin can change pay.

alter table public.staff_profiles
  add column classes_per_month smallint check (classes_per_month between 1 and 1000),
  add column absence_deduction_cents integer check (absence_deduction_cents >= 0),
  add constraint pay_rate_not_negative check (pay_rate_cents >= 0);

comment on column public.staff_profiles.classes_per_month is
  'Monthly pay: an absence not made up deducts salary / this. Null = app setting payroll_classes_per_month.';
comment on column public.staff_profiles.absence_deduction_cents is
  'Monthly pay: fixed deduction per absence not made up. Overrides classes_per_month when set.';

-- Coordinators manage staff profiles (courses, hours) but not pay.
create or replace function private.guard_staff_pay()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and not private.is_admin()
     and (tg_op = 'INSERT' and (new.pay_rate_cents <> 0 or new.classes_per_month is not null or new.absence_deduction_cents is not null)
          or tg_op = 'UPDATE' and (new.pay_type, new.pay_rate_cents, new.classes_per_month, new.absence_deduction_cents)
                             is distinct from (old.pay_type, old.pay_rate_cents, old.classes_per_month, old.absence_deduction_cents)) then
    raise exception 'only an admin can change pay' using errcode = '42501';
  end if;
  return new;
end $$;

create trigger staff_pay_admin_only before insert or update on public.staff_profiles
  for each row execute function private.guard_staff_pay();

create or replace function public.set_staff_pay(
  p_user_id uuid, p_pay_type public.pay_type, p_pay_rate_cents int,
  p_classes_per_month int default null, p_absence_deduction_cents int default null
) returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  update public.staff_profiles
     set pay_type = p_pay_type, pay_rate_cents = p_pay_rate_cents,
         classes_per_month = p_classes_per_month, absence_deduction_cents = p_absence_deduction_cents
   where user_id = p_user_id;
  if not found then
    raise exception 'no such staff member' using errcode = 'P0002';
  end if;
end $$;

-- ---------------------------------------------------------------- one-off adjustments
create table public.payroll_adjustments (
  id uuid primary key default gen_random_uuid(),
  month date not null check (month = date_trunc('month', month)::date),
  staff_id uuid not null references public.staff_profiles (user_id) on delete cascade,
  amount_cents integer not null check (amount_cents <> 0),   -- + bonus, - deduction
  note text not null check (length(trim(note)) between 2 and 300),
  created_by uuid references public.profiles (id) default auth.uid(),
  created_at timestamptz not null default now()
);
create index on public.payroll_adjustments (month, staff_id);
alter table public.payroll_adjustments enable row level security;

create policy "admin manages adjustments" on public.payroll_adjustments for all to authenticated
  using (private.is_admin()) with check (private.is_admin());
create policy "staff see own adjustments" on public.payroll_adjustments for select to authenticated
  using (staff_id = auth.uid());

create or replace function private.month_is_open(p_month date)
returns boolean language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.payroll_runs where month = date_trunc('month', p_month)::date and status <> 'draft')
$$;

create or replace function public.add_pay_adjustment(p_month date, p_staff_id uuid, p_amount_cents int, p_note text)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare v_id uuid;
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if not private.month_is_open(p_month) then
    raise exception 'payroll for this month is already approved' using errcode = '22023';
  end if;
  insert into public.payroll_adjustments (month, staff_id, amount_cents, note)
  values (date_trunc('month', p_month)::date, p_staff_id, p_amount_cents, trim(p_note))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.remove_pay_adjustment(p_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if not private.month_is_open((select month from public.payroll_adjustments where id = p_id)) then
    raise exception 'payroll for this month is already approved' using errcode = '22023';
  end if;
  delete from public.payroll_adjustments where id = p_id;
end $$;

-- ---------------------------------------------------------------- payroll with per-person rules
alter table public.payroll_items
  add column base_cents integer not null default 0,
  add column deduction_cents integer not null default 0,
  add column adjustment_cents integer not null default 0;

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

  insert into public.payroll_items (run_id, staff_id, classes_taken, absences, makeups,
                                    base_cents, deduction_cents, adjustment_cents, amount_cents)
  select v_run, x.user_id, x.taken, x.absences, x.makeups, x.base, x.deduction, x.adjustment,
         greatest(x.base - x.deduction + x.adjustment, 0)
  from (
    select sp.user_id,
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

create or replace view public.payroll_sheet with (security_invoker = true) as
select r.month, r.status as run_status, pi.staff_id, p.full_name, p.role,
       pi.classes_taken, pi.absences, pi.makeups, pi.amount_cents, sp.pay_type, sp.pay_rate_cents,
       pi.base_cents, pi.deduction_cents, pi.adjustment_cents
from public.payroll_items pi
join public.payroll_runs r on r.id = pi.run_id
join public.profiles p on p.id = pi.staff_id
join public.staff_profiles sp on sp.user_id = pi.staff_id;

create or replace view public.staff_directory with (security_invoker = true) as
select p.id, p.full_name, p.role, p.status, sp.gender, sp.pay_type, sp.pay_rate_cents, sp.courses,
       (select t.name from public.teams t where t.active and p.id in (t.teacher_id, t.qc_id) limit 1) as team_name,
       sp.classes_per_month, sp.absence_deduction_cents
from public.profiles p
join public.staff_profiles sp on sp.user_id = p.id
where p.role in ('teacher', 'qc', 'coordinator', 'admin');
