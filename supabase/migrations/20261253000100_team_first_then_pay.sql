-- B-013 / B-014 (Decision D2): team first, then pay.
-- B-017 / B-020 (server side): the payment summary is agreed before checkout,
-- and GB and IE families choose an express start or a start after 14 days.
--
-- * The Coordinator can confirm a team for a family that has not paid. The
--   learner's team and time are then HELD for `team_hold_hours` (48): the
--   enrollment keeps status awaiting_team, with team_id, slot_id, the
--   Monday-Friday pattern and team_held_until. No classes are made.
--   The parent is told "Your team is ready. Pay to start".
-- * A held seat counts as taken (suggest_teams), and the held learner leaves
--   the allotment queue. Once the hold time passes, the seat is free again and
--   the learner is back in the queue at once (the views compare with now());
--   release_expired_holds() (hourly) then clears the hold and tells the parent.
--   It waits one more hour, so a checkout already in flight still finds it.
-- * Only learners with a held or active team are charged (quote_family).
--   Waiting learners are not billed; create-checkout refuses a family with no
--   held team ("We will tell you when your team is ready").
-- * Classes are made only once the family has paid: private.create_sessions
--   makes none for a family whose subscription is not active or past due.
--   On payment (stripe webhook -> resume_family) every held learner becomes
--   active and gets classes from the family's local today, or 14 days later
--   for a GB or IE family who chose "Start after 14 days" (no express_start
--   consent). If the seat was taken meanwhile, the learner goes back to the
--   queue and the office is told.
-- * checkout_plan(family): the payment summary the parent sees and the amounts
--   create-checkout charges: monthly lines, the first payment pro rata from the
--   start date to the end of that month (days in the family's time zone),
--   renewal on the 1st, cooling-off terms. agree_to_pay() records the
--   agreement (consents kind contract_summary, given_at = when they tapped
--   Agree and pay) and the express start choice before checkout.

alter table public.enrollments add column team_held_until timestamptz;

insert into public.app_settings (key, value) values
  ('team_hold_hours', '48'),
  ('team_wait_days', '7')
on conflict (key) do nothing;

-- The old order (pay, then allot) goes.
drop trigger enrollments_paid_before_allotment on public.enrollments;
drop function private.require_paid_before_allotment();

-- ---------------------------------------------------------------- helpers
-- Does this enrollment hold a seat (team + time) right now?
create or replace function private.takes_seat(p_status public.enrollment_status, p_held_until timestamptz)
returns boolean language sql stable set search_path = '' as $$
  select p_status in ('active', 'paused') or (p_status = 'awaiting_team' and p_held_until > now())
$$;

-- The family has paid and is still paying (classes may be made).
create or replace function private.family_paying(p_family_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.subscriptions
                 where family_id = p_family_id and status in ('active', 'past_due'))
$$;

-- The family's time zone (the parent's) and its local date at p_now.
create or replace function private.family_timezone(p_family_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(p.timezone, ''), 'Europe/London')
  from public.families f join public.profiles p on p.id = f.parent_id where f.id = p_family_id
$$;

create or replace function private.family_today(p_family_id uuid, p_now timestamptz)
returns date language sql stable security definer set search_path = '' as $$
  select (p_now at time zone coalesce(private.family_timezone(p_family_id), 'Europe/London'))::date
$$;

-- GB and IE consumers have 14 days to cancel (cooling-off).
create or replace function private.has_cooling_off(p_family_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select upper(country) in ('GB', 'IE') from public.families where id = p_family_id), false)
$$;

-- The learner asked to start inside the 14 days.
create or replace function private.express_start(p_student_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.consents
                 where student_id = p_student_id and kind = 'express_start' and withdrawn_at is null)
$$;

