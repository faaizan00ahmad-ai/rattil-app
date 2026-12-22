-- B-021 (R1-21): cooling-off refund, and the Admin Refunds screen.
--
-- GB and IE families may cancel within 14 days of their first payment. If
-- classes started inside the 14 days (express start, B-020), the academy keeps
-- only the value of the classes taken:
--   refund = paid - sum over learners of (classes taken x monthly fee / classes in that month)
-- where "classes in that month" is the weekdays (Monday to Friday, less
-- academy holidays) of the month of the payment, in the family's time zone,
-- and "taken" is a class of that learner since the payment that has started
-- and was not cancelled.
--
-- * cooling_off_refund(family): what the parent sees before confirming.
-- * request_cooling_off_refund(): the parent asks; a refunds row (requested)
--   is stored with the numbers, the Admins are told.
-- * Admin Refunds screen: refund_list(); the Admin issues it through the
--   billing-portal function (action refund), which calls refund_to_issue()
--   (service role: recomputes the amount, marks it pending), refunds the
--   payment in Stripe and cancels the subscription at once.
-- * Stripe tells us the result (refund.created / refund.updated):
--   stripe_refund_changed() marks it succeeded or failed and stores a notice.
-- * The dashboard's revenue this month is net of refunds.

create table public.refunds (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  payment_id uuid references public.payments (id) on delete set null,
  reason text not null default 'cooling_off' check (reason in ('cooling_off')),
  status text not null default 'requested' check (status in ('requested', 'pending', 'succeeded', 'failed', 'cancelled')),
  paid_cents int not null,
  charge_cents int not null,
  amount_cents int not null check (amount_cents >= 0),
  currency public.currency not null,
  classes_taken int not null,
  details jsonb not null default '[]',
  stripe_refund_id text unique,
  requested_by uuid references public.profiles (id) on delete set null,
  requested_at timestamptz not null default now(),
  issued_by uuid references public.profiles (id) on delete set null,
  issued_at timestamptz,
  settled_at timestamptz
);
create index refunds_family on public.refunds (family_id);
-- One open refund per family.
create unique index refunds_one_open on public.refunds (family_id) where status in ('requested', 'pending');
alter table public.refunds enable row level security;
revoke all on public.refunds from anon, authenticated;
grant select on public.refunds to authenticated;
create policy "family parent or office reads refunds" on public.refunds for select to authenticated
  using (private.is_office()
         or exists (select 1 from public.families f where f.id = family_id and f.parent_id = auth.uid()));
create trigger audit_refunds after insert or update or delete on public.refunds
  for each row execute function private.audit();

-- The rule, in one place: paid less the value of the classes taken.
create or replace function private.refund_due(p_paid int, p_monthly int, p_taken int, p_in_month int)
returns int language sql immutable set search_path = '' as $$
  select greatest(p_paid - round(p_monthly::numeric * p_taken / greatest(p_in_month, 1))::int, 0)
$$;

-- Weekdays (Monday to Friday) of a month, less academy holidays.
create or replace function private.classes_in_month(p_day date)
returns int language sql stable security definer set search_path = '' as $$
  select count(*)::int
  from generate_series(date_trunc('month', p_day)::date,
                       (date_trunc('month', p_day) + interval '1 month' - interval '1 day')::date, interval '1 day') d
  where extract(isodow from d) <= 5
    and not exists (select 1 from public.academy_holidays h where h.day = d::date)
$$;

-- The refund a family would get if they cancelled now (p_now for tests).
create or replace function private.cooling_off_refund(p_family_id uuid, p_now timestamptz)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_pay public.payments;
  v_tz text := private.family_timezone(p_family_id);
  v_in_month int;
  v_details jsonb;
  v_charge int;
  v_taken int;
