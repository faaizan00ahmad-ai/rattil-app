-- QA verify round 3 (docs/team/qa_verify_r3.md): fixes for QA-R3-01 to -13
-- and -17. Shown by supabase/tests/qa_verify_r3_probe.sql (QA's probe,
-- unchanged) and supabase/tests/r3_fixes_check.sql.
--
-- 1. Meet rooms (QA-R3-01): a room is its meeting code, lower case, without
--    the query. Links are stored that way and compared by code, so
--    "?pli=1" or capitals no longer give another family's room.
-- 2. Refunds (QA-R3-02, -03, -05, -17):
--    * The 14 days run from the first payment of the current Stripe
--      subscription and cover every payment made inside them (the renewal on
--      the 1st included). A returning family's new subscription starts anew.
--    * Classes taken are counted from the learners' classes, whatever the
--      enrollment or subscription status, at the monthly price the family
--      paid (stored on the payment). Only classes that were held count
--      (done, or the learner marked present or late); missed ones do not.
--    * One refund per payment period (unique index on the first payment);
--      a failed one can be asked again.
--    * The amount is fixed when the parent confirms.
--    * Issuing tracks its state (refund sent, subscription ended) and the
--      Stripe calls use idempotency keys from the refund's parts, so a failed
--      cancel can be retried without refunding again.
-- 3. Paying twice (QA-R3-04): one open checkout per family
--    (checkout_attempts), refused while the family has a live subscription;
--    the webhook never overwrites a live subscription with a second one: it
--    records it (duplicate_subscriptions), tells the Admins, and the webhook
--    cancels and refunds it in Stripe.
-- 4. Webhook order (QA-R3-06): a subscription event older than the last one
--    applied is ignored; a cancelled subscription is never brought back by a
--    late event; invoice.paid records the payment but does not reopen it.
-- 5. Locked columns (QA-R3-07, -08, -12, -13): nobody writes subscriptions or
--    payments directly; agree_to_pay keeps the agreement linked to a payment;
--    the express-start request cannot be withdrawn while the family is under
--    contract or once classes ran under it; a parent cannot change the family country once billing started (the
--    office can, audited).
-- 6. Price-change notices (QA-R3-10): one notice per change.
-- 7. Held seats (QA-R3-09): opening a checkout keeps the held seats held
--    until the page closes.
-- 8. Copy my data (QA-R3-11) includes the notices and refunds.

-- ================================================================ 1. Meet rooms
-- The room: the meeting code of a Google Meet link, lower case, no query.
create or replace function private.meet_room_code(p_url text)
returns text language sql immutable set search_path = '' as $$
  select lower(substring(trim(coalesce(p_url, '')) from '(?i)^(?:https?://)?meet\.google\.com/([a-z0-9_-]+)'))
$$;

-- A Google Meet link as people paste it, cleaned up to the room itself; the
-- same rule as the app's cleanMeetLink.
create or replace function private.clean_meet_url(p_url text)
returns text language plpgsql immutable set search_path = '' as $$
declare v_url text := trim(coalesce(p_url, ''));
begin
  if v_url !~* '^https?://' then
    v_url := 'https://' || v_url;
  end if;
  v_url := regexp_replace(v_url, '^http://', 'https://', 'i');
  if v_url !~ '^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$' then
    raise exception 'paste a Google Meet link, like https://meet.google.com/abc-defg-hij' using errcode = '22023';
  end if;
  return 'https://meet.google.com/' || private.meet_room_code(v_url);
end $$;

create index if not exists class_sessions_meet_room on public.class_sessions (private.meet_room_code(meet_url))
  where meet_url is not null;

-- As 20261252000200_meet_room_family, comparing rooms, not link text.
create or replace function private.meet_link_used_by_other_family(p_session_id uuid, p_url text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    where cs.meet_url is not null
      and private.meet_room_code(cs.meet_url) = private.meet_room_code(p_url)
      and cs.id <> p_session_id
      and s.family_id is distinct from private.session_family(p_session_id)
      and greatest(coalesce(cs.meet_url_set_at, cs.starts_at), cs.starts_at) > now() - interval '60 days')
$$;

create or replace function private.guard_meet_room_family()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.meet_url is not null
     and private.meet_room_code(new.meet_url) is distinct from private.meet_room_code(old.meet_url)
     and private.meet_link_used_by_other_family(new.id, new.meet_url) then
    raise exception 'This room belongs to another family. Make a new meeting.' using errcode = '22023';
  end if;
  return new;
end $$;

