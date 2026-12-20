-- Phase 6: billing with Stripe.
-- Prices are computed here (the server is what charges); the app only shows
-- a preview with the same rules. Stripe webhooks call the stripe_* functions
-- with the service role; parents and staff cannot call them.

create unique index subscriptions_one_per_family on public.subscriptions (family_id);

-- Monthly price per learner for a family: base plan for the currency, female
-- teacher premium, recording add-on, and the sibling discount on lessons for
-- everyone but the most expensive learner.
create or replace function public.quote_family(p_family_id uuid)
returns table (enrollment_id uuid, student_name text, description text, base_cents int, female_cents int,
               recording_cents int, discount_cents int, total_cents int, currency public.currency)
language sql stable security invoker set search_path = '' as $$
  with fam as (
    select id, currency from public.families
    where id = p_family_id
      -- the family itself, office staff, or the server (webhooks, no user)
      and (auth.uid() is null or private.is_office() or id = private.my_family_id())
  ),
  settings as (
    select coalesce((select (value)::int from public.app_settings where key = 'sibling_discount_pct'), 0) as pct,
           (select value from public.app_settings where key = 'recording_addon_prices') as rec
  ),
  lines as (
    select e.id, e.created_at, s.full_name, p.class_minutes, s.course,
           coalesce((p.prices ->> fam.currency::text)::int, 0) as base,
           case when e.teacher_gender = 'female' then coalesce((p.female_premium ->> fam.currency::text)::int, 0) else 0 end as female,
           case when e.recording_addon then coalesce((settings.rec ->> fam.currency::text)::int, 0) else 0 end as rec,
           fam.currency
    from fam
    cross join settings
    join public.students s on s.family_id = fam.id
    join public.enrollments e on e.student_id = s.id and e.status in ('awaiting_team', 'active', 'paused')
    join public.plans p on p.id = e.plan_id
  ),
  ranked as (
    select l.*, row_number() over (order by l.base + l.female desc, l.created_at) as rnk from lines l
  )
  select r.id, r.full_name,
         r.full_name || ': ' || initcap(replace(r.course::text, '_', ' ')) || ', ' || r.class_minutes || ' min, 5 days a week',
         r.base, r.female, r.rec,
         case when r.rnk = 1 then 0 else round((r.base + r.female) * (select pct from settings) / 100.0)::int end,
         r.base + r.female + r.rec - case when r.rnk = 1 then 0 else round((r.base + r.female) * (select pct from settings) / 100.0)::int end,
         r.currency
  from ranked r
  order by r.created_at
$$;

-- What the parent's Billing card shows.
create view public.billing_overview with (security_invoker = true) as
select f.id as family_id, f.currency, sub.status, sub.current_period_end, sub.grace_until,
       (select sum(q.total_cents)::int from public.quote_family(f.id) q) as monthly_total_cents,
       (select max(p.paid_at) from public.payments p where p.subscription_id = sub.id and p.status = 'paid') as last_paid_at
from public.families f
left join public.subscriptions sub on sub.family_id = f.id
where f.id = private.my_family_id() or private.is_office();