begin
  select p.* into v_pay from public.payments p join public.subscriptions s on s.id = p.subscription_id
  where s.family_id = p_family_id and p.status = 'paid' and p.paid_at is not null
  order by p.paid_at limit 1;
  if v_pay.id is null or not private.has_cooling_off(p_family_id)
     or v_pay.paid_at <= p_now - interval '14 days'
     or exists (select 1 from public.payments p2 where p2.subscription_id = v_pay.subscription_id
                and p2.status = 'paid' and p2.id <> v_pay.id) then
    return jsonb_build_object('eligible', false);
  end if;
  v_in_month := private.classes_in_month((v_pay.paid_at at time zone v_tz)::date);
  select coalesce(jsonb_agg(jsonb_build_object('learner', x.student_name, 'monthly_cents', x.total_cents,
                                               'taken', x.taken, 'charge_cents', x.charge)), '[]'),
         coalesce(sum(x.charge), 0)::int, coalesce(sum(x.taken), 0)::int
    into v_details, v_charge, v_taken
  from (
    select q.student_name, q.total_cents,
           (select count(*)::int from public.class_sessions cs
             where cs.enrollment_id = q.enrollment_id and cs.starts_at >= v_pay.paid_at and cs.starts_at <= p_now
               and cs.status not in ('cancelled', 'rescheduled')) as taken,
           round(q.total_cents::numeric * (select count(*) from public.class_sessions cs
             where cs.enrollment_id = q.enrollment_id and cs.starts_at >= v_pay.paid_at and cs.starts_at <= p_now
               and cs.status not in ('cancelled', 'rescheduled')) / greatest(v_in_month, 1))::int as charge
    from public.quote_family(p_family_id) q
  ) x;
  return jsonb_build_object(
    'eligible', true,
    'payment_id', v_pay.id,
    'paid_at', v_pay.paid_at,
    'deadline', v_pay.paid_at + interval '14 days',
    'currency', v_pay.currency,
    'paid_cents', v_pay.amount_cents,
    'classes_in_month', v_in_month,
    'classes_taken', v_taken,
    'charge_cents', v_charge,
    'refund_cents', greatest(v_pay.amount_cents - v_charge, 0),
    'details', v_details);
end $$;