-- As 20261232000100_video_options, storing the room itself.
create or replace function public.set_class_link(p_session_id uuid, p_url text)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_url text;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then
    raise exception 'no such class' using errcode = 'P0002';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  if auth.uid() is distinct from v_team.qc_id and not private.is_office() then
    raise exception 'only the class''s QC can set the class link' using errcode = '42501';
  end if;
  if not private.video_on('google_meet') then
    raise exception 'Google Meet is switched off. Start the class in the app instead.' using errcode = '22023';
  end if;
  if v_cs.status not in ('scheduled', 'live') then
    raise exception 'this class is %', v_cs.status using errcode = '22023';
  end if;
  if now() > v_cs.ends_at then
    raise exception 'this class has ended' using errcode = '22023';
  end if;
  v_url := private.clean_meet_url(p_url);

  update public.class_sessions
     set meet_url = v_url, meet_url_set_at = now(), meet_url_set_by = auth.uid(), video_provider = 'google_meet'
   where id = p_session_id;
  update public.meeting_rooms set last_used_at = now()
   where owner_id = auth.uid() and private.meet_room_code(url) = private.meet_room_code(v_url);

  -- Prepared ahead: the class reminder tells everyone; Join opens 10
  -- minutes before the start.
  if now() < v_cs.starts_at - interval '10 minutes' then
    return v_url;
  end if;

  perform private.notify(who.user_id, 'class_link', s.full_name || '''s class has started',
                         'Tap Join class to open Google Meet.',
                         jsonb_build_object('session_id', p_session_id, 'route', '/' || who.area))
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  cross join lateral (values (f.parent_id, 'parent'), (s.user_id, 'learner'), (v_team.teacher_id, 'teacher')) as who(user_id, area)
  where e.id = v_cs.enrollment_id and who.user_id is not null;
  return v_url;
end $$;

revoke execute on function private.meet_room_code(text) from public, anon;
grant execute on function private.meet_room_code(text) to authenticated, service_role;

-- ================================================================ 5. locked columns
-- QA-R3-07: only the webhook (service role) writes subscriptions and payments.
drop policy if exists "office edits subscription" on public.subscriptions;
revoke insert, update, delete, truncate on public.subscriptions, public.payments from authenticated, anon;

-- QA-R3-13: the country decides the 14-day cooling-off right. A parent cannot
-- change it once billing has started; the office can, and it is audited.
create or replace function private.family_billing_started(p_family_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.subscriptions where family_id = p_family_id)
$$;

-- Security invoker on purpose: current_user is the caller ('authenticated'
-- for the app; server functions and the webhook run as their owner).
create or replace function private.guard_family_country()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.country is distinct from old.country and current_user in ('authenticated', 'anon')
     and not private.is_office() and private.family_billing_started(new.id) then
    raise exception 'Your country is fixed once you have paid. Ask the office to change it.' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger families_country_fixed before update of country on public.families
  for each row execute function private.guard_family_country();
create trigger audit_families_country after update of country on public.families
  for each row when (old.country is distinct from new.country) execute function private.audit();
revoke execute on function private.family_billing_started(uuid) from public, anon;
grant execute on function private.family_billing_started(uuid) to authenticated, service_role;
revoke execute on function private.guard_family_country() from public, anon;
grant execute on function private.guard_family_country() to authenticated, service_role;

-- Is the family under a contract now (paying, overdue or paused for it)?
create or replace function private.family_under_contract(p_family_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.subscriptions
                 where family_id = p_family_id and status in ('active', 'past_due', 'paused'))
$$;
revoke execute on function private.family_under_contract(uuid) from public, anon;
grant execute on function private.family_under_contract(uuid) to authenticated, service_role;

-- QA-R3-08: the agreement a payment was made under is a record. While the
-- family is under contract agree_to_pay never changes the stored agreement or
-- start choice (it only adds what is missing, e.g. for a new learner). Before
-- a new contract, an agreement that a payment was already made under is kept
-- (marked replaced, withdrawn_at) and a new row is added; one not yet used
-- is updated in place, as before.
create or replace function public.agree_to_pay(p_express_start boolean default null, p_app_version text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_family uuid := private.my_family_id();
  v_line record;
  v_cooling boolean;
  v_contract boolean;
  v_c public.consents;
begin
  if v_family is null or private.my_role() is distinct from 'parent' then
    raise exception 'only the family''s parent can agree to pay' using errcode = '42501';
  end if;
  if not exists (select 1 from public.quote_family(v_family)) then
    raise exception 'We will tell you when your team is ready' using errcode = '22023';
  end if;
  v_cooling := private.has_cooling_off(v_family);
  if v_cooling and p_express_start is null then
    raise exception 'Choose when classes start' using errcode = '22023';
  end if;
  v_contract := private.family_under_contract(v_family);
  for v_line in select s.id as student_id from public.quote_family(v_family) q
                join public.enrollments e on e.id = q.enrollment_id join public.students s on s.id = e.student_id loop
    select * into v_c from public.consents
     where student_id = v_line.student_id and kind = 'contract_summary' and withdrawn_at is null;
    if v_c.id is not null and not v_contract then
      if exists (select 1 from public.payments p join public.subscriptions sub on sub.id = p.subscription_id
                 where sub.family_id = v_family and p.status = 'paid' and p.created_at >= v_c.given_at) then
        -- Paid under it: keep it as the record, add the new agreement.
        update public.consents set withdrawn_at = now(), withdrawn_by = auth.uid() where id = v_c.id;
        perform private.give_consent(v_line.student_id, 'contract_summary', p_app_version);
      else
        update public.consents
           set given_at = now(), given_by = auth.uid(),
               policy_version = coalesce(nullif(private.setting_text('policy_version'), ''), 'unversioned'),
               app_version = nullif(left(trim(coalesce(p_app_version, '')), 40), '')
         where id = v_c.id;
      end if;
    elsif v_c.id is null then
      perform private.give_consent(v_line.student_id, 'contract_summary', p_app_version);
    end if;
    if v_cooling and p_express_start then
      perform private.give_consent(v_line.student_id, 'express_start', p_app_version);
    elsif v_cooling and not v_contract then
      update public.consents set withdrawn_at = now(), withdrawn_by = auth.uid()
       where student_id = v_line.student_id and kind = 'express_start' and withdrawn_at is null
         and not private.express_start_used(id);
    end if;
  end loop;
  return private.checkout_plan(v_family, now(), p_express_start);
end $$;
revoke execute on function public.agree_to_pay(boolean, text) from public, anon;
grant execute on function public.agree_to_pay(boolean, text) to authenticated, service_role;

-- QA-R3-12: this express-start request is in force: the family is under the
-- contract it was given for, or classes ran under it (it is what lets the
-- academy keep their value from a cooling-off refund).
create or replace function private.express_start_used(p_consent_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.consents c
    where c.id = p_consent_id and c.kind = 'express_start'
      and (private.family_under_contract(c.family_id)
           or exists (select 1 from public.enrollments e
                      join public.class_sessions cs on cs.enrollment_id = e.id
                      where e.student_id = c.student_id
                        and cs.starts_at >= c.given_at and cs.starts_at <= now()
                        and cs.status not in ('cancelled', 'rescheduled'))))
$$;
revoke execute on function private.express_start_used(uuid) from public, anon;
grant execute on function private.express_start_used(uuid) to authenticated, service_role;

-- As 20261253000100_team_first_then_pay, plus: an express-start request that
-- classes ran under is kept.
create or replace function public.withdraw_consent(p_consent_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_c public.consents;
  v_name text;
begin
  select c.* into v_c from public.consents c
  join public.families f on f.id = c.family_id
  where c.id = p_consent_id and (f.parent_id = auth.uid() or private.is_office());
  if v_c.id is null then
    raise exception 'not your consent' using errcode = '42501';
  end if;
  if v_c.kind = 'contract_summary' then
    raise exception 'This is a record of what you agreed to. To stop, cancel the subscription.' using errcode = '22023';
  end if;
  if v_c.withdrawn_at is not null then
    return;
  end if;
  if v_c.kind = 'express_start' and private.express_start_used(v_c.id) then
    raise exception 'You started classes under this choice, so it is kept as a record. To stop, cancel the subscription.'
      using errcode = '22023';
  end if;
  update public.consents set withdrawn_at = now(), withdrawn_by = auth.uid() where id = p_consent_id;
  select full_name into v_name from public.students where id = v_c.student_id;

  if v_c.kind = 'recording' then
    update public.enrollments set recording_addon = false where student_id = v_c.student_id and recording_addon;
  elsif v_c.kind = 'data_processing' then
    perform private.notify(p.id, 'consent_withdrawn', 'Consent withdrawn',
                           'The family withdrew consent to use ' || v_name || '''s details. Contact them about stopping classes.',
                           jsonb_build_object('student_id', v_c.student_id, 'route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
end $$;

-- ================================================================ payments: which contract, at what price
-- The Stripe subscription a payment belongs to (so a returning family's new
-- subscription starts its own 14 days), and the monthly lines the family was
-- charged then (so a refund charges classes at the price paid, even after the
-- learners' enrollments ended).
alter table public.payments add column stripe_subscription_id text;
alter table public.payments add column lines jsonb;
update public.payments p set stripe_subscription_id = s.stripe_subscription_id
  from public.subscriptions s where s.id = p.subscription_id and p.stripe_subscription_id is null;

create or replace function private.payment_fill()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_sub public.subscriptions;
begin
  select * into v_sub from public.subscriptions where id = new.subscription_id;
  new.stripe_subscription_id := coalesce(new.stripe_subscription_id, v_sub.stripe_subscription_id);
  if new.status = 'paid' and new.lines is null then
    new.lines := (select jsonb_agg(jsonb_build_object('enrollment_id', q.enrollment_id, 'student_name', q.student_name,
                                                      'total_cents', q.total_cents))
                  from public.quote_family(v_sub.family_id) q);
  end if;
  return new;
end $$;
create trigger payments_fill before insert or update of status on public.payments
  for each row execute function private.payment_fill();
revoke execute on function private.payment_fill() from public, anon, authenticated;

-- ================================================================ 3/4. subscriptions from Stripe
alter table public.subscriptions add column stripe_event_at timestamptz;
-- The family's earlier Stripe subscriptions (ended), so their late events are
-- recognised as old, never as a second subscription to cancel and refund.
alter table public.subscriptions add column ended_stripe_subscription_ids text[] not null default '{}';

-- QA-R3-04: a second Stripe subscription for a family that already has a live
-- one. Never stored over the first; the webhook cancels and refunds it.
create table public.duplicate_subscriptions (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  stripe_subscription_id text not null unique,
  detected_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index duplicate_subscriptions_family on public.duplicate_subscriptions (family_id);
alter table public.duplicate_subscriptions enable row level security;
revoke all on public.duplicate_subscriptions from anon, authenticated;
grant select on public.duplicate_subscriptions to authenticated;
create policy "office reads duplicate subscriptions" on public.duplicate_subscriptions for select to authenticated
  using (private.is_office());
create trigger audit_duplicate_subscriptions after insert or update or delete on public.duplicate_subscriptions
  for each row execute function private.audit();

-- Returns what was done: applied, duplicate (the webhook must cancel and
-- refund that Stripe subscription), stale (older than what is stored) or
-- ignored (an ended subscription's late event).
-- p_event_at: Stripe's event time (event.created); null for callers that
-- have none.
drop function public.stripe_subscription_changed(uuid, text, text, timestamptz, timestamptz, timestamptz);
create function public.stripe_subscription_changed(
  p_family_id uuid, p_stripe_subscription_id text, p_status text,
  p_period_start timestamptz, p_period_end timestamptz, p_cancel_at timestamptz default null,
  p_event_at timestamptz default null
) returns text language plpgsql security definer set search_path = '' as $$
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
  perform 1 from public.families where id = p_family_id for update;
  select * into v_old from public.subscriptions where family_id = p_family_id for update;

  if v_old.id is not null and p_stripe_subscription_id = any(v_old.ended_stripe_subscription_ids) then
    -- A late event of the family's earlier, ended subscription.
    return 'ignored';
  end if;
  if v_old.id is not null and v_old.stripe_subscription_id is not null
     and v_old.stripe_subscription_id <> p_stripe_subscription_id then
    if v_old.status in ('active', 'past_due', 'paused') then
      -- A second subscription while the first is live: never overwrite.
      if v_status = 'cancelled' then
        update public.duplicate_subscriptions set resolved_at = coalesce(resolved_at, now())
         where stripe_subscription_id = p_stripe_subscription_id;
        return case when found then 'duplicate' else 'ignored' end;
      end if;
      insert into public.duplicate_subscriptions (family_id, stripe_subscription_id)
      values (p_family_id, p_stripe_subscription_id)
      on conflict (stripe_subscription_id) do nothing
      returning id into v_id;
      if v_id is not null then
        perform private.notify(p.id, 'billing', 'A family paid twice',
                               'A second Stripe subscription was started for a family that already pays. '
                               || 'It is being cancelled and refunded; check Stripe.',
                               jsonb_build_object('family_id', p_family_id, 'route', '/admin'))
        from public.profiles p where p.role = 'admin' and p.status = 'active';
      end if;
      return 'duplicate';
    end if;
    if v_status = 'cancelled' then
      -- An old or never-used subscription ending: the row is about another one.
      return 'ignored';
    end if;
    -- The old one ended: this is a new contract. Its payments keep the old id.
    update public.payments set stripe_subscription_id = v_old.stripe_subscription_id
     where subscription_id = v_old.id and stripe_subscription_id is null;
    update public.subscriptions
       set ended_stripe_subscription_ids = array_append(ended_stripe_subscription_ids, v_old.stripe_subscription_id)
     where id = v_old.id;
  elsif v_old.id is not null and v_old.stripe_subscription_id = p_stripe_subscription_id then
    if v_old.status = 'cancelled' then
      -- Stripe never reopens a cancelled subscription: a late event.
      return 'ignored';
    end if;
    if p_event_at is not null and v_old.stripe_event_at is not null and p_event_at < v_old.stripe_event_at then
      return 'stale';
    end if;
  end if;

  insert into public.subscriptions (family_id, stripe_subscription_id, status, current_period_start, current_period_end,
                                    cancel_at, stripe_event_at)
  values (p_family_id, p_stripe_subscription_id, v_status, p_period_start, p_period_end,
          case when v_status = 'cancelled' then null else p_cancel_at end, p_event_at)
  on conflict (family_id) do update set
    stripe_subscription_id = excluded.stripe_subscription_id, status = excluded.status,
    current_period_start = coalesce(excluded.current_period_start, public.subscriptions.current_period_start),
    current_period_end = coalesce(excluded.current_period_end, public.subscriptions.current_period_end),
    cancel_at = excluded.cancel_at,
    stripe_event_at = case when public.subscriptions.stripe_subscription_id is distinct from excluded.stripe_subscription_id
                           then excluded.stripe_event_at
                           else greatest(public.subscriptions.stripe_event_at, excluded.stripe_event_at) end,
    grace_until = case when excluded.status = 'active' then null else public.subscriptions.grace_until end
  returning * into v_sub;

  -- A new contract starts from a clean state.
  if v_old.stripe_subscription_id is not null and v_old.stripe_subscription_id <> p_stripe_subscription_id then
    v_old.cancel_at := null;
    v_old.status := 'incomplete';
  end if;

  if v_status = 'active' then
    perform private.resume_family(p_family_id);
  elsif v_status = 'cancelled' then
    update public.enrollments e set status = 'ended', end_date = current_date
      from public.students s where s.id = e.student_id and s.family_id = p_family_id and e.status <> 'ended';
    update public.class_sessions cs set status = 'cancelled'
      from public.enrollments e join public.students s on s.id = e.student_id
     where cs.enrollment_id = e.id and s.family_id = p_family_id and cs.status = 'scheduled' and cs.starts_at > now();
    if v_old.id is not null and v_old.status <> 'cancelled' then
      perform private.add_notice(p_family_id, 'subscription_ended', 'ended:' || v_sub.id || ':' || p_stripe_subscription_id,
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
  return 'applied';
end $$;
revoke execute on function public.stripe_subscription_changed(uuid, text, text, timestamptz, timestamptz, timestamptz, timestamptz)
  from public, anon, authenticated;
grant execute on function public.stripe_subscription_changed(uuid, text, text, timestamptz, timestamptz, timestamptz, timestamptz)
  to service_role;

-- invoice.paid: the payment is always recorded. A cancelled subscription stays
-- cancelled (a retried or late event), and an event older than the last one
-- applied does not change the status. Returns applied, or duplicate for an
-- invoice of a second subscription (the webhook refunds it).
drop function public.stripe_invoice_paid(text, text, int, text, timestamptz, timestamptz);
create function public.stripe_invoice_paid(
  p_stripe_subscription_id text, p_invoice_id text, p_amount_cents int, p_currency text,
  p_period_start timestamptz, p_period_end timestamptz, p_event_at timestamptz default null
) returns text language plpgsql security definer set search_path = '' as $$
declare
  v_sub public.subscriptions;
  v_live boolean;
begin
  select * into v_sub from public.subscriptions where stripe_subscription_id = p_stripe_subscription_id for update;
  if v_sub.id is null then
    if exists (select 1 from public.duplicate_subscriptions where stripe_subscription_id = p_stripe_subscription_id) then
      return 'duplicate';
    end if;
    -- A late invoice of the family's earlier subscription: recorded, nothing else.
    select * into v_sub from public.subscriptions
     where p_stripe_subscription_id = any(ended_stripe_subscription_ids) for update;
    if v_sub.id is null then
      raise exception 'unknown subscription %', p_stripe_subscription_id using errcode = 'P0002';
    end if;
    v_sub.status := 'cancelled';
  end if;
  v_live := v_sub.status <> 'cancelled'
            and (p_event_at is null or v_sub.stripe_event_at is null or p_event_at >= v_sub.stripe_event_at);
  if v_live then
    update public.subscriptions
       set status = 'active', grace_until = null,
           current_period_start = coalesce(p_period_start, current_period_start),
           current_period_end = coalesce(p_period_end, current_period_end),
           stripe_event_at = greatest(stripe_event_at, p_event_at)
     where id = v_sub.id;
  end if;
  insert into public.payments (subscription_id, stripe_invoice_id, amount_cents, currency, status, paid_at, stripe_subscription_id)
  values (v_sub.id, p_invoice_id, p_amount_cents, upper(p_currency)::public.currency, 'paid', now(), p_stripe_subscription_id)
  on conflict (stripe_invoice_id) do update set status = 'paid', paid_at = coalesce(public.payments.paid_at, now());
  if v_live then
    perform private.resume_family(v_sub.family_id);
  end if;
  return 'applied';
end $$;
revoke execute on function public.stripe_invoice_paid(text, text, int, text, timestamptz, timestamptz, timestamptz)
  from public, anon, authenticated;
grant execute on function public.stripe_invoice_paid(text, text, int, text, timestamptz, timestamptz, timestamptz)
  to service_role;

-- As 20261253000300_cancel_and_notices, but a duplicate's invoice is ignored
-- (it is being cancelled) and a cancelled or newer state is not overwritten.
drop function public.stripe_invoice_failed(text, text, int, text);
create function public.stripe_invoice_failed(
  p_stripe_subscription_id text, p_invoice_id text, p_amount_cents int, p_currency text,
  p_event_at timestamptz default null
) returns void language plpgsql security definer set search_path = '' as $$
declare v_sub public.subscriptions;
begin
  select * into v_sub from public.subscriptions where stripe_subscription_id = p_stripe_subscription_id for update;
  if v_sub.id is null then
    if exists (select 1 from public.duplicate_subscriptions where stripe_subscription_id = p_stripe_subscription_id)
       or exists (select 1 from public.subscriptions where p_stripe_subscription_id = any(ended_stripe_subscription_ids)) then
      return;
    end if;
    raise exception 'unknown subscription %', p_stripe_subscription_id using errcode = 'P0002';
  end if;
  insert into public.payments (subscription_id, stripe_invoice_id, amount_cents, currency, status, stripe_subscription_id)
  values (v_sub.id, p_invoice_id, p_amount_cents, upper(p_currency)::public.currency, 'failed', p_stripe_subscription_id)
  on conflict (stripe_invoice_id) do update set status = 'failed' where public.payments.status <> 'paid';
  if v_sub.status = 'cancelled'
     or (p_event_at is not null and v_sub.stripe_event_at is not null and p_event_at < v_sub.stripe_event_at) then
    return;
  end if;
  update public.subscriptions
     set status = 'past_due',
         grace_until = coalesce(grace_until, now() + make_interval(days => private.setting_int('grace_days', 5))),
         stripe_event_at = greatest(stripe_event_at, p_event_at)
   where id = v_sub.id
  returning * into v_sub;
  perform private.add_notice(v_sub.family_id, 'payment_failed', 'failed:' || p_invoice_id,
    'Payment failed',
    'We could not take your payment of ' || private.money_text(p_amount_cents, upper(p_currency)::public.currency)
    || '. Please update your card in Account by '
    || to_char(v_sub.grace_until at time zone private.family_timezone(v_sub.family_id), 'FMDD FMMonth')
    || ' to keep classes going.', p_amount_cents);
end $$;
revoke execute on function public.stripe_invoice_failed(text, text, int, text, timestamptz) from public, anon, authenticated;
grant execute on function public.stripe_invoice_failed(text, text, int, text, timestamptz) to service_role;

-- The webhook cancelled and refunded a duplicate in Stripe.
create or replace function public.duplicate_subscription_resolved(p_stripe_subscription_id text)
returns void language plpgsql security definer set search_path = '' as $$
declare v public.duplicate_subscriptions;
begin
  update public.duplicate_subscriptions set resolved_at = coalesce(resolved_at, now())
   where stripe_subscription_id = p_stripe_subscription_id
  returning * into v;
  if v.id is not null then
    perform private.notify(f.parent_id, 'billing', 'Second payment refunded',
                           'You paid twice for the same classes. We cancelled the second subscription and refunded it to your card.',
                           jsonb_build_object('route', '/parent'))
    from public.families f where f.id = v.family_id;
  end if;
end $$;
revoke execute on function public.duplicate_subscription_resolved(text) from public, anon, authenticated;
grant execute on function public.duplicate_subscription_resolved(text) to service_role;

-- ================================================================ 3/7. one checkout at a time
create table public.checkout_attempts (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  status text not null default 'open' check (status in ('open', 'completed', 'expired')),
  expires_at timestamptz not null,
  stripe_session_id text unique,
  url text,
  stripe_subscription_id text,
  created_at timestamptz not null default now(),
  finished_at timestamptz
);
create unique index checkout_attempts_one_open on public.checkout_attempts (family_id) where status = 'open';
alter table public.checkout_attempts enable row level security;
revoke all on public.checkout_attempts from anon, authenticated;
grant select on public.checkout_attempts to authenticated;
create policy "office reads checkout attempts" on public.checkout_attempts for select to authenticated
  using (private.is_office());

-- create-checkout (service role): refuses while the family has a live
-- subscription or a payment being confirmed; returns the open checkout to
-- reuse, or a new one. Its id is the Stripe idempotency key, and its
-- expiry is fixed here, so a retried call asks Stripe for the same page.
-- The held seats stay held until the page closes (QA-R3-09).
create or replace function public.checkout_reserve(p_family_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_a public.checkout_attempts;
  v_plan jsonb;
  v_hold timestamptz;
  v_expires timestamptz;
begin
  perform 1 from public.families where id = p_family_id for update;
  if not found then
    raise exception 'Add your learners first' using errcode = 'P0002';
  end if;
  if private.family_under_contract(p_family_id) then
    raise exception 'Already subscribed. Use Manage billing to change your card.' using errcode = '22023';
  end if;
  if exists (select 1 from public.checkout_attempts where family_id = p_family_id and status = 'completed'
               and finished_at > now() - interval '1 hour') then
    raise exception 'We are confirming your payment. Please wait a few minutes.' using errcode = '22023';
  end if;
  -- An open page about to close is not handed out again.
  update public.checkout_attempts set status = 'expired', finished_at = now()
   where family_id = p_family_id and status = 'open' and expires_at <= now() + interval '2 minutes';
  select * into v_a from public.checkout_attempts where family_id = p_family_id and status = 'open';
  if v_a.id is not null then
    return jsonb_build_object('id', v_a.id, 'expires_at', v_a.expires_at, 'url', v_a.url, 'reused', true);
  end if;
  v_plan := private.checkout_plan(p_family_id, now(), null);
  v_hold := (v_plan ->> 'hold_until')::timestamptz;
  -- 30 minutes to 24 hours (Stripe's limits); closes when the hold ends.
  v_expires := least(now() + interval '23 hours 59 minutes',
                     greatest(now() + interval '31 minutes', coalesce(v_hold, now() + interval '1 day')));
  insert into public.checkout_attempts (family_id, expires_at) values (p_family_id, v_expires) returning * into v_a;
  update public.enrollments e set team_held_until = greatest(e.team_held_until, v_expires)
    from public.students s
   where s.id = e.student_id and s.family_id = p_family_id and e.status = 'awaiting_team'
     and e.team_id is not null and e.team_held_until > now();
  return jsonb_build_object('id', v_a.id, 'expires_at', v_a.expires_at, 'url', null, 'reused', false);
end $$;

create or replace function public.checkout_created(p_attempt_id uuid, p_session_id text, p_url text)
returns void language sql security definer set search_path = '' as $$
  update public.checkout_attempts set stripe_session_id = p_session_id, url = p_url where id = p_attempt_id
$$;

-- Webhook: checkout.session.completed / expired.
create or replace function public.checkout_finished(p_session_id text, p_status text, p_stripe_subscription_id text default null)
returns void language sql security definer set search_path = '' as $$
  update public.checkout_attempts
     set status = case when p_status = 'completed' then 'completed' else 'expired' end,
         stripe_subscription_id = coalesce(p_stripe_subscription_id, stripe_subscription_id),
         finished_at = coalesce(finished_at, now())
   where stripe_session_id = p_session_id and status = 'open'
$$;

do $$
declare f text;
begin
  foreach f in array array['public.checkout_reserve(uuid)', 'public.checkout_created(uuid, text, text)',
                           'public.checkout_finished(text, text, text)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;

-- ================================================================ 2. refunds
alter table public.refunds add column payments jsonb not null default '[]';
alter table public.refunds add column refund_sent_at timestamptz;
alter table public.refunds add column subscription_ended_at timestamptz;
-- One refund per payment period (the first payment of the 14 days). A failed
-- one can be asked again.
create unique index refunds_one_per_payment on public.refunds (payment_id) where status not in ('failed', 'cancelled');

-- What is refunded from each payment, one Stripe refund each. The part's id
-- is the Stripe idempotency key, so asking twice never refunds twice.
create table public.refund_parts (
  id uuid primary key default gen_random_uuid(),
  refund_id uuid not null references public.refunds (id) on delete cascade,
  payment_id uuid references public.payments (id) on delete set null,
  stripe_invoice_id text,
  amount_cents int not null check (amount_cents > 0),
  stripe_refund_id text unique,
  status text not null default 'to_send' check (status in ('to_send', 'pending', 'succeeded', 'failed')),
  created_at timestamptz not null default now(),
  unique (refund_id, payment_id)
);
alter table public.refund_parts enable row level security;
revoke all on public.refund_parts from anon, authenticated;
grant select on public.refund_parts to authenticated;
create policy "admin reads refund parts" on public.refund_parts for select to authenticated using (private.is_admin());
create trigger audit_refund_parts after insert or update or delete on public.refund_parts
  for each row execute function private.audit();

-- A class that was held: done, or the learner marked present or late.
-- Missed (absent), cancelled and rescheduled classes, and ones nobody held,
-- are not charged.
create or replace function private.class_held(p_session_id uuid, p_status public.session_status)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_status = 'done'
      or (p_status in ('scheduled', 'live')
          and exists (select 1 from public.attendance a where a.session_id = p_session_id
                        and a.attendee = 'student' and a.mark in ('present', 'late')))
$$;

-- The refund a family would get if they cancelled now (p_now for tests).
create or replace function private.cooling_off_refund(p_family_id uuid, p_now timestamptz)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_sub public.subscriptions;
  v_first public.payments;
  v_refund public.refunds;
  v_tz text := private.family_timezone(p_family_id);
  v_in_month int;
  v_lines jsonb;
  v_details jsonb;
  v_payments jsonb;
  v_paid int;
  v_charge int;
  v_taken int;
begin
  select * into v_sub from public.subscriptions where family_id = p_family_id;
  if v_sub.id is null or not private.has_cooling_off(p_family_id) then
    return jsonb_build_object('eligible', false);
  end if;
  -- The contract: the first payment of the current Stripe subscription.
  select p.* into v_first from public.payments p
  where p.subscription_id = v_sub.id and p.status = 'paid' and p.paid_at is not null and p.paid_at <= p_now
    and coalesce(p.stripe_subscription_id, v_sub.stripe_subscription_id) is not distinct from v_sub.stripe_subscription_id
  order by p.paid_at limit 1;
  if v_first.id is null or v_first.paid_at <= p_now - interval '14 days' then
    return jsonb_build_object('eligible', false);
  end if;
  select * into v_refund from public.refunds
  where payment_id = v_first.id and status not in ('failed', 'cancelled') order by requested_at desc limit 1;
  if v_refund.id is not null then
    return jsonb_build_object('eligible', false, 'already_refunded', true, 'refund_id', v_refund.id,
                              'refund_status', v_refund.status);
  end if;

  -- Every payment of the 14 days (the renewal on the 1st included).
  select coalesce(sum(p.amount_cents), 0)::int,
         coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'stripe_invoice_id', p.stripe_invoice_id,
                                               'amount_cents', p.amount_cents, 'paid_at', p.paid_at) order by p.paid_at), '[]')
    into v_paid, v_payments
  from public.payments p
  where p.subscription_id = v_sub.id and p.status = 'paid' and p.paid_at is not null
    and coalesce(p.stripe_subscription_id, v_sub.stripe_subscription_id) is not distinct from v_sub.stripe_subscription_id
    and p.paid_at >= v_first.paid_at and p.paid_at < v_first.paid_at + interval '14 days' and p.paid_at <= p_now;

  v_in_month := private.classes_in_month((v_first.paid_at at time zone v_tz)::date);
  -- The monthly price per learner the family paid (or today's, for a
  -- payment stored before prices were kept on it).
  v_lines := coalesce(nullif(v_first.lines, '[]'::jsonb),
                      (select jsonb_agg(jsonb_build_object('enrollment_id', q.enrollment_id, 'student_name', q.student_name,
                                                           'total_cents', q.total_cents))
                       from public.quote_family(p_family_id) q),
                      '[]'::jsonb);
  select coalesce(jsonb_agg(jsonb_build_object('learner', x.student_name, 'monthly_cents', x.total_cents,
                                               'taken', x.taken, 'charge_cents', x.charge)), '[]'),
         coalesce(sum(x.charge), 0)::int, coalesce(sum(x.taken), 0)::int
    into v_details, v_charge, v_taken
  from (
    select l.student_name, l.total_cents, t.taken,
           round(l.total_cents::numeric * t.taken / greatest(v_in_month, 1))::int as charge
    from jsonb_to_recordset(v_lines) as l(enrollment_id uuid, student_name text, total_cents int)
    cross join lateral (
      select count(*)::int as taken from public.class_sessions cs
      where cs.enrollment_id = l.enrollment_id and cs.starts_at >= v_first.paid_at and cs.starts_at <= p_now
        and private.class_held(cs.id, cs.status)) t
  ) x;
  return jsonb_build_object(
    'eligible', true,
    'payment_id', v_first.id,
    'paid_at', v_first.paid_at,
    'deadline', v_first.paid_at + interval '14 days',
    'currency', v_first.currency,
    'paid_cents', v_paid,
    'classes_in_month', v_in_month,
    'classes_taken', v_taken,
    'charge_cents', v_charge,
    'refund_cents', greatest(v_paid - v_charge, 0),
    'details', v_details,
    'payments', v_payments);
end $$;

-- The parent cancels within the 14 days and asks for the refund. The amount
-- is fixed now (QA-R3-17).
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
  if coalesce((v ->> 'already_refunded')::boolean, false) then
    if v ->> 'refund_status' in ('requested', 'pending') then
      raise exception 'You have already asked for a refund' using errcode = '22023';
    end if;
    raise exception 'You have already had a refund for this payment' using errcode = '22023';
  end if;
  if not coalesce((v ->> 'eligible')::boolean, false) then
    raise exception 'The 14 days to cancel with a refund have passed' using errcode = '22023';
  end if;
  if exists (select 1 from public.refunds where family_id = v_family and status in ('requested', 'pending')) then
    raise exception 'You have already asked for a refund' using errcode = '22023';
  end if;
  insert into public.refunds (family_id, payment_id, paid_cents, charge_cents, amount_cents, currency,
                              classes_taken, details, payments, requested_by)
  values (v_family, (v ->> 'payment_id')::uuid, (v ->> 'paid_cents')::int, (v ->> 'charge_cents')::int,
          (v ->> 'refund_cents')::int, (v ->> 'currency')::public.currency, (v ->> 'classes_taken')::int,
          v -> 'details', v -> 'payments', auth.uid());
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

-- Admin Refunds list, with where issuing got to.
drop function public.refund_list();
create function public.refund_list()
returns table (id uuid, family text, status text, paid_cents int, charge_cents int, amount_cents int, currency text,
               classes_taken int, requested_at timestamptz, issued_at timestamptz, settled_at timestamptz, details jsonb,
               refund_sent_at timestamptz, subscription_ended_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only an Admin sees refunds' using errcode = '42501';
  end if;
  return query
  select r.id, p.full_name, r.status, r.paid_cents, r.charge_cents, r.amount_cents, r.currency::text,
         r.classes_taken, r.requested_at, r.issued_at, r.settled_at, r.details, r.refund_sent_at, r.subscription_ended_at
  from public.refunds r
  join public.families f on f.id = r.family_id
  left join public.profiles p on p.id = f.parent_id
  order by (r.status in ('requested', 'pending')) desc, r.requested_at desc;
end $$;

-- billing-portal (service role), when the Admin taps Issue refund (or Try
-- again): the amount fixed at the request, split over the payments (newest
-- first), and which steps are still to do. A pending refund whose Stripe
-- refund or subscription cancel did not finish can be issued again: the same
-- parts (idempotency keys) are sent.
create or replace function public.refund_to_issue(p_refund_id uuid, p_admin_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r public.refunds;
  v_pays jsonb;
begin
  if (select role from public.profiles where id = p_admin_id) is distinct from 'admin' then
    raise exception 'only an Admin can issue a refund' using errcode = '42501';
  end if;
  select * into r from public.refunds where id = p_refund_id for update;
  if r.id is null then
    raise exception 'this refund is not waiting to be issued' using errcode = '22023';
  end if;
  if r.status = 'requested' then
    update public.refunds set status = 'pending', issued_by = p_admin_id, issued_at = now()
     where id = r.id returning * into r;
    v_pays := case when jsonb_array_length(r.payments) > 0 then r.payments
                   else jsonb_build_array(jsonb_build_object(
                          'id', r.payment_id, 'amount_cents', r.paid_cents, 'paid_at', r.requested_at,
                          'stripe_invoice_id', (select stripe_invoice_id from public.payments where id = r.payment_id))) end;
    insert into public.refund_parts (refund_id, payment_id, stripe_invoice_id, amount_cents)
    select r.id, x.id, x.stripe_invoice_id, x.part
    from (
      select y.id, y.stripe_invoice_id,
             least(y.amount_cents, greatest(r.amount_cents - coalesce(sum(y.amount_cents) over (
               order by y.paid_at desc rows between unbounded preceding and 1 preceding), 0), 0)) as part
      from jsonb_to_recordset(v_pays) as y(id uuid, stripe_invoice_id text, amount_cents int, paid_at timestamptz)
    ) x
    where x.part > 0
    on conflict (refund_id, payment_id) do nothing;
    if r.amount_cents = 0 then
      update public.refunds set refund_sent_at = now() where id = r.id returning * into r;
    end if;
  elsif not (r.status = 'pending' and (r.refund_sent_at is null or r.subscription_ended_at is null)) then
    raise exception 'this refund is not waiting to be issued' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'refund_id', r.id, 'amount_cents', r.amount_cents, 'currency', r.currency,
    'refund_sent', r.refund_sent_at is not null,
    'subscription_ended', r.subscription_ended_at is not null,
    'parts', coalesce((select jsonb_agg(jsonb_build_object('part_id', rp.id, 'stripe_invoice_id', rp.stripe_invoice_id,
                                                           'amount_cents', rp.amount_cents, 'sent', rp.stripe_refund_id is not null)
                                        order by rp.created_at, rp.amount_cents desc)
                       from public.refund_parts rp where rp.refund_id = r.id), '[]'),
    'stripe_invoice_id', coalesce((select rp.stripe_invoice_id from public.refund_parts rp where rp.refund_id = r.id
                                   order by rp.amount_cents desc limit 1),
                                  (select stripe_invoice_id from public.payments where id = r.payment_id)),
    'stripe_subscription_id', (select stripe_subscription_id from public.subscriptions where family_id = r.family_id));
end $$;

-- Every part was accepted by Stripe.
create or replace function public.refund_marked_sent(p_refund_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.refunds set refund_sent_at = coalesce(refund_sent_at, now()) where id = p_refund_id and status <> 'requested'
$$;

-- The subscription was ended in Stripe (or was already). A refund of nothing
-- is then done.
create or replace function public.refund_subscription_ended(p_refund_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.refunds
     set subscription_ended_at = coalesce(subscription_ended_at, now()),
         status = case when amount_cents = 0 and status = 'pending' then 'succeeded' else status end,
         settled_at = case when amount_cents = 0 and status = 'pending' then coalesce(settled_at, now()) else settled_at end
   where id = p_refund_id and status <> 'requested'
$$;

-- Stripe was never asked (the call failed before any refund was made): back
-- to requested. Once a part was sent, or every part was accepted, the row is
-- left pending for Try again.
create or replace function public.refund_not_sent(p_refund_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.refunds set status = 'requested', issued_by = null, issued_at = null
   where id = p_refund_id and status = 'pending' and refund_sent_at is null and stripe_refund_id is null
     and not exists (select 1 from public.refund_parts rp where rp.refund_id = p_refund_id and rp.stripe_refund_id is not null)
$$;

-- Webhook: refund.created / refund.updated (metadata refund_id, part_id).
drop function public.stripe_refund_changed(uuid, text, text, int);
create function public.stripe_refund_changed(p_refund_id uuid, p_stripe_refund_id text, p_status text, p_amount_cents int,
                                             p_part_id uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r public.refunds;
  v_part public.refund_parts;
  v_part_status text := case p_status when 'succeeded' then 'succeeded' when 'failed' then 'failed'
                                      when 'canceled' then 'failed' else 'pending' end;
  v_new text;
  v_ok int;
  v_failed int;
  v_open int;
begin
  select * into r from public.refunds where id = p_refund_id for update;
  if r.id is null then
    raise exception 'unknown refund %', p_refund_id using errcode = 'P0002';
  end if;
  select * into v_part from public.refund_parts
   where refund_id = r.id and (id = p_part_id or stripe_refund_id = p_stripe_refund_id) limit 1;
  if v_part.id is null then
    select * into v_part from public.refund_parts
     where refund_id = r.id and stripe_refund_id is null order by created_at, amount_cents desc limit 1;
  end if;
  if v_part.id is null then
    insert into public.refund_parts (refund_id, payment_id, amount_cents, stripe_refund_id, status)
    values (r.id, r.payment_id, greatest(coalesce(p_amount_cents, r.amount_cents), 1), p_stripe_refund_id, v_part_status)
    on conflict do nothing;
  else
    update public.refund_parts
       set stripe_refund_id = coalesce(stripe_refund_id, p_stripe_refund_id),
           -- A settled part does not go back to pending.
           status = case when status in ('succeeded', 'failed') and v_part_status = 'pending' then status else v_part_status end
     where id = v_part.id;
  end if;

  select count(*) filter (where status = 'succeeded'), count(*) filter (where status = 'failed'),
         count(*) filter (where status in ('to_send', 'pending'))
    into v_ok, v_failed, v_open
  from public.refund_parts where refund_id = r.id;
  v_new := case when v_open = 0 and v_failed = 0 and v_ok > 0 then 'succeeded'
                when v_open = 0 and v_ok = 0 and v_failed > 0 then 'failed'
                else r.status end;
  update public.refunds
     set stripe_refund_id = coalesce(stripe_refund_id, p_stripe_refund_id),
         status = v_new,
         settled_at = case when v_new in ('succeeded', 'failed') then coalesce(settled_at, now()) else settled_at end
   where id = r.id;

  if v_new = 'succeeded' then
    perform private.add_notice(r.family_id, 'refund', 'refund:' || r.id,
      'Refund of ' || private.money_text(r.amount_cents, r.currency),
      'We have refunded ' || private.money_text(r.amount_cents, r.currency) || ' to your card: you paid '
      || private.money_text(r.paid_cents, r.currency) || ', less ' || r.classes_taken || ' classes taken ('
      || private.money_text(r.paid_cents - r.amount_cents, r.currency) || '). It can take 5 to 10 days to show.',
      r.amount_cents);
  elsif v_part_status = 'failed' and (v_new = 'failed' or v_ok > 0) and r.status <> 'failed' then
    perform private.notify(p.id, 'refund', 'Refund failed',
                           'Stripe could not refund a family' || case when v_ok > 0 then ' in full' else '' end
                           || '. Check Settings, Refunds and Stripe.', jsonb_build_object('route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
end $$;

do $$
declare f text;
begin
  foreach f in array array['private.class_held(uuid, public.session_status)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
  foreach f in array array['public.refund_list()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
  foreach f in array array['public.refund_to_issue(uuid, uuid)', 'public.refund_not_sent(uuid)',
                           'public.refund_marked_sent(uuid)', 'public.refund_subscription_ended(uuid)',
                           'public.stripe_refund_changed(uuid, text, text, int, uuid)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;

-- ================================================================ 6. a notice for every price change
-- As 20261253000300_cancel_and_notices, but the notice key is new for each
-- change (it was the prices themselves, so a price that came back was not
-- told again).
create or replace function private.plan_price_notices()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v record; v_on date; v_old int; v_new int; v_change uuid := gen_random_uuid();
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
      'price:' || v.family_id || ':' || new.id || ':' || v_change,
      'Price change from ' || to_char(v_on, 'FMDD FMMonth YYYY'),
      'From ' || to_char(v_on, 'FMDD FMMonth YYYY') || ', ' || new.name || ' costs '
      || private.money_text(v_new, v.currency) || ' a month (now ' || private.money_text(v_old, v.currency)
      || '), before any sibling discount. You can cancel at any time before then in Account.',
      v_new, v_on);
  end loop;
  return new;
end $$;

-- ================================================================ 8. Copy my data: notices and refunds
-- As 20261252000300_consents, plus the family's notices (the durable record,
-- D5) and refunds.
create or replace function public.export_my_data()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := auth.uid(); v_family uuid;
begin
  if v_uid is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select id into v_family from public.families where parent_id = v_uid;
  return jsonb_build_object(
    'exported_at', now(),
    'profile', (select to_jsonb(p) - 'id' from public.profiles p where p.id = v_uid),
    'family', (select to_jsonb(f) from public.families f where f.id = v_family),
    'learners', coalesce((select jsonb_agg(to_jsonb(s)) from public.students s where s.family_id = v_family), '[]'),
    'enrollments', coalesce((select jsonb_agg(to_jsonb(e)) from public.enrollments e
                              join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'consents', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'kind', c.kind,
                                  'policy_version', c.policy_version, 'app_version', c.app_version,
                                  'given_at', c.given_at, 'withdrawn_at', c.withdrawn_at) order by c.given_at)
                          from public.consents c join public.students s on s.id = c.student_id
                          where c.family_id = v_family), '[]'),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('starts_at', cs.starts_at, 'ends_at', cs.ends_at, 'status', cs.status,
                                  'learner', s.full_name) order by cs.starts_at)
                          from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
                          join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'daily_reports', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'class_start', cs.starts_at,
                                  'notes', r.qc_notes, 'minutes_taught', r.minutes_taught, 'sent_at', r.sent_at))
                                from public.daily_reports r join public.class_sessions cs on cs.id = r.session_id
                                join public.enrollments e on e.id = cs.enrollment_id
                                join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'lesson_logs', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'class_start', cs.starts_at,
                                  'lesson', l.lesson, 'from', l.from_ref, 'to', l.to_ref, 'mistakes', l.mistakes, 'homework', l.homework))
                                from public.lesson_logs l join public.class_sessions cs on cs.id = l.session_id
                                join public.enrollments e on e.id = cs.enrollment_id
                                join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'at', m.created_at,
                                  'from_me', m.sender_id = v_uid, 'body', m.body) order by m.created_at)
                          from public.chat_messages m join public.chat_threads th on th.id = m.thread_id
                          join public.students s on s.id = th.student_id where s.family_id = v_family), '[]'),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('type', r.type, 'status', r.status, 'details', r.details,
                                  'created_at', r.created_at)) from public.requests r where r.family_id = v_family), '[]'),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('amount_cents', pm.amount_cents, 'currency', pm.currency,
                                  'status', pm.status, 'paid_at', pm.paid_at))
                          from public.payments pm join public.subscriptions sub on sub.id = pm.subscription_id
                          where sub.family_id = v_family), '[]'),
    'notices', coalesce((select jsonb_agg(jsonb_build_object('kind', n.kind, 'title', n.title, 'body', n.body,
                                  'amount_cents', n.amount_cents, 'currency', n.currency, 'applies_on', n.applies_on,
                                  'created_at', n.created_at) order by n.created_at)
                         from public.notices n where n.family_id = v_family), '[]'),
    'refunds', coalesce((select jsonb_agg(jsonb_build_object('status', r.status, 'paid_cents', r.paid_cents,
                                  'charge_cents', r.charge_cents, 'amount_cents', r.amount_cents, 'currency', r.currency,
                                  'classes_taken', r.classes_taken, 'requested_at', r.requested_at, 'settled_at', r.settled_at)
                                  order by r.requested_at)
                         from public.refunds r where r.family_id = v_family), '[]')
  );
end $$;
