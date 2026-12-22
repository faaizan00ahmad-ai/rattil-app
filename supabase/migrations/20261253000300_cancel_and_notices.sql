-- B-016 (R1-16): cancel the subscription at the end of the paid month.
-- B-018 (R1-18): in-app legal notices (Decision D5): renewal in 7 days,
-- price change (30 days ahead), cancellation confirmed, payment failed.
--
-- * The parent cancels in the app; the billing-portal function asks Stripe
--   for cancel_at_period_end (or undoes it). The status changes only when
--   Stripe tells us: the webhook passes cancel_at to
--   stripe_subscription_changed, which stores it, removes the classes that
--   would start at or after it, and stores a notice. Undoing it (Keep my
--   subscription) clears cancel_at and makes the classes again.
-- * create_sessions makes no class that starts at or after cancel_at.
-- * cancel_reason(reason): the optional reason (price, time, teacher, moving,
--   other) becomes a cancel_subscription request for the Coordinator.
-- * public.notices: one row per notice, kept, readable by the family's parent
--   and the office; nobody writes directly. A dedupe key makes every job safe
--   to rerun. Each new notice is also pushed as a notification.
-- * send_renewal_notices() (daily): a paying family whose renewal is within
--   7 days and not cancelling gets one "Renewal on {date}: {amount}" notice
--   per renewal date.
-- * A plan price change (Admin) stores a notice for every paying family on
--   that plan, with the date it applies from: the first renewal at least 30
--   days later. Charging the new price in Stripe from that date is B-024.

alter table public.subscriptions add column cancel_at timestamptz;

-- ---------------------------------------------------------------- notices
create table public.notices (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  kind text not null check (kind in ('renewal', 'price_change', 'cancellation', 'cancellation_undone',
                                     'subscription_ended', 'payment_failed', 'refund')),
  title text not null,
  body text not null,
  amount_cents int,
  currency public.currency,
  applies_on date,
  dedupe_key text not null unique,
  created_at timestamptz not null default now()
);
create index notices_family on public.notices (family_id, created_at desc);
alter table public.notices enable row level security;
revoke all on public.notices from anon, authenticated;
grant select on public.notices to authenticated;
create policy "family parent or office reads notices" on public.notices for select to authenticated
  using (private.is_office()
         or exists (select 1 from public.families f where f.id = family_id and f.parent_id = auth.uid()));

-- Money as the family reads it, e.g. £72.00.
create or replace function private.money_text(p_cents int, p_currency public.currency)
returns text language sql immutable set search_path = '' as $$
  select case p_currency::text when 'GBP' then '£' when 'EUR' then '€' when 'USD' then '$' when 'CAD' then 'CA$'
         else p_currency::text || ' ' end
         || to_char(coalesce(p_cents, 0) / 100.0, 'FM999999990.00')
$$;

create or replace function private.add_notice(p_family_id uuid, p_kind text, p_key text, p_title text, p_body text,
                                              p_amount_cents int default null, p_applies_on date default null)
returns boolean language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  insert into public.notices (family_id, kind, title, body, amount_cents, currency, applies_on, dedupe_key)
  select p_family_id, p_kind, p_title, p_body, p_amount_cents, f.currency, p_applies_on, p_key
  from public.families f where f.id = p_family_id
  on conflict (dedupe_key) do nothing
  returning id into v_id;
  if v_id is null then
    return false;
  end if;
  perform private.notify(f.parent_id, 'billing', p_title, p_body, jsonb_build_object('notice_id', v_id, 'route', '/parent'))
  from public.families f where f.id = p_family_id;
  return true;
end $$;