create or replace function public.cooling_off_refund(p_family_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_family uuid := coalesce(p_family_id, private.my_family_id());
begin
  if v_family is null or not (private.is_office() or v_family = private.my_family_id() or auth.uid() is null) then
    raise exception 'not your family' using errcode = '42501';
  end if;
  return private.cooling_off_refund(v_family, now());
end $$;

-- The parent cancels within the 14 days and asks for the refund.
create or replace function public.request_cooling_off_refund()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_family uuid := private.my_family_id();
  v jsonb;
begin
  if v_family is null or private.my_role() is distinct from 'parent' then
    raise exception 'only the family''s parent can do this' using errcode = '42501';
  end if;
  v := private.cooling_off_refund(v_family, now());
  if not coalesce((v ->> 'eligible')::boolean, false) then
    raise exception 'The 14 days to cancel with a refund have passed' using errcode = '22023';
  end if;
  if exists (select 1 from public.refunds where family_id = v_family and status in ('requested', 'pending')) then
    raise exception 'You have already asked for a refund' using errcode = '22023';
  end if;
  insert into public.refunds (family_id, payment_id, paid_cents, charge_cents, amount_cents, currency,
                              classes_taken, details, requested_by)
  values (v_family, (v ->> 'payment_id')::uuid, (v ->> 'paid_cents')::int, (v ->> 'charge_cents')::int,
          (v ->> 'refund_cents')::int, (v ->> 'currency')::public.currency, (v ->> 'classes_taken')::int,
          v -> 'details', auth.uid());
  insert into public.requests (family_id, type, details)
  values (v_family, 'cancel_subscription', 'Cancel within 14 days with a refund of '
          || private.money_text((v ->> 'refund_cents')::int, (v ->> 'currency')::public.currency));
  perform private.notify(p.id, 'refund', 'Refund to issue',
                         'A family cancelled within 14 days. Refund '
                         || private.money_text((v ->> 'refund_cents')::int, (v ->> 'currency')::public.currency)
                         || ' in Settings, Refunds.', jsonb_build_object('route', '/admin'))
  from public.profiles p where p.role = 'admin' and p.status = 'active';
  return v;
end $$;

-- Admin Refunds list.
create or replace function public.refund_list()
returns table (id uuid, family text, status text, paid_cents int, charge_cents int, amount_cents int, currency text,
               classes_taken int, requested_at timestamptz, issued_at timestamptz, settled_at timestamptz, details jsonb)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only an Admin sees refunds' using errcode = '42501';
  end if;
  return query
  select r.id, p.full_name, r.status, r.paid_cents, r.charge_cents, r.amount_cents, r.currency::text,
         r.classes_taken, r.requested_at, r.issued_at, r.settled_at, r.details
  from public.refunds r
  join public.families f on f.id = r.family_id
  left join public.profiles p on p.id = f.parent_id
  order by (r.status in ('requested', 'pending')) desc, r.requested_at desc;
end $$;

-- Called by the billing-portal function (service role) when the Admin taps
-- Issue refund: recomputes the amount now (classes may have run since the
-- request), marks it pending, and returns what Stripe needs.
create or replace function public.refund_to_issue(p_refund_id uuid, p_admin_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r public.refunds;
  v jsonb;
  v_amount int;
begin
  if (select role from public.profiles where id = p_admin_id) is distinct from 'admin' then
    raise exception 'only an Admin can issue a refund' using errcode = '42501';
  end if;
  select * into r from public.refunds where id = p_refund_id for update;
  if r.id is null or r.status <> 'requested' then
    raise exception 'this refund is not waiting to be issued' using errcode = '22023';
  end if;
  v := private.cooling_off_refund(r.family_id, now());
  -- Past the 14 days now: the amount asked for within them still stands.
  v_amount := case when coalesce((v ->> 'eligible')::boolean, false) then (v ->> 'refund_cents')::int else r.amount_cents end;
  update public.refunds
     set status = 'pending', amount_cents = least(v_amount, r.amount_cents),
         charge_cents = r.paid_cents - least(v_amount, r.amount_cents),
         classes_taken = coalesce((v ->> 'classes_taken')::int, r.classes_taken),
         issued_by = p_admin_id, issued_at = now()
   where id = r.id
  returning * into r;
  return jsonb_build_object('refund_id', r.id, 'amount_cents', r.amount_cents, 'currency', r.currency,
    'stripe_invoice_id', (select stripe_invoice_id from public.payments where id = r.payment_id),
    'stripe_subscription_id', (select stripe_subscription_id from public.subscriptions where family_id = r.family_id));
end $$;

-- Stripe could not be reached: back to requested.
create or replace function public.refund_not_sent(p_refund_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.refunds set status = 'requested', issued_by = null, issued_at = null
   where id = p_refund_id and status = 'pending' and stripe_refund_id is null
$$;

-- Webhook: refund.created / refund.updated (metadata refund_id).
create or replace function public.stripe_refund_changed(p_refund_id uuid, p_stripe_refund_id text, p_status text, p_amount_cents int)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.refunds;
begin
  update public.refunds
     set stripe_refund_id = coalesce(stripe_refund_id, p_stripe_refund_id),
         status = case p_status when 'succeeded' then 'succeeded' when 'failed' then 'failed'
                                when 'canceled' then 'failed' else status end,
         amount_cents = case when p_status = 'succeeded' then coalesce(p_amount_cents, amount_cents) else amount_cents end,
         settled_at = case when p_status in ('succeeded', 'failed', 'canceled') then coalesce(settled_at, now()) end
   where id = p_refund_id
  returning * into r;
  if r.id is null then
    raise exception 'unknown refund %', p_refund_id using errcode = 'P0002';
  end if;
  if r.status = 'succeeded' then
    perform private.add_notice(r.family_id, 'refund', 'refund:' || r.id,
      'Refund of ' || private.money_text(r.amount_cents, r.currency),
      'We have refunded ' || private.money_text(r.amount_cents, r.currency) || ' to your card: you paid '
      || private.money_text(r.paid_cents, r.currency) || ', less ' || r.classes_taken || ' classes taken ('
      || private.money_text(r.paid_cents - r.amount_cents, r.currency) || '). It can take 5 to 10 days to show.',
      r.amount_cents);
  elsif r.status = 'failed' then
    perform private.notify(p.id, 'refund', 'Refund failed', 'Stripe could not refund a family. Check Settings, Refunds.',
                           jsonb_build_object('route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
end $$;

do $$
declare f text;
begin
  foreach f in array array['private.refund_due(int, int, int, int)', 'private.classes_in_month(date)',
                           'private.cooling_off_refund(uuid, timestamptz)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
  foreach f in array array['public.cooling_off_refund(uuid)', 'public.request_cooling_off_refund()',
                           'public.refund_list()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
  foreach f in array array['public.refund_to_issue(uuid, uuid)', 'public.refund_not_sent(uuid)',
                           'public.stripe_refund_changed(uuid, text, text, int)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- dashboard: revenue net of refunds
-- As 20261220000700_admin, with refunds taken off this month's revenue and
-- held seats counted as taken.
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
                            select currency, sum(cents) as cents from (
                              select currency::text, amount_cents as cents from public.payments
                              where status = 'paid' and paid_at >= date_trunc('month', now())
                              union all
                              select currency::text, -amount_cents from public.refunds
                              where status = 'succeeded' and settled_at >= date_trunc('month', now())) m
                            group by currency) r), '{}'),
    'refunds_to_issue', (select count(*) from public.refunds where status = 'requested'),
    'free_capacity', coalesce((select jsonb_agg(row_to_json(c)) from (
        select sh.name as shift, sp.gender::text as teacher_gender,
               count(*) filter (where not exists (
                 select 1 from public.enrollments e where e.team_id = t.id and e.slot_id = sl.id
                   and private.takes_seat(e.status, e.team_held_until))) as free_slots,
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