revoke execute on function private.takes_seat(public.enrollment_status, timestamptz) from public, anon;
grant execute on function private.takes_seat(public.enrollment_status, timestamptz) to authenticated, service_role;
do $$
declare f text;
begin
  foreach f in array array[
    'private.family_paying(uuid)', 'private.family_timezone(uuid)', 'private.family_today(uuid, timestamptz)',
    'private.has_cooling_off(uuid)', 'private.express_start(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- consents: the payment agreement
alter table public.consents drop constraint consents_kind_check;
alter table public.consents add constraint consents_kind_check
  check (kind in ('data_processing', 'recording', 'express_start', 'contract_summary'));

create or replace function private.give_consent(p_student_id uuid, p_kind text, p_app_version text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_family uuid;
begin
  select s.family_id into v_family
  from public.students s join public.families f on f.id = s.family_id
  where s.id = p_student_id and (f.parent_id = auth.uid() or private.is_office());
  if v_family is null then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  if p_kind not in ('data_processing', 'recording', 'express_start', 'contract_summary') then
    raise exception 'unknown consent: %', p_kind using errcode = '22023';
  end if;
  insert into public.consents (student_id, family_id, given_by, kind, policy_version, app_version)
  values (p_student_id, v_family, auth.uid(), p_kind,
          coalesce(nullif(private.setting_text('policy_version'), ''), 'unversioned'),
          nullif(left(trim(coalesce(p_app_version, '')), 40), ''))
  on conflict (student_id, kind) where withdrawn_at is null do nothing;
end $$;

-- ---------------------------------------------------------------- price: only held or active learners
-- As 20261252000100_recordings_off, but a learner still waiting for a team
-- (awaiting_team with no live hold) is not charged.
create or replace function public.quote_family(p_family_id uuid)
returns table (enrollment_id uuid, student_name text, description text, base_cents int, female_cents int,
               recording_cents int, discount_cents int, total_cents int, currency public.currency)
language sql stable security invoker set search_path = '' as $$
  with fam as (
    select id, currency from public.families
    where id = p_family_id
      and (auth.uid() is null or private.is_office() or id = private.my_family_id())
  ),
  settings as (
    select coalesce((select (value)::int from public.app_settings where key = 'sibling_discount_pct'), 0) as pct,
           (select value from public.app_settings where key = 'recording_addon_prices') as rec,
           private.recording_charged(p_family_id) as rec_on
  ),
  lines as (
    select e.id, e.created_at, s.full_name, p.class_minutes, s.course,
           coalesce((p.prices ->> fam.currency::text)::int, 0) as base,
           case when e.teacher_gender = 'female' then coalesce((p.female_premium ->> fam.currency::text)::int, 0) else 0 end as female,
           case when e.recording_addon and settings.rec_on then coalesce((settings.rec ->> fam.currency::text)::int, 0) else 0 end as rec,
           fam.currency
    from fam
    cross join settings
    join public.students s on s.family_id = fam.id
    join public.enrollments e on e.student_id = s.id
      and (e.status in ('active', 'paused')
           or (e.status = 'awaiting_team' and e.team_id is not null and e.team_held_until > now()))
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

-- ---------------------------------------------------------------- queue and suggestions
-- Held learners have left the queue; an expired hold puts them back at once.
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
where e.status = 'awaiting_team'
  and not (e.team_id is not null and coalesce(e.team_held_until > now(), false));

-- Held seats, waiting for the family's first payment (office).
create view public.allotment_holds with (security_invoker = true) as
select e.id as enrollment_id, s.full_name, t.name as team_name, e.slot_id,
       (select so.next_start_at from public.slot_options so where so.id = e.slot_id) as next_slot_start,
       e.team_held_until, f.country
from public.enrollments e
join public.students s on s.id = e.student_id
join public.families f on f.id = s.family_id
join public.teams t on t.id = e.team_id
where e.status = 'awaiting_team' and e.team_held_until > now()
  and private.is_office();

-- As 20261220000100_allotment, but a held seat is taken too.
create or replace function public.suggest_teams(p_enrollment_id uuid, p_slot_id uuid default null)
returns table (team_id uuid, team_name text, teacher_name text, qc_name text, learners int, capacity int, has_sibling boolean)
language sql stable security invoker set search_path = '' as $$
  with e as (
    select en.id, en.teacher_gender, en.qc_gender, coalesce(p_slot_id, en.preferred_slot_id) as slot_id,
           s.course, s.family_id
    from public.enrollments en join public.students s on s.id = en.student_id
    where en.id = p_enrollment_id
  ), cap as (
    select coalesce((select (value)::int from public.app_settings where key = 'max_learners_per_team_shift'), 10) as n
  ), candidates as (
    select t.id, t.name, tp.full_name as teacher_name, qp.full_name as qc_name,
           (select count(*)::int from public.enrollments x
             where x.team_id = t.id and private.takes_seat(x.status, x.team_held_until) and x.id <> e.id) as learners,
           exists (select 1 from public.enrollments x join public.students s2 on s2.id = x.student_id
                    where x.team_id = t.id and s2.family_id = e.family_id
                      and x.status in ('active', 'paused')) as has_sibling
    from e
    cross join public.teams t
    join public.staff_profiles ts on ts.user_id = t.teacher_id
    join public.staff_profiles qs on qs.user_id = t.qc_id
    join public.profiles tp on tp.id = t.teacher_id
    join public.profiles qp on qp.id = t.qc_id
    where t.active
      and ts.gender = e.teacher_gender
      and qs.gender = e.qc_gender
      and (cardinality(ts.courses) = 0 or e.course = any (ts.courses))
      and not exists (select 1 from public.enrollments x
                       where x.team_id = t.id and x.slot_id = e.slot_id and x.id <> e.id
                         and private.takes_seat(x.status, x.team_held_until))
  )
  select c.id, c.name, c.teacher_name, c.qc_name, c.learners, cap.n, c.has_sibling
  from candidates c, cap
  where c.learners < cap.n
  order by c.has_sibling desc, c.learners, c.name
$$;

-- ---------------------------------------------------------------- classes only after payment
-- As 20261220000100_allotment, plus: nothing for a family that is not paying.
create or replace function private.create_sessions(p_enrollment_id uuid, p_from date, p_to date)
returns int language plpgsql security invoker set search_path = '' as $$
declare n int;
begin
  if not private.family_paying((select s.family_id from public.enrollments e
                                join public.students s on s.id = e.student_id where e.id = p_enrollment_id)) then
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
    and (e.end_date is null or d::date <= e.end_date)
    and not exists (select 1 from public.academy_holidays h where h.day = d::date)
  on conflict (enrollment_id, starts_at) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------- confirm: hold or start
-- A paying family: as before (active, classes made). A family that has not
-- paid: the team and time are held, no classes, the parent is asked to pay.
-- Returns the number of classes made (0 for a hold).
create or replace function public.confirm_allotment(p_enrollment_id uuid, p_team_id uuid, p_slot_id uuid)
returns int language plpgsql security invoker set search_path = '' as $$
declare
  v_e public.enrollments;
  v_family uuid;
  v_name text;
  v_start time;
  v_tz text;
  v_minutes int;
  v_until date;
  v_count int;
  v_hold timestamptz;
begin
  if not private.is_office() then
    raise exception 'only a coordinator or admin can allot learners' using errcode = '42501';
  end if;

  select * into v_e from public.enrollments where id = p_enrollment_id for update;
  if v_e.id is null then
    raise exception 'enrollment not found' using errcode = 'P0002';
  end if;
  if v_e.status <> 'awaiting_team' then
    raise exception 'this learner is already allotted' using errcode = '22023';
  end if;
  if v_e.team_id is not null and v_e.team_held_until > now() then
    raise exception 'this learner''s team is already held, waiting for payment' using errcode = '22023';
  end if;
  if not exists (select 1 from public.suggest_teams(p_enrollment_id, p_slot_id) t where t.team_id = p_team_id) then
    raise exception 'that team cannot take this learner at that time' using errcode = '22023';
  end if;

  select s.family_id, s.full_name into v_family, v_name from public.students s where s.id = v_e.student_id;
  select sl.start_time, sh.timezone into v_start, v_tz
  from public.slots sl join public.shifts sh on sh.id = sl.shift_id where sl.id = p_slot_id;
  select class_minutes into v_minutes from public.plans where id = v_e.plan_id;

  delete from public.schedule_patterns where enrollment_id = p_enrollment_id;
  insert into public.schedule_patterns (enrollment_id, weekday, start_time, timezone, minutes)
  select p_enrollment_id, d, v_start, v_tz, v_minutes from generate_series(1, 5) d;

  if not private.family_paying(v_family) then
    v_hold := now() + make_interval(hours => private.setting_int('team_hold_hours', 48));
    update public.enrollments
       set team_id = p_team_id, slot_id = p_slot_id, team_held_until = v_hold
     where id = p_enrollment_id;
    perform private.notify(f.parent_id, 'billing', 'Your team is ready. Pay to start',
             v_name || ' has a Teacher and QC at ' || to_char(v_start, 'HH24:MI') || ' (' || v_tz || '), Monday to Friday. '
             || 'We hold this time until ' || to_char(v_hold at time zone private.family_timezone(v_family), 'Dy DD Mon HH24:MI')
             || '. Pay in Account to start classes.',
             jsonb_build_object('enrollment_id', p_enrollment_id, 'route', '/parent'))
    from public.families f where f.id = v_family;
    return 0;
  end if;

  update public.enrollments
     set team_id = p_team_id, slot_id = p_slot_id, status = 'active', team_held_until = null,
         start_date = greatest(start_date, current_date)
   where id = p_enrollment_id;

  v_until := (date_trunc('month', current_date) + interval '1 month')::date;
  if extract(day from current_date) >= 25 then
    v_until := (v_until + interval '1 month')::date;
  end if;
  v_count := private.create_sessions(p_enrollment_id, greatest(v_e.start_date, current_date), v_until);

  update public.class_sessions set is_assessment = true
   where id = (select id from public.class_sessions
                where enrollment_id = p_enrollment_id order by starts_at limit 1);
  return v_count;
end $$;

-- ---------------------------------------------------------------- payment starts held learners
-- Every held learner of the family becomes active and gets classes, from the
-- family's local today, or 14 days later for GB/IE without an express start.
create or replace function private.start_held_classes(p_family_id uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_e record;
  v_start date;
  v_until date;
  v_n int := 0;
  v_parent uuid := (select parent_id from public.families where id = p_family_id);
begin
  for v_e in
    select e.id, e.team_id, e.slot_id, e.student_id, s.full_name
    from public.enrollments e join public.students s on s.id = e.student_id
    where s.family_id = p_family_id and e.status = 'awaiting_team'
      and e.team_id is not null and e.slot_id is not null
    for update of e
  loop
    if exists (select 1 from public.enrollments x
               where x.team_id = v_e.team_id and x.slot_id = v_e.slot_id and x.id <> v_e.id
                 and private.takes_seat(x.status, x.team_held_until)) then
      -- The hold ran out and the seat went to someone else: back to the queue.
      update public.enrollments set team_id = null, slot_id = null, team_held_until = null where id = v_e.id;
      delete from public.schedule_patterns where enrollment_id = v_e.id;
      perform private.notify(p.id, 'allotment', 'Paid, but the held time was taken',
                             v_e.full_name || '''s family paid after the hold ran out and the time went to another learner. '
                             || 'Allot a new team and time soon.', jsonb_build_object('enrollment_id', v_e.id))
      from public.profiles p where p.role in ('coordinator', 'admin') and p.status = 'active';
      perform private.notify(v_parent, 'billing', 'Thank you for paying',
                             'The time we held for ' || v_e.full_name || ' was given to another learner after the hold ran out. '
                             || 'A coordinator will confirm a new time very soon.', '{}');
      continue;
    end if;
    v_start := private.family_today(p_family_id, now());
    if private.has_cooling_off(p_family_id) and not private.express_start(v_e.student_id) then
      v_start := v_start + 14;
    end if;
    update public.enrollments
       set status = 'active', team_held_until = null, start_date = v_start
     where id = v_e.id;
    v_until := (date_trunc('month', v_start) + interval '1 month')::date;
    if extract(day from v_start) >= 25 then
      v_until := (v_until + interval '1 month')::date;
    end if;
    perform private.create_sessions(v_e.id, v_start, v_until);
    update public.class_sessions set is_assessment = true
     where id = (select id from public.class_sessions where enrollment_id = v_e.id order by starts_at limit 1);
    perform private.notify(v_parent, 'billing', 'Classes are booked',
                           v_e.full_name || '''s classes start on ' || to_char(v_start, 'Dy DD Mon') || '.',
                           jsonb_build_object('enrollment_id', v_e.id, 'route', '/parent'));
    perform private.notify_team(v_e.team_id, 'allotment', 'New learner',
                                v_e.full_name || ' joins your team from ' || to_char(v_start, 'Dy DD Mon') || '.',
                                jsonb_build_object('enrollment_id', v_e.id));
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;
revoke execute on function private.start_held_classes(uuid) from public, anon, authenticated;
grant execute on function private.start_held_classes(uuid) to service_role;

-- As 20261220000500_billing, plus held learners start.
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
  perform private.start_held_classes(p_family_id);
end $$;

-- ---------------------------------------------------------------- holds run out
create or replace function public.release_expired_holds()
returns int language plpgsql security definer set search_path = '' as $$
declare v record; n int := 0;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  for v in
    select e.id, s.full_name, f.parent_id
    from public.enrollments e
    join public.students s on s.id = e.student_id
    join public.families f on f.id = s.family_id
    where e.status = 'awaiting_team' and e.team_held_until is not null
      -- one hour more, so a checkout already in flight still finds its seat
      and e.team_held_until < now() - interval '1 hour'
    for update of e
  loop
    update public.enrollments set team_id = null, slot_id = null, team_held_until = null where id = v.id;
    delete from public.schedule_patterns where enrollment_id = v.id;
    perform private.notify(v.parent_id, 'billing', 'Held time released',
                           'We held a time for ' || v.full_name || ' but no payment came. '
                           || v.full_name || ' is back on the waiting list; we will tell you when a team is ready again.', '{}');
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function public.release_expired_holds() from public, anon;
grant execute on function public.release_expired_holds() to authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('release-expired-holds', '7 * * * *', $job$select public.release_expired_holds()$job$);
  end if;
end $$;

-- ---------------------------------------------------------------- parent's learners
-- As 20261220000300_requests, plus the hold.
create or replace view public.my_learners with (security_invoker = true) as
select s.id as student_id, s.full_name, s.category, s.course, s.level,
       e.id as enrollment_id, e.status as enrollment_status, e.slot_id, e.preferred_slot_id,
       e.teacher_gender, e.qc_gender, e.recording_addon,
       (select so.next_start_at from public.slot_options so where so.id = coalesce(e.slot_id, e.preferred_slot_id)) as next_slot_start,
       public.time_changes_left(e.id) as time_changes_left,
       case when e.status = 'awaiting_team' and e.team_held_until > now() then e.team_held_until end as team_held_until
from public.students s
join public.enrollments e on e.student_id = s.id and e.status <> 'ended';

-- ---------------------------------------------------------------- payment summary
-- What the family pays: the monthly lines (quote_family), and the first
-- payment pro rata from the start date to the end of that month, counted in
-- days in the family's time zone. Renewals are on the 1st.
-- p_express_start: the choice on the summary screen (null: the stored one).
create or replace function private.checkout_plan(p_family_id uuid, p_now timestamptz, p_express_start boolean)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_f public.families;
  v_tz text := private.family_timezone(p_family_id);
  v_today date;
  v_cooling boolean := private.has_cooling_off(p_family_id);
  v_express boolean;
  v_from date;
  v_to date;
  v_dim int;
  v_days int;
  v_lines jsonb;
  v_monthly int;
  v_first int;
begin
  select * into v_f from public.families where id = p_family_id;
  if v_f.id is null then
    return null;
  end if;
  v_today := (p_now at time zone v_tz)::date;
  v_express := coalesce(p_express_start, exists (
    select 1 from public.consents c where c.family_id = p_family_id and c.kind = 'express_start' and c.withdrawn_at is null));
  v_from := case when v_cooling and not v_express then v_today + 14 else v_today end;
  v_to := (date_trunc('month', v_from) + interval '1 month' - interval '1 day')::date;
  v_dim := extract(day from v_to)::int;
  v_days := v_to - v_from + 1;

  select coalesce(jsonb_agg(jsonb_build_object(
           'enrollment_id', q.enrollment_id, 'student_name', q.student_name, 'description', q.description,
           'total_cents', q.total_cents, 'first_cents', round(q.total_cents * v_days::numeric / v_dim)::int)), '[]'),
         coalesce(sum(q.total_cents), 0)::int,
         coalesce(sum(round(q.total_cents * v_days::numeric / v_dim)::int), 0)::int
    into v_lines, v_monthly, v_first
  from public.quote_family(p_family_id) q;

  return jsonb_build_object(
    'family_id', p_family_id,
    'currency', v_f.currency,
    'country', v_f.country,
    'timezone', v_tz,
    'lines', v_lines,
    'monthly_cents', v_monthly,
    'first_from', v_from,
    'first_to', v_to,
    'first_days', v_days,
    'days_in_month', v_dim,
    'first_cents', v_first,
    'renews_on', v_to + 1,
    'anchor_at', ((v_to + 1)::timestamp at time zone v_tz),
    'cooling_off', v_cooling,
    'express_start', v_express,
    'hold_until', (select min(e.team_held_until) from public.enrollments e join public.students s on s.id = e.student_id
                    where s.family_id = p_family_id and e.status = 'awaiting_team' and e.team_held_until > p_now),
    'agreed_at', (select max(c.given_at) from public.consents c
                   where c.family_id = p_family_id and c.kind = 'contract_summary' and c.withdrawn_at is null)
  );
end $$;
revoke execute on function private.checkout_plan(uuid, timestamptz, boolean) from public, anon, authenticated;
grant execute on function private.checkout_plan(uuid, timestamptz, boolean) to service_role;

-- The family's parent, the office, or the server (create-checkout).
create or replace function public.checkout_plan(p_family_id uuid, p_express_start boolean default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not (auth.uid() is null or private.is_office() or p_family_id = private.my_family_id()) then
    raise exception 'not your family' using errcode = '42501';
  end if;
  return private.checkout_plan(p_family_id, now(), p_express_start);
end $$;
revoke execute on function public.checkout_plan(uuid, boolean) from public, anon;
grant execute on function public.checkout_plan(uuid, boolean) to authenticated, service_role;

-- The parent taps "Agree and pay" on the summary (B-017). Records, for each
-- learner charged: contract_summary (given_at is the time they agreed; a
-- later agreement moves it), and for GB/IE the express start choice (B-020).
-- Returns the plan, which create-checkout then charges.
create or replace function public.agree_to_pay(p_express_start boolean default null, p_app_version text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_family uuid := private.my_family_id();
  v_line record;
  v_cooling boolean;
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
  for v_line in select s.id as student_id from public.quote_family(v_family) q
                join public.enrollments e on e.id = q.enrollment_id join public.students s on s.id = e.student_id loop
    update public.consents
       set given_at = now(), given_by = auth.uid(),
           policy_version = coalesce(nullif(private.setting_text('policy_version'), ''), 'unversioned'),
           app_version = nullif(left(trim(coalesce(p_app_version, '')), 40), '')
     where student_id = v_line.student_id and kind = 'contract_summary' and withdrawn_at is null;
    if not found then
      perform private.give_consent(v_line.student_id, 'contract_summary', p_app_version);
    end if;
    if v_cooling and p_express_start then
      perform private.give_consent(v_line.student_id, 'express_start', p_app_version);
    elsif v_cooling then
      update public.consents set withdrawn_at = now(), withdrawn_by = auth.uid()
       where student_id = v_line.student_id and kind = 'express_start' and withdrawn_at is null;
    end if;
  end loop;
  return private.checkout_plan(v_family, now(), p_express_start);
end $$;
revoke execute on function public.agree_to_pay(boolean, text) from public, anon;
grant execute on function public.agree_to_pay(boolean, text) to authenticated, service_role;

-- ---------------------------------------------------------------- B-017: the agreement is a record
-- As 20261252000300_consents, but the time the parent agreed to the payment
-- summary cannot be withdrawn (it is a record of the contract, not a consent).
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