-- ---------------------------------------------------------------- pause and resume
create or replace function private.pause_family(p_family_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.enrollments e set status = 'paused'
    from public.students s where s.id = e.student_id and s.family_id = p_family_id and e.status = 'active';
  update public.class_sessions cs set status = 'cancelled'
    from public.enrollments e join public.students s on s.id = e.student_id
   where cs.enrollment_id = e.id and s.family_id = p_family_id and cs.status = 'scheduled' and cs.starts_at > now();
  perform private.notify(f.parent_id, 'billing', 'Classes paused',
                         'Classes are paused until the payment goes through. Update your card to continue.', '{}')
  from public.families f where f.id = p_family_id;
end $$;

-- Classes come back when payment clears: the team and slot were held.
create or replace function private.resume_family(p_family_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  for v_id in
    update public.enrollments e set status = 'active'
      from public.students s where s.id = e.student_id and s.family_id = p_family_id and e.status = 'paused'
    returning e.id
  loop
    update public.class_sessions set status = 'scheduled'
     where enrollment_id = v_id and status = 'cancelled' and starts_at > now()
       and not exists (select 1 from public.makeup_credits mc where mc.source_session_id = class_sessions.id);
    perform private.create_sessions(v_id, current_date, (date_trunc('month', current_date) + interval '2 months')::date);
  end loop;
end $$;

-- Daily job: families still unpaid after the grace period are paused.
create or replace function public.pause_overdue_families()
returns int language plpgsql security definer set search_path = '' as $$
declare v_family uuid; n int := 0;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  for v_family in
    select s.family_id from public.subscriptions s
    where s.status = 'past_due' and s.grace_until < now()
      and exists (select 1 from public.enrollments e join public.students st on st.id = e.student_id
                  where st.family_id = s.family_id and e.status = 'active')
  loop
    perform private.pause_family(v_family);
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------- Stripe webhook handlers (service role only)
create or replace function public.stripe_subscription_changed(
  p_family_id uuid, p_stripe_subscription_id text, p_status text,
  p_period_start timestamptz, p_period_end timestamptz
) returns void language plpgsql security definer set search_path = '' as $$
declare v_status public.subscription_status := case p_status
    when 'active' then 'active' when 'trialing' then 'active'
    when 'past_due' then 'past_due' when 'unpaid' then 'past_due'
    when 'paused' then 'paused'
    when 'canceled' then 'cancelled' when 'incomplete_expired' then 'cancelled'
    else 'incomplete' end;
begin
  insert into public.subscriptions (family_id, stripe_subscription_id, status, current_period_start, current_period_end)
  values (p_family_id, p_stripe_subscription_id, v_status, p_period_start, p_period_end)
  on conflict (family_id) do update set
    stripe_subscription_id = excluded.stripe_subscription_id, status = excluded.status,
    current_period_start = coalesce(excluded.current_period_start, public.subscriptions.current_period_start),
    current_period_end = coalesce(excluded.current_period_end, public.subscriptions.current_period_end),
    grace_until = case when excluded.status = 'active' then null else public.subscriptions.grace_until end;
  if v_status = 'active' then
    perform private.resume_family(p_family_id);
  elsif v_status = 'cancelled' then
    update public.enrollments e set status = 'ended', end_date = current_date
      from public.students s where s.id = e.student_id and s.family_id = p_family_id and e.status <> 'ended';
    update public.class_sessions cs set status = 'cancelled'
      from public.enrollments e join public.students s on s.id = e.student_id
     where cs.enrollment_id = e.id and s.family_id = p_family_id and cs.status = 'scheduled' and cs.starts_at > now();
  end if;
end $$;

create or replace function public.stripe_invoice_paid(
  p_stripe_subscription_id text, p_invoice_id text, p_amount_cents int, p_currency text,
  p_period_start timestamptz, p_period_end timestamptz
) returns void language plpgsql security definer set search_path = '' as $$
declare v_sub public.subscriptions;
begin
  update public.subscriptions
     set status = 'active', grace_until = null,
         current_period_start = coalesce(p_period_start, current_period_start),
         current_period_end = coalesce(p_period_end, current_period_end)
   where stripe_subscription_id = p_stripe_subscription_id
  returning * into v_sub;
  if v_sub.id is null then
    raise exception 'unknown subscription %', p_stripe_subscription_id using errcode = 'P0002';
  end if;
  insert into public.payments (subscription_id, stripe_invoice_id, amount_cents, currency, status, paid_at)
  values (v_sub.id, p_invoice_id, p_amount_cents, upper(p_currency)::public.currency, 'paid', now())
  on conflict (stripe_invoice_id) do update set status = 'paid', paid_at = coalesce(public.payments.paid_at, now());
  perform private.resume_family(v_sub.family_id);
end $$;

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
  perform private.notify(f.parent_id, 'billing', 'Payment failed',
                         'We could not take this month''s payment. Please update your card within '
                         || private.setting_int('grace_days', 5) || ' days to keep classes going.', '{}')
  from public.families f where f.id = v_sub.family_id;
end $$;

revoke execute on function public.stripe_subscription_changed(uuid, text, text, timestamptz, timestamptz) from public, anon, authenticated;
revoke execute on function public.stripe_invoice_paid(text, text, int, text, timestamptz, timestamptz) from public, anon, authenticated;
revoke execute on function public.stripe_invoice_failed(text, text, int, text) from public, anon, authenticated;
grant execute on function public.stripe_subscription_changed(uuid, text, text, timestamptz, timestamptz) to service_role;
grant execute on function public.stripe_invoice_paid(text, text, int, text, timestamptz, timestamptz) to service_role;
grant execute on function public.stripe_invoice_failed(text, text, int, text) to service_role;
revoke execute on function public.quote_family(uuid) from anon;
revoke execute on function public.pause_overdue_families() from anon;

-- ---------------------------------------------------------------- no timetable before the first payment
create or replace view public.allotment_queue with (security_invoker = true) as
select e.id as enrollment_id, e.created_at, s.id as student_id, s.full_name, s.category, s.course,
       s.level, s.birth_year, e.teacher_gender, e.qc_gender, e.preferred_slot_id, e.recording_addon,
       p.class_minutes, f.country,
       coalesce(sub.status = 'active', false) as paid
from public.enrollments e
join public.students s on s.id = e.student_id
join public.families f on f.id = s.family_id
join public.plans p on p.id = e.plan_id
left join public.subscriptions sub on sub.family_id = f.id
where e.status = 'awaiting_team';

create or replace function private.require_paid_before_allotment()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'awaiting_team' and new.status = 'active' and not exists (
    select 1 from public.subscriptions sub join public.students s on s.family_id = sub.family_id
    where s.id = new.student_id and sub.status = 'active') then
    raise exception 'the family has not paid yet' using errcode = '22023';
  end if;
  return new;
end $$;

create trigger enrollments_paid_before_allotment before update of status on public.enrollments
  for each row execute function private.require_paid_before_allotment();

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('pause-overdue-families', '15 4 * * *', $job$select public.pause_overdue_families()$job$);
  end if;
end $$;
