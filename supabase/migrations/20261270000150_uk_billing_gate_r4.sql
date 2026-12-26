-- B-016 rework (QA verify r4, UK payment gate): QA-R4-UK-01, -02, -03.
--
-- 1. QA-R4-UK-01 (B-016). Subscription events and invoice events shared one
--    stored time, stripe_event_at, so a retried customer.subscription.updated
--    (the webhook re-reads the subscription from Stripe, so it carries the
--    state now) was answered 'stale' after a later invoice event: a
--    cancellation or a Keep was lost. Subscription events now keep their own
--    time, stripe_subscription_event_at, and are compared only with each
--    other. Invoice events still compare with stripe_event_at, which every
--    event moves forward as before, so an old invoice event never overwrites
--    a newer subscription state. An end (canceled) is always applied: Stripe
--    never reopens a subscription. Existing rows start with no subscription
--    time, so the next subscription event (a re-read) is applied.
-- 2. QA-R4-UK-02 (B-021). A refund asked for in the 14 days whose Stripe
--    refund then failed can be asked again after day 14, for the amount
--    fixed at that first request; classes are not counted again (inside the
--    14 days too). A first ask after day 14 is still refused.
-- 3. QA-R4-UK-03 (B-009). The one-family Meet room rule also runs when a
--    class is inserted with a room (after insert, so the class's family is
--    known), not only on update.
-- Function bodies are copied from 20261254000100_qa_r3_fixes (their latest
-- version) and changed only where marked.

-- ================================================================ 1. subscription event time
alter table public.subscriptions add column stripe_subscription_event_at timestamptz;

-- As 20261254000100_qa_r3_fixes: the stale check uses the subscription
-- event time only, and never stops an end.
create or replace function public.stripe_subscription_changed(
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
    -- Older than the last subscription event applied (invoice events do not
    -- count: QA-R4-UK-01). An end is always applied: Stripe never reopens.
    if p_event_at is not null and v_old.stripe_subscription_event_at is not null
       and p_event_at < v_old.stripe_subscription_event_at and v_status <> 'cancelled' then
      return 'stale';
    end if;
  end if;

  insert into public.subscriptions (family_id, stripe_subscription_id, status, current_period_start, current_period_end,
                                    cancel_at, stripe_event_at, stripe_subscription_event_at)
  values (p_family_id, p_stripe_subscription_id, v_status, p_period_start, p_period_end,
          case when v_status = 'cancelled' then null else p_cancel_at end, p_event_at, p_event_at)
  on conflict (family_id) do update set
    stripe_subscription_id = excluded.stripe_subscription_id, status = excluded.status,
    current_period_start = coalesce(excluded.current_period_start, public.subscriptions.current_period_start),
    current_period_end = coalesce(excluded.current_period_end, public.subscriptions.current_period_end),
    cancel_at = excluded.cancel_at,
    stripe_event_at = case when public.subscriptions.stripe_subscription_id is distinct from excluded.stripe_subscription_id
                           then excluded.stripe_event_at
                           else greatest(public.subscriptions.stripe_event_at, excluded.stripe_event_at) end,
    stripe_subscription_event_at = case when public.subscriptions.stripe_subscription_id
                                             is distinct from excluded.stripe_subscription_id
                                        then excluded.stripe_subscription_event_at
                                        else greatest(public.subscriptions.stripe_subscription_event_at,
                                                      excluded.stripe_subscription_event_at) end,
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

-- ================================================================ 2. a failed timely refund can be asked again
-- As 20261254000100_qa_r3_fixes, plus the earlier failed request.
create or replace function private.cooling_off_refund(p_family_id uuid, p_now timestamptz)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_sub public.subscriptions;
  v_first public.payments;
  v_refund public.refunds;
  v_failed public.refunds;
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
  if v_first.id is null then
    return jsonb_build_object('eligible', false);
  end if;
  -- QA-R4-UK-02: the first request in the 14 days whose Stripe refund failed.
  -- The right was used in time, so it can be asked again after day 14, for
  -- the amount fixed then (classes are not counted again).
  select * into v_failed from public.refunds
  where payment_id = v_first.id and status = 'failed' and requested_at < v_first.paid_at + interval '14 days'
  order by requested_at limit 1;
  if v_failed.id is null and v_first.paid_at <= p_now - interval '14 days' then
    return jsonb_build_object('eligible', false);
  end if;
  select * into v_refund from public.refunds
  where payment_id = v_first.id and status not in ('failed', 'cancelled') order by requested_at desc limit 1;
  if v_refund.id is not null then
    return jsonb_build_object('eligible', false, 'already_refunded', true, 'refund_id', v_refund.id,
                              'refund_status', v_refund.status);
  end if;
  if v_failed.id is not null then
    return jsonb_build_object(
      'eligible', true,
      'asked_again', true,
      'payment_id', v_first.id,
      'paid_at', v_first.paid_at,
      'deadline', v_first.paid_at + interval '14 days',
      'currency', v_failed.currency,
      'paid_cents', v_failed.paid_cents,
      'classes_in_month', private.classes_in_month((v_first.paid_at at time zone v_tz)::date),
      'classes_taken', v_failed.classes_taken,
      'charge_cents', v_failed.charge_cents,
      'refund_cents', v_failed.amount_cents,
      'details', v_failed.details,
      'payments', v_failed.payments);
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


-- ================================================================ 3. Meet room rule on insert
-- As 20261254000100_qa_r3_fixes, also for a new class.
create or replace function private.guard_meet_room_family()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.meet_url is not null
     and (tg_op = 'INSERT' or private.meet_room_code(new.meet_url) is distinct from private.meet_room_code(old.meet_url))
     and private.meet_link_used_by_other_family(new.id, new.meet_url) then
    raise exception 'This room belongs to another family. Make a new meeting.' using errcode = '22023';
  end if;
  return new;
end $$;
create trigger meet_room_one_family_insert after insert on public.class_sessions
  for each row when (new.meet_url is not null) execute function private.guard_meet_room_family();