do $$
declare f text;
begin
  foreach f in array array['private.money_text(int, public.currency)',
                           'private.add_notice(uuid, text, text, text, text, int, date)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- classes stop at cancel_at
create or replace function private.create_sessions(p_enrollment_id uuid, p_from date, p_to date)
returns int language plpgsql security invoker set search_path = '' as $$
declare
  n int;
  v_family uuid := (select s.family_id from public.enrollments e
                    join public.students s on s.id = e.student_id where e.id = p_enrollment_id);
  v_cancel_at timestamptz := private.family_cancel_at(v_family);
begin
  if not private.family_paying(v_family) then
    return 0;
  end if;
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
    and (v_cancel_at is null or (d::date + sp.start_time) at time zone sp.timezone < v_cancel_at)
    and (e.end_date is null or d::date <= e.end_date)
    and not exists (select 1 from public.academy_holidays h where h.day = d::date)
  on conflict (enrollment_id, starts_at) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function private.family_cancel_at(p_family_id uuid)
returns timestamptz language sql stable security definer set search_path = '' as $$
  select cancel_at from public.subscriptions where family_id = p_family_id
$$;
revoke execute on function private.family_cancel_at(uuid) from public, anon;
grant execute on function private.family_cancel_at(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------- Stripe: subscription changed
-- As 20261220000500_billing, plus cancel_at (Stripe's cancel_at, set by
-- cancel_at_period_end) and the notices.
drop function public.stripe_subscription_changed(uuid, text, text, timestamptz, timestamptz);
create function public.stripe_subscription_changed(
  p_family_id uuid, p_stripe_subscription_id text, p_status text,
  p_period_start timestamptz, p_period_end timestamptz, p_cancel_at timestamptz default null
) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_status public.subscription_status := case p_status
    when 'active' then 'active' when 'trialing' then 'active'
    when 'past_due' then 'past_due' when 'unpaid' then 'past_due'
    when 'paused' then 'paused'
    when 'canceled' then 'cancelled' when 'incomplete_expired' then 'cancelled'
    else 'incomplete' end;
  v_old public.subscriptions;
  v_sub public.subscriptions;
  v_tz text := private.family_timezone(p_family_id);
  v_until date;
  v_id uuid;
begin
  select * into v_old from public.subscriptions where family_id = p_family_id;
  insert into public.subscriptions (family_id, stripe_subscription_id, status, current_period_start, current_period_end, cancel_at)
  values (p_family_id, p_stripe_subscription_id, v_status, p_period_start, p_period_end,
          case when v_status = 'cancelled' then null else p_cancel_at end)
  on conflict (family_id) do update set
    stripe_subscription_id = excluded.stripe_subscription_id, status = excluded.status,
    current_period_start = coalesce(excluded.current_period_start, public.subscriptions.current_period_start),
    current_period_end = coalesce(excluded.current_period_end, public.subscriptions.current_period_end),
    cancel_at = excluded.cancel_at,
    grace_until = case when excluded.status = 'active' then null else public.subscriptions.grace_until end
  returning * into v_sub;

  if v_status = 'active' then
    perform private.resume_family(p_family_id);
  elsif v_status = 'cancelled' then
    update public.enrollments e set status = 'ended', end_date = current_date
      from public.students s where s.id = e.student_id and s.family_id = p_family_id and e.status <> 'ended';
    update public.class_sessions cs set status = 'cancelled'
      from public.enrollments e join public.students s on s.id = e.student_id
     where cs.enrollment_id = e.id and s.family_id = p_family_id and cs.status = 'scheduled' and cs.starts_at > now();
    if v_old.id is not null and v_old.status <> 'cancelled' then
      perform private.add_notice(p_family_id, 'subscription_ended', 'ended:' || v_sub.id,
        'Subscription ended',
        'Your subscription has ended and no more payments will be taken. Thank you for learning with Rattil.');
    end if;
  end if;

  if v_sub.cancel_at is not null and v_sub.cancel_at is distinct from v_old.cancel_at then
    -- Classes at or after the end are removed (none can have happened yet).
    delete from public.class_sessions cs
     using public.enrollments e, public.students s
     where cs.enrollment_id = e.id and s.id = e.student_id and s.family_id = p_family_id
       and cs.status = 'scheduled' and cs.starts_at >= v_sub.cancel_at and cs.starts_at > now()
       and not exists (select 1 from public.attendance a where a.session_id = cs.id);
    perform private.add_notice(p_family_id, 'cancellation', 'cancel:' || v_sub.id || ':' || v_sub.cancel_at,
      'Cancellation confirmed',
      'Your subscription ends on ' || to_char(v_sub.cancel_at at time zone v_tz, 'FMDD FMMonth YYYY')
      || '. Classes continue until then. No more payments will be taken.',
      null, (v_sub.cancel_at at time zone v_tz)::date);
  elsif v_sub.cancel_at is null and v_old.cancel_at is not null and v_status <> 'cancelled' then
    v_until := (date_trunc('month', current_date) + interval '1 month')::date;
    if extract(day from current_date) >= 25 then
      v_until := (v_until + interval '1 month')::date;
    end if;
    for v_id in select e.id from public.enrollments e join public.students s on s.id = e.student_id
                where s.family_id = p_family_id and e.status = 'active' loop
      perform private.create_sessions(v_id, current_date, v_until);
    end loop;
    perform private.add_notice(p_family_id, 'cancellation_undone', 'keep:' || v_sub.id || ':' || v_old.cancel_at,
      'Subscription kept',
      'You chose to keep your subscription. Classes and monthly payments continue as before.');
  end if;
end $$;
revoke execute on function public.stripe_subscription_changed(uuid, text, text, timestamptz, timestamptz, timestamptz)
  from public, anon, authenticated;
grant execute on function public.stripe_subscription_changed(uuid, text, text, timestamptz, timestamptz, timestamptz)
  to service_role;

-- As 20261220000500_billing, plus the payment-failed notice.
create or replace function public.stripe_invoice_failed(
  p_stripe_subscription_id text, p_invoice_id text, p_amount_cents int, p_currency text
) returns void language plpgsql security definer set search_path = '' as $$
declare v_sub public.subscriptions;
begin
  update public.subscriptions
     set status = 'past_due',
         grace_until = coalesce(grace_until, now() + make_interval(days => private.setting_int('grace_days', 5)))
   where stripe_subscription_id = p_stripe_subscription_id
  returning * into v_sub;
  if v_sub.id is null then
    raise exception 'unknown subscription %', p_stripe_subscription_id using errcode = 'P0002';
  end if;
  insert into public.payments (subscription_id, stripe_invoice_id, amount_cents, currency, status)
  values (v_sub.id, p_invoice_id, p_amount_cents, upper(p_currency)::public.currency, 'failed')
  on conflict (stripe_invoice_id) do update set status = 'failed';
  perform private.add_notice(v_sub.family_id, 'payment_failed', 'failed:' || p_invoice_id,
    'Payment failed',
    'We could not take your payment of ' || private.money_text(p_amount_cents, upper(p_currency)::public.currency)
    || '. Please update your card in Account by '
    || to_char(v_sub.grace_until at time zone private.family_timezone(v_sub.family_id), 'FMDD FMMonth')
    || ' to keep classes going.', p_amount_cents);
end $$;

-- What the parent's Billing card shows, plus the end date when cancelling.
create or replace view public.billing_overview with (security_invoker = true) as
select f.id as family_id, f.currency, sub.status, sub.current_period_end, sub.grace_until,
       (select sum(q.total_cents)::int from public.quote_family(f.id) q) as monthly_total_cents,
       (select max(p.paid_at) from public.payments p where p.subscription_id = sub.id and p.status = 'paid') as last_paid_at,
       sub.cancel_at
from public.families f
left join public.subscriptions sub on sub.family_id = f.id
where f.id = private.my_family_id() or private.is_office();

-- ---------------------------------------------------------------- reason for leaving
create or replace function public.cancel_reason(p_reason text, p_details text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_family uuid := private.my_family_id();
begin
  if v_family is null or private.my_role() is distinct from 'parent' then
    raise exception 'only the family''s parent can do this' using errcode = '42501';
  end if;
  if p_reason not in ('price', 'time', 'teacher', 'moving', 'other') then
    raise exception 'pick a reason' using errcode = '22023';
  end if;
  insert into public.requests (family_id, type, details)
  values (v_family, 'cancel_subscription',
          'Reason: ' || p_reason || coalesce(nullif(' · ' || left(trim(coalesce(p_details, '')), 500), ' · '), ''));
  perform private.notify(p.id, 'request', 'A family is cancelling',
                         'Reason: ' || p_reason || '. Consider a call before their subscription ends.',
                         jsonb_build_object('route', '/coordinator'))
  from public.profiles p where p.role = 'coordinator' and p.status = 'active';
end $$;
revoke execute on function public.cancel_reason(text, text) from public, anon;
grant execute on function public.cancel_reason(text, text) to authenticated, service_role;

-- ---------------------------------------------------------------- renewal in 7 days
create or replace function private.send_renewal_notices(p_now timestamptz)
returns int language plpgsql security definer set search_path = '' as $$
declare v record; n int := 0; v_amount int; v_tz text; v_day date;
begin
  for v in
    select s.id, s.family_id, s.current_period_end from public.subscriptions s
    where s.status = 'active' and s.cancel_at is null
      and s.current_period_end > p_now and s.current_period_end <= p_now + interval '7 days'
  loop
    v_tz := private.family_timezone(v.family_id);
    v_day := (v.current_period_end at time zone v_tz)::date;
    select coalesce(sum(q.total_cents), 0)::int into v_amount from public.quote_family(v.family_id) q;
    if v_amount = 0 then
      continue;
    end if;
    if private.add_notice(v.family_id, 'renewal', 'renewal:' || v.id || ':' || v_day,
         'Renewal on ' || to_char(v_day, 'FMDD FMMonth') || ': '
           || private.money_text(v_amount, (select currency from public.families where id = v.family_id)),
         'Your subscription renews on ' || to_char(v_day, 'FMDD FMMonth YYYY') || ' and '
           || private.money_text(v_amount, (select currency from public.families where id = v.family_id))
           || ' will be taken. To stop, open Account, Billing, Cancel subscription before then.',
         v_amount, v_day) then
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
revoke execute on function private.send_renewal_notices(timestamptz) from public, anon, authenticated;
grant execute on function private.send_renewal_notices(timestamptz) to service_role;

create or replace function public.send_renewal_notices()
returns int language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return private.send_renewal_notices(now());
end $$;
revoke execute on function public.send_renewal_notices() from public, anon;
grant execute on function public.send_renewal_notices() to authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('send-renewal-notices', '23 6 * * *', $job$select public.send_renewal_notices()$job$);
  end if;
end $$;

-- ---------------------------------------------------------------- price change: 30 days' notice
-- The first renewal on or after p_now + 30 days.
create or replace function private.price_change_date(p_period_end timestamptz, p_now timestamptz, p_tz text)
returns date language plpgsql stable set search_path = '' as $$
declare v_base date := (coalesce(p_period_end, p_now) at time zone p_tz)::date;
        v_min date := ((p_now + interval '30 days') at time zone p_tz)::date;
        k int := 0;
begin
  -- From the base each time, so 31 January gives 28 February, then 31 March.
  while (v_base + make_interval(months => k))::date < v_min loop
    k := k + 1;
  end loop;
  return (v_base + make_interval(months => k))::date;
end $$;
revoke execute on function private.price_change_date(timestamptz, timestamptz, text) from public, anon;
grant execute on function private.price_change_date(timestamptz, timestamptz, text) to authenticated, service_role;

create or replace function private.plan_price_notices()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v record; v_on date; v_old int; v_new int;
begin
  if new.prices is not distinct from old.prices and new.female_premium is not distinct from old.female_premium then
    return new;
  end if;
  for v in
    select distinct f.id as family_id, f.currency, sub.current_period_end
    from public.families f
    join public.subscriptions sub on sub.family_id = f.id and sub.status in ('active', 'past_due') and sub.cancel_at is null
    join public.students s on s.family_id = f.id
    join public.enrollments e on e.student_id = s.id and e.plan_id = new.id and e.status in ('active', 'paused')
  loop
    v_old := coalesce((old.prices ->> v.currency::text)::int, 0);
    v_new := coalesce((new.prices ->> v.currency::text)::int, 0);
    if v_old = v_new and (old.female_premium ->> v.currency::text) is not distinct from (new.female_premium ->> v.currency::text) then
      continue;
    end if;
    v_on := private.price_change_date(v.current_period_end, now(), private.family_timezone(v.family_id));
    perform private.add_notice(v.family_id, 'price_change',
      'price:' || v.family_id || ':' || new.id || ':' || md5(new.prices::text || new.female_premium::text),
      'Price change from ' || to_char(v_on, 'FMDD FMMonth YYYY'),
      'From ' || to_char(v_on, 'FMDD FMMonth YYYY') || ', ' || new.name || ' costs '
      || private.money_text(v_new, v.currency) || ' a month (now ' || private.money_text(v_old, v.currency)
      || '), before any sibling discount. You can cancel at any time before then in Account.',
      v_new, v_on);
  end loop;
  return new;
end $$;
create trigger plans_price_notices after update of prices, female_premium on public.plans
  for each row execute function private.plan_price_notices();
revoke execute on function private.plan_price_notices() from public, anon;
