-- Rattil: the whole database in one file (all migrations, then the starter data).
-- For a Supabase project: first turn on pg_cron and pg_net (Database -> Extensions),
-- then paste this file into the SQL editor and run it once, on an empty project.
-- It runs as one transaction: enum values that migrations add later are already
-- in each enum's create line (scripts/build_database_file.sh).

-- ===== supabase/migrations/20261219000000_initial_schema.sql =====
-- Rattil: initial schema.
-- Chain that matters: family -> student -> enrollment -> schedule pattern
--   -> class session -> attendance + lesson log -> daily report.
-- Every time is stored in UTC (timestamptz, or `time` columns named *_utc).
-- Apps show each user their own local time.

create extension if not exists btree_gist;

-- ---------------------------------------------------------------- enums
create type public.app_role as enum ('parent', 'teacher', 'qc', 'coordinator', 'admin', 'learner', 'reader', 'scholar');
create type public.gender as enum ('male', 'female');
create type public.learner_category as enum ('child', 'adult');
create type public.course as enum ('noorani_qaida', 'nazra', 'tajweed', 'hifz', 'islamic_studies');
create type public.currency as enum ('GBP', 'EUR', 'USD', 'CAD', 'PKR');
create type public.record_status as enum ('active', 'paused', 'inactive');
create type public.subscription_status as enum ('incomplete', 'active', 'past_due', 'paused', 'cancelled');
create type public.enrollment_status as enum ('awaiting_team', 'active', 'paused', 'ended');
create type public.session_status as enum ('scheduled', 'live', 'done', 'missed', 'rescheduled', 'cancelled');
create type public.attendee_type as enum ('student', 'teacher', 'qc');
create type public.attendance_mark as enum ('present', 'late', 'absent', 'excused');
create type public.request_type as enum ('reschedule', 'complaint', 'cancel_class', 'cancel_subscription', 'makeup', 'group_class');
create type public.request_status as enum ('open', 'in_progress', 'resolved', 'escalated', 'rejected');
create type public.pay_type as enum ('per_class', 'monthly');
create type public.payroll_status as enum ('draft', 'approved', 'paid');

-- ---------------------------------------------------------------- people
-- One row per login. Role is set by Admin/server only (see grants below).
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role public.app_role not null default 'parent',
  full_name text not null default '',
  timezone text not null default 'Europe/London',
  country text,
  status public.record_status not null default 'active',
  created_at timestamptz not null default now()
);

-- Phone numbers live apart from profiles so staff can never read them.
create table public.private_contacts (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  phone text,
  updated_at timestamptz not null default now()
);

create table public.families (
  id uuid primary key default gen_random_uuid(),
  parent_id uuid not null unique references public.profiles (id) on delete cascade,
  country text not null,
  currency public.currency not null,
  stripe_customer_id text unique,
  created_at timestamptz not null default now()
);

create table public.students (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  full_name text not null,
  category public.learner_category not null,
  date_of_birth date,
  gender public.gender,
  course public.course not null,
  level text,
  status public.record_status not null default 'active',
  created_at timestamptz not null default now()
);
create index on public.students (family_id);

create table public.staff_profiles (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  gender public.gender not null,
  languages text[] not null default '{}',
  courses public.course[] not null default '{}',
  working_hours jsonb not null default '{}',
  pay_type public.pay_type not null default 'monthly',
  pay_rate_cents integer not null default 0,
  vetting_checked_at date,
  vetting_notes text
);

-- The unit of capacity: one Teacher + one QC.
create table public.teams (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  teacher_id uuid not null references public.staff_profiles (user_id),
  qc_id uuid not null references public.staff_profiles (user_id),
  active boolean not null default true,
  max_classes_per_day smallint not null default 10,
  created_at timestamptz not null default now(),
  check (teacher_id <> qc_id)
);
create index on public.teams (teacher_id);
create index on public.teams (qc_id);

-- ---------------------------------------------------------------- timetable
create table public.shifts (
  id uuid primary key default gen_random_uuid(),
  name text not null,                -- e.g. 'UK/Ireland evening'
  region text not null,              -- 'uk_ie' | 'north_america' | 'adult_day'
  starts_at_utc time not null,
  ends_at_utc time not null
);

create table public.slots (
  id uuid primary key default gen_random_uuid(),
  shift_id uuid not null references public.shifts (id) on delete cascade,
  start_time_utc time not null,
  unique (shift_id, start_time_utc)
);

-- ---------------------------------------------------------------- plans and billing
create table public.plans (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category public.learner_category not null,
  class_minutes smallint not null check (class_minutes in (30, 45)),
  days_per_week smallint not null default 5,
  prices jsonb not null,             -- {"GBP": 8000, "EUR": 9000, ...} in cents
  female_premium jsonb not null default '{}',
  is_family_package boolean not null default false,
  max_learners smallint,
  active boolean not null default true
);

create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  stripe_subscription_id text unique,
  status public.subscription_status not null default 'incomplete',
  current_period_start timestamptz,
  current_period_end timestamptz,
  grace_until timestamptz,           -- classes pause after this if still unpaid
  created_at timestamptz not null default now()
);
create index on public.subscriptions (family_id);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  subscription_id uuid not null references public.subscriptions (id) on delete cascade,
  stripe_invoice_id text unique,
  amount_cents integer not null,
  currency public.currency not null,
  status text not null,              -- mirrors Stripe invoice status
  paid_at timestamptz,
  created_at timestamptz not null default now()
);
create index on public.payments (subscription_id);

-- ---------------------------------------------------------------- enrollment and classes
create table public.enrollments (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  plan_id uuid not null references public.plans (id),
  team_id uuid references public.teams (id),       -- null until the Coordinator allots
  preferred_slot_id uuid references public.slots (id),
  slot_id uuid references public.slots (id),
  teacher_gender public.gender not null,
  qc_gender public.gender not null,
  recording_addon boolean not null default false,
  start_date date not null,
  end_date date,
  status public.enrollment_status not null default 'awaiting_team',
  created_at timestamptz not null default now()
);
create index on public.enrollments (student_id);
create index on public.enrollments (team_id);

create table public.schedule_patterns (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid not null references public.enrollments (id) on delete cascade,
  weekday smallint not null check (weekday between 1 and 7),  -- ISO, 1 = Monday
  start_time_utc time not null,
  minutes smallint not null check (minutes in (30, 45)),
  unique (enrollment_id, weekday)
);

create table public.class_sessions (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid not null references public.enrollments (id) on delete cascade,
  team_id uuid not null references public.teams (id),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status public.session_status not null default 'scheduled',
  is_assessment boolean not null default false,
  is_makeup boolean not null default false,
  group_id uuid,                     -- Phase 2: sibling group classes
  video_room text,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at),
  -- No double booking of a team. Cancelled/rescheduled sessions free the slot.
  constraint class_sessions_no_team_overlap exclude using gist (
    team_id with =, tstzrange(starts_at, ends_at) with &&
  ) where (status not in ('cancelled', 'rescheduled') and group_id is null)
);
create index on public.class_sessions (enrollment_id, starts_at);
create index on public.class_sessions (team_id, starts_at);

create table public.attendance (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.class_sessions (id) on delete cascade,
  attendee public.attendee_type not null,
  person_id uuid,                    -- student id or staff profile id
  joined_at timestamptz,
  left_at timestamptz,
  mark public.attendance_mark,
  marked_by uuid references public.profiles (id),
  unique (session_id, attendee)
);

create table public.lesson_logs (
  session_id uuid primary key references public.class_sessions (id) on delete cascade,
  course public.course not null,
  lesson text,                       -- Qaida lesson, surah name, topic
  from_ref text,                     -- ayah or page
  to_ref text,
  mistakes text,
  homework text,
  teacher_notes text,
  created_by uuid references public.profiles (id),
  updated_at timestamptz not null default now()
);

create table public.daily_reports (
  session_id uuid primary key references public.class_sessions (id) on delete cascade,
  qc_notes text,
  minutes_taught smallint,
  sent_at timestamptz,               -- null = draft, invisible to the parent
  read_at timestamptz
);

create table public.monthly_reports (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  month date not null,               -- first day of the month
  attendance_pct numeric(5, 2),
  summary jsonb not null default '{}',
  sent_at timestamptz,
  unique (student_id, month)
);

create table public.recordings (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.class_sessions (id) on delete cascade,
  storage_key text not null,         -- object key in Cloudflare R2
  expires_at timestamptz not null,   -- deleted by a scheduled job after 1 month
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------- requests and quality
create table public.requests (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  student_id uuid references public.students (id) on delete cascade,
  session_id uuid references public.class_sessions (id) on delete set null,
  type public.request_type not null,
  status public.request_status not null default 'open',
  details text,
  handled_by uuid references public.profiles (id),
  resolution text,
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index on public.requests (family_id);

create table public.time_changes (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid not null references public.enrollments (id) on delete cascade,
  from_slot_id uuid references public.slots (id),
  to_slot_id uuid not null references public.slots (id),
  to_team_id uuid references public.teams (id),
  month date not null,               -- counts the 2-per-month limit
  approved_by uuid references public.profiles (id),
  created_at timestamptz not null default now()
);
create index on public.time_changes (enrollment_id, month);

create table public.makeup_credits (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid not null references public.enrollments (id) on delete cascade,
  source_session_id uuid references public.class_sessions (id) on delete set null,
  reason text not null,              -- 'parent_cancelled' | 'academy_cancelled' | ...
  expires_at timestamptz not null,
  used_session_id uuid references public.class_sessions (id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.teacher_reviews (
  session_id uuid primary key references public.class_sessions (id) on delete cascade,
  qc_id uuid not null references public.profiles (id),
  rating smallint not null check (rating between 1 and 5),
  notes text,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------- payroll
create table public.payroll_runs (
  id uuid primary key default gen_random_uuid(),
  month date not null unique,
  status public.payroll_status not null default 'draft',
  approved_by uuid references public.profiles (id),
  approved_at timestamptz
);

create table public.payroll_items (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.payroll_runs (id) on delete cascade,
  staff_id uuid not null references public.staff_profiles (user_id),
  classes_taken integer not null default 0,
  absences integer not null default 0,
  makeups integer not null default 0,
  amount_cents integer not null default 0,
  unique (run_id, staff_id)
);

-- ---------------------------------------------------------------- chat and notifications
create table public.chat_threads (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families (id) on delete cascade,
  student_id uuid references public.students (id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (family_id, student_id)
);

create table public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.chat_threads (id) on delete cascade,
  sender_id uuid not null references public.profiles (id),
  body text not null check (length(body) between 1 and 4000),
  created_at timestamptz not null default now()
);
create index on public.chat_messages (thread_id, created_at);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null,
  title text not null,
  body text,
  data jsonb not null default '{}',
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index on public.notifications (user_id, created_at desc);

create table public.device_tokens (
  token text primary key,            -- Firebase Cloud Messaging token
  user_id uuid not null references public.profiles (id) on delete cascade,
  platform text not null,
  updated_at timestamptz not null default now()
);

create table public.audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid,
  table_name text not null,
  row_id text,
  action text not null,
  old_data jsonb,
  new_data jsonb,
  created_at timestamptz not null default now()
);

create table public.app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);

-- ===== supabase/migrations/20261219000100_security.sql =====
-- Rattil: who can see and change what (row level security).
--
-- Rules from the spec:
-- * Parents see only their own family and learners.
-- * Teachers and QCs see only learners allotted to their team, and never a
--   parent's phone or email (phones live in private_contacts; emails stay
--   in auth.users, which clients cannot read).
-- * Coordinators and Admins ("office") see everything.
-- * Card details never touch this database (Stripe holds them).
-- Stripe webhooks, LiveKit webhooks and scheduled jobs use the service
-- role, which bypasses these policies.

create schema if not exists private;
grant usage on schema private to authenticated;

-- ---------------------------------------------------------------- helpers
create or replace function private.my_role()
returns public.app_role language sql stable security definer set search_path = '' as $$
  select role from public.profiles where id = auth.uid()
$$;

create or replace function private.is_office()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() in ('coordinator', 'admin'), false)
$$;

create or replace function private.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() = 'admin', false)
$$;

create or replace function private.my_family_id()
returns uuid language sql stable security definer set search_path = '' as $$
  select id from public.families where parent_id = auth.uid()
$$;

create or replace function private.my_team_ids()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select id from public.teams where teacher_id = auth.uid() or qc_id = auth.uid()
$$;

create or replace function private.can_see_student(p_student_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.students s
                 where s.id = p_student_id and s.family_id = private.my_family_id())
      or exists (select 1 from public.enrollments e
                 where e.student_id = p_student_id
                   and e.status in ('active', 'paused')
                   and e.team_id in (select private.my_team_ids()))
$$;

create or replace function private.can_see_family(p_family_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or p_family_id = private.my_family_id()
      or exists (select 1 from public.students s
                 join public.enrollments e on e.student_id = s.id
                 where s.family_id = p_family_id
                   and e.status in ('active', 'paused')
                   and e.team_id in (select private.my_team_ids()))
$$;

create or replace function private.can_see_enrollment(p_enrollment_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.enrollments e
                 where e.id = p_enrollment_id and private.can_see_student(e.student_id))
$$;

create or replace function private.can_see_session(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs
                 where cs.id = p_session_id and cs.team_id in (select private.my_team_ids()))
      or exists (select 1 from public.class_sessions cs
                 join public.enrollments e on e.id = cs.enrollment_id
                 join public.students s on s.id = e.student_id
                 where cs.id = p_session_id and s.family_id = private.my_family_id())
$$;

-- Teacher or QC of the team teaching this session (or office).
create or replace function private.works_session(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs
                 where cs.id = p_session_id and cs.team_id in (select private.my_team_ids()))
$$;

create or replace function private.can_see_profile(p_profile_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_profile_id = auth.uid()
      or private.is_office()
      -- staff see the names of parents they teach
      or exists (select 1 from public.families f
                 where f.parent_id = p_profile_id and private.can_see_family(f.id))
      -- parents see the names of their learners' Teacher and QC
      or exists (select 1 from public.teams t
                 join public.enrollments e on e.team_id = t.id
                 join public.students s on s.id = e.student_id
                 where s.family_id = private.my_family_id()
                   and p_profile_id in (t.teacher_id, t.qc_id))
$$;

-- ---------------------------------------------------------------- new users
-- Every sign-up becomes a parent. Staff roles are set by Admin with
-- public.admin_set_role, never by the user.
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''));
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();

create or replace function public.admin_set_role(p_user_id uuid, p_role public.app_role)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only an admin can change roles' using errcode = '42501';
  end if;
  update public.profiles set role = p_role where id = p_user_id;
end $$;

-- Parent marks a daily report as read without being able to edit it.
create or replace function public.mark_report_read(p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.daily_reports r set read_at = coalesce(r.read_at, now())
  where r.session_id = p_session_id
    and r.sent_at is not null
    and exists (select 1 from public.class_sessions cs
                join public.enrollments e on e.id = cs.enrollment_id
                join public.students s on s.id = e.student_id
                where cs.id = p_session_id and s.family_id = private.my_family_id());
end $$;

-- ---------------------------------------------------------------- business rules
-- Time change limit: 2 per learner per month unless office approves.
create or replace function private.check_time_change_limit()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_limit int := coalesce((select (value)::int from public.app_settings where key = 'time_changes_per_month'), 2);
begin
  if private.is_office() or auth.uid() is null then
    return new;
  end if;
  if (select count(*) from public.time_changes
      where enrollment_id = new.enrollment_id and month = new.month) >= v_limit then
    raise exception 'time change limit reached for this month; ask the Coordinator' using errcode = 'P0001';
  end if;
  new.approved_by := null;
  return new;
end $$;

create trigger time_changes_limit
  before insert on public.time_changes
  for each row execute function private.check_time_change_limit();

-- Audit log of schedule and billing changes.
create or replace function private.audit()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.audit_log (actor_id, table_name, row_id, action, old_data, new_data)
  values (auth.uid(), tg_table_name,
          coalesce((to_jsonb(new) ->> 'id'), (to_jsonb(old) ->> 'id')),
          tg_op,
          case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
          case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end);
  return coalesce(new, old);
end $$;

create trigger audit_enrollments after insert or update or delete on public.enrollments
  for each row execute function private.audit();
create trigger audit_class_sessions after update or delete on public.class_sessions
  for each row execute function private.audit();
create trigger audit_subscriptions after insert or update or delete on public.subscriptions
  for each row execute function private.audit();
create trigger audit_time_changes after insert or update or delete on public.time_changes
  for each row execute function private.audit();
create trigger audit_profiles_role after update of role on public.profiles
  for each row execute function private.audit();

-- ---------------------------------------------------------------- column guards
-- Users may edit only these profile fields; role and status are server/admin only.
revoke update on public.profiles from authenticated, anon;
grant update (full_name, timezone, country) on public.profiles to authenticated;
-- Stripe ids are written by webhooks only.
revoke update on public.families from authenticated, anon;
grant update (country) on public.families to authenticated;

-- ---------------------------------------------------------------- enable RLS everywhere
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;

-- ---------------------------------------------------------------- policies
-- profiles
create policy "see allowed profiles" on public.profiles for select to authenticated
  using (private.can_see_profile(id));
create policy "edit own profile" on public.profiles for update to authenticated
  using (id = auth.uid() or private.is_admin()) with check (id = auth.uid() or private.is_admin());

-- private_contacts: owner and office only, never Teacher/QC
create policy "own or office reads contact" on public.private_contacts for select to authenticated
  using (user_id = auth.uid() or private.is_office());
create policy "own contact insert" on public.private_contacts for insert to authenticated
  with check (user_id = auth.uid());
create policy "own contact update" on public.private_contacts for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- families
create policy "see family" on public.families for select to authenticated
  using (private.can_see_family(id));
create policy "parent creates own family" on public.families for insert to authenticated
  with check (parent_id = auth.uid() and private.my_role() = 'parent' and stripe_customer_id is null);
create policy "parent or office edits family" on public.families for update to authenticated
  using (parent_id = auth.uid() or private.is_office());

-- students
create policy "see student" on public.students for select to authenticated
  using (private.can_see_student(id));
create policy "parent adds learner" on public.students for insert to authenticated
  with check (family_id = private.my_family_id() or private.is_office());
create policy "parent, team or office edits learner" on public.students for update to authenticated
  using (private.can_see_student(id)) with check (private.can_see_student(id));
create policy "office removes learner" on public.students for delete to authenticated
  using (private.is_office());

-- staff and teams
create policy "staff sees self, office sees all" on public.staff_profiles for select to authenticated
  using (user_id = auth.uid() or private.is_office());
create policy "office manages staff" on public.staff_profiles for all to authenticated
  using (private.is_office()) with check (private.is_office());

create policy "see teams" on public.teams for select to authenticated
  using (private.is_office() or id in (select private.my_team_ids())
         or exists (select 1 from public.enrollments e join public.students s on s.id = e.student_id
                    where e.team_id = teams.id and s.family_id = private.my_family_id()));
create policy "office manages teams" on public.teams for all to authenticated
  using (private.is_office()) with check (private.is_office());

-- reference data: everyone signed in reads, admin writes
create policy "read shifts" on public.shifts for select to authenticated using (true);
create policy "admin writes shifts" on public.shifts for all to authenticated
  using (private.is_admin()) with check (private.is_admin());
create policy "read slots" on public.slots for select to authenticated using (true);
create policy "admin writes slots" on public.slots for all to authenticated
  using (private.is_admin()) with check (private.is_admin());
create policy "read plans" on public.plans for select to authenticated using (true);
create policy "admin writes plans" on public.plans for all to authenticated
  using (private.is_admin()) with check (private.is_admin());
create policy "read settings" on public.app_settings for select to authenticated using (true);
create policy "admin writes settings" on public.app_settings for all to authenticated
  using (private.is_admin()) with check (private.is_admin());

-- billing: Teacher/QC see status only (subscriptions), never payments
create policy "see subscription status" on public.subscriptions for select to authenticated
  using (private.can_see_family(family_id));
create policy "office edits subscription" on public.subscriptions for update to authenticated
  using (private.is_office());
create policy "parent or office sees payments" on public.payments for select to authenticated
  using (private.is_office() or exists (
    select 1 from public.subscriptions s where s.id = payments.subscription_id
      and s.family_id = private.my_family_id()));

-- enrollments and timetable
create policy "see enrollment" on public.enrollments for select to authenticated
  using (private.can_see_student(student_id));
create policy "parent requests enrollment" on public.enrollments for insert to authenticated
  with check (private.is_office() or (
    status = 'awaiting_team' and team_id is null and slot_id is null
    and exists (select 1 from public.students s where s.id = student_id
                and s.family_id = private.my_family_id())));
create policy "office edits enrollment" on public.enrollments for update to authenticated
  using (private.is_office()) with check (private.is_office());

create policy "see schedule" on public.schedule_patterns for select to authenticated
  using (private.can_see_enrollment(enrollment_id));
create policy "office edits schedule" on public.schedule_patterns for all to authenticated
  using (private.is_office()) with check (private.is_office());

-- classes
create policy "see session" on public.class_sessions for select to authenticated
  using (private.can_see_session(id));
create policy "team or office updates session" on public.class_sessions for update to authenticated
  using (private.works_session(id)) with check (private.works_session(id));
create policy "office creates sessions" on public.class_sessions for insert to authenticated
  with check (private.is_office());
create policy "office deletes sessions" on public.class_sessions for delete to authenticated
  using (private.is_office());

create policy "see attendance" on public.attendance for select to authenticated
  using (private.can_see_session(session_id));
create policy "team marks attendance" on public.attendance for insert to authenticated
  with check (private.works_session(session_id));
create policy "team edits attendance" on public.attendance for update to authenticated
  using (private.works_session(session_id)) with check (private.works_session(session_id));

create policy "see lesson log" on public.lesson_logs for select to authenticated
  using (private.can_see_session(session_id));
create policy "team writes lesson log" on public.lesson_logs for insert to authenticated
  with check (private.works_session(session_id));
create policy "team edits lesson log" on public.lesson_logs for update to authenticated
  using (private.works_session(session_id)) with check (private.works_session(session_id));

-- daily reports: parents see them only once the QC has sent them
create policy "team sees reports, parent sees sent" on public.daily_reports for select to authenticated
  using (private.works_session(session_id)
         or (sent_at is not null and private.can_see_session(session_id)));
create policy "team writes report" on public.daily_reports for insert to authenticated
  with check (private.works_session(session_id));
create policy "team edits report" on public.daily_reports for update to authenticated
  using (private.works_session(session_id)) with check (private.works_session(session_id));

create policy "see sent monthly report" on public.monthly_reports for select to authenticated
  using (private.can_see_student(student_id)
         and (sent_at is not null or private.my_role() <> 'parent'));
create policy "office writes monthly report" on public.monthly_reports for all to authenticated
  using (private.is_office()) with check (private.is_office());

-- recordings: QC, office and the family only (not the Teacher)
create policy "qc, office or family sees recording" on public.recordings for select to authenticated
  using (private.can_see_session(session_id) and private.my_role() <> 'teacher');

-- requests and complaints
create policy "see requests" on public.requests for select to authenticated
  using (private.can_see_family(family_id));
create policy "parent or staff raises request" on public.requests for insert to authenticated
  with check (private.can_see_family(family_id) and status = 'open' and handled_by is null);
create policy "staff handles request" on public.requests for update to authenticated
  using (private.my_role() in ('qc', 'coordinator', 'admin') and private.can_see_family(family_id))
  with check (private.my_role() in ('qc', 'coordinator', 'admin'));

create policy "see time changes" on public.time_changes for select to authenticated
  using (private.can_see_enrollment(enrollment_id));
create policy "parent or office changes time" on public.time_changes for insert to authenticated
  with check (private.is_office() or exists (
    select 1 from public.enrollments e join public.students s on s.id = e.student_id
    where e.id = enrollment_id and s.family_id = private.my_family_id()));

create policy "see makeup credits" on public.makeup_credits for select to authenticated
  using (private.can_see_enrollment(enrollment_id));
create policy "office manages makeups" on public.makeup_credits for all to authenticated
  using (private.is_office()) with check (private.is_office());

create policy "team and office see reviews" on public.teacher_reviews for select to authenticated
  using (private.works_session(session_id));
create policy "qc reviews own team" on public.teacher_reviews for insert to authenticated
  with check (qc_id = auth.uid() and private.my_role() = 'qc' and private.works_session(session_id));

-- payroll
create policy "admin sees payroll runs" on public.payroll_runs for select to authenticated
  using (private.is_office());
create policy "admin manages payroll runs" on public.payroll_runs for all to authenticated
  using (private.is_admin()) with check (private.is_admin());
create policy "staff sees own pay" on public.payroll_items for select to authenticated
  using (staff_id = auth.uid() or private.is_office());
create policy "admin manages payroll items" on public.payroll_items for all to authenticated
  using (private.is_admin()) with check (private.is_admin());

-- chat: in-app only, auditable, no edits or deletes
create or replace function private.can_see_thread(p_thread_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.chat_threads t
                 where t.id = p_thread_id
                   and (private.is_office()
                        or t.family_id = private.my_family_id()
                        or (t.student_id is not null and private.can_see_student(t.student_id))))
$$;

create policy "see thread" on public.chat_threads for select to authenticated
  using (private.can_see_thread(id));
create policy "open thread" on public.chat_threads for insert to authenticated
  with check (private.can_see_family(family_id)
              and (student_id is null or private.can_see_student(student_id)));
create policy "see messages" on public.chat_messages for select to authenticated
  using (private.can_see_thread(thread_id));
create policy "send message" on public.chat_messages for insert to authenticated
  with check (sender_id = auth.uid() and private.can_see_thread(thread_id));

-- notifications and devices
create policy "own notifications" on public.notifications for select to authenticated
  using (user_id = auth.uid());
create policy "mark own notification read" on public.notifications for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own device tokens" on public.device_tokens for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- audit log
create policy "admin reads audit log" on public.audit_log for select to authenticated
  using (private.is_admin());

-- Live chat updates (the publication exists on Supabase projects).
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.chat_messages;
  end if;
end $$;

-- ===== supabase/migrations/20261220000000_onboarding.sql =====
-- Phase 1: parent onboarding.

-- Age is asked as years; we keep only the birth year (data minimisation for
-- children), not a full date of birth.
alter table public.students add column birth_year smallint
  check (birth_year between 1900 and 2100);

create or replace function public.currency_for_country(p_country text)
returns public.currency language sql immutable as $$
  select case upper(p_country)
    when 'GB' then 'GBP' when 'IE' then 'EUR'
    when 'US' then 'USD' when 'CA' then 'CAD'
  end::public.currency
$$;

-- Saves the whole onboarding in one transaction: family details, learners
-- and one enrollment request per learner (status awaiting_team, for the
-- Coordinator to allot). Runs as the caller, so row level security applies.
-- Can be called again later to add more learners to the same family.
--
-- p_learners: [{ "full_name", "category": "child"|"adult", "age", "gender",
--   "course", "level", "class_minutes": 30|45, "teacher_gender", "qc_gender",
--   "preferred_slot_id", "recording_addon": bool }]
create or replace function public.submit_onboarding(
  p_country text,
  p_timezone text,
  p_phone text,
  p_learners jsonb
) returns uuid
language plpgsql security invoker set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_currency public.currency := public.currency_for_country(p_country);
  v_family uuid;
  v_learner jsonb;
  v_student uuid;
  v_plan uuid;
  v_age int;
begin
  if v_uid is null or private.my_role() is distinct from 'parent' then
    raise exception 'only a parent account can do onboarding' using errcode = '42501';
  end if;
  if v_currency is null then
    raise exception 'country must be GB, IE, US or CA' using errcode = '22023';
  end if;
  if jsonb_typeof(p_learners) <> 'array' or jsonb_array_length(p_learners) not between 1 and 10 then
    raise exception 'add between 1 and 10 learners' using errcode = '22023';
  end if;

  update public.profiles
     set country = upper(p_country),
         timezone = coalesce(nullif(p_timezone, ''), timezone)
   where id = v_uid;

  if nullif(trim(p_phone), '') is not null then
    insert into public.private_contacts (user_id, phone) values (v_uid, trim(p_phone))
    on conflict (user_id) do update set phone = excluded.phone, updated_at = now();
  end if;

  select id into v_family from public.families where parent_id = v_uid;
  if v_family is null then
    insert into public.families (parent_id, country, currency)
    values (v_uid, upper(p_country), v_currency)
    returning id into v_family;
  end if;

  for v_learner in select * from jsonb_array_elements(p_learners) loop
    if coalesce(trim(v_learner ->> 'full_name'), '') = '' then
      raise exception 'every learner needs a name' using errcode = '22023';
    end if;
    v_age := (v_learner ->> 'age')::int;
    if v_age is not null and v_age not between 3 and 100 then
      raise exception 'age must be between 3 and 100' using errcode = '22023';
    end if;

    select id into v_plan from public.plans
     where active and not is_family_package
       and category = (v_learner ->> 'category')::public.learner_category
       and class_minutes = (v_learner ->> 'class_minutes')::smallint
     limit 1;
    if v_plan is null then
      raise exception 'no plan for % / % min', v_learner ->> 'category', v_learner ->> 'class_minutes'
        using errcode = '22023';
    end if;

    insert into public.students (family_id, full_name, category, birth_year, gender, course, level)
    values (v_family,
            trim(v_learner ->> 'full_name'),
            (v_learner ->> 'category')::public.learner_category,
            case when v_age is not null then extract(year from now())::int - v_age end,
            (v_learner ->> 'gender')::public.gender,
            (v_learner ->> 'course')::public.course,
            nullif(v_learner ->> 'level', ''))
    returning id into v_student;

    insert into public.enrollments (student_id, plan_id, preferred_slot_id, teacher_gender, qc_gender,
                                    recording_addon, start_date, status)
    values (v_student, v_plan,
            nullif(v_learner ->> 'preferred_slot_id', '')::uuid,
            (v_learner ->> 'teacher_gender')::public.gender,
            (v_learner ->> 'qc_gender')::public.gender,
            coalesce((v_learner ->> 'recording_addon')::boolean, false),
            current_date, 'awaiting_team');
  end loop;

  return v_family;
end $$;

revoke execute on function public.submit_onboarding(text, text, text, jsonb) from anon;

-- Row-based read rules for the owner. The helper functions look rows up in
-- the table, which cannot see a row inserted by the same statement, so
-- `insert ... returning` needs a policy that checks the row's own columns.
create policy "parent sees own family row" on public.families for select to authenticated
  using (parent_id = auth.uid());
create policy "parent sees own learner rows" on public.students for select to authenticated
  using (family_id = private.my_family_id());

-- ===== supabase/migrations/20261220000100_allotment.sql =====
-- Phase 2: allotment and timetable.

-- ---------------------------------------------------------------- local-time slots
-- Families expect "5pm every weekday" to stay 5pm when the clocks change.
-- So a slot is a local time in its shift's time zone, and each class's UTC
-- start is worked out per date. Pakistan has no daylight saving, so the
-- teacher's local time moves instead, as the spec describes.
alter table public.shifts rename column starts_at_utc to starts_at;
alter table public.shifts rename column ends_at_utc to ends_at;
alter table public.shifts add column timezone text not null default 'Europe/London';
alter table public.slots rename column start_time_utc to start_time;
alter table public.schedule_patterns rename column start_time_utc to start_time;
alter table public.schedule_patterns add column timezone text not null default 'Europe/London';

-- Slots with their next weekday start as a real timestamp, for display.
create view public.slot_options with (security_invoker = true) as
select sl.id, sh.name as shift_name, sh.region, sh.timezone, sl.start_time,
       (select (d::date + sl.start_time) at time zone sh.timezone
          from generate_series(current_date - 1, current_date + 8, interval '1 day') d
         where extract(isodow from d) <= 5
           and (d::date + sl.start_time) at time zone sh.timezone > now()
         order by d limit 1) as next_start_at
from public.slots sl
join public.shifts sh on sh.id = sl.shift_id;

-- ---------------------------------------------------------------- holidays
create table public.academy_holidays (
  day date primary key,
  name text not null
);
alter table public.academy_holidays enable row level security;
create policy "read holidays" on public.academy_holidays for select to authenticated using (true);
create policy "admin writes holidays" on public.academy_holidays for all to authenticated
  using (private.is_admin()) with check (private.is_admin());

-- ---------------------------------------------------------------- integrity
-- A team teaches one learner per slot.
create unique index enrollments_one_learner_per_team_slot
  on public.enrollments (team_id, slot_id)
  where status in ('active', 'paused') and team_id is not null and slot_id is not null;
-- Session generation can run again without making duplicates.
create unique index class_sessions_one_per_start on public.class_sessions (enrollment_id, starts_at);

-- ---------------------------------------------------------------- queue
create view public.allotment_queue with (security_invoker = true) as
select e.id as enrollment_id, e.created_at, s.id as student_id, s.full_name, s.category, s.course,
       s.level, s.birth_year, e.teacher_gender, e.qc_gender, e.preferred_slot_id, e.recording_addon,
       p.class_minutes, f.country
from public.enrollments e
join public.students s on s.id = e.student_id
join public.families f on f.id = s.family_id
join public.plans p on p.id = e.plan_id
where e.status = 'awaiting_team';

-- Teams that can take this learner at this slot: right teacher and QC
-- gender, teacher teaches the course (or has no course list yet), slot free,
-- under capacity. Teams already teaching a sibling come first, then the
-- least loaded.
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
             where x.team_id = t.id and x.status in ('active', 'paused') and x.id <> e.id) as learners,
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
                       where x.team_id = t.id and x.slot_id = e.slot_id and x.status in ('active', 'paused'))
  )
  select c.id, c.name, c.teacher_name, c.qc_name, c.learners, cap.n, c.has_sibling
  from candidates c, cap
  where c.learners < cap.n
  order by c.has_sibling desc, c.learners, c.name
$$;

-- ---------------------------------------------------------------- sessions
-- Creates class sessions for one enrollment on dates in [p_from, p_to).
-- Skips weekends (per schedule pattern), holidays, the past and dates after
-- the enrollment ends. Safe to run again.
create or replace function private.create_sessions(p_enrollment_id uuid, p_from date, p_to date)
returns int language plpgsql security invoker set search_path = '' as $$
declare n int;
begin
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

-- Coordinator confirms a team and slot. Writes the Monday-Friday pattern,
-- creates classes for the rest of this month (and next month once the
-- monthly job has run on the 25th), and marks the first class as the
-- assessment class. Returns the number of classes created.
create or replace function public.confirm_allotment(p_enrollment_id uuid, p_team_id uuid, p_slot_id uuid)
returns int language plpgsql security invoker set search_path = '' as $$
declare
  v_e public.enrollments;
  v_start time;
  v_tz text;
  v_minutes int;
  v_until date;
  v_count int;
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
  if not exists (select 1 from public.suggest_teams(p_enrollment_id, p_slot_id) t where t.team_id = p_team_id) then
    raise exception 'that team cannot take this learner at that time' using errcode = '22023';
  end if;

  select sl.start_time, sh.timezone into v_start, v_tz
  from public.slots sl join public.shifts sh on sh.id = sl.shift_id where sl.id = p_slot_id;
  select class_minutes into v_minutes from public.plans where id = v_e.plan_id;

  update public.enrollments
     set team_id = p_team_id, slot_id = p_slot_id, status = 'active',
         start_date = greatest(start_date, current_date)
   where id = p_enrollment_id;

  delete from public.schedule_patterns where enrollment_id = p_enrollment_id;
  insert into public.schedule_patterns (enrollment_id, weekday, start_time, timezone, minutes)
  select p_enrollment_id, d, v_start, v_tz, v_minutes from generate_series(1, 5) d;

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

-- Monthly job: classes for every active enrollment in the given month.
create or replace function public.generate_sessions(p_month date)
returns int language plpgsql security invoker set search_path = '' as $$
declare
  v_from date := date_trunc('month', p_month)::date;
  v_to date := (date_trunc('month', p_month) + interval '1 month')::date;
  v_total int := 0;
  v_id uuid;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'only a coordinator or admin can generate classes' using errcode = '42501';
  end if;
  for v_id in select id from public.enrollments where status = 'active' loop
    v_total := v_total + private.create_sessions(v_id, v_from, v_to);
  end loop;
  return v_total;
end $$;

revoke execute on function public.confirm_allotment(uuid, uuid, uuid) from anon;
revoke execute on function public.generate_sessions(date) from anon;
revoke execute on function public.suggest_teams(uuid, uuid) from anon;

-- On the 25th, create next month's classes (only where pg_cron is enabled).
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('generate-next-month-sessions', '0 2 25 * *',
      $job$select public.generate_sessions((date_trunc('month', now()) + interval '1 month')::date)$job$);
  end if;
end $$;

-- ===== supabase/migrations/20261220000200_class_day.sql =====
-- Phase 3: lesson log, attendance, daily and monthly reports.

-- In-app notifications are written by trusted SQL only.
create or replace function private.notify(p_user_id uuid, p_kind text, p_title text, p_body text, p_data jsonb default '{}')
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, kind, title, body, data)
  values (p_user_id, p_kind, p_title, p_body, coalesce(p_data, '{}'))
$$;

-- Teacher (or QC) writes or updates the lesson log for a class.
create or replace function public.save_lesson_log(
  p_session_id uuid, p_lesson text, p_from_ref text, p_to_ref text,
  p_mistakes text, p_homework text, p_teacher_notes text
) returns void language plpgsql security invoker set search_path = '' as $$
declare v_course public.course;
begin
  if not private.works_session(p_session_id) then
    raise exception 'only this class''s Teacher or QC can log the lesson' using errcode = '42501';
  end if;
  select s.course into v_course
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  where cs.id = p_session_id;

  insert into public.lesson_logs (session_id, course, lesson, from_ref, to_ref, mistakes, homework, teacher_notes, created_by)
  values (p_session_id, v_course, nullif(trim(p_lesson), ''), nullif(trim(p_from_ref), ''), nullif(trim(p_to_ref), ''),
          nullif(trim(p_mistakes), ''), nullif(trim(p_homework), ''), nullif(trim(p_teacher_notes), ''), auth.uid())
  on conflict (session_id) do update set
    lesson = excluded.lesson, from_ref = excluded.from_ref, to_ref = excluded.to_ref,
    mistakes = excluded.mistakes, homework = excluded.homework,
    teacher_notes = excluded.teacher_notes, updated_at = now();
end $$;

-- QC (or office) marks attendance for the learner, the Teacher or the QC.
create or replace function public.mark_attendance(p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not private.works_session(p_session_id) then
    raise exception 'only this class''s team can mark attendance' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark, marked_by)
  values (p_session_id, p_attendee, p_mark, auth.uid())
  on conflict (session_id, attendee) do update set mark = excluded.mark, marked_by = excluded.marked_by;
end $$;

-- QC sends the daily report. Needs the learner's attendance; closes the class
-- (done, or missed when the learner was absent) and tells the parent.
create or replace function public.send_daily_report(p_session_id uuid, p_qc_notes text, p_minutes_taught int)
returns void language plpgsql security invoker set search_path = '' as $$
declare
  v_mark public.attendance_mark;
  v_parent uuid;
  v_student text;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC can send the report' using errcode = '42501';
  end if;
  select mark into v_mark from public.attendance where session_id = p_session_id and attendee = 'student';
  if v_mark is null then
    raise exception 'mark the learner''s attendance first' using errcode = '22023';
  end if;

  insert into public.daily_reports (session_id, qc_notes, minutes_taught, sent_at)
  values (p_session_id, nullif(trim(p_qc_notes), ''), p_minutes_taught, now())
  on conflict (session_id) do update set
    qc_notes = excluded.qc_notes, minutes_taught = excluded.minutes_taught, sent_at = now();

  update public.class_sessions
     set status = case when v_mark = 'absent' then 'missed'::public.session_status else 'done'::public.session_status end
   where id = p_session_id;

  select f.parent_id, s.full_name into v_parent, v_student
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where cs.id = p_session_id;
  perform private.notify(v_parent, 'daily_report', 'Daily report for ' || v_student,
                         'Today''s class report is ready.', jsonb_build_object('session_id', p_session_id));
end $$;

-- One row per class with its report, log and attendance. Parents only see
-- rows whose report has been sent (daily_reports policy).
create view public.class_reports with (security_invoker = true) as
select cs.id as session_id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
       s.id as student_id, s.full_name as student_name, s.course,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_mark,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher') as teacher_mark,
       ll.lesson, ll.from_ref, ll.to_ref, ll.mistakes, ll.homework, ll.teacher_notes,
       dr.qc_notes, dr.minutes_taught, dr.sent_at, dr.read_at
from public.class_sessions cs
join public.enrollments e on e.id = cs.enrollment_id
join public.students s on s.id = e.student_id
left join public.lesson_logs ll on ll.session_id = cs.id
left join public.daily_reports dr on dr.session_id = cs.id;

-- A teacher's learners with their latest lesson.
create view public.student_progress with (security_invoker = true) as
select s.id as student_id, s.full_name, s.course, s.level, s.category, e.team_id,
       last.lesson, last.to_ref, last.homework, last.starts_at as last_class_at
from public.students s
join public.enrollments e on e.student_id = s.id and e.status in ('active', 'paused')
left join lateral (
  select ll.lesson, ll.to_ref, ll.homework, cs.starts_at
  from public.class_sessions cs
  join public.lesson_logs ll on ll.session_id = cs.id
  where cs.enrollment_id = e.id
  order by cs.starts_at desc limit 1
) last on true;

-- Month-end report per learner: attendance %, classes, lessons covered.
create or replace function public.build_monthly_reports(p_month date)
returns int language plpgsql security invoker set search_path = '' as $$
declare
  v_from timestamptz := date_trunc('month', p_month);
  v_to timestamptz := date_trunc('month', p_month) + interval '1 month';
  n int;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'only a coordinator or admin can build monthly reports' using errcode = '42501';
  end if;
  insert into public.monthly_reports (student_id, month, attendance_pct, summary, sent_at)
  select e.student_id, v_from::date,
         round(100.0 * count(*) filter (where a.mark in ('present', 'late'))
               / nullif(count(*) filter (where cs.status in ('done', 'missed')), 0), 2),
         jsonb_build_object(
           'classes_held', count(*) filter (where cs.status in ('done', 'missed')),
           'attended', count(*) filter (where a.mark in ('present', 'late')),
           'late', count(*) filter (where a.mark = 'late'),
           'first_lesson', (array_agg(ll.lesson order by cs.starts_at) filter (where ll.lesson is not null))[1],
           'last_lesson', (array_agg(ll.lesson || coalesce(' to ' || ll.to_ref, '') order by cs.starts_at desc)
                           filter (where ll.lesson is not null))[1]),
         now()
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  left join public.attendance a on a.session_id = cs.id and a.attendee = 'student'
  left join public.lesson_logs ll on ll.session_id = cs.id
  where cs.starts_at >= v_from and cs.starts_at < v_to
    and cs.status not in ('cancelled', 'rescheduled')
  group by e.student_id
  on conflict (student_id, month) do update set
    attendance_pct = excluded.attendance_pct, summary = excluded.summary, sent_at = excluded.sent_at;
  get diagnostics n = row_count;
  return n;
end $$;

revoke execute on function public.save_lesson_log(uuid, text, text, text, text, text, text) from anon;
revoke execute on function public.mark_attendance(uuid, public.attendee_type, public.attendance_mark) from anon;
revoke execute on function public.send_daily_report(uuid, text, int) from anon;
revoke execute on function public.build_monthly_reports(date) from anon;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('build-monthly-reports', '0 3 1 * *',
      $job$select public.build_monthly_reports((date_trunc('month', now()) - interval '1 month')::date)$job$);
  end if;
end $$;

-- ===== supabase/migrations/20261220000300_requests.sql =====
-- Phase 4: time changes, cancellations and makeups, complaints.
-- These functions run with owner rights (security definer) because a parent
-- must find free teams without seeing staff records. Each one checks who is
-- calling before doing anything.

create or replace function private.owns_enrollment(p_enrollment_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.enrollments e join public.students s on s.id = e.student_id
                 where e.id = p_enrollment_id and s.family_id = private.my_family_id())
$$;

create or replace function private.notify_team(p_team_id uuid, p_kind text, p_title text, p_body text, p_data jsonb)
returns void language sql security definer set search_path = '' as $$
  select private.notify(u, p_kind, p_title, p_body, p_data)
  from public.teams t, unnest(array[t.teacher_id, t.qc_id]) u
  where t.id = p_team_id
$$;

create or replace function private.setting_int(p_key text, p_default int)
returns int language sql stable security definer set search_path = '' as $$
  select coalesce((select (value)::int from public.app_settings where key = p_key), p_default)
$$;

-- ---------------------------------------------------------------- time changes
-- Times this learner could move to: same shift region, a team with the right
-- staff free at that slot. The current team first.
create or replace function public.available_slots(p_enrollment_id uuid)
returns table (slot_id uuid, next_start_at timestamptz, team_id uuid, same_team boolean)
language plpgsql stable security definer set search_path = '' as $$
declare v_e public.enrollments; v_region text;
begin
  if not (private.is_office() or private.owns_enrollment(p_enrollment_id)) then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  select * into v_e from public.enrollments where id = p_enrollment_id;
  select sh.region into v_region from public.slots sl join public.shifts sh on sh.id = sl.shift_id
   where sl.id = coalesce(v_e.slot_id, v_e.preferred_slot_id);

  return query
  select so.id, so.next_start_at, pick.team_id, pick.team_id = v_e.team_id
  from public.slot_options so
  cross join lateral (
    select t.team_id from public.suggest_teams(p_enrollment_id, so.id) t
    order by (t.team_id = v_e.team_id) desc, t.has_sibling desc, t.learners
    limit 1
  ) pick
  where so.region = v_region and so.id is distinct from v_e.slot_id
  order by (pick.team_id = v_e.team_id) desc, so.next_start_at;
end $$;

create or replace function public.time_changes_left(p_enrollment_id uuid)
returns int language sql stable security definer set search_path = '' as $$
  select greatest(0, private.setting_int('time_changes_per_month', 2) - count(*)::int)
  from public.time_changes
  where enrollment_id = p_enrollment_id
    and month = date_trunc('month', current_date)::date
    and (private.is_office() or private.owns_enrollment(p_enrollment_id))
$$;

-- Moves a learner to a new weekday time from today on. Twice a month for
-- parents (the time_changes trigger refuses a third); office has no limit.
create or replace function public.change_class_time(p_enrollment_id uuid, p_slot_id uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_e public.enrollments;
  v_team uuid;
  v_start time;
  v_tz text;
  v_until date;
begin
  if not (private.is_office() or private.owns_enrollment(p_enrollment_id)) then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  select * into v_e from public.enrollments where id = p_enrollment_id for update;
  if v_e.status <> 'active' then
    raise exception 'only an active learner can change time' using errcode = '22023';
  end if;
  select a.team_id into v_team from public.available_slots(p_enrollment_id) a where a.slot_id = p_slot_id limit 1;
  if v_team is null then
    raise exception 'that time is not free' using errcode = '22023';
  end if;

  -- Counts toward the monthly limit; the trigger raises if it is used up.
  insert into public.time_changes (enrollment_id, from_slot_id, to_slot_id, to_team_id, month)
  values (p_enrollment_id, v_e.slot_id, p_slot_id, v_team, date_trunc('month', current_date)::date);

  select sl.start_time, sh.timezone into v_start, v_tz
  from public.slots sl join public.shifts sh on sh.id = sl.shift_id where sl.id = p_slot_id;

  update public.class_sessions set status = 'rescheduled'
   where enrollment_id = p_enrollment_id and status = 'scheduled' and starts_at > now();
  update public.enrollments set slot_id = p_slot_id, team_id = v_team where id = p_enrollment_id;
  update public.schedule_patterns set start_time = v_start, timezone = v_tz where enrollment_id = p_enrollment_id;

  v_until := (select coalesce(max(starts_at)::date + 1, (date_trunc('month', current_date) + interval '1 month')::date)
                from public.class_sessions where enrollment_id = p_enrollment_id);
  perform private.create_sessions(p_enrollment_id, current_date, greatest(v_until, (date_trunc('month', current_date) + interval '1 month')::date));

  perform private.notify_team(v_team, 'time_change', 'Class time changed',
                              'A learner''s class time has changed.', jsonb_build_object('enrollment_id', p_enrollment_id));
  if v_e.team_id is distinct from v_team then
    perform private.notify_team(v_e.team_id, 'time_change', 'Learner moved to another team',
                                'A learner has moved to another team.', jsonb_build_object('enrollment_id', p_enrollment_id));
  end if;
  return v_team;
end $$;

-- ---------------------------------------------------------------- cancellations
-- Parent cancels one class. With enough notice it becomes a makeup credit
-- (up to the monthly limit); otherwise it counts as taken.
-- Returns 'makeup_credit' or 'counts_as_taken'.
create or replace function public.cancel_class(p_session_id uuid, p_reason text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_family uuid;
  v_student uuid;
  v_credits int;
  v_result text;
begin
  select * into v_s from public.class_sessions where id = p_session_id for update;
  if v_s.id is null or not (private.is_office() or private.owns_enrollment(v_s.enrollment_id)) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  if v_s.status <> 'scheduled' or v_s.starts_at <= now() then
    raise exception 'only an upcoming class can be cancelled' using errcode = '22023';
  end if;

  select s.family_id, s.id into v_family, v_student
  from public.enrollments e join public.students s on s.id = e.student_id where e.id = v_s.enrollment_id;
  select count(*) into v_credits from public.makeup_credits
   where enrollment_id = v_s.enrollment_id and reason = 'parent_cancelled'
     and created_at >= date_trunc('month', now());

  if v_s.starts_at - now() >= make_interval(hours => private.setting_int('cancel_notice_hours', 12))
     and v_credits < private.setting_int('makeup_credits_per_month', 2) then
    update public.class_sessions set status = 'cancelled' where id = p_session_id;
    insert into public.makeup_credits (enrollment_id, source_session_id, reason, expires_at)
    values (v_s.enrollment_id, p_session_id, 'parent_cancelled', date_trunc('month', now()) + interval '1 month');
    v_result := 'makeup_credit';
  else
    -- Late notice, or no credits left: the class counts as taken and staff are paid.
    update public.class_sessions set status = 'missed' where id = p_session_id;
    insert into public.attendance (session_id, attendee, mark, marked_by)
    values (p_session_id, 'student', 'absent', auth.uid())
    on conflict (session_id, attendee) do update set mark = 'absent';
    v_result := 'counts_as_taken';
  end if;

  insert into public.requests (family_id, student_id, session_id, type, status, details, resolution, resolved_at)
  values (v_family, v_student, p_session_id, 'cancel_class', 'resolved', nullif(trim(p_reason), ''), v_result, now());
  perform private.notify_team(v_s.team_id, 'class_cancelled', 'Class cancelled by the family',
                              case v_result when 'makeup_credit' then 'A makeup class will be booked.'
                                            else 'Late cancellation: the class counts as taken.' end,
                              jsonb_build_object('session_id', p_session_id));
  return v_result;
end $$;

-- Coordinator books a makeup class with the same team.
create or replace function public.book_makeup(p_credit_id uuid, p_starts_at timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_c public.makeup_credits;
  v_team uuid;
  v_minutes int;
  v_id uuid;
begin
  if not private.is_office() then
    raise exception 'only a coordinator can book makeups' using errcode = '42501';
  end if;
  select * into v_c from public.makeup_credits where id = p_credit_id for update;
  if v_c.id is null or v_c.used_session_id is not null or v_c.expires_at < now() then
    raise exception 'this credit is used or expired' using errcode = '22023';
  end if;
  select e.team_id, p.class_minutes into v_team, v_minutes
  from public.enrollments e join public.plans p on p.id = e.plan_id where e.id = v_c.enrollment_id;

  insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, is_makeup)
  values (v_c.enrollment_id, v_team, p_starts_at, p_starts_at + make_interval(mins => v_minutes), true)
  returning id into v_id;   -- the overlap rule refuses a time the team is busy
  update public.makeup_credits set used_session_id = v_id where id = p_credit_id;
  perform private.notify_team(v_team, 'makeup_booked', 'Makeup class booked', 'A makeup class was added to your timetable.',
                              jsonb_build_object('session_id', v_id));
  return v_id;
end $$;

create view public.open_makeup_credits with (security_invoker = true) as
select mc.id, mc.enrollment_id, mc.reason, mc.expires_at, mc.created_at, s.full_name, e.team_id
from public.makeup_credits mc
join public.enrollments e on e.id = mc.enrollment_id
join public.students s on s.id = e.student_id
where mc.used_session_id is null and mc.expires_at > now();

-- ---------------------------------------------------------------- complaints
create or replace function public.raise_complaint(p_student_id uuid, p_details text, p_session_id uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_family uuid; v_team uuid; v_id uuid;
begin
  select s.family_id into v_family from public.students s where s.id = p_student_id;
  if v_family is null or v_family is distinct from private.my_family_id() then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  if coalesce(trim(p_details), '') = '' then
    raise exception 'describe the problem' using errcode = '22023';
  end if;
  insert into public.requests (family_id, student_id, session_id, type, details)
  values (v_family, p_student_id, p_session_id, 'complaint', trim(p_details))
  returning id into v_id;
  select team_id into v_team from public.enrollments where student_id = p_student_id and status in ('active', 'paused') limit 1;
  if v_team is not null then
    perform private.notify(t.qc_id, 'complaint', 'New complaint', 'A family raised a complaint.', jsonb_build_object('request_id', v_id))
    from public.teams t where t.id = v_team;
  end if;
  return v_id;
end $$;

-- QC, Coordinator or Admin resolves, rejects or escalates a request.
create or replace function public.handle_request(p_request_id uuid, p_status public.request_status, p_resolution text)
returns void language plpgsql security invoker set search_path = '' as $$
declare v_parent uuid;
begin
  if private.my_role() not in ('qc', 'coordinator', 'admin') then
    raise exception 'only QC or office staff handle requests' using errcode = '42501';
  end if;
  update public.requests
     set status = p_status, resolution = nullif(trim(p_resolution), ''), handled_by = auth.uid(),
         resolved_at = case when p_status in ('resolved', 'rejected') then now() end
   where id = p_request_id;
  if not found then
    raise exception 'request not found' using errcode = 'P0002';
  end if;
  select f.parent_id into v_parent from public.requests r join public.families f on f.id = r.family_id where r.id = p_request_id;
  perform private.notify(v_parent, 'request_update', 'Update on your request', coalesce(p_resolution, p_status::text),
                         jsonb_build_object('request_id', p_request_id));
end $$;

create view public.request_inbox with (security_invoker = true) as
select r.id, r.type, r.status, r.details, r.resolution, r.created_at, r.resolved_at,
       s.full_name as student_name, r.student_id, r.session_id
from public.requests r
left join public.students s on s.id = r.student_id;

-- A parent's learners with their class time and changes left this month.
create view public.my_learners with (security_invoker = true) as
select s.id as student_id, s.full_name, s.category, s.course, s.level,
       e.id as enrollment_id, e.status as enrollment_status, e.slot_id, e.preferred_slot_id,
       e.teacher_gender, e.qc_gender, e.recording_addon,
       (select so.next_start_at from public.slot_options so where so.id = coalesce(e.slot_id, e.preferred_slot_id)) as next_slot_start,
       public.time_changes_left(e.id) as time_changes_left
from public.students s
join public.enrollments e on e.student_id = s.id and e.status <> 'ended';

do $$
declare f text;
begin
  foreach f in array array[
    'public.available_slots(uuid)', 'public.time_changes_left(uuid)', 'public.change_class_time(uuid, uuid)',
    'public.cancel_class(uuid, text)', 'public.book_makeup(uuid, timestamptz)',
    'public.raise_complaint(uuid, text, uuid)', 'public.handle_request(uuid, public.request_status, text)'] loop
    execute format('revoke execute on function %s from anon', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261220000400_chat.sql =====
-- Phase 5: in-app chat. One thread per learner between the family and the
-- learner's Teacher and QC. Coordinator and Admin can read every thread.

-- Row-based read rule (needed for insert ... on conflict, which checks the
-- new row before it is visible to the lookup in can_see_thread).
create policy "see thread row" on public.chat_threads for select to authenticated
  using (private.is_office() or family_id = private.my_family_id()
         or (student_id is not null and private.can_see_student(student_id)));

-- Safeguarding: contact details never travel through chat. Phone numbers and
-- email addresses are replaced before the message is stored.
create or replace function private.scrub_contact_details()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.body := regexp_replace(new.body, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '[contact details removed]', 'g');
  new.body := regexp_replace(new.body, '\+?\d[\d\s().-]{7,}\d', '[contact details removed]', 'g');
  return new;
end $$;

create trigger chat_messages_scrub before insert on public.chat_messages
  for each row execute function private.scrub_contact_details();

-- Everyone in a thread except the sender gets a notification.
create or replace function private.notify_chat()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_student text;
begin
  select s.full_name into v_student from public.chat_threads t
  join public.students s on s.id = t.student_id where t.id = new.thread_id;
  perform private.notify(p, 'chat', 'New message about ' || coalesce(v_student, 'your learner'),
                         left(new.body, 120), jsonb_build_object('thread_id', new.thread_id))
  from (
    select f.parent_id as p from public.chat_threads t join public.families f on f.id = t.family_id where t.id = new.thread_id
    union
    select unnest(array[tm.teacher_id, tm.qc_id]) from public.chat_threads t
    join public.enrollments e on e.student_id = t.student_id and e.status in ('active', 'paused')
    join public.teams tm on tm.id = e.team_id where t.id = new.thread_id
  ) people
  where p <> new.sender_id;
  return new;
end $$;

create trigger chat_messages_notify after insert on public.chat_messages
  for each row execute function private.notify_chat();

-- Read markers for unread counts.
create table public.chat_reads (
  thread_id uuid not null references public.chat_threads (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  last_read_at timestamptz not null default now(),
  primary key (thread_id, user_id)
);
alter table public.chat_reads enable row level security;
create policy "own read markers" on public.chat_reads for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and private.can_see_thread(thread_id));

-- Returns the learner's thread, creating it the first time.
create or replace function public.open_chat(p_student_id uuid)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare v_family uuid; v_id uuid;
begin
  if not private.can_see_student(p_student_id) then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  select family_id into v_family from public.students where id = p_student_id;
  select id into v_id from public.chat_threads where family_id = v_family and student_id = p_student_id;
  if v_id is null then
    insert into public.chat_threads (family_id, student_id) values (v_family, p_student_id)
    on conflict (family_id, student_id) do nothing;
    select id into v_id from public.chat_threads where family_id = v_family and student_id = p_student_id;
  end if;
  return v_id;
end $$;

create or replace function public.mark_chat_read(p_thread_id uuid)
returns void language sql security invoker set search_path = '' as $$
  insert into public.chat_reads (thread_id, user_id) values (p_thread_id, auth.uid())
  on conflict (thread_id, user_id) do update set last_read_at = now()
$$;

-- Names (never contact details) of the people in a thread.
create or replace function public.chat_participants(p_thread_id uuid)
returns table (user_id uuid, full_name text, role public.app_role)
language sql stable security definer set search_path = '' as $$
  select p.id, p.full_name, p.role
  from public.profiles p
  where private.can_see_thread(p_thread_id)
    and p.id in (
      select f.parent_id from public.chat_threads t join public.families f on f.id = t.family_id where t.id = p_thread_id
      union
      select unnest(array[tm.teacher_id, tm.qc_id]) from public.chat_threads t
      join public.enrollments e on e.student_id = t.student_id and e.status in ('active', 'paused')
      join public.teams tm on tm.id = e.team_id where t.id = p_thread_id
      union
      select m.sender_id from public.chat_messages m where m.thread_id = p_thread_id
    )
$$;

-- Learners the user can chat about, with their thread's last message and
-- unread count. A learner without a thread yet shows with nulls.
create view public.chat_inbox with (security_invoker = true) as
select s.id as student_id, s.full_name as student_name, t.id as thread_id,
       last.body as last_body, last.created_at as last_at,
       (select count(*)::int from public.chat_messages m
         where m.thread_id = t.id and m.sender_id <> auth.uid()
           and m.created_at > coalesce((select r.last_read_at from public.chat_reads r
                                         where r.thread_id = t.id and r.user_id = auth.uid()), '-infinity')) as unread
from public.students s
join public.enrollments e on e.student_id = s.id and e.status in ('active', 'paused')
left join public.chat_threads t on t.student_id = s.id
left join lateral (
  select m.body, m.created_at from public.chat_messages m where m.thread_id = t.id order by m.created_at desc limit 1
) last on true;

revoke execute on function public.open_chat(uuid) from anon;
revoke execute on function public.mark_chat_read(uuid) from anon;
revoke execute on function public.chat_participants(uuid) from anon;

-- ===== supabase/migrations/20261220000500_billing.sql =====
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

-- ===== supabase/migrations/20261220000600_video.sql =====
-- Phase 7: video classes (LiveKit).
-- The livekit-token Edge Function asks class_join_info whether the caller may
-- join; LiveKit's webhook reports joins and leaves to record_video_presence.

-- Who is joining, as what, and whether the room is open (10 minutes before
-- the start until the end). Runs as the caller, so row level security
-- decides whether the class is theirs at all.
create or replace function public.class_join_info(p_session_id uuid)
returns table (session_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz, can_join boolean)
language plpgsql stable security invoker set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_role text;
  v_name text;
  v_paused boolean;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;   -- RLS: null if not theirs
  if v_cs.id is null then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_role := case
    when auth.uid() = v_team.teacher_id then 'teacher'
    when auth.uid() = v_team.qc_id then 'qc'
    when private.is_office() then 'observer'
    else 'family' end;
  select case when v_role = 'family' then s.full_name else p.full_name end into v_name
  from public.enrollments e join public.students s on s.id = e.student_id, public.profiles p
  where e.id = v_cs.enrollment_id and p.id = auth.uid();
  select e.status = 'paused' into v_paused from public.enrollments e where e.id = v_cs.enrollment_id;

  return query select v_cs.id, 'session-' || v_cs.id::text, v_role, v_name,
    v_cs.starts_at - interval '10 minutes', v_cs.ends_at,
    v_cs.status in ('scheduled', 'live') and not v_paused
      and now() between v_cs.starts_at - interval '10 minutes' and v_cs.ends_at;
end $$;

-- LiveKit webhook (service role): a person joined or left a class room.
-- Fills attendance join and leave times. The first join marks attendance
-- automatically (learner late after the setting's minutes); a QC's manual
-- mark is never overwritten.
create or replace function public.record_video_presence(p_session_id uuid, p_user_id uuid, p_event text, p_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_attendee public.attendee_type;
  v_mark public.attendance_mark;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then return; end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_attendee := case
    when p_user_id = v_team.teacher_id then 'teacher'
    when p_user_id = v_team.qc_id then 'qc'
    when exists (select 1 from public.enrollments e join public.students s on s.id = e.student_id
                 join public.families f on f.id = s.family_id
                 where e.id = v_cs.enrollment_id and f.parent_id = p_user_id) then 'student'
    end::public.attendee_type;
  if v_attendee is null then return; end if;   -- office observers are not counted

  if p_event = 'participant_joined' then
    v_mark := case
      when v_attendee = 'student' and p_at > v_cs.starts_at + make_interval(mins => private.setting_int('late_after_minutes', 15))
        then 'late' else 'present' end;
    insert into public.attendance (session_id, attendee, person_id, joined_at, mark)
    values (p_session_id, v_attendee, p_user_id, p_at, v_mark)
    on conflict (session_id, attendee) do update set
      joined_at = coalesce(public.attendance.joined_at, excluded.joined_at),
      person_id = coalesce(public.attendance.person_id, excluded.person_id),
      mark = coalesce(public.attendance.mark, excluded.mark);
    update public.class_sessions set status = 'live', video_room = 'session-' || p_session_id
     where id = p_session_id and status = 'scheduled';
  elsif p_event = 'participant_left' then
    update public.attendance set left_at = p_at where session_id = p_session_id and attendee = v_attendee;
  end if;
end $$;

-- Ten-minute job: anyone missing 20 minutes after the start is absent;
-- a class nobody from the family joined is missed.
create or replace function public.mark_no_shows()
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark)
  select cs.id, a.attendee, 'absent'
  from public.class_sessions cs
  cross join unnest(array['student', 'teacher', 'qc']::public.attendee_type[]) a(attendee)
  where cs.status in ('scheduled', 'live')
    and now() > cs.starts_at + make_interval(mins => private.setting_int('absent_after_minutes', 20))
    and cs.starts_at > now() - interval '1 day'
  on conflict (session_id, attendee) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

revoke execute on function public.record_video_presence(uuid, uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function public.record_video_presence(uuid, uuid, text, timestamptz) to service_role;
revoke execute on function public.class_join_info(uuid) from anon;
revoke execute on function public.mark_no_shows() from anon;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('mark-no-shows', '*/10 * * * *', $job$select public.mark_no_shows()$job$);
  end if;
end $$;

-- ===== supabase/migrations/20261220000700_admin.sql =====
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

-- ===== supabase/migrations/20261220000800_notifications_privacy.sql =====
-- Phase 9: push notifications, data export, account deletion, recording expiry.

-- ---------------------------------------------------------------- push
alter table public.notifications add column pushed_at timestamptz;
create index notifications_unpushed on public.notifications (created_at) where pushed_at is null;

-- One reminder per person per class.
create unique index notifications_one_reminder on public.notifications (user_id, (data ->> 'session_id'))
  where kind = 'class_reminder';

-- A phone's FCM token belongs to whoever signed in on it last. The token is
-- the key, so a definer function moves it between accounts on a shared phone.
create or replace function public.register_device(p_token text, p_platform text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if length(coalesce(p_token, '')) not between 20 and 4096 or p_platform not in ('android', 'ios', 'web') then
    raise exception 'invalid device token' using errcode = '22023';
  end if;
  insert into public.device_tokens (token, user_id, platform)
  values (p_token, auth.uid(), p_platform)
  on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, updated_at = now();
end $$;

create or replace function public.unregister_device(p_token text)
returns void language sql security invoker set search_path = '' as $$
  delete from public.device_tokens where token = p_token and user_id = auth.uid()
$$;

-- Queues a reminder for the family, Teacher and QC of every class starting
-- within `reminder_minutes_before` minutes. Runs every minute.
create or replace function public.queue_class_reminders()
returns int language plpgsql security definer set search_path = '' as $$
declare v_count int;
begin
  insert into public.notifications (user_id, kind, title, body, data)
  select who.user_id, 'class_reminder',
         'Class at ' || to_char(cs.starts_at at time zone who.tz, 'HH24:MI'),
         s.full_name || '''s class starts in ' ||
           greatest(1, ceil(extract(epoch from cs.starts_at - now()) / 60))::int || ' minutes.',
         jsonb_build_object('session_id', cs.id, 'route', '/' || who.area)
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  join public.teams t on t.id = cs.team_id
  cross join lateral (values (f.parent_id, 'parent'), (t.teacher_id, 'teacher'), (t.qc_id, 'qc')) as w(user_id, area)
  join lateral (select w.user_id, w.area, coalesce(p.timezone, 'UTC') as tz
                from public.profiles p where p.id = w.user_id) who on true
  where cs.status = 'scheduled'
    and e.status = 'active'
    and cs.starts_at > now()
    and cs.starts_at <= now() + make_interval(mins => private.setting_int('reminder_minutes_before', 15))
  on conflict do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- For the push-dispatch Edge Function: unsent notices from the last hour
-- with their device tokens. Older ones stay in the in-app list only.
create or replace function public.claim_pushes(p_limit int default 200)
returns table (notification_id uuid, token text, title text, body text, data jsonb)
language plpgsql security definer set search_path = '' as $$
begin
  return query
  with picked as (
    update public.notifications n set pushed_at = now()
     where n.id in (select n2.id from public.notifications n2
                     where n2.pushed_at is null and n2.created_at > now() - interval '1 hour'
                     order by n2.created_at limit p_limit
                     for update skip locked)
    returning n.id, n.user_id, n.title, n.body, n.data
  )
  select p.id, d.token, p.title, coalesce(p.body, ''), p.data
  from picked p join public.device_tokens d on d.user_id = p.user_id;
end $$;

-- FCM said the token is dead (app uninstalled).
create or replace function public.drop_device_token(p_token text)
returns void language sql security definer set search_path = '' as $$
  delete from public.device_tokens where token = p_token
$$;

revoke execute on function public.queue_class_reminders() from public, anon, authenticated;
revoke execute on function public.claim_pushes(int) from public, anon, authenticated;
revoke execute on function public.drop_device_token(text) from public, anon, authenticated;
grant execute on function public.queue_class_reminders() to service_role;
grant execute on function public.claim_pushes(int) to service_role;
grant execute on function public.drop_device_token(text) to service_role;

create or replace function public.mark_all_notifications_read()
returns void language sql security invoker set search_path = '' as $$
  update public.notifications set read_at = now() where user_id = auth.uid() and read_at is null
$$;

-- ---------------------------------------------------------------- privacy
-- Everything Rattil holds about the signed-in parent's family, as JSON.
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
                          where sub.family_id = v_family), '[]')
  );
end $$;

-- Erases a parent's family before their login is deleted by the
-- delete-account Edge Function (which cancels Stripe first). Classes, reports,
-- chats, requests and payment rows go with the family. Stripe keeps its own
-- invoices for the accounts.
create or replace function public.erase_parent(p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if (select role from public.profiles where id = p_user_id) <> 'parent' then
    raise exception 'only parent accounts can be deleted here; staff are removed by the admin' using errcode = '42501';
  end if;
  delete from public.chat_messages where sender_id = p_user_id;
  delete from public.families where parent_id = p_user_id;
  delete from public.notifications where user_id = p_user_id;
  delete from public.device_tokens where user_id = p_user_id;
end $$;

revoke execute on function public.erase_parent(uuid) from public, anon, authenticated;
grant execute on function public.erase_parent(uuid) to service_role;

-- Recordings older than their expiry date. The R2 bucket also has a 30-day
-- lifecycle rule, so files go even if this job does not run.
create or replace function public.expire_recordings()
returns int language plpgsql security definer set search_path = '' as $$
declare v_count int;
begin
  delete from public.recordings where expires_at < now();
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke execute on function public.expire_recordings() from public, anon, authenticated;
grant execute on function public.expire_recordings() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('queue-class-reminders', '* * * * *', $job$select public.queue_class_reminders()$job$);
    perform cron.schedule('expire-recordings', '30 4 * * *', $job$select public.expire_recordings()$job$);
    -- Sends queued pushes every minute. Needs pg_net and two Vault secrets
    -- (project_url, push_dispatch_secret): see README.
    if exists (select 1 from pg_extension where extname = 'pg_net') then
      perform cron.schedule('push-dispatch', '* * * * *', $job$
        select net.http_post(
          url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/push-dispatch',
          headers := jsonb_build_object('Content-Type', 'application/json',
            'x-dispatch-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'push_dispatch_secret')),
          body := '{}'::jsonb)
      $job$);
    end if;
  end if;
end $$;

-- ===== supabase/migrations/20261220000900_custom_pay.sql =====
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

-- ===== supabase/migrations/20261221000000_learner_role.sql =====
-- Learners (children, or adults learning themselves) get their own login.
-- A new enum value cannot be used in the transaction that adds it, so it
-- has its own migration.
alter type public.app_role add value if not exists 'learner';

-- ===== supabase/migrations/20261221000100_learners.sql =====
-- Parent and learners together.
--
-- One parent account holds the family: up to 5 learners, one subscription and
-- one bill. Each learner can also have their own login (a username and PIN the
-- parent sets), for their own phone or tablet. A learner sees only their own
-- classes, lessons and reports, and can join their class. Billing, chat, time
-- changes, cancellations and complaints stay with the parent.

alter table public.students
  add column user_id uuid unique references public.profiles (id) on delete set null,
  add column login_username text unique check (login_username ~ '^[a-z0-9]{3,20}$');

comment on column public.students.user_id is 'The learner''s own login, if the parent set one up.';

create or replace function private.my_student_id()
returns uuid language sql stable security definer set search_path = '' as $$
  select id from public.students where user_id = auth.uid()
$$;

create or replace function private.is_learner()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() = 'learner', false)
$$;

-- A learner sees themselves (and through that, their enrollment).
create or replace function private.can_see_student(p_student_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.students s
                 where s.id = p_student_id and s.family_id = private.my_family_id())
      or p_student_id = private.my_student_id()
      or exists (select 1 from public.enrollments e
                 where e.student_id = p_student_id
                   and e.status in ('active', 'paused')
                   and e.team_id in (select private.my_team_ids()))
$$;

-- ... and their own classes.
create or replace function private.can_see_session(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs
                 where cs.id = p_session_id and cs.team_id in (select private.my_team_ids()))
      or exists (select 1 from public.class_sessions cs
                 join public.enrollments e on e.id = cs.enrollment_id
                 join public.students s on s.id = e.student_id
                 where cs.id = p_session_id
                   and (s.family_id = private.my_family_id() or s.id = private.my_student_id()))
$$;

-- ... and the names of their own Teacher and QC.
create or replace function private.can_see_profile(p_profile_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_profile_id = auth.uid()
      or private.is_office()
      or exists (select 1 from public.families f
                 where f.parent_id = p_profile_id and private.can_see_family(f.id))
      or exists (select 1 from public.teams t
                 join public.enrollments e on e.team_id = t.id
                 join public.students s on s.id = e.student_id
                 where (s.family_id = private.my_family_id() or s.id = private.my_student_id())
                   and p_profile_id in (t.teacher_id, t.qc_id))
$$;

-- Chat is between the parent and staff; learners are kept out of it.
create or replace function private.can_see_thread(p_thread_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select not private.is_learner() and exists (
    select 1 from public.chat_threads t
    where t.id = p_thread_id
      and (private.is_office()
           or t.family_id = private.my_family_id()
           or (t.student_id is not null and private.can_see_student(t.student_id))))
$$;

-- Learners read their own row but do not edit learner records.
drop policy "parent, team or office edits learner" on public.students;
create policy "parent, team or office edits learner" on public.students for update to authenticated
  using (private.can_see_student(id) and not private.is_learner())
  with check (private.can_see_student(id) and not private.is_learner());

-- Login links are set only by the server (learner-login Edge Function).
create or replace function private.guard_learner_login()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null
     and (tg_op = 'INSERT' and (new.user_id is not null or new.login_username is not null)
          or tg_op = 'UPDATE' and (new.user_id, new.login_username) is distinct from (old.user_id, old.login_username)) then
    raise exception 'learner logins are set up from the parent''s Account screen' using errcode = '42501';
  end if;
  return new;
end $$;

create trigger students_login_server_only before insert or update on public.students
  for each row execute function private.guard_learner_login();

-- ---------------------------------------------------------------- up to 5 learners per family
insert into public.app_settings (key, value) values ('max_learners_per_family', '5')
on conflict (key) do nothing;

create or replace function private.limit_family_size()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_max int := private.setting_int('max_learners_per_family', 5);
begin
  -- serialise inserts for one family so two at once cannot pass the check
  perform 1 from public.families where id = new.family_id for update;
  if (select count(*) from public.students where family_id = new.family_id) >= v_max then
    raise exception 'a family can have up to % learners', v_max using errcode = '22023';
  end if;
  return new;
end $$;

create trigger students_family_limit before insert on public.students
  for each row execute function private.limit_family_size();

-- ---------------------------------------------------------------- learner logins
-- Called by the learner-login Edge Function after it created the auth user.
-- Checks that the caller is the learner's parent.
create or replace function public.link_learner_login(p_parent_id uuid, p_student_id uuid, p_user_id uuid, p_username text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_student public.students;
begin
  select s.* into v_student from public.students s
  join public.families f on f.id = s.family_id
  where s.id = p_student_id and f.parent_id = p_parent_id;
  if v_student.id is null then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  if v_student.user_id is not null and v_student.user_id <> p_user_id then
    raise exception 'this learner already has a login' using errcode = '23505';
  end if;
  update public.profiles
     set role = 'learner', full_name = v_student.full_name,
         timezone = (select p.timezone from public.profiles p where p.id = p_parent_id),
         country = (select p.country from public.profiles p where p.id = p_parent_id)
   where id = p_user_id;
  update public.students set user_id = p_user_id, login_username = p_username where id = p_student_id;
end $$;

revoke execute on function public.link_learner_login(uuid, uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.link_learner_login(uuid, uuid, uuid, text) to service_role;

-- The learner's own name and course, for the app after sign-in.
create or replace view public.my_learner_profile with (security_invoker = true) as
select s.id as student_id, s.full_name, s.course, s.level, s.family_id
from public.students s
where s.id = private.my_student_id();

-- Parent's list now says which learners have their own login.
create or replace view public.learner_logins with (security_invoker = true) as
select s.id as student_id, s.full_name, s.login_username, s.user_id is not null as has_login
from public.students s
where s.family_id = private.my_family_id();

-- A learner joining with their own login counts as the student.
create or replace function public.record_video_presence(p_session_id uuid, p_user_id uuid, p_event text, p_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_attendee public.attendee_type;
  v_mark public.attendance_mark;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then return; end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_attendee := case
    when p_user_id = v_team.teacher_id then 'teacher'
    when p_user_id = v_team.qc_id then 'qc'
    when exists (select 1 from public.enrollments e join public.students s on s.id = e.student_id
                 join public.families f on f.id = s.family_id
                 where e.id = v_cs.enrollment_id and (f.parent_id = p_user_id or s.user_id = p_user_id)) then 'student'
    end::public.attendee_type;
  if v_attendee is null then return; end if;   -- office observers are not counted

  if p_event = 'participant_joined' then
    v_mark := case
      when v_attendee = 'student' and p_at > v_cs.starts_at + make_interval(mins => private.setting_int('late_after_minutes', 15))
        then 'late' else 'present' end;
    insert into public.attendance (session_id, attendee, person_id, joined_at, mark)
    values (p_session_id, v_attendee, p_user_id, p_at, v_mark)
    on conflict (session_id, attendee) do update set
      joined_at = coalesce(public.attendance.joined_at, excluded.joined_at),
      person_id = coalesce(public.attendance.person_id, excluded.person_id),
      mark = coalesce(public.attendance.mark, excluded.mark);
    update public.class_sessions set status = 'live', video_room = 'session-' || p_session_id
     where id = p_session_id and status = 'scheduled';
  elsif p_event = 'participant_left' then
    update public.attendance set left_at = p_at where session_id = p_session_id and attendee = v_attendee;
  end if;
end $$;

-- The row-based chat policies must keep learners out too.
drop policy "see thread row" on public.chat_threads;
create policy "see thread row" on public.chat_threads for select to authenticated
  using (not private.is_learner()
         and (private.is_office() or family_id = private.my_family_id()
              or (student_id is not null and private.can_see_student(student_id))));
drop policy "open thread" on public.chat_threads;
create policy "open thread" on public.chat_threads for insert to authenticated
  with check (not private.is_learner() and private.can_see_family(family_id)
              and (student_id is null or private.can_see_student(student_id)));

-- Learners with their own login get the class reminder too.
create or replace function public.queue_class_reminders()
returns int language plpgsql security definer set search_path = '' as $$
declare v_count int;
begin
  insert into public.notifications (user_id, kind, title, body, data)
  select who.user_id, 'class_reminder',
         'Class at ' || to_char(cs.starts_at at time zone who.tz, 'HH24:MI'),
         case when who.area = 'learner' then 'Your class starts in ' else s.full_name || '''s class starts in ' end ||
           greatest(1, ceil(extract(epoch from cs.starts_at - now()) / 60))::int || ' minutes.',
         jsonb_build_object('session_id', cs.id, 'route', '/' || who.area)
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  join public.teams t on t.id = cs.team_id
  cross join lateral (values (f.parent_id, 'parent'), (s.user_id, 'learner'), (t.teacher_id, 'teacher'), (t.qc_id, 'qc')) as w(user_id, area)
  join lateral (select w.user_id, w.area, coalesce(p.timezone, 'UTC') as tz
                from public.profiles p where p.id = w.user_id) who on true
  where cs.status = 'scheduled'
    and e.status = 'active'
    and cs.starts_at > now()
    and cs.starts_at <= now() + make_interval(mins => private.setting_int('reminder_minutes_before', 15))
  on conflict do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- ===== supabase/migrations/20261221000200_google_meet.sql =====
-- Classes on Google Meet (the default), with in-app LiveKit video as an option.
--
-- Flow: the QC taps Start class, opens Google Meet in the browser inside the
-- app (signed in to their own Google account), starts a free meeting, copies
-- the link and pastes it into the app. From then on the Teacher, the learner,
-- the parent and the office see a Join class button that opens that link.
-- Until then, Join says the class will start soon.

insert into public.app_settings (key, value) values ('video_provider', '"google_meet"')
on conflict (key) do nothing;

create or replace function private.video_provider()
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select value #>> '{}' from public.app_settings where key = 'video_provider'), 'google_meet')
$$;

alter table public.class_sessions
  add column meet_url text check (meet_url ~ '^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$'),
  add column meet_url_set_at timestamptz,
  add column meet_url_set_by uuid references public.profiles (id) on delete set null;

-- The QC of the class (or office) pastes the Meet link.
create or replace function public.set_class_link(p_session_id uuid, p_url text)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_url text := trim(coalesce(p_url, ''));
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then
    raise exception 'no such class' using errcode = 'P0002';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  if auth.uid() is distinct from v_team.qc_id and not private.is_office() then
    raise exception 'only the class''s QC can set the class link' using errcode = '42501';
  end if;
  if v_cs.status not in ('scheduled', 'live') then
    raise exception 'this class is %', v_cs.status using errcode = '22023';
  end if;
  -- Accept what people paste: "meet.google.com/abc-defg-hij" or the full link.
  if v_url !~* '^https?://' then
    v_url := 'https://' || v_url;
  end if;
  v_url := regexp_replace(v_url, '^http://', 'https://');
  if v_url !~ '^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$' then
    raise exception 'paste a Google Meet link, like https://meet.google.com/abc-defg-hij' using errcode = '22023';
  end if;

  update public.class_sessions
     set meet_url = v_url, meet_url_set_at = now(), meet_url_set_by = auth.uid()
   where id = p_session_id;

  -- Tell everyone in the class that they can join now.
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

-- The link this team used last, so the QC can reuse one Meet room.
create or replace function public.last_class_link(p_session_id uuid)
returns text language sql stable security invoker set search_path = '' as $$
  select cs.meet_url from public.class_sessions cs
  where cs.team_id = (select team_id from public.class_sessions where id = p_session_id)
    and cs.meet_url is not null and cs.id <> p_session_id
  order by cs.meet_url_set_at desc nulls last
  limit 1
$$;

-- class_join_info now also says how the class runs and gives the Meet link.
drop function public.class_join_info(uuid);
create function public.class_join_info(p_session_id uuid)
returns table (session_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz,
               can_join boolean, provider text, meet_url text)
language plpgsql stable security invoker set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_role text;
  v_name text;
  v_paused boolean;
  v_provider text := private.video_provider();
begin
  select * into v_cs from public.class_sessions where id = p_session_id;   -- RLS: null if not theirs
  if v_cs.id is null then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_role := case
    when auth.uid() = v_team.teacher_id then 'teacher'
    when auth.uid() = v_team.qc_id then 'qc'
    when private.is_office() then 'observer'
    else 'family' end;
  select case when v_role = 'family' then s.full_name else p.full_name end into v_name
  from public.enrollments e join public.students s on s.id = e.student_id, public.profiles p
  where e.id = v_cs.enrollment_id and p.id = auth.uid();
  select e.status = 'paused' into v_paused from public.enrollments e where e.id = v_cs.enrollment_id;

  return query select v_cs.id, 'session-' || v_cs.id::text, v_role, v_name,
    v_cs.starts_at - interval '10 minutes', v_cs.ends_at,
    v_cs.status in ('scheduled', 'live') and not v_paused and now() <= v_cs.ends_at
      and case when v_provider = 'google_meet' then v_cs.meet_url is not null
               else now() >= v_cs.starts_at - interval '10 minutes' end,
    v_provider,
    case when v_cs.status in ('scheduled', 'live') and not v_paused then v_cs.meet_url end;
end $$;
revoke execute on function public.class_join_info(uuid) from public, anon;
grant execute on function public.class_join_info(uuid) to authenticated, service_role;

-- With Google Meet there is no join signal, so the QC marks attendance by
-- hand; automatic "absent" marks only make sense with in-app video.
create or replace function public.mark_no_shows()
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if private.video_provider() <> 'livekit' then
    return 0;
  end if;
  insert into public.attendance (session_id, attendee, mark)
  select cs.id, a.attendee, 'absent'
  from public.class_sessions cs
  cross join unnest(array['student', 'teacher', 'qc']::public.attendee_type[]) a(attendee)
  where cs.status in ('scheduled', 'live')
    and now() > cs.starts_at + make_interval(mins => private.setting_int('absent_after_minutes', 20))
    and cs.starts_at > now() - interval '1 day'
  on conflict (session_id, attendee) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------- admin assigns Teacher and QC
-- Change who teaches a team. Classes follow the team, so every learner on it
-- gets the new Teacher or QC from the next class. A learner who asked for a
-- female teacher is never moved to a male one.
create or replace function public.admin_update_team(p_team_id uuid, p_name text, p_teacher_id uuid, p_qc_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
declare v_gender public.gender;
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if p_teacher_id = p_qc_id then
    raise exception 'the Teacher and the QC must be two different people' using errcode = '22023';
  end if;
  if (select role from public.profiles where id = p_teacher_id) <> 'teacher' then
    raise exception 'pick a Quran Teacher as the teacher' using errcode = '22023';
  end if;
  if (select role from public.profiles where id = p_qc_id) <> 'qc' then
    raise exception 'pick a QC as the QC' using errcode = '22023';
  end if;
  select gender into v_gender from public.staff_profiles where user_id = p_teacher_id;
  if v_gender = 'male' and exists (select 1 from public.enrollments e
                                    where e.team_id = p_team_id and e.status in ('active', 'paused')
                                      and e.teacher_gender = 'female') then
    raise exception 'a learner on this team asked for a female teacher' using errcode = '22023';
  end if;
  update public.teams set name = coalesce(nullif(trim(p_name), ''), name), teacher_id = p_teacher_id, qc_id = p_qc_id
   where id = p_team_id;
  if not found then
    raise exception 'no such team' using errcode = 'P0002';
  end if;
end $$;

-- team_overview gains the staff ids, so the admin can edit a team.
create or replace view public.team_overview with (security_invoker = true) as
select t.id, t.name, t.active, t.max_classes_per_day,
       tp.full_name as teacher_name, ts.gender as teacher_gender,
       qp.full_name as qc_name, qs.gender as qc_gender,
       (select count(*)::int from public.enrollments e where e.team_id = t.id and e.status in ('active', 'paused')) as learners,
       t.teacher_id, t.qc_id
from public.teams t
join public.profiles tp on tp.id = t.teacher_id
join public.staff_profiles ts on ts.user_id = t.teacher_id
join public.profiles qp on qp.id = t.qc_id
join public.staff_profiles qs on qs.user_id = t.qc_id;

-- ===== supabase/migrations/20261222000000_qc_workspace.sql =====
-- QC workspace: placement assessments, attendance with join and leave times,
-- monthly attendance sheets (QC acts as HR for the team), richer daily
-- reports, weekly reports, complaint escalation with deadlines, and chat
-- notifications cleared when the chat is read.

-- ---------------------------------------------------------------- chat
-- Reading a chat also clears its "New message" notifications, so the bell
-- does not keep showing a message the user has already seen.
create or replace function public.mark_chat_read(p_thread_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  insert into public.chat_reads (thread_id, user_id) values (p_thread_id, auth.uid())
  on conflict (thread_id, user_id) do update set last_read_at = now();
  update public.notifications set read_at = now()
   where user_id = auth.uid() and kind = 'chat' and read_at is null
     and data ->> 'thread_id' = p_thread_id::text;
end $$;

-- ---------------------------------------------------------------- settings
insert into public.app_settings (key, value) values
  ('complaint_ack_hours', '4'),
  ('complaint_resolve_hours', '48'),
  ('complaint_reopen_days', '7')
on conflict (key) do nothing;

create or replace function private.setting_int(p_key text, p_default int)
returns int language sql stable security definer set search_path = '' as $$
  select coalesce((select (value #>> '{}')::int from public.app_settings where key = p_key), p_default)
$$;

-- ---------------------------------------------------------------- attendance sheets
-- The QC submits each month's attendance for their team. A submitted month
-- is locked for everyone but the Admin, who can reopen it.
create table public.attendance_months (
  team_id uuid not null references public.teams (id) on delete cascade,
  month date not null check (month = date_trunc('month', month)::date),
  submitted_by uuid references public.profiles (id),
  submitted_at timestamptz not null default now(),
  primary key (team_id, month)
);
alter table public.attendance_months enable row level security;
create policy "team or office sees attendance sheets" on public.attendance_months for select to authenticated
  using (private.is_office() or team_id in (select private.my_team_ids()));

create or replace function private.attendance_locked(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.class_sessions cs
                 join public.attendance_months am
                   on am.team_id = cs.team_id and am.month = date_trunc('month', cs.starts_at at time zone 'UTC')::date
                 where cs.id = p_session_id)
$$;

create or replace function private.guard_attendance_lock()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and not private.is_admin() and private.attendance_locked(coalesce(new.session_id, old.session_id)) then
    raise exception 'this month''s attendance was submitted; ask the Admin to reopen it' using errcode = '42501';
  end if;
  return coalesce(new, old);
end $$;
create trigger attendance_lock before insert or update or delete on public.attendance
  for each row execute function private.guard_attendance_lock();

-- QC (the team's HR) marks attendance. For the learner it can also record
-- when they joined and left; for the Teacher only the mark.
create or replace function public.record_attendance(
  p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark,
  p_joined_at timestamptz default null, p_left_at timestamptz default null
) returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  if p_mark in ('absent', 'excused') then
    p_joined_at := null;
    p_left_at := null;
  end if;
  if p_joined_at is not null and p_left_at is not null and p_left_at < p_joined_at then
    raise exception 'left before joining' using errcode = '22023';
  end if;
  insert into public.attendance (session_id, attendee, mark, joined_at, left_at, marked_by)
  values (p_session_id, p_attendee, p_mark, p_joined_at, p_left_at, auth.uid())
  on conflict (session_id, attendee) do update set
    mark = excluded.mark, joined_at = excluded.joined_at, left_at = excluded.left_at, marked_by = excluded.marked_by;
end $$;

-- Teams the user works in (or every team for the office), with the month's
-- sheet: classes held so far, how many still need the learner's attendance,
-- and whether it was submitted.
create or replace function public.attendance_month_status(p_month date)
returns table (team_id uuid, team_name text, classes int, unmarked int, submitted_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select t.id, t.name,
         count(cs.id)::int,
         count(cs.id) filter (where a.mark is null)::int,
         am.submitted_at
  from public.teams t
  left join public.class_sessions cs
    on cs.team_id = t.id
   and cs.starts_at >= date_trunc('month', p_month)::timestamp at time zone 'UTC'
   and cs.starts_at < (date_trunc('month', p_month) + interval '1 month')::timestamp at time zone 'UTC'
   and cs.starts_at < now()
   and cs.status not in ('cancelled', 'rescheduled')
  left join public.attendance a on a.session_id = cs.id and a.attendee = 'student'
  left join public.attendance_months am on am.team_id = t.id and am.month = date_trunc('month', p_month)::date
  where private.is_office() or t.id in (select private.my_team_ids())
  group by t.id, t.name, am.submitted_at
  order by t.name
$$;

create or replace function public.submit_attendance_month(p_team_id uuid, p_month date)
returns void language plpgsql security definer set search_path = '' as $$
declare v_missing int; v_team text;
begin
  if not (private.is_office() or exists (select 1 from public.teams where id = p_team_id and qc_id = auth.uid())) then
    raise exception 'only this team''s QC submits attendance' using errcode = '42501';
  end if;
  select unmarked, team_name into v_missing, v_team from public.attendance_month_status(p_month) where team_id = p_team_id;
  if coalesce(v_missing, 0) > 0 then
    raise exception '% classes still need attendance', v_missing using errcode = '22023';
  end if;
  insert into public.attendance_months (team_id, month, submitted_by)
  values (p_team_id, date_trunc('month', p_month)::date, auth.uid())
  on conflict (team_id, month) do update set submitted_by = excluded.submitted_by, submitted_at = now();
  perform private.notify(p.id, 'attendance_submitted', 'Attendance submitted',
                         v_team || ' sent the attendance for ' || to_char(p_month, 'FMMonth YYYY') || '.',
                         jsonb_build_object('team_id', p_team_id, 'month', date_trunc('month', p_month)::date))
  from public.profiles p where p.role = 'admin';
end $$;

create or replace function public.reopen_attendance_month(p_team_id uuid, p_month date)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin reopens attendance' using errcode = '42501';
  end if;
  delete from public.attendance_months where team_id = p_team_id and month = date_trunc('month', p_month)::date;
end $$;

-- ---------------------------------------------------------------- daily reports
alter table public.daily_reports
  add column recitation smallint check (recitation between 1 and 5),
  add column tajweed smallint check (tajweed between 1 and 5),
  add column focus smallint check (focus between 1 and 5),
  add column homework_status text check (homework_status in ('done', 'partly', 'not_done', 'none'));

-- The daily report with the QC's ratings (1 to 5) and whether the last
-- homework was done.
create or replace function public.send_class_report(
  p_session_id uuid, p_qc_notes text, p_minutes_taught int,
  p_recitation int default null, p_tajweed int default null, p_focus int default null,
  p_homework_status text default null
) returns void language plpgsql security invoker set search_path = '' as $$
begin
  perform public.send_daily_report(p_session_id, p_qc_notes, p_minutes_taught);
  update public.daily_reports
     set recitation = p_recitation, tajweed = p_tajweed, focus = p_focus, homework_status = p_homework_status
   where session_id = p_session_id;
end $$;

-- The class report view gains join and leave times, ratings, the team and
-- the names of its Teacher and QC (for the PDF).
create or replace view public.class_reports with (security_invoker = true) as
select cs.id as session_id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
       s.id as student_id, s.full_name as student_name, s.course,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_mark,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher') as teacher_mark,
       ll.lesson, ll.from_ref, ll.to_ref, ll.mistakes, ll.homework, ll.teacher_notes,
       dr.qc_notes, dr.minutes_taught, dr.sent_at, dr.read_at,
       (select a.joined_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_joined_at,
       (select a.left_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_left_at,
       dr.recitation, dr.tajweed, dr.focus, dr.homework_status,
       cs.team_id,
       (select p.full_name from public.teams t join public.profiles p on p.id = t.teacher_id where t.id = cs.team_id) as teacher_name,
       (select p.full_name from public.teams t join public.profiles p on p.id = t.qc_id where t.id = cs.team_id) as qc_name
from public.class_sessions cs
join public.enrollments e on e.id = cs.enrollment_id
join public.students s on s.id = e.student_id
left join public.lesson_logs ll on ll.session_id = cs.id
left join public.daily_reports dr on dr.session_id = cs.id;

-- ---------------------------------------------------------------- assessments
-- The first class is a placement assessment. The QC scores the learner 1 to 5
-- on each skill, recommends a course, level and starting point, and sends it
-- to the family.
create table public.assessments (
  session_id uuid primary key references public.class_sessions (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  scores jsonb not null default '{}',
  recommended_course public.course,
  recommended_level text,
  start_point text,
  strengths text,
  focus_areas text,
  notes text,
  assessed_by uuid references public.profiles (id),
  updated_at timestamptz not null default now(),
  sent_at timestamptz,
  read_at timestamptz
);
alter table public.assessments enable row level security;
create policy "team sees assessments, family sees sent" on public.assessments for select to authenticated
  using (private.can_see_session(session_id)
         and (sent_at is not null or private.my_role() not in ('parent', 'learner')));

create or replace function public.save_assessment(
  p_session_id uuid, p_scores jsonb, p_course public.course, p_level text, p_start_point text,
  p_strengths text, p_focus_areas text, p_notes text, p_send boolean default false
) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_student uuid; v_name text; v_parent uuid; v_learner uuid; v_is_assessment boolean; k text; v text;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC records the assessment' using errcode = '42501';
  end if;
  select s.id, s.full_name, f.parent_id, s.user_id, cs.is_assessment
    into v_student, v_name, v_parent, v_learner, v_is_assessment
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where cs.id = p_session_id;
  if not coalesce(v_is_assessment, false) then
    raise exception 'this class is not an assessment' using errcode = '22023';
  end if;
  for k, v in select * from jsonb_each_text(coalesce(p_scores, '{}')) loop
    if k not in ('letters', 'makharij', 'harakat', 'fluency', 'tajweed', 'memorisation')
       or v !~ '^[1-5]$' then
      raise exception 'score % must be 1 to 5', k using errcode = '22023';
    end if;
  end loop;
  if p_send and coalesce(trim(p_level), '') = '' then
    raise exception 'choose a level before sending' using errcode = '22023';
  end if;

  insert into public.assessments as a (session_id, student_id, scores, recommended_course, recommended_level,
                                       start_point, strengths, focus_areas, notes, assessed_by, sent_at)
  values (p_session_id, v_student, coalesce(p_scores, '{}'), p_course, nullif(trim(p_level), ''),
          nullif(trim(p_start_point), ''), nullif(trim(p_strengths), ''), nullif(trim(p_focus_areas), ''),
          nullif(trim(p_notes), ''), auth.uid(), case when p_send then now() end)
  on conflict (session_id) do update set
    scores = excluded.scores, recommended_course = excluded.recommended_course,
    recommended_level = excluded.recommended_level, start_point = excluded.start_point,
    strengths = excluded.strengths, focus_areas = excluded.focus_areas, notes = excluded.notes,
    assessed_by = excluded.assessed_by, updated_at = now(),
    sent_at = case when p_send then now() else a.sent_at end;

  if p_send then
    update public.students set level = trim(p_level), course = coalesce(p_course, course) where id = v_student;
    update public.class_sessions set status = 'done' where id = p_session_id and status in ('scheduled', 'live');
    perform private.notify(x, 'assessment', 'Assessment result for ' || v_name,
                           'The placement assessment is ready. Level: ' || trim(p_level) || '.',
                           jsonb_build_object('session_id', p_session_id))
    from unnest(array[v_parent, v_learner]) x where x is not null;
  end if;
end $$;

create or replace function public.mark_assessment_read(p_session_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.assessments set read_at = coalesce(read_at, now())
   where session_id = p_session_id and sent_at is not null
     and student_id in (select id from public.students
                        where family_id = private.my_family_id() or id = private.my_student_id())
$$;

create view public.assessment_list with (security_invoker = true) as
select a.session_id, a.student_id, s.full_name as student_name, s.course as current_course,
       cs.starts_at, a.scores, a.recommended_course, a.recommended_level, a.start_point,
       a.strengths, a.focus_areas, a.notes, a.updated_at, a.sent_at, a.read_at,
       (select p.full_name from public.profiles p where p.id = a.assessed_by) as assessed_by_name
from public.assessments a
join public.students s on s.id = a.student_id
join public.class_sessions cs on cs.id = a.session_id;

-- ---------------------------------------------------------------- weekly reports
create table public.weekly_reports (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  week_start date not null check (extract(isodow from week_start) = 1),
  classes_held smallint not null default 0,
  attended smallint not null default 0,
  late smallint not null default 0,
  absent smallint not null default 0,
  covered text[] not null default '{}',
  avg_recitation numeric(3, 1),
  avg_focus numeric(3, 1),
  summary text,
  next_target text,
  sent_by uuid references public.profiles (id),
  sent_at timestamptz,
  read_at timestamptz,
  unique (student_id, week_start)
);
alter table public.weekly_reports enable row level security;
create policy "team sees weekly reports, family sees sent" on public.weekly_reports for select to authenticated
  using (private.can_see_student(student_id)
         and (sent_at is not null or private.my_role() not in ('parent', 'learner')));

-- The week's numbers for one learner, worked out from classes, attendance,
-- lesson logs and daily ratings.
create or replace function public.weekly_report_stats(p_student_id uuid, p_week_start date)
returns table (classes_held int, attended int, late int, absent int, covered text[],
               avg_recitation numeric, avg_focus numeric)
language sql stable security invoker set search_path = '' as $$
  select count(*) filter (where cs.status in ('done', 'missed') or a.mark is not null)::int,
         count(*) filter (where a.mark in ('present', 'late'))::int,
         count(*) filter (where a.mark = 'late')::int,
         count(*) filter (where a.mark = 'absent')::int,
         coalesce(array_agg(ll.lesson || coalesce(', ' || ll.from_ref, '') || coalesce(' to ' || ll.to_ref, '')
                            order by cs.starts_at) filter (where ll.lesson is not null), '{}'),
         round(avg(dr.recitation), 1),
         round(avg(dr.focus), 1)
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  left join public.attendance a on a.session_id = cs.id and a.attendee = 'student'
  left join public.lesson_logs ll on ll.session_id = cs.id
  left join public.daily_reports dr on dr.session_id = cs.id
  where e.student_id = p_student_id
    and cs.starts_at >= p_week_start::timestamp at time zone 'UTC'
    and cs.starts_at < (p_week_start + 7)::timestamp at time zone 'UTC'
    and cs.starts_at < now()
    and cs.status not in ('cancelled', 'rescheduled')
$$;

create or replace function public.send_weekly_report(p_student_id uuid, p_week_start date, p_summary text, p_next_target text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_name text; v_parent uuid; v_learner uuid; st record;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and exists (
            select 1 from public.enrollments e join public.teams t on t.id = e.team_id
            where e.student_id = p_student_id and e.status in ('active', 'paused') and t.qc_id = auth.uid()))) then
    raise exception 'only the learner''s QC sends the weekly report' using errcode = '42501';
  end if;
  if extract(isodow from p_week_start) <> 1 then
    raise exception 'a week starts on Monday' using errcode = '22023';
  end if;
  if coalesce(trim(p_summary), '') = '' then
    raise exception 'write a short summary for the family' using errcode = '22023';
  end if;
  select * into st from public.weekly_report_stats(p_student_id, p_week_start);
  insert into public.weekly_reports (student_id, week_start, classes_held, attended, late, absent, covered,
                                     avg_recitation, avg_focus, summary, next_target, sent_by, sent_at)
  values (p_student_id, p_week_start, st.classes_held, st.attended, st.late, st.absent, st.covered,
          st.avg_recitation, st.avg_focus, trim(p_summary), nullif(trim(p_next_target), ''), auth.uid(), now())
  on conflict (student_id, week_start) do update set
    classes_held = excluded.classes_held, attended = excluded.attended, late = excluded.late,
    absent = excluded.absent, covered = excluded.covered, avg_recitation = excluded.avg_recitation,
    avg_focus = excluded.avg_focus, summary = excluded.summary, next_target = excluded.next_target,
    sent_by = excluded.sent_by, sent_at = now(), read_at = null
  returning id into v_id;

  select s.full_name, f.parent_id, s.user_id into v_name, v_parent, v_learner
  from public.students s join public.families f on f.id = s.family_id where s.id = p_student_id;
  perform private.notify(x, 'weekly_report', 'Weekly report for ' || v_name,
                         st.attended || ' of ' || st.classes_held || ' classes attended this week.',
                         jsonb_build_object('weekly_report_id', v_id))
  from unnest(array[v_parent, v_learner]) x where x is not null;
  return v_id;
end $$;

create or replace function public.mark_weekly_report_read(p_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.weekly_reports set read_at = coalesce(read_at, now())
   where id = p_id and sent_at is not null
     and student_id in (select id from public.students
                        where family_id = private.my_family_id() or id = private.my_student_id())
$$;

create view public.weekly_report_list with (security_invoker = true) as
select w.id, w.student_id, s.full_name as student_name, s.course, w.week_start, w.classes_held, w.attended,
       w.late, w.absent, w.covered, w.avg_recitation, w.avg_focus, w.summary, w.next_target, w.sent_at, w.read_at,
       (select p.full_name from public.profiles p where p.id = w.sent_by) as sent_by_name
from public.weekly_reports w
join public.students s on s.id = w.student_id;

-- ---------------------------------------------------------------- complaints
-- Three levels: 1 the team's QC, 2 a Coordinator, 3 the Admin. Each level has
-- a deadline; a complaint not resolved in time moves up a level by itself.
alter table public.requests
  add column category text not null default 'other'
    check (category in ('teacher', 'qc', 'timing', 'technical', 'billing', 'other')),
  add column priority text not null default 'normal' check (priority in ('low', 'normal', 'high', 'urgent')),
  add column level smallint not null default 1 check (level between 1 and 3),
  add column acknowledged_at timestamptz,
  add column due_at timestamptz,
  add column reopened_count smallint not null default 0;

create table public.request_events (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.requests (id) on delete cascade,
  actor_id uuid references public.profiles (id) on delete set null,
  action text not null check (action in ('raised', 'acknowledged', 'replied', 'note', 'priority',
                                         'escalated', 'auto_escalated', 'resolved', 'rejected', 'reopened')),
  note text,
  public boolean not null default false,
  created_at timestamptz not null default now()
);
create index on public.request_events (request_id, created_at);
alter table public.request_events enable row level security;
create policy "see request timeline" on public.request_events for select to authenticated
  using (exists (select 1 from public.requests r where r.id = request_id and private.can_see_family(r.family_id))
         and (public or private.my_role() not in ('parent', 'learner')));

create or replace function private.complaint_due(p_priority text)
returns timestamptz language sql stable security definer set search_path = '' as $$
  select now() + make_interval(hours => private.setting_int('complaint_resolve_hours', 48))
               * case p_priority when 'urgent' then 0.25 when 'high' then 0.5 when 'low' then 2 else 1 end
$$;

create or replace function private.request_raised()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_when = 'BEFORE' then
    if new.type = 'complaint' and new.due_at is null then
      new.due_at := private.complaint_due(new.priority);
    end if;
    return new;
  end if;
  insert into public.request_events (request_id, actor_id, action, note, public)
  values (new.id, auth.uid(), 'raised', new.details, true);
  return new;
end $$;
create trigger requests_due before insert on public.requests
  for each row execute function private.request_raised();
create trigger requests_raised after insert on public.requests
  for each row execute function private.request_raised();

-- Who works a complaint at each level.
create or replace function private.notify_level(p_request_id uuid, p_level int, p_title text, p_body text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_level = 1 then
    perform private.notify(t.qc_id, 'complaint', p_title, p_body, jsonb_build_object('request_id', p_request_id))
    from public.requests r
    join public.enrollments e on e.student_id = r.student_id and e.status in ('active', 'paused')
    join public.teams t on t.id = e.team_id
    where r.id = p_request_id;
  else
    perform private.notify(p.id, 'complaint', p_title, p_body, jsonb_build_object('request_id', p_request_id))
    from public.profiles p where p.role = case when p_level = 2 then 'coordinator'::public.app_role else 'admin'::public.app_role end;
  end if;
end $$;

create or replace function private.notify_family(p_request_id uuid, p_title text, p_body text)
returns void language sql security definer set search_path = '' as $$
  select private.notify(f.parent_id, 'request_update', p_title, p_body, jsonb_build_object('request_id', p_request_id))
  from public.requests r join public.families f on f.id = r.family_id where r.id = p_request_id
$$;

drop function public.raise_complaint(uuid, text, uuid);
create function public.raise_complaint(p_student_id uuid, p_details text, p_session_id uuid default null,
                                       p_category text default 'other')
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_family uuid; v_id uuid;
begin
  select s.family_id into v_family from public.students s where s.id = p_student_id;
  if v_family is null or v_family is distinct from private.my_family_id() then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  if coalesce(trim(p_details), '') = '' then
    raise exception 'describe the problem' using errcode = '22023';
  end if;
  -- A complaint about the QC goes straight to a Coordinator.
  insert into public.requests (family_id, student_id, session_id, type, details, category, level)
  values (v_family, p_student_id, p_session_id, 'complaint', trim(p_details), coalesce(p_category, 'other'),
          case when p_category = 'qc' then 2 else 1 end)
  returning id into v_id;
  perform private.notify_level(v_id, case when p_category = 'qc' then 2 else 1 end,
                               'New complaint', 'A family raised a complaint.');
  return v_id;
end $$;

-- One action on a complaint by QC, Coordinator or Admin:
--   acknowledge, reply (family sees it), note (staff only), priority,
--   escalate (reason needed), resolve or reject (answer needed).
create or replace function public.request_action(p_request_id uuid, p_action text, p_note text default null,
                                                 p_priority text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r public.requests;
  v_role public.app_role := private.my_role();
  v_rank int := case private.my_role() when 'qc' then 1 when 'coordinator' then 2 when 'admin' then 3 else 0 end;
  v_note text := nullif(trim(p_note), '');
begin
  select * into r from public.requests where id = p_request_id for update;
  if not found or v_rank = 0 or not private.can_see_family(r.family_id) then
    raise exception 'only QC or office staff handle complaints' using errcode = '42501';
  end if;
  if r.status in ('resolved', 'rejected') then
    raise exception 'this complaint is closed' using errcode = '22023';
  end if;
  if p_action in ('resolve', 'reject', 'escalate', 'priority', 'acknowledge') and v_rank < r.level then
    raise exception 'this complaint is with the % now', case r.level when 2 then 'Coordinator' else 'Admin' end
      using errcode = '42501';
  end if;

  case p_action
  when 'acknowledge' then
    update public.requests set status = 'in_progress', acknowledged_at = coalesce(acknowledged_at, now()), handled_by = auth.uid()
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), 'acknowledged', coalesce(v_note, 'We have received your complaint and are looking into it.'), true);
    perform private.notify_family(r.id, 'We are looking into it', coalesce(v_note, 'We have received your complaint.'));
  when 'reply' then
    if v_note is null then raise exception 'write a reply' using errcode = '22023'; end if;
    update public.requests set status = case when status = 'open' then 'in_progress' else status end,
                               acknowledged_at = coalesce(acknowledged_at, now())
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public) values (r.id, auth.uid(), 'replied', v_note, true);
    perform private.notify_family(r.id, 'Reply about your complaint', v_note);
  when 'note' then
    if v_note is null then raise exception 'write a note' using errcode = '22023'; end if;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'note', v_note);
  when 'priority' then
    if p_priority not in ('low', 'normal', 'high', 'urgent') then
      raise exception 'priority is low, normal, high or urgent' using errcode = '22023';
    end if;
    update public.requests set priority = p_priority, due_at = private.complaint_due(p_priority) where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'priority', p_priority);
  when 'escalate' then
    if v_note is null then raise exception 'say why it needs escalating' using errcode = '22023'; end if;
    if r.level >= 3 then raise exception 'already with the Admin' using errcode = '22023'; end if;
    update public.requests set level = r.level + 1, status = 'escalated', due_at = private.complaint_due(r.priority)
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'escalated', v_note);
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), 'escalated', 'Passed to our senior team.', true);
    perform private.notify_level(r.id, r.level + 1, 'Complaint escalated to you', v_note);
  when 'resolve', 'reject' then
    if v_note is null then raise exception 'write the answer for the family' using errcode = '22023'; end if;
    update public.requests
       set status = case when p_action = 'resolve' then 'resolved'::public.request_status else 'rejected'::public.request_status end,
           resolution = v_note, resolved_at = now(), handled_by = auth.uid(),
           acknowledged_at = coalesce(acknowledged_at, now())
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), case when p_action = 'resolve' then 'resolved' else 'rejected' end, v_note, true);
    perform private.notify_family(r.id, case when p_action = 'resolve' then 'Complaint resolved' else 'About your complaint' end, v_note);
  else
    raise exception 'unknown action %', p_action using errcode = '22023';
  end case;
end $$;

-- The family is not happy with the answer: the complaint opens again, one
-- level higher, within the reopen window.
create or replace function public.reopen_request(p_request_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.requests; v_level int;
begin
  select * into r from public.requests where id = p_request_id for update;
  if not found or r.family_id is distinct from private.my_family_id() then
    raise exception 'not your complaint' using errcode = '42501';
  end if;
  if r.status not in ('resolved', 'rejected')
     or r.resolved_at < now() - make_interval(days => private.setting_int('complaint_reopen_days', 7)) then
    raise exception 'this complaint can no longer be reopened' using errcode = '22023';
  end if;
  if coalesce(trim(p_reason), '') = '' then
    raise exception 'say what is still wrong' using errcode = '22023';
  end if;
  v_level := least(r.level + 1, 3);
  update public.requests
     set status = 'escalated', level = v_level, resolved_at = null, reopened_count = reopened_count + 1,
         due_at = private.complaint_due(r.priority)
   where id = r.id;
  insert into public.request_events (request_id, actor_id, action, note, public)
  values (r.id, auth.uid(), 'reopened', trim(p_reason), true);
  perform private.notify_level(r.id, v_level, 'Complaint reopened by the family', trim(p_reason));
end $$;

-- Runs every 15 minutes: complaints past their deadline move up a level.
create or replace function public.escalate_overdue_requests()
returns int language plpgsql security definer set search_path = '' as $$
declare r record; n int := 0;
begin
  for r in select id, level, priority from public.requests
           where type = 'complaint' and status in ('open', 'in_progress', 'escalated')
             and level < 3 and due_at < now()
           for update skip locked loop
    update public.requests set level = r.level + 1, status = 'escalated', due_at = private.complaint_due(r.priority)
     where id = r.id;
    insert into public.request_events (request_id, action, note)
    values (r.id, 'auto_escalated', 'Not resolved in time, moved up a level.');
    perform private.notify_level(r.id, r.level + 1, 'Overdue complaint escalated to you', 'Not resolved in time.');
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace view public.request_inbox with (security_invoker = true) as
select r.id, r.type, r.status, r.details, r.resolution, r.created_at, r.resolved_at,
       s.full_name as student_name, r.student_id, r.session_id,
       r.category, r.priority, r.level, r.acknowledged_at, r.due_at, r.reopened_count
from public.requests r
left join public.students s on s.id = r.student_id;

-- ---------------------------------------------------------------- grants and jobs
do $$
declare f text;
begin
  foreach f in array array[
    'public.record_attendance(uuid, public.attendee_type, public.attendance_mark, timestamptz, timestamptz)',
    'public.attendance_month_status(date)', 'public.submit_attendance_month(uuid, date)',
    'public.reopen_attendance_month(uuid, date)',
    'public.send_class_report(uuid, text, int, int, int, int, text)',
    'public.save_assessment(uuid, jsonb, public.course, text, text, text, text, text, boolean)',
    'public.mark_assessment_read(uuid)',
    'public.weekly_report_stats(uuid, date)', 'public.send_weekly_report(uuid, date, text, text)',
    'public.mark_weekly_report_read(uuid)',
    'public.raise_complaint(uuid, text, uuid, text)', 'public.request_action(uuid, text, text, text)',
    'public.reopen_request(uuid, text)', 'public.mark_chat_read(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function public.escalate_overdue_requests() from public, anon, authenticated;
grant execute on function public.escalate_overdue_requests() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('escalate-overdue-complaints', '*/15 * * * *',
      $job$select public.escalate_overdue_requests()$job$);
  end if;
end $$;

-- ===== supabase/migrations/20261222000100_qc_oversight.sql =====
-- Admin and Coordinator oversight of the QCs: a live class monitor, a QC
-- scorecard, reminders to a QC, and payroll that waits for every team's
-- attendance sheet.

insert into public.app_settings (key, value) values
  ('report_due_hours', '12'),
  ('late_start_minutes', '5')
on conflict (key) do nothing;

-- Every class in a time range, across all teams, with what the QC has done
-- for it so far. Office only.
create or replace function public.class_monitor(p_from timestamptz, p_to timestamptz)
returns table (
  session_id uuid, starts_at timestamptz, ends_at timestamptz, status public.session_status, is_assessment boolean,
  student_id uuid, student_name text, course public.course,
  team_id uuid, team_name text, teacher_name text, qc_id uuid, qc_name text,
  meet_url text, meet_url_set_at timestamptz, student_mark public.attendance_mark, teacher_mark public.attendance_mark,
  report_sent_at timestamptz, assessment_sent_at timestamptz
) language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office sees every class' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
         s.id, s.full_name, s.course,
         t.id, t.name, tp.full_name, t.qc_id, qp.full_name,
         cs.meet_url, cs.meet_url_set_at,
         (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student'),
         (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher'),
         dr.sent_at, asm.sent_at
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.teams t on t.id = cs.team_id
  left join public.profiles tp on tp.id = t.teacher_id
  left join public.profiles qp on qp.id = t.qc_id
  left join public.daily_reports dr on dr.session_id = cs.id
  left join public.assessments asm on asm.session_id = cs.id
  where cs.starts_at >= p_from and cs.starts_at < p_to
    and cs.status not in ('cancelled', 'rescheduled')
  order by cs.starts_at, t.name;
end $$;

-- One row per team (its QC) for a period: how the QC is doing.
--   started_on_time: Meet link set no later than late_start_minutes after the start
--   reports_on_time: daily report sent within report_due_hours of the end
--   reports_overdue: past that deadline and still not sent
create or replace function public.qc_scorecard(p_from date, p_to date)
returns table (
  team_id uuid, team_name text, qc_id uuid, qc_name text,
  classes int, started_on_time int, started_late int, not_started int,
  attendance_marked int, reports_sent int, reports_on_time int, reports_overdue int,
  assessments_pending int, learners int, weekly_sent int,
  complaints_open int, complaints_overdue int, sheet_submitted_at timestamptz
) language plpgsql stable security definer set search_path = '' as $$
declare
  v_late interval := make_interval(mins => private.setting_int('late_start_minutes', 5));
  v_due interval := make_interval(hours => private.setting_int('report_due_hours', 12));
  v_from timestamptz := p_from::timestamp at time zone 'UTC';
  v_to timestamptz := (p_to + 1)::timestamp at time zone 'UTC';
begin
  if not private.is_office() then
    raise exception 'only the office sees QC scorecards' using errcode = '42501';
  end if;
  return query
  with c as (
    select cs.team_id, cs.id, cs.starts_at, cs.ends_at, cs.is_assessment, cs.meet_url_set_at,
           (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as mark,
           dr.sent_at as report_at, asm.sent_at as assessment_at
    from public.class_sessions cs
    left join public.daily_reports dr on dr.session_id = cs.id
    left join public.assessments asm on asm.session_id = cs.id
    where cs.starts_at >= v_from and cs.starts_at < v_to and cs.starts_at < now()
      and cs.status not in ('cancelled', 'rescheduled')
  )
  select t.id, t.name, t.qc_id, qp.full_name,
         (select count(*) from c where c.team_id = t.id)::int,
         (select count(*) from c where c.team_id = t.id and c.meet_url_set_at <= c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id and c.meet_url_set_at > c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id and c.meet_url_set_at is null)::int,
         (select count(*) from c where c.team_id = t.id and c.mark is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at <= c.ends_at + v_due)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is null
                                    and c.ends_at + v_due < now())::int,
         (select count(*) from c where c.team_id = t.id and c.is_assessment and c.assessment_at is null and c.ends_at < now())::int,
         (select count(*) from public.enrollments e where e.team_id = t.id and e.status in ('active', 'paused'))::int,
         (select count(*) from public.weekly_reports w
           join public.enrollments e on e.student_id = w.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where w.week_start between p_from - 6 and p_to and w.sent_at is not null)::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected'))::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected') and r.due_at < now())::int,
         (select am.submitted_at from public.attendance_months am
           where am.team_id = t.id and am.month = date_trunc('month', p_from)::date)
  from public.teams t
  left join public.profiles qp on qp.id = t.qc_id
  order by t.name;
end $$;

-- The office reminds a team's QC (late start, report overdue, sheet missing).
create or replace function public.nudge_qc(p_team_id uuid, p_message text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_qc uuid;
begin
  if not private.is_office() then
    raise exception 'only the office sends reminders' using errcode = '42501';
  end if;
  if coalesce(trim(p_message), '') = '' then
    raise exception 'write the reminder' using errcode = '22023';
  end if;
  select qc_id into v_qc from public.teams where id = p_team_id;
  if v_qc is null then
    raise exception 'team not found' using errcode = 'P0002';
  end if;
  perform private.notify(v_qc, 'reminder', 'Reminder from the office', trim(p_message),
                         jsonb_build_object('team_id', p_team_id, 'from', auth.uid()));
end $$;

-- Payroll is approved once every team with classes that month has submitted
-- its attendance sheet. The Admin can approve anyway (p_force).
drop function public.approve_payroll(date);
create function public.approve_payroll(p_month date, p_force boolean default false)
returns void language plpgsql security invoker set search_path = '' as $$
declare v_missing text;
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  select string_agg(team_name, ', ' order by team_name) into v_missing
  from public.attendance_month_status(p_month) where classes > 0 and submitted_at is null;
  if v_missing is not null and not p_force then
    raise exception 'attendance not submitted yet: %', v_missing using errcode = '22023';
  end if;
  update public.payroll_runs set status = 'approved', approved_by = auth.uid(), approved_at = now()
   where month = date_trunc('month', p_month)::date and status = 'draft';
  if not found then
    raise exception 'no draft payroll for that month' using errcode = 'P0002';
  end if;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.class_monitor(timestamptz, timestamptz)', 'public.qc_scorecard(date, date)',
    'public.nudge_qc(uuid, text)', 'public.approve_payroll(date, boolean)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261222000200_teacher_workspace.sql =====
-- The Quran Teacher's side of a class: accept it, join it (which records
-- when they joined), teach and write their own remarks (lesson log). The QC
-- still marks attendance, which payroll uses; the self check-in is the
-- second side the QC and the office can compare it with.
-- Also: a learner with their own login can chat with their Teacher and QC
-- in their own learner's thread (the parent, QC and office see it too).

-- ---------------------------------------------------------------- accept
alter table public.class_sessions add column if not exists teacher_accepted_at timestamptz;

create or replace function public.accept_class(p_session_id uuid)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare v_at timestamptz;
begin
  if not exists (select 1 from public.class_sessions cs join public.teams t on t.id = cs.team_id
                 where cs.id = p_session_id and t.teacher_id = auth.uid()) then
    raise exception 'only this class''s Teacher accepts it' using errcode = '42501';
  end if;
  update public.class_sessions set teacher_accepted_at = coalesce(teacher_accepted_at, now())
   where id = p_session_id and status not in ('cancelled', 'rescheduled')
  returning teacher_accepted_at into v_at;
  if v_at is null then
    raise exception 'this class was cancelled or moved' using errcode = '22023';
  end if;
  return v_at;
end $$;

-- ---------------------------------------------------------------- check-ins
-- Who tapped Join class, and when. Written only by check_in().
create table if not exists public.class_checkins (
  session_id uuid not null references public.class_sessions (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null check (role in ('teacher', 'qc', 'learner', 'parent', 'office')),
  first_joined_at timestamptz not null default now(),
  last_joined_at timestamptz not null default now(),
  joins int not null default 1,
  primary key (session_id, user_id)
);
alter table public.class_checkins enable row level security;
create policy "see check-ins of visible classes" on public.class_checkins for select to authenticated
  using (private.can_see_session(session_id));

-- Records that the caller joined the class. Joins from 15 minutes before
-- the start to 30 minutes after the end count; others are ignored.
create or replace function public.check_in(p_session_id uuid)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare
  v_role text;
  v_at timestamptz;
  cs record;
begin
  if not private.can_see_session(p_session_id) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select c.starts_at, c.ends_at, t.teacher_id, t.qc_id, s.user_id as learner_id
    into cs
  from public.class_sessions c
  join public.teams t on t.id = c.team_id
  join public.enrollments e on e.id = c.enrollment_id
  join public.students s on s.id = e.student_id
  where c.id = p_session_id;
  if now() < cs.starts_at - interval '15 minutes' or now() > cs.ends_at + interval '30 minutes' then
    return null;
  end if;
  v_role := case
    when auth.uid() = cs.teacher_id then 'teacher'
    when auth.uid() = cs.qc_id then 'qc'
    when auth.uid() = cs.learner_id then 'learner'
    when private.is_office() then 'office'
    else 'parent' end;
  insert into public.class_checkins (session_id, user_id, role)
  values (p_session_id, auth.uid(), v_role)
  on conflict (session_id, user_id) do update set last_joined_at = now(), joins = public.class_checkins.joins + 1
  returning first_joined_at into v_at;
  return v_at;
end $$;

-- ---------------------------------------------------------------- monitor
-- The office's class monitor also shows the Teacher's accept and both
-- check-ins.
drop function if exists public.class_monitor(timestamptz, timestamptz);
create function public.class_monitor(p_from timestamptz, p_to timestamptz)
returns table (
  session_id uuid, starts_at timestamptz, ends_at timestamptz, status public.session_status, is_assessment boolean,
  student_id uuid, student_name text, course public.course,
  team_id uuid, team_name text, teacher_name text, qc_id uuid, qc_name text,
  meet_url text, meet_url_set_at timestamptz, student_mark public.attendance_mark, teacher_mark public.attendance_mark,
  report_sent_at timestamptz, assessment_sent_at timestamptz,
  teacher_accepted_at timestamptz, teacher_checkin_at timestamptz, student_checkin_at timestamptz
) language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office sees every class' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
         s.id, s.full_name, s.course,
         t.id, t.name, tp.full_name, t.qc_id, qp.full_name,
         cs.meet_url, cs.meet_url_set_at,
         (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student'),
         (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher'),
         dr.sent_at, asm.sent_at,
         cs.teacher_accepted_at,
         (select min(ci.first_joined_at) from public.class_checkins ci where ci.session_id = cs.id and ci.role = 'teacher'),
         (select min(ci.first_joined_at) from public.class_checkins ci where ci.session_id = cs.id and ci.role in ('learner', 'parent'))
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.teams t on t.id = cs.team_id
  left join public.profiles tp on tp.id = t.teacher_id
  left join public.profiles qp on qp.id = t.qc_id
  left join public.daily_reports dr on dr.session_id = cs.id
  left join public.assessments asm on asm.session_id = cs.id
  where cs.starts_at >= p_from and cs.starts_at < p_to
    and cs.status not in ('cancelled', 'rescheduled')
  order by cs.starts_at, t.name;
end $$;

-- ---------------------------------------------------------------- chat with learners
-- A learner sees and writes in their own learner's thread only. The parent,
-- the team's Teacher and QC, and the office are in the same thread, so no
-- adult talks to a child alone.
create or replace function private.can_see_thread(p_thread_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.chat_threads t
    where t.id = p_thread_id
      and (private.is_office()
           or t.family_id = private.my_family_id()
           or (t.student_id is not null and private.can_see_student(t.student_id))))
$$;

drop policy "see thread row" on public.chat_threads;
create policy "see thread row" on public.chat_threads for select to authenticated
  using (private.is_office() or family_id = private.my_family_id()
         or (student_id is not null and private.can_see_student(student_id)));

drop policy "open thread" on public.chat_threads;
create policy "open thread" on public.chat_threads for insert to authenticated
  with check (student_id is not null and private.can_see_student(student_id)
              and family_id = (select s.family_id from public.students s where s.id = student_id)
              and (private.can_see_family(family_id) or student_id = private.my_student_id()));

-- Everyone in a thread except the sender gets a notification: now the
-- learner too, if they have a login.
create or replace function private.notify_chat()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_student text;
begin
  select s.full_name into v_student from public.chat_threads t
  join public.students s on s.id = t.student_id where t.id = new.thread_id;
  perform private.notify(p, 'chat', 'New message about ' || coalesce(v_student, 'your learner'),
                         left(new.body, 120), jsonb_build_object('thread_id', new.thread_id))
  from (
    select f.parent_id as p from public.chat_threads t join public.families f on f.id = t.family_id where t.id = new.thread_id
    union
    select s.user_id from public.chat_threads t join public.students s on s.id = t.student_id
     where t.id = new.thread_id and s.user_id is not null
    union
    select unnest(array[tm.teacher_id, tm.qc_id]) from public.chat_threads t
    join public.enrollments e on e.student_id = t.student_id and e.status in ('active', 'paused')
    join public.teams tm on tm.id = e.team_id where t.id = new.thread_id
  ) people
  where p is not null and p <> new.sender_id;
  return new;
end $$;

create or replace function public.chat_participants(p_thread_id uuid)
returns table (user_id uuid, full_name text, role public.app_role)
language sql stable security definer set search_path = '' as $$
  select p.id, p.full_name, p.role
  from public.profiles p
  where private.can_see_thread(p_thread_id)
    and p.id in (
      select f.parent_id from public.chat_threads t join public.families f on f.id = t.family_id where t.id = p_thread_id
      union
      select s.user_id from public.chat_threads t join public.students s on s.id = t.student_id where t.id = p_thread_id
      union
      select unnest(array[tm.teacher_id, tm.qc_id]) from public.chat_threads t
      join public.enrollments e on e.student_id = t.student_id and e.status in ('active', 'paused')
      join public.teams tm on tm.id = e.team_id where t.id = p_thread_id
      union
      select m.sender_id from public.chat_messages m where m.thread_id = p_thread_id
    )
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.accept_class(uuid)', 'public.check_in(uuid)', 'public.class_monitor(timestamptz, timestamptz)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
grant select on public.class_checkins to authenticated;

-- ===== supabase/migrations/20261222000300_meeting_links.sql =====
-- QC meeting links: Meet rooms a QC makes ahead of time and keeps, and links
-- attached to upcoming classes before they start.
--
-- A link set more than 10 minutes before the class is "prepared": nobody is
-- told yet, and the Teacher, learner and parent see Join class from 10
-- minutes before the start (as with the class reminder). The QC and the
-- office see it at once.

create table public.meeting_rooms (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  label text not null check (length(trim(label)) between 1 and 60),
  url text not null check (url ~ '^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$'),
  created_at timestamptz not null default now(),
  last_used_at timestamptz,
  unique (owner_id, url)
);
alter table public.meeting_rooms enable row level security;
create policy "own meeting rooms" on public.meeting_rooms for all to authenticated
  using (owner_id = auth.uid())
  with check (owner_id = auth.uid() and private.my_role() in ('qc', 'coordinator', 'admin'));
grant select, insert, update, delete on public.meeting_rooms to authenticated;

-- The QC of the class (or office) pastes the Meet link, now or ahead of time.
create or replace function public.set_class_link(p_session_id uuid, p_url text)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_url text := trim(coalesce(p_url, ''));
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then
    raise exception 'no such class' using errcode = 'P0002';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  if auth.uid() is distinct from v_team.qc_id and not private.is_office() then
    raise exception 'only the class''s QC can set the class link' using errcode = '42501';
  end if;
  if v_cs.status not in ('scheduled', 'live') then
    raise exception 'this class is %', v_cs.status using errcode = '22023';
  end if;
  if now() > v_cs.ends_at then
    raise exception 'this class has ended' using errcode = '22023';
  end if;
  if v_url !~* '^https?://' then
    v_url := 'https://' || v_url;
  end if;
  v_url := regexp_replace(v_url, '^http://', 'https://');
  if v_url !~ '^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$' then
    raise exception 'paste a Google Meet link, like https://meet.google.com/abc-defg-hij' using errcode = '22023';
  end if;

  update public.class_sessions
     set meet_url = v_url, meet_url_set_at = now(), meet_url_set_by = auth.uid()
   where id = p_session_id;
  update public.meeting_rooms set last_used_at = now() where owner_id = auth.uid() and url = v_url;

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

-- The QC removes a link (for example, a wrong one prepared ahead).
create or replace function public.clear_class_link(p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.class_sessions cs join public.teams t on t.id = cs.team_id
                 where cs.id = p_session_id and (t.qc_id = auth.uid() or private.is_office())) then
    raise exception 'only the class''s QC can change the class link' using errcode = '42501';
  end if;
  update public.class_sessions set meet_url = null, meet_url_set_at = null, meet_url_set_by = null
   where id = p_session_id;
end $$;

-- Join info: a prepared link reaches the Teacher and family from 10 minutes
-- before the start; the QC and office see it straight away.
create or replace function public.class_join_info(p_session_id uuid)
returns table (session_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz,
               can_join boolean, provider text, meet_url text)
language plpgsql stable security invoker set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_role text;
  v_name text;
  v_paused boolean;
  v_provider text := private.video_provider();
  v_open boolean;
  v_url text;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;   -- RLS: null if not theirs
  if v_cs.id is null then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_role := case
    when auth.uid() = v_team.qc_id then 'qc'
    when auth.uid() = v_team.teacher_id then 'teacher'
    when private.is_office() then 'observer'
    else 'family' end;
  select case when v_role = 'family' then s.full_name else p.full_name end into v_name
  from public.enrollments e join public.students s on s.id = e.student_id, public.profiles p
  where e.id = v_cs.enrollment_id and p.id = auth.uid();
  select e.status = 'paused' into v_paused from public.enrollments e where e.id = v_cs.enrollment_id;

  v_open := v_cs.status in ('scheduled', 'live') and not coalesce(v_paused, false);
  v_url := case when v_open and (v_role in ('qc', 'observer') or now() >= v_cs.starts_at - interval '10 minutes')
                then v_cs.meet_url end;

  return query select v_cs.id, 'session-' || v_cs.id::text, v_role, v_name,
    v_cs.starts_at - interval '10 minutes', v_cs.ends_at,
    v_open and now() <= v_cs.ends_at
      and case when v_provider = 'google_meet' then v_url is not null
               else now() >= v_cs.starts_at - interval '10 minutes' end,
    v_provider,
    v_url;
end $$;

-- A QC's upcoming classes (next days) with any link already attached.
create or replace function public.upcoming_class_links(p_days int default 7)
returns table (session_id uuid, starts_at timestamptz, ends_at timestamptz, student_id uuid, student_name text,
               course public.course, is_assessment boolean, meet_url text)
language sql stable security definer set search_path = '' as $$
  select cs.id, cs.starts_at, cs.ends_at, s.id, s.full_name, s.course, cs.is_assessment, cs.meet_url
  from public.class_sessions cs
  join public.teams t on t.id = cs.team_id
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  where (t.qc_id = auth.uid() or private.is_office())
    and cs.status in ('scheduled', 'live')
    and cs.ends_at > now()
    and cs.starts_at < now() + make_interval(days => least(greatest(p_days, 1), 31))
  order by cs.starts_at
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.set_class_link(uuid, text)', 'public.clear_class_link(uuid)',
    'public.class_join_info(uuid)', 'public.upcoming_class_links(int)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261222000400_learner_app.sql =====
-- The learner's app: homework the learner (or their parent) marks as done.
--
-- The Teacher writes homework in the class remarks (lesson_logs.homework).
-- The learner taps "I've done it"; the Teacher, the QC and the parent are told,
-- and the QC sees it when rating the last homework in the next daily report.

create table public.homework_checks (
  session_id uuid primary key references public.class_sessions (id) on delete cascade,
  done_at timestamptz not null default now(),
  marked_by uuid references public.profiles (id) on delete set null,
  marked_role text not null default 'learner' check (marked_role in ('learner', 'parent')),
  note text check (char_length(note) <= 300)
);
alter table public.homework_checks enable row level security;

-- Whoever can see the class sees whether its homework was done.
create policy "class members see homework checks" on public.homework_checks for select to authenticated
  using (private.can_see_session(session_id));
grant select on public.homework_checks to authenticated;
revoke insert, update, delete on public.homework_checks from authenticated, anon;

-- The learner or their parent marks a class's homework done (or not done).
-- Returns when it was marked done, or null after undoing.
create or replace function public.set_homework_done(p_session_id uuid, p_done boolean, p_note text default null)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare
  v record;
  v_at timestamptz;
  v_who text;
begin
  select c.team_id, s.id as student_id, s.full_name, s.user_id as learner_id, f.parent_id, l.homework
    into v
  from public.class_sessions c
  join public.enrollments e on e.id = c.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  left join public.lesson_logs l on l.session_id = c.id
  where c.id = p_session_id;
  if v.student_id is null or auth.uid() is null or auth.uid() not in (v.learner_id, v.parent_id) then
    raise exception 'only the learner or their parent can mark homework' using errcode = '42501';
  end if;
  if coalesce(trim(v.homework), '') = '' then
    raise exception 'this class has no homework' using errcode = '22023';
  end if;

  if not p_done then
    delete from public.homework_checks where session_id = p_session_id;
    return null;
  end if;

  insert into public.homework_checks (session_id, marked_by, marked_role, note)
  values (p_session_id, auth.uid(), case when auth.uid() = v.learner_id then 'learner' else 'parent' end, nullif(trim(p_note), ''))
  on conflict (session_id) do update
    set done_at = now(), marked_by = auth.uid(), marked_role = excluded.marked_role, note = excluded.note
  returning done_at into v_at;

  v_who := case when auth.uid() = v.learner_id then v.full_name else 'The parent' end;
  perform private.notify_team(v.team_id, 'homework', v.full_name || ' did the homework',
    v_who || ' marked "' || left(v.homework, 80) || '" as done.',
    jsonb_build_object('session_id', p_session_id, 'student_id', v.student_id));
  if auth.uid() = v.learner_id then
    perform private.notify(v.parent_id, 'homework', v.full_name || ' did the homework',
      v.full_name || ' marked "' || left(v.homework, 80) || '" as done.',
      jsonb_build_object('session_id', p_session_id, 'student_id', v.student_id));
  end if;
  return v_at;
end $$;

revoke execute on function public.set_homework_done(uuid, boolean, text) from public, anon;
grant execute on function public.set_homework_done(uuid, boolean, text) to authenticated, service_role;

-- ===== supabase/migrations/20261223000000_learner_record_guard.sql =====
-- B-002: staff and parents can't change who a learner is or which family
-- they belong to.
--
-- The update policy on students lets the parent, the team and the office
-- edit a learner row, with no column limit. This trigger limits the columns
-- for direct writes from the app:
-- * Teacher or QC: only level and course.
-- * Parent: not family_id, gender, category or status (name and age are fine).
-- * Coordinator and Admin: everything.
-- Server functions (security definer, for example save_assessment), the
-- service role and SQL run as the database owner are not limited: the check
-- runs only when the current role is "authenticated".

create or replace function private.guard_learner_fields()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if current_user <> 'authenticated' or private.is_office() then
    return new;
  end if;
  if old.family_id = private.my_family_id() then
    if (new.family_id, new.gender, new.category, new.status)
       is distinct from (old.family_id, old.gender, old.category, old.status) then
      raise exception 'Only the office can change a learner''s family, gender, category or status'
        using errcode = '42501';
    end if;
    return new;
  end if;
  if (to_jsonb(new) - 'level' - 'course') is distinct from (to_jsonb(old) - 'level' - 'course') then
    raise exception 'Teachers and QCs can change only a learner''s level and course' using errcode = '42501';
  end if;
  return new;
end $$;

create trigger students_guard_fields before update on public.students
  for each row execute function private.guard_learner_fields();

-- ===== supabase/migrations/20261223000100_attendance_qc_only.sql =====
-- B-003: only the class's QC or the office writes attendance.
--
-- Payroll reads attendance, so the Teacher must not write their own mark.
-- The team policies allowed any team member to insert or update attendance
-- directly; now the QC marks it through record_attendance / mark_attendance
-- (security definer, checked below) and only the office writes the table.

drop policy "team marks attendance" on public.attendance;
drop policy "team edits attendance" on public.attendance;
create policy "office marks attendance" on public.attendance for insert to authenticated
  with check (private.is_office());
create policy "office edits attendance" on public.attendance for update to authenticated
  using (private.is_office()) with check (private.is_office());

-- The QC of this class, or the office.
create or replace function private.is_class_qc(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs join public.teams t on t.id = cs.team_id
                 where cs.id = p_session_id and t.qc_id = auth.uid())
$$;

create or replace function public.mark_attendance(p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_class_qc(p_session_id) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark, marked_by)
  values (p_session_id, p_attendee, p_mark, auth.uid())
  on conflict (session_id, attendee) do update set mark = excluded.mark, marked_by = excluded.marked_by;
end $$;

create or replace function public.record_attendance(
  p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark,
  p_joined_at timestamptz default null, p_left_at timestamptz default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_class_qc(p_session_id) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  if p_mark in ('absent', 'excused') then
    p_joined_at := null;
    p_left_at := null;
  end if;
  if p_joined_at is not null and p_left_at is not null and p_left_at < p_joined_at then
    raise exception 'left before joining' using errcode = '22023';
  end if;
  insert into public.attendance (session_id, attendee, mark, joined_at, left_at, marked_by)
  values (p_session_id, p_attendee, p_mark, p_joined_at, p_left_at, auth.uid())
  on conflict (session_id, attendee) do update set
    mark = excluded.mark, joined_at = excluded.joined_at, left_at = excluded.left_at, marked_by = excluded.marked_by;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.mark_attendance(uuid, public.attendee_type, public.attendance_mark)',
    'public.record_attendance(uuid, public.attendee_type, public.attendance_mark, timestamptz, timestamptz)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261223000200_class_and_report_writes.sql =====
-- B-004: no direct writes to classes and daily reports by the team.
--
-- The Teacher and QC could update any column of their classes (cancel, move,
-- re-link them) and write daily reports straight into the table, skipping
-- the rules in the RPCs (attendance before the report, notifications). Now
-- only the office writes these tables directly. The team uses the RPCs:
-- accept_class, check_in, set_class_link, clear_class_link (already security
-- definer) and send_daily_report / send_class_report (security definer from
-- here, with the same checks as before).

drop policy "team or office updates session" on public.class_sessions;
create policy "office updates session" on public.class_sessions for update to authenticated
  using (private.is_office()) with check (private.is_office());

drop policy "team writes report" on public.daily_reports;
drop policy "team edits report" on public.daily_reports;
create policy "office writes report" on public.daily_reports for insert to authenticated
  with check (private.is_office());
create policy "office edits report" on public.daily_reports for update to authenticated
  using (private.is_office()) with check (private.is_office());

-- QC sends the daily report. Needs the learner's attendance; closes the class
-- (done, or missed when the learner was absent) and tells the parent.
create or replace function public.send_daily_report(p_session_id uuid, p_qc_notes text, p_minutes_taught int)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_mark public.attendance_mark;
  v_parent uuid;
  v_student text;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC can send the report' using errcode = '42501';
  end if;
  select mark into v_mark from public.attendance where session_id = p_session_id and attendee = 'student';
  if v_mark is null then
    raise exception 'mark the learner''s attendance first' using errcode = '22023';
  end if;

  insert into public.daily_reports (session_id, qc_notes, minutes_taught, sent_at)
  values (p_session_id, nullif(trim(p_qc_notes), ''), p_minutes_taught, now())
  on conflict (session_id) do update set
    qc_notes = excluded.qc_notes, minutes_taught = excluded.minutes_taught, sent_at = now();

  update public.class_sessions
     set status = case when v_mark = 'absent' then 'missed'::public.session_status else 'done'::public.session_status end
   where id = p_session_id;

  select f.parent_id, s.full_name into v_parent, v_student
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where cs.id = p_session_id;
  perform private.notify(v_parent, 'daily_report', 'Daily report for ' || v_student,
                         'Today''s class report is ready.', jsonb_build_object('session_id', p_session_id));
end $$;

create or replace function public.send_class_report(
  p_session_id uuid, p_qc_notes text, p_minutes_taught int,
  p_recitation int default null, p_tajweed int default null, p_focus int default null,
  p_homework_status text default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.send_daily_report(p_session_id, p_qc_notes, p_minutes_taught);
  update public.daily_reports
     set recitation = p_recitation, tajweed = p_tajweed, focus = p_focus, homework_status = p_homework_status
   where session_id = p_session_id;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.send_daily_report(uuid, text, int)',
    'public.send_class_report(uuid, text, int, int, int, int, text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261223000300_team_gender_guard.sql =====
-- B-005: a learner who asked for a female Teacher or QC never gets a male
-- one, whoever changes the team and however.
--
-- admin_update_team checked the Teacher only, and a Coordinator could update
-- teams directly with no check at all. This trigger checks every change of a
-- team's Teacher or QC against each learner on the team (active, paused or
-- held for the team), so the RPC and direct updates are both covered.

create or replace function private.guard_team_genders()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.teacher_id is distinct from old.teacher_id
     and (select gender from public.staff_profiles where user_id = new.teacher_id) is distinct from 'female'
     and exists (select 1 from public.enrollments e
                 where e.team_id = new.id and e.status in ('awaiting_team', 'active', 'paused')
                   and e.teacher_gender = 'female') then
    raise exception 'A learner on this team asked for a female Teacher.' using errcode = '22023';
  end if;
  if new.qc_id is distinct from old.qc_id
     and (select gender from public.staff_profiles where user_id = new.qc_id) is distinct from 'female'
     and exists (select 1 from public.enrollments e
                 where e.team_id = new.id and e.status in ('awaiting_team', 'active', 'paused')
                   and e.qc_gender = 'female') then
    raise exception 'A learner on this team asked for a female QC.' using errcode = '22023';
  end if;
  return new;
end $$;

create trigger teams_guard_genders before update of teacher_id, qc_id on public.teams
  for each row execute function private.guard_team_genders();

-- Change who teaches a team. Classes follow the team, so every learner on it
-- gets the new Teacher or QC from the next class. The female-staff check is
-- the trigger above (same message for the app).
create or replace function public.admin_update_team(p_team_id uuid, p_name text, p_teacher_id uuid, p_qc_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if p_teacher_id = p_qc_id then
    raise exception 'the Teacher and the QC must be two different people' using errcode = '22023';
  end if;
  if (select role from public.profiles where id = p_teacher_id) is distinct from 'teacher' then
    raise exception 'pick a Quran Teacher as the teacher' using errcode = '22023';
  end if;
  if (select role from public.profiles where id = p_qc_id) is distinct from 'qc' then
    raise exception 'pick a QC as the QC' using errcode = '22023';
  end if;
  update public.teams set name = coalesce(nullif(trim(p_name), ''), name), teacher_id = p_teacher_id, qc_id = p_qc_id
   where id = p_team_id;
  if not found then
    raise exception 'no such team' using errcode = 'P0002';
  end if;
end $$;

revoke execute on function public.admin_update_team(uuid, text, uuid, uuid) from public, anon;
grant execute on function public.admin_update_team(uuid, text, uuid, uuid) to authenticated, service_role;

-- ===== supabase/migrations/20261223000400_complaint_access.sql =====
-- B-006: complaints go only through the RPCs; a QC can't see or close
-- complaints about herself.
--
-- * Parents and staff no longer insert requests directly (raise_complaint,
--   cancel_class and the other RPCs do it, with the level, deadline and
--   notifications). Only the office inserts or updates requests directly.
-- * A QC never sees a complaint about the QC (category 'qc'), nor its
--   timeline. On complaints she can see, staff-only notes are shown to her
--   only while the complaint is at level 1 (hers); from level 2 they are for
--   the office. The Teacher and the family see public events only.
-- * request_action and handle_request refuse a QC on a complaint about the QC
--   or above level 1.

drop policy "parent or staff raises request" on public.requests;
create policy "office raises request" on public.requests for insert to authenticated
  with check (private.is_office());

drop policy "staff handles request" on public.requests;
create policy "office handles request" on public.requests for update to authenticated
  using (private.is_office()) with check (private.is_office());

drop policy "see requests" on public.requests;
create policy "see requests" on public.requests for select to authenticated
  using (private.can_see_family(family_id)
         and not (category = 'qc' and private.my_role() = 'qc'));

drop policy "see request timeline" on public.request_events;
create policy "see request timeline" on public.request_events for select to authenticated
  using (exists (select 1 from public.requests r
                 where r.id = request_id and private.can_see_family(r.family_id)
                   and not (r.category = 'qc' and private.my_role() = 'qc')
                   and (public or private.is_office()
                        or (private.my_role() = 'qc' and r.level = 1))));

-- Whether the caller (QC or office) may work this request.
create or replace function private.can_handle_request(r public.requests)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or (private.my_role() = 'qc' and private.can_see_family(r.family_id)
          and r.category <> 'qc' and r.level = 1)
$$;

-- One action on a complaint by QC, Coordinator or Admin:
--   acknowledge, reply (family sees it), note (staff only), priority,
--   escalate (reason needed), resolve or reject (answer needed).
-- A QC acts only on level-1 complaints that are not about the QC.
create or replace function public.request_action(p_request_id uuid, p_action text, p_note text default null,
                                                 p_priority text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r public.requests;
  v_rank int := case private.my_role() when 'qc' then 1 when 'coordinator' then 2 when 'admin' then 3 else 0 end;
  v_note text := nullif(trim(p_note), '');
begin
  select * into r from public.requests where id = p_request_id for update;
  if not found or v_rank = 0 or not private.can_see_family(r.family_id) then
    raise exception 'only QC or office staff handle complaints' using errcode = '42501';
  end if;
  if not private.can_handle_request(r) then
    raise exception 'this complaint is with the % now', case when r.level = 3 then 'Admin' else 'Coordinator' end
      using errcode = '42501';
  end if;
  if r.status in ('resolved', 'rejected') then
    raise exception 'this complaint is closed' using errcode = '22023';
  end if;
  if p_action in ('resolve', 'reject', 'escalate', 'priority', 'acknowledge') and v_rank < r.level then
    raise exception 'this complaint is with the % now', case r.level when 2 then 'Coordinator' else 'Admin' end
      using errcode = '42501';
  end if;

  case p_action
  when 'acknowledge' then
    update public.requests set status = 'in_progress', acknowledged_at = coalesce(acknowledged_at, now()), handled_by = auth.uid()
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), 'acknowledged', coalesce(v_note, 'We have received your complaint and are looking into it.'), true);
    perform private.notify_family(r.id, 'We are looking into it', coalesce(v_note, 'We have received your complaint.'));
  when 'reply' then
    if v_note is null then raise exception 'write a reply' using errcode = '22023'; end if;
    update public.requests set status = case when status = 'open' then 'in_progress' else status end,
                               acknowledged_at = coalesce(acknowledged_at, now())
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public) values (r.id, auth.uid(), 'replied', v_note, true);
    perform private.notify_family(r.id, 'Reply about your complaint', v_note);
  when 'note' then
    if v_note is null then raise exception 'write a note' using errcode = '22023'; end if;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'note', v_note);
  when 'priority' then
    if p_priority not in ('low', 'normal', 'high', 'urgent') then
      raise exception 'priority is low, normal, high or urgent' using errcode = '22023';
    end if;
    update public.requests set priority = p_priority, due_at = private.complaint_due(p_priority) where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'priority', p_priority);
  when 'escalate' then
    if v_note is null then raise exception 'say why it needs escalating' using errcode = '22023'; end if;
    if r.level >= 3 then raise exception 'already with the Admin' using errcode = '22023'; end if;
    update public.requests set level = r.level + 1, status = 'escalated', due_at = private.complaint_due(r.priority)
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'escalated', v_note);
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), 'escalated', 'Passed to our senior team.', true);
    perform private.notify_level(r.id, r.level + 1, 'Complaint escalated to you', v_note);
  when 'resolve', 'reject' then
    if v_note is null then raise exception 'write the answer for the family' using errcode = '22023'; end if;
    update public.requests
       set status = case when p_action = 'resolve' then 'resolved'::public.request_status else 'rejected'::public.request_status end,
           resolution = v_note, resolved_at = now(), handled_by = auth.uid(),
           acknowledged_at = coalesce(acknowledged_at, now())
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), case when p_action = 'resolve' then 'resolved' else 'rejected' end, v_note, true);
    perform private.notify_family(r.id, case when p_action = 'resolve' then 'Complaint resolved' else 'About your complaint' end, v_note);
  else
    raise exception 'unknown action %', p_action using errcode = '22023';
  end case;
end $$;

-- QC, Coordinator or Admin resolves, rejects or escalates a request. Now
-- security definer (the QC no longer updates requests directly), with the
-- same rule as request_action.
create or replace function public.handle_request(p_request_id uuid, p_status public.request_status, p_resolution text)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.requests; v_parent uuid;
begin
  if private.my_role() is null or private.my_role() not in ('qc', 'coordinator', 'admin') then
    raise exception 'only QC or office staff handle requests' using errcode = '42501';
  end if;
  select * into r from public.requests where id = p_request_id for update;
  if not found then
    raise exception 'request not found' using errcode = 'P0002';
  end if;
  if not private.can_handle_request(r) then
    raise exception 'only the office handles this request' using errcode = '42501';
  end if;
  update public.requests
     set status = p_status, resolution = nullif(trim(p_resolution), ''), handled_by = auth.uid(),
         resolved_at = case when p_status in ('resolved', 'rejected') then now() end
   where id = p_request_id;
  select f.parent_id into v_parent from public.families f where f.id = r.family_id;
  perform private.notify(v_parent, 'request_update', 'Update on your request', coalesce(p_resolution, p_status::text),
                         jsonb_build_object('request_id', p_request_id));
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.request_action(uuid, text, text, text)',
    'public.handle_request(uuid, public.request_status, text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function private.can_handle_request(public.requests) from public, anon;
grant execute on function private.can_handle_request(public.requests) to authenticated, service_role;

-- ===== supabase/migrations/20261223000500_report_and_link_reads.sql =====
-- B-007: families and learners can't read unsent reports or early Meet links.
--
-- * lesson_logs (the Teacher's remarks and mistakes) reach the family and
--   the learner only once the QC has sent that class's daily report. The
--   class_reports view shows them a class only once its report is sent.
-- * Draft monthly reports are hidden from learners too (the old rule only
--   named parents).
-- * class_sessions.meet_url is no longer readable from the table by anyone
--   signed in. Everyone gets the link through class_join_info, which keeps
--   the Join class rule: the QC and the office at once, the Teacher and the
--   family from 10 minutes before the start, and never for a paused family.
--   The QC also reads it through upcoming_class_links and last_class_link,
--   the office through class_monitor. A new column on class_sessions must be
--   granted to authenticated explicitly (see the grant below).

-- ---------------------------------------------------------------- lesson logs
drop policy "see lesson log" on public.lesson_logs;
create policy "see lesson log" on public.lesson_logs for select to authenticated
  using (private.works_session(session_id)
         or (private.can_see_session(session_id)
             and exists (select 1 from public.daily_reports d
                         where d.session_id = lesson_logs.session_id and d.sent_at is not null)));

create or replace view public.class_reports with (security_invoker = true) as
select cs.id as session_id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
       s.id as student_id, s.full_name as student_name, s.course,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_mark,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher') as teacher_mark,
       ll.lesson, ll.from_ref, ll.to_ref, ll.mistakes, ll.homework, ll.teacher_notes,
       dr.qc_notes, dr.minutes_taught, dr.sent_at, dr.read_at,
       (select a.joined_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_joined_at,
       (select a.left_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_left_at,
       dr.recitation, dr.tajweed, dr.focus, dr.homework_status,
       cs.team_id,
       (select p.full_name from public.teams t join public.profiles p on p.id = t.teacher_id where t.id = cs.team_id) as teacher_name,
       (select p.full_name from public.teams t join public.profiles p on p.id = t.qc_id where t.id = cs.team_id) as qc_name
from public.class_sessions cs
join public.enrollments e on e.id = cs.enrollment_id
join public.students s on s.id = e.student_id
left join public.lesson_logs ll on ll.session_id = cs.id
left join public.daily_reports dr on dr.session_id = cs.id
-- The team and the office see every class; the family only sent reports.
where dr.sent_at is not null or private.works_session(cs.id);

-- ---------------------------------------------------------------- monthly reports
drop policy "see sent monthly report" on public.monthly_reports;
create policy "see sent monthly report" on public.monthly_reports for select to authenticated
  using (private.can_see_student(student_id)
         and (sent_at is not null or private.my_role() not in ('parent', 'learner')));

-- ---------------------------------------------------------------- Meet links
revoke select on public.class_sessions from anon, authenticated;
do $$
declare c text;
begin
  for c in select column_name from information_schema.columns
           where table_schema = 'public' and table_name = 'class_sessions' and column_name <> 'meet_url' loop
    execute format('grant select (%I) on public.class_sessions to authenticated', c);
  end loop;
end $$;

-- Join info: a prepared link reaches the Teacher and family from 10 minutes
-- before the start; the QC and office see it straight away. Security definer
-- now (the link is not readable from the table), so it checks who may see
-- the class itself.
create or replace function public.class_join_info(p_session_id uuid)
returns table (session_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz,
               can_join boolean, provider text, meet_url text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_role text;
  v_name text;
  v_paused boolean;
  v_provider text := private.video_provider();
  v_open boolean;
  v_url text;
begin
  if not private.can_see_session(p_session_id) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_role := case
    when auth.uid() = v_team.qc_id then 'qc'
    when auth.uid() = v_team.teacher_id then 'teacher'
    when private.is_office() then 'observer'
    else 'family' end;
  select case when v_role = 'family' then s.full_name else p.full_name end into v_name
  from public.enrollments e join public.students s on s.id = e.student_id, public.profiles p
  where e.id = v_cs.enrollment_id and p.id = auth.uid();
  select e.status = 'paused' into v_paused from public.enrollments e where e.id = v_cs.enrollment_id;

  v_open := v_cs.status in ('scheduled', 'live') and not coalesce(v_paused, false);
  v_url := case when v_open and (v_role in ('qc', 'observer') or now() >= v_cs.starts_at - interval '10 minutes')
                then v_cs.meet_url end;

  return query select v_cs.id, 'session-' || v_cs.id::text, v_role, v_name,
    v_cs.starts_at - interval '10 minutes', v_cs.ends_at,
    v_open and now() <= v_cs.ends_at
      and case when v_provider = 'google_meet' then v_url is not null
               else now() >= v_cs.starts_at - interval '10 minutes' end,
    v_provider,
    v_url;
end $$;

-- The link this team used last, so the QC can reuse one Meet room. For the
-- class's QC and the office only.
create or replace function public.last_class_link(p_session_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_class_qc(p_session_id) then
    return null;
  end if;
  return (select cs.meet_url from public.class_sessions cs
          where cs.team_id = (select team_id from public.class_sessions where id = p_session_id)
            and cs.meet_url is not null and cs.id <> p_session_id
          order by cs.meet_url_set_at desc nulls last
          limit 1);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.class_join_info(uuid)', 'public.last_class_link(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261230000000_reader_role.sql =====
-- B-069: free "Read" accounts (Quran and Adhkar). A new enum value cannot be
-- used in the transaction that adds it, so it has its own migration.
alter type public.app_role add value if not exists 'reader';

-- ===== supabase/migrations/20261230000100_reader.sql =====
-- B-069: the free "Read" side. Anyone can sign up for a free reading account
-- (role `reader`) to read the Quran and Adhkar, keep bookmarks and carry on
-- where they stopped. A reader sees no family, class or staff data. "Learn
-- with a teacher" turns the account into a parent account (become_parent),
-- keeping their bookmarks and reading place, and runs the normal onboarding.
--
-- The Quran and Adhkar text ships inside the app (app/assets/quran,
-- app/assets/adhkar); only each person's bookmarks and place are stored here.
--
-- Switches (app_settings), until the Modules system (B-068) replaces them:
--   read_quran_enabled, read_adhkar_enabled  reading the Quran / the Adhkar
--   quran_audio_enabled                      listening to recitations
--   tasbeeh_enabled                          the tasbeeh counter
--   content_reviewed_by, content_reviewed_at who checked the text, and when
--   quran_audio_sources                      the reciters: [{id, name, url_pattern}]
-- All are off by default. The Quran, Adhkar and audio switches cannot be
-- turned on until a qualified Teacher's name is recorded in
-- content_reviewed_by (set_content_review). The tasbeeh counter has no
-- religious text (transliterated labels only), so it needs no review. The
-- app's demo mode has no server and shows everything.
--
-- url_pattern placeholders: {sss} surah as 3 digits, {aaa} ayah as 3 digits,
-- {surah}, {ayah}, and {n} the ayah's number in the whole Quran (1-6236).
-- The seeded reciters stream from everyayah.com; its terms of use must be
-- confirmed by the academy before launch (see app/assets/quran/SOURCE.md).

-- ---------------------------------------------------------------- settings
insert into public.app_settings (key, value) values
  ('read_quran_enabled', 'false'),
  ('read_adhkar_enabled', 'false'),
  ('quran_audio_enabled', 'false'),
  ('tasbeeh_enabled', 'false'),
  ('quran_audio_sources', '[
     {"id": "alafasy", "name": "Mishary Rashid Alafasy", "url_pattern": "https://everyayah.com/data/Alafasy_128kbps/{sss}{aaa}.mp3"},
     {"id": "husary", "name": "Mahmoud Khalil Al-Husary", "url_pattern": "https://everyayah.com/data/Husary_128kbps/{sss}{aaa}.mp3"},
     {"id": "abdulbasit", "name": "Abdul Basit Abdus Samad (Murattal)", "url_pattern": "https://everyayah.com/data/Abdul_Basit_Murattal_192kbps/{sss}{aaa}.mp3"}
   ]'),
  ('content_reviewed_by', '""'),
  ('content_reviewed_at', '""')
on conflict (key) do nothing;

create or replace function private.read_content_reviewed()
returns boolean language sql stable security definer set search_path = '' as $$
  select nullif(trim((select value #>> '{}' from public.app_settings where key = 'content_reviewed_by')), '') is not null
$$;

-- Is this part of the Read side on? p_part is 'quran' or 'adhkar'.
create or replace function private.read_side_on(p_part text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.read_content_reviewed()
     and coalesce((select (value #>> '{}') = 'true' from public.app_settings
                   where key = 'read_' || p_part || '_enabled'), false)
$$;

-- Switches that show religious text or recitation, so need the review.
create or replace function private.is_reviewed_switch(p_key text)
returns boolean language sql immutable set search_path = '' as $$
  select p_key in ('read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled')
$$;

-- A switch stays off until the text has been reviewed.
create or replace function private.guard_read_switches()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if private.is_reviewed_switch(new.key)
     and (new.value #>> '{}') = 'true'
     and not private.read_content_reviewed() then
    raise exception 'a qualified Teacher must review the Quran and Adhkar text before the Read side is turned on'
      using errcode = 'P0001';
  end if;
  if new.key = 'quran_audio_sources' and (
       jsonb_typeof(new.value) <> 'array'
       or exists (select 1 from jsonb_array_elements(new.value) r
                  where jsonb_typeof(r) <> 'object'
                     or coalesce(r ->> 'id', '') = '' or coalesce(r ->> 'name', '') = ''
                     or coalesce(r ->> 'url_pattern', '') !~ '^https://[^ ]+$')) then
    raise exception 'each reciter needs an id, a name and an https url_pattern' using errcode = '22023';
  end if;
  return new;
end $$;

create trigger app_settings_read_switches
  before insert or update on public.app_settings
  for each row execute function private.guard_read_switches();

-- Admin records who reviewed the text (empty clears it and turns the
-- reviewed switches off).
create or replace function public.set_content_review(p_reviewed_by text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_name text := nullif(trim(coalesce(p_reviewed_by, '')), '');
begin
  if not private.is_admin() then
    raise exception 'only an admin can record the content review' using errcode = '42501';
  end if;
  if v_name is null then
    update public.app_settings set value = 'false', updated_at = now()
     where private.is_reviewed_switch(key);
  end if;
  insert into public.app_settings (key, value, updated_at) values
    ('content_reviewed_by', to_jsonb(coalesce(v_name, '')), now()),
    ('content_reviewed_at', to_jsonb(case when v_name is null then '' else to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') end), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
end $$;

-- ---------------------------------------------------------------- sign-up
-- A sign-up that asks for a reading account (account_type = reader in the
-- sign-up data) becomes a reader; every other sign-up is still a parent.
-- Staff roles are still given only by an Admin.
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''),
          case when new.raw_user_meta_data ->> 'account_type' = 'reader'
               then 'reader'::public.app_role else 'parent'::public.app_role end);
  return new;
end $$;

-- "Learn with a teacher": a reader becomes a parent, once. Their bookmarks
-- and reading place stay (they belong to the same login).
create or replace function public.become_parent()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or private.my_role() is distinct from 'reader' then
    raise exception 'only a free reading account can become a parent account' using errcode = '42501';
  end if;
  update public.profiles set role = 'parent' where id = auth.uid();
end $$;

-- ---------------------------------------------------------------- reading data
-- Ayahs in each surah (Tanzil Quran Metadata 1.0, 6236 in all).
create or replace function private.surah_ayahs(p_surah int)
returns int language sql immutable set search_path = '' as $$
  select (array[7,286,200,176,120,165,206,75,129,109,123,111,43,52,99,128,111,110,98,135,112,78,118,64,77,227,93,88,69,60,
                34,30,73,54,45,83,182,88,75,85,54,53,89,59,37,35,38,29,18,45,60,49,62,55,78,96,29,22,24,13,14,11,11,18,12,12,
                30,52,52,44,28,28,20,56,40,31,50,40,46,42,29,19,36,25,22,17,19,26,30,20,15,21,11,8,8,19,5,8,8,11,11,8,3,9,5,
                4,7,3,6,3,5,4,5,6])[p_surah]
$$;

create table public.reader_bookmarks (
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  surah int not null check (surah between 1 and 114),
  ayah int not null,
  created_at timestamptz not null default now(),
  primary key (user_id, surah, ayah),
  check (ayah between 1 and private.surah_ayahs(surah))
);

create table public.reader_progress (
  user_id uuid primary key references public.profiles (id) on delete cascade default auth.uid(),
  surah int not null check (surah between 1 and 114),
  ayah int not null,
  updated_at timestamptz not null default now(),
  check (ayah between 1 and private.surah_ayahs(surah))
);

alter table public.reader_bookmarks enable row level security;
alter table public.reader_progress enable row level security;

revoke all on public.reader_bookmarks, public.reader_progress from anon;
grant select, insert, update, delete on public.reader_bookmarks, public.reader_progress to authenticated;

-- Each person sees and changes only their own. Saving needs the Quran part on.
create policy "own bookmarks" on public.reader_bookmarks for select to authenticated
  using (user_id = auth.uid());
create policy "add own bookmark" on public.reader_bookmarks for insert to authenticated
  with check (user_id = auth.uid() and private.read_side_on('quran'));
create policy "remove own bookmark" on public.reader_bookmarks for delete to authenticated
  using (user_id = auth.uid());

create policy "own place" on public.reader_progress for select to authenticated
  using (user_id = auth.uid());
create policy "save own place" on public.reader_progress for insert to authenticated
  with check (user_id = auth.uid() and private.read_side_on('quran'));
create policy "move own place" on public.reader_progress for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and private.read_side_on('quran'));

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array['public.become_parent()', 'public.set_content_review(text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261231000100_donations.sql =====
-- Donations (B-070).
-- Anyone signed in except learners (children) can give to a cause the Admin
-- set up: one-off or monthly, through Stripe Checkout. The app never sets a
-- donation's status: start_donation() makes a 'pending' row, and only the
-- stripe_donation_* functions (service role, called by stripe-webhook) mark
-- it paid, failed or refunded.
--
-- Settings (app_settings, Admin only, through admin_set_donation_settings):
--   donations_enabled         false until the Admin turns donations on
--   donations_zakat_enabled   Zakat causes are shown only when this is true
--   donations_zakat_policy    ... and a policy text is written
--   charity_number            Gift Aid and "tax receipt" wording only when set
-- Zakat gifts carry fund = 'zakat' and are totalled apart from general gifts.
-- This gate moves to the Modules system (B-068) later; private.donations_on()
-- is the one place to change.

insert into public.app_settings (key, value) values
  ('donations_enabled', 'false'),
  ('donations_zakat_enabled', 'false'),
  ('donations_zakat_policy', '""'),
  ('charity_number', '""')
on conflict (key) do nothing;

-- ---------------------------------------------------------------- helpers
create or replace function private.setting_text(p_key text)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select value #>> '{}' from public.app_settings where key = p_key), '')
$$;

create or replace function private.donations_on()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.setting_text('donations_enabled') = 'true', false)
$$;

-- Zakat needs the switch and a written policy.
create or replace function private.zakat_on()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.donations_on()
     and private.setting_text('donations_zakat_enabled') = 'true'
     and length(trim(private.setting_text('donations_zakat_policy'))) > 0
$$;

-- ---------------------------------------------------------------- tables
create table public.donation_causes (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 80),
  description text not null default '' check (length(description) <= 1000),
  target_cents int check (target_cents is null or target_cents > 0),
  currency public.currency,
  is_zakat boolean not null default false,
  active boolean not null default true,
  sort int not null default 0,
  created_at timestamptz not null default now(),
  constraint donation_causes_target_currency check (target_cents is null or currency is not null)
);

create sequence public.donation_receipt_seq;

create table public.donations (
  id uuid primary key default gen_random_uuid(),
  -- Kept when the account is deleted: the academy must keep money records.
  donor_id uuid references public.profiles (id) on delete set null,
  donor_name text not null default '',
  cause_id uuid not null references public.donation_causes (id),
  fund text not null check (fund in ('general', 'zakat')),
  amount_cents int not null check (amount_cents between 100 and 1000000),
  currency public.currency not null,
  recurring boolean not null default false,
  anonymous boolean not null default false,
  message text check (message is null or length(message) <= 500),
  gift_aid boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'paid', 'failed', 'refunded')),
  -- For a monthly gift, each later month is a new row with the same
  -- subscription and parent_id = the first gift.
  parent_id uuid references public.donations (id),
  stripe_session_id text unique,
  stripe_subscription_id text,
  stripe_invoice_id text unique,
  stripe_payment_intent text,
  monthly_ended_at timestamptz,
  receipt_no text unique,
  paid_at timestamptz,
  created_at timestamptz not null default now()
);
create index donations_donor_idx on public.donations (donor_id, created_at desc);
create index donations_cause_idx on public.donations (cause_id);
create index donations_parent_idx on public.donations (parent_id);
create index donations_subscription_idx on public.donations (stripe_subscription_id);

alter table public.donation_causes enable row level security;
alter table public.donations enable row level security;

-- Causes: donors see active ones while donations are on (Zakat ones only
-- with the Zakat policy); the Admin sees all. Writes only through RPCs.
create policy "see causes" on public.donation_causes for select to authenticated
  using (private.is_admin()
         or (active and private.donations_on() and (not is_zakat or private.zakat_on())));

-- Donations: each donor sees their own; the Admin sees all. No direct writes.
create policy "donor or admin sees donations" on public.donations for select to authenticated
  using (donor_id = (select auth.uid()) or private.is_admin());

revoke insert, update, delete on public.donation_causes from anon, authenticated;
revoke insert, update, delete on public.donations from anon, authenticated;
revoke all on public.donation_causes, public.donations from anon;

-- ---------------------------------------------------------------- settings
create or replace function public.donation_settings()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'enabled', private.donations_on(),
    'zakat_enabled', private.zakat_on(),
    'zakat_policy', case when private.zakat_on() or private.is_admin()
                         then private.setting_text('donations_zakat_policy') else '' end,
    'zakat_switch', private.setting_text('donations_zakat_enabled') = 'true',
    'charity_number', private.setting_text('charity_number'))
$$;

create or replace function public.admin_set_donation_settings(
  p_enabled boolean, p_zakat_enabled boolean, p_zakat_policy text, p_charity_number text
) returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin changes donation settings' using errcode = '42501';
  end if;
  if coalesce(p_zakat_enabled, false) and length(trim(coalesce(p_zakat_policy, ''))) = 0 then
    raise exception 'Write the Zakat policy before accepting Zakat' using errcode = '22023';
  end if;
  insert into public.app_settings (key, value, updated_at) values
    ('donations_enabled', to_jsonb(coalesce(p_enabled, false)), now()),
    ('donations_zakat_enabled', to_jsonb(coalesce(p_zakat_enabled, false)), now()),
    ('donations_zakat_policy', to_jsonb(trim(coalesce(p_zakat_policy, ''))), now()),
    ('charity_number', to_jsonb(trim(coalesce(p_charity_number, ''))), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
  return public.donation_settings();
end $$;

-- ---------------------------------------------------------------- causes (Admin)
create or replace function public.admin_save_cause(
  p_id uuid, p_name text, p_description text, p_target_cents int, p_currency text,
  p_is_zakat boolean, p_active boolean, p_sort int
) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not private.is_admin() then
    raise exception 'Only the Admin manages causes' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_name, ''))) = 0 then
    raise exception 'Give the cause a name' using errcode = '22023';
  end if;
  if p_target_cents is not null and p_currency is null then
    raise exception 'A target needs a currency' using errcode = '22023';
  end if;
  if p_id is null then
    insert into public.donation_causes (name, description, target_cents, currency, is_zakat, active, sort)
    values (trim(p_name), coalesce(p_description, ''), p_target_cents, p_currency::public.currency,
            coalesce(p_is_zakat, false), coalesce(p_active, true), coalesce(p_sort, 0))
    returning id into v_id;
  else
    -- A cause's fund can't change once money was given to it.
    if exists (select 1 from public.donation_causes c where c.id = p_id and c.is_zakat <> coalesce(p_is_zakat, false))
       and exists (select 1 from public.donations d where d.cause_id = p_id) then
      raise exception 'This cause already has gifts; make a new cause instead of changing Zakat' using errcode = '22023';
    end if;
    update public.donation_causes set
      name = trim(p_name), description = coalesce(p_description, ''), target_cents = p_target_cents,
      currency = p_currency::public.currency, is_zakat = coalesce(p_is_zakat, false),
      active = coalesce(p_active, true), sort = coalesce(p_sort, 0)
    where id = p_id returning id into v_id;
    if v_id is null then
      raise exception 'No such cause' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end $$;

-- Money raised toward each visible cause, in the cause's target currency.
create or replace function public.donation_cause_progress()
returns table (cause_id uuid, raised_cents bigint, gifts bigint)
language sql stable security definer set search_path = '' as $$
  select c.id,
         coalesce(sum(d.amount_cents) filter (where d.currency = c.currency), 0),
         count(d.id)
  from public.donation_causes c
  left join public.donations d on d.cause_id = c.id and d.status = 'paid'
  where private.is_admin()
     or (c.active and private.donations_on() and (not c.is_zakat or private.zakat_on()))
  group by c.id
$$;

-- ---------------------------------------------------------------- giving
-- Makes the pending gift the create-donation Edge Function charges. Runs as
-- the donor, so every rule here applies to them.
create or replace function public.start_donation(
  p_cause_id uuid, p_amount_cents int, p_currency text, p_recurring boolean,
  p_anonymous boolean default false, p_message text default null, p_gift_aid boolean default false
) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_cause public.donation_causes; v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not private.donations_on() then
    raise exception 'Donations are turned off' using errcode = '42501';
  end if;
  if private.my_role() = 'learner' then
    raise exception 'Ask a parent to give' using errcode = '42501';
  end if;
  select * into v_cause from public.donation_causes where id = p_cause_id and active;
  if v_cause.id is null or (v_cause.is_zakat and not private.zakat_on()) then
    raise exception 'This cause is not open for gifts' using errcode = '22023';
  end if;
  if p_amount_cents is null or p_amount_cents < 100 or p_amount_cents > 1000000 then
    raise exception 'Give between 1 and 10,000' using errcode = '22023';
  end if;
  if p_currency is null or p_currency not in ('GBP', 'EUR', 'USD', 'CAD') then
    raise exception 'Choose a currency' using errcode = '22023';
  end if;
  if length(coalesce(p_message, '')) > 500 then
    raise exception 'Keep the message under 500 letters' using errcode = '22023';
  end if;
  insert into public.donations (donor_id, donor_name, cause_id, fund, amount_cents, currency, recurring,
                                anonymous, message, gift_aid)
  values (auth.uid(), coalesce((select full_name from public.profiles where id = auth.uid()), ''),
          v_cause.id, case when v_cause.is_zakat then 'zakat' else 'general' end, p_amount_cents,
          p_currency::public.currency, coalesce(p_recurring, false), coalesce(p_anonymous, false),
          nullif(trim(coalesce(p_message, '')), ''),
          -- Gift Aid only exists with a charity number, and only in pounds.
          coalesce(p_gift_aid, false) and p_currency = 'GBP' and length(private.setting_text('charity_number')) > 0)
  returning id into v_id;
  return v_id;
end $$;

-- Admin report: paid totals by month, fund and cause. Zakat is its own fund.
create or replace view public.donation_totals with (security_invoker = true) as
select date_trunc('month', d.paid_at)::date as month, d.fund, d.cause_id, c.name as cause_name, d.currency,
       sum(d.amount_cents)::bigint as total_cents, count(*)::int as gifts
from public.donations d
join public.donation_causes c on c.id = d.cause_id
where d.status = 'paid' and private.is_admin()
group by 1, 2, 3, 4, 5;

-- ---------------------------------------------------------------- Stripe (service role only)
create or replace function private.next_receipt_no()
returns text language sql security definer set search_path = '' as $$
  select 'RD-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.donation_receipt_seq')::text, 6, '0')
$$;

create or replace function public.stripe_donation_session(p_donation_id uuid, p_session_id text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.donations set stripe_session_id = p_session_id
   where id = p_donation_id and status = 'pending';
end $$;

-- Checkout finished: the first (or only) gift is paid.
create or replace function public.stripe_donation_completed(
  p_donation_id uuid, p_session_id text, p_subscription_id text, p_payment_intent text,
  p_amount_cents int, p_currency text
) returns void language plpgsql security definer set search_path = '' as $$
declare v public.donations;
begin
  update public.donations set
    status = 'paid', paid_at = now(), receipt_no = private.next_receipt_no(),
    stripe_session_id = coalesce(p_session_id, stripe_session_id),
    stripe_subscription_id = coalesce(p_subscription_id, stripe_subscription_id),
    stripe_payment_intent = coalesce(p_payment_intent, stripe_payment_intent),
    -- What Stripe actually took is the record.
    amount_cents = coalesce(p_amount_cents, amount_cents),
    currency = coalesce(upper(p_currency)::public.currency, currency)
  where id = p_donation_id and status in ('pending', 'failed')
  returning * into v;
  if v.id is null then
    if not exists (select 1 from public.donations where id = p_donation_id) then
      raise exception 'unknown donation %', p_donation_id using errcode = 'P0002';
    end if;
    return; -- already paid: Stripe sent the event twice
  end if;
  if v.donor_id is not null then
    perform private.notify(v.donor_id, 'donation', 'Thank you for your gift',
      'Your receipt is in Account, My donations.', jsonb_build_object('donation_id', v.id));
  end if;
end $$;

-- Checkout closed without paying.
create or replace function public.stripe_donation_failed(p_donation_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.donations set status = 'failed' where id = p_donation_id and status = 'pending'
$$;

-- A later month of a monthly gift. The first invoice (p_first) is already
-- counted by stripe_donation_completed; a repeat of an invoice is ignored.
-- Returns false if the subscription is not a gift we know.
create or replace function public.stripe_donation_renewed(
  p_subscription_id text, p_invoice_id text, p_amount_cents int, p_currency text, p_first boolean
) returns boolean language plpgsql security definer set search_path = '' as $$
declare v_first public.donations;
begin
  if p_first then
    return true;
  end if;
  select * into v_first from public.donations
   where stripe_subscription_id = p_subscription_id and parent_id is null
   order by created_at limit 1;
  if v_first.id is null then
    return false;
  end if;
  if exists (select 1 from public.donations where stripe_invoice_id = p_invoice_id) then
    return true;
  end if;
  insert into public.donations (donor_id, donor_name, cause_id, fund, amount_cents, currency, recurring,
                                anonymous, message, gift_aid, status, parent_id, stripe_subscription_id,
                                stripe_invoice_id, receipt_no, paid_at)
  values (v_first.donor_id, v_first.donor_name, v_first.cause_id, v_first.fund, p_amount_cents,
          upper(p_currency)::public.currency, true, v_first.anonymous, null, v_first.gift_aid, 'paid',
          v_first.id, p_subscription_id, p_invoice_id, private.next_receipt_no(), now());
  return true;
end $$;

-- The monthly gift was stopped (in Stripe, by the donor or the Admin).
create or replace function public.stripe_donation_subscription_ended(p_subscription_id text)
returns void language sql security definer set search_path = '' as $$
  update public.donations set monthly_ended_at = coalesce(monthly_ended_at, now())
   where stripe_subscription_id = p_subscription_id and parent_id is null
$$;

create or replace function public.stripe_donation_refunded(p_payment_intent text)
returns void language sql security definer set search_path = '' as $$
  update public.donations set status = 'refunded'
   where stripe_payment_intent = p_payment_intent and status = 'paid'
$$;

-- ---------------------------------------------------------------- grants
revoke execute on function public.donation_settings() from public, anon;
revoke execute on function public.admin_set_donation_settings(boolean, boolean, text, text) from public, anon;
revoke execute on function public.admin_save_cause(uuid, text, text, int, text, boolean, boolean, int) from public, anon;
revoke execute on function public.donation_cause_progress() from public, anon;
revoke execute on function public.start_donation(uuid, int, text, boolean, boolean, text, boolean) from public, anon;
grant execute on function public.donation_settings() to authenticated, service_role;
grant execute on function public.admin_set_donation_settings(boolean, boolean, text, text) to authenticated, service_role;
grant execute on function public.admin_save_cause(uuid, text, text, int, text, boolean, boolean, int) to authenticated, service_role;
grant execute on function public.donation_cause_progress() to authenticated, service_role;
grant execute on function public.start_donation(uuid, int, text, boolean, boolean, text, boolean) to authenticated, service_role;

revoke execute on function public.stripe_donation_session(uuid, text) from public, anon, authenticated;
revoke execute on function public.stripe_donation_completed(uuid, text, text, text, int, text) from public, anon, authenticated;
revoke execute on function public.stripe_donation_failed(uuid) from public, anon, authenticated;
revoke execute on function public.stripe_donation_renewed(text, text, int, text, boolean) from public, anon, authenticated;
revoke execute on function public.stripe_donation_subscription_ended(text) from public, anon, authenticated;
revoke execute on function public.stripe_donation_refunded(text) from public, anon, authenticated;
grant execute on function public.stripe_donation_session(uuid, text) to service_role;
grant execute on function public.stripe_donation_completed(uuid, text, text, text, int, text) to service_role;
grant execute on function public.stripe_donation_failed(uuid) to service_role;
grant execute on function public.stripe_donation_renewed(text, text, int, text, boolean) to service_role;
grant execute on function public.stripe_donation_subscription_ended(text) to service_role;
grant execute on function public.stripe_donation_refunded(text) to service_role;

revoke all on public.donation_totals from anon;

-- ===== supabase/migrations/20261232000100_video_options.sql =====
-- B-067: Google Meet and in-app video (LiveKit), each switchable by the Admin.
--
-- Before: one setting, video_provider, ran every class on Google Meet or
-- every class in the app. Now:
--   video_meet_enabled     Google Meet can be used (default on)
--   video_livekit_enabled  in-app video can be used (default off)
--   video_default          'google_meet' | 'livekit': what a class uses until
--                          its QC starts it one way or the other
-- At least one stays on and the default is always an enabled one (checked by
-- admin_set_video_options and, for direct writes, a deferred trigger).
--
-- Each class remembers how its QC started it (class_sessions.video_provider:
-- set_class_link stamps google_meet, start_in_app_class stamps livekit). The
-- class's provider is that value while it is still switched on, else the
-- default (private.class_provider). private.video_provider() keeps answering
-- the default for old callers. These switches move into the Modules system
-- (B-068) later; private.video_on() is the one place to change.

-- ---------------------------------------------------------------- settings
insert into public.app_settings (key, value)
select k, v from (
  select coalesce((select value #>> '{}' from public.app_settings where key = 'video_provider'), 'google_meet') as old
) s
cross join lateral (values
  ('video_meet_enabled', to_jsonb(s.old <> 'livekit')),
  ('video_livekit_enabled', to_jsonb(s.old = 'livekit')),
  ('video_default', to_jsonb(case when s.old = 'livekit' then 'livekit' else 'google_meet' end))
) as t(k, v)
on conflict (key) do nothing;

delete from public.app_settings where key = 'video_provider';

-- Is this way of running classes switched on?
create or replace function private.video_on(p_provider text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select (value #>> '{}') = 'true' from public.app_settings
                   where key = case p_provider when 'google_meet' then 'video_meet_enabled'
                                               when 'livekit' then 'video_livekit_enabled' end), false)
$$;

-- What a class uses when its QC has not chosen. Never a switched-off one.
create or replace function private.video_default()
returns text language sql stable security definer set search_path = '' as $$
  select case
    when private.video_on(d) then d
    when private.video_on('google_meet') then 'google_meet'
    when private.video_on('livekit') then 'livekit'
    else 'google_meet' end
  from (select coalesce((select value #>> '{}' from public.app_settings where key = 'video_default'), 'google_meet') as d) s
$$;

-- Old callers: the one provider is now the default.
create or replace function private.video_provider()
returns text language sql stable security definer set search_path = '' as $$
  select private.video_default()
$$;

-- Direct writes to the settings (the Admin may write app_settings) must
-- leave one way on and the default on. Checked at the end of the
-- transaction, so the three keys can be changed one by one.
create or replace function private.check_video_settings()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_default text := (select value #>> '{}' from public.app_settings where key = 'video_default');
begin
  if not private.video_on('google_meet') and not private.video_on('livekit') then
    raise exception 'keep Google Meet or in-app video switched on' using errcode = '22023';
  end if;
  if v_default not in ('google_meet', 'livekit') then
    raise exception 'the default must be google_meet or livekit' using errcode = '22023';
  end if;
  if not private.video_on(v_default) then
    raise exception 'the default must be one that is switched on' using errcode = '22023';
  end if;
  return null;
end $$;

create constraint trigger app_settings_video_check
  after insert or update on public.app_settings
  deferrable initially deferred
  for each row
  when (new.key in ('video_meet_enabled', 'video_livekit_enabled', 'video_default'))
  execute function private.check_video_settings();

-- The three settings can't be deleted (a missing key would read as off).
create or replace function private.keep_video_settings()
returns trigger language plpgsql set search_path = '' as $$
begin
  if old.key in ('video_meet_enabled', 'video_livekit_enabled', 'video_default') then
    raise exception 'the video settings can''t be deleted; switch them instead' using errcode = '22023';
  end if;
  return old;
end $$;

create trigger app_settings_keep_video
  before delete on public.app_settings
  for each row execute function private.keep_video_settings();

-- What the app shows: anyone signed in may read it.
create or replace function public.video_options()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'meet_enabled', private.video_on('google_meet'),
    'livekit_enabled', private.video_on('livekit'),
    'default', private.video_default())
$$;

-- The Admin (or Coordinator) switches the ways on and off and picks the default.
create or replace function public.admin_set_video_options(p_meet boolean, p_livekit boolean, p_default text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_default text := coalesce(nullif(trim(p_default), ''), case when coalesce(p_meet, false) then 'google_meet' else 'livekit' end);
begin
  if not private.is_office() then
    raise exception 'only the office changes how classes run' using errcode = '42501';
  end if;
  if not coalesce(p_meet, false) and not coalesce(p_livekit, false) then
    raise exception 'Keep Google Meet or in-app video switched on' using errcode = '22023';
  end if;
  if v_default not in ('google_meet', 'livekit') then
    raise exception 'Pick Google Meet or in-app video as the default' using errcode = '22023';
  end if;
  if (v_default = 'google_meet' and not coalesce(p_meet, false))
     or (v_default = 'livekit' and not coalesce(p_livekit, false)) then
    raise exception 'The default must be one that is switched on' using errcode = '22023';
  end if;
  insert into public.app_settings (key, value, updated_at) values
    ('video_meet_enabled', to_jsonb(coalesce(p_meet, false)), now()),
    ('video_livekit_enabled', to_jsonb(coalesce(p_livekit, false)), now()),
    ('video_default', to_jsonb(v_default), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
  return public.video_options();
end $$;

-- ---------------------------------------------------------------- per class
alter table public.class_sessions
  add column video_provider text check (video_provider in ('google_meet', 'livekit'));
-- class_sessions is readable column by column (B-007): grant the new one.
grant select (video_provider) on public.class_sessions to authenticated;

-- How this class runs: its own choice while that is still switched on,
-- else the default.
create or replace function private.class_provider(p_session_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case when cs.video_provider is not null and private.video_on(cs.video_provider)
              then cs.video_provider else private.video_default() end
  from public.class_sessions cs where cs.id = p_session_id
$$;

-- ---------------------------------------------------------------- start on Google Meet
-- As before (20261222000300_meeting_links), and the class is stamped as a
-- Google Meet class. Refused while Google Meet is switched off.
create or replace function public.set_class_link(p_session_id uuid, p_url text)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_url text := trim(coalesce(p_url, ''));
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
  if v_url !~* '^https?://' then
    v_url := 'https://' || v_url;
  end if;
  v_url := regexp_replace(v_url, '^http://', 'https://');
  if v_url !~ '^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$' then
    raise exception 'paste a Google Meet link, like https://meet.google.com/abc-defg-hij' using errcode = '22023';
  end if;

  update public.class_sessions
     set meet_url = v_url, meet_url_set_at = now(), meet_url_set_by = auth.uid(), video_provider = 'google_meet'
   where id = p_session_id;
  update public.meeting_rooms set last_used_at = now() where owner_id = auth.uid() and url = v_url;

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

-- ---------------------------------------------------------------- start in the app
-- The QC of the class (or the office) starts it in the in-app room: from 30
-- minutes before the start until the end. Everyone in the class is told.
create or replace function public.start_in_app_class(p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then
    raise exception 'no such class' using errcode = 'P0002';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  if auth.uid() is distinct from v_team.qc_id and not private.is_office() then
    raise exception 'only the class''s QC can start the class' using errcode = '42501';
  end if;
  if not private.video_on('livekit') then
    raise exception 'In-app video is switched off. Start the class on Google Meet instead.' using errcode = '22023';
  end if;
  if v_cs.status not in ('scheduled', 'live') then
    raise exception 'this class is %', v_cs.status using errcode = '22023';
  end if;
  if now() > v_cs.ends_at then
    raise exception 'this class has ended' using errcode = '22023';
  end if;
  if now() < v_cs.starts_at - interval '30 minutes' then
    raise exception 'the class room can be started from 30 minutes before the class' using errcode = '22023';
  end if;

  update public.class_sessions
     set video_provider = 'livekit', status = 'live', video_room = 'session-' || p_session_id
   where id = p_session_id;

  perform private.notify(who.user_id, 'class_link', s.full_name || '''s class has started',
                         'Tap Join class to open the class room in the app.',
                         jsonb_build_object('session_id', p_session_id, 'route', '/' || who.area))
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  cross join lateral (values (f.parent_id, 'parent'), (s.user_id, 'learner'), (v_team.teacher_id, 'teacher')) as who(user_id, area)
  where e.id = v_cs.enrollment_id and who.user_id is not null;
end $$;

-- ---------------------------------------------------------------- join
-- Same rules as 20261223000500_report_and_link_reads, with the class's own
-- provider, and `started` (the QC started it: a Meet link, or the in-app
-- room is live). In-app: Join opens 10 minutes before the start, or as soon
-- as the QC starts it in the app. The Meet link is given only for a Meet class.
drop function public.class_join_info(uuid);
create function public.class_join_info(p_session_id uuid)
returns table (session_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz,
               can_join boolean, provider text, meet_url text, started boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_role text;
  v_name text;
  v_paused boolean;
  v_provider text;
  v_open boolean;
  v_url text;
  v_live boolean;
begin
  if not private.can_see_session(p_session_id) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then
    raise exception 'not your class' using errcode = '42501';
  end if;
  v_provider := private.class_provider(p_session_id);
  select * into v_team from public.teams where id = v_cs.team_id;
  v_role := case
    when auth.uid() = v_team.qc_id then 'qc'
    when auth.uid() = v_team.teacher_id then 'teacher'
    when private.is_office() then 'observer'
    else 'family' end;
  select case when v_role = 'family' then s.full_name else p.full_name end into v_name
  from public.enrollments e join public.students s on s.id = e.student_id, public.profiles p
  where e.id = v_cs.enrollment_id and p.id = auth.uid();
  select e.status = 'paused' into v_paused from public.enrollments e where e.id = v_cs.enrollment_id;

  v_open := v_cs.status in ('scheduled', 'live') and not coalesce(v_paused, false);
  v_url := case when v_provider = 'google_meet' and v_open
                     and (v_role in ('qc', 'observer') or now() >= v_cs.starts_at - interval '10 minutes')
                then v_cs.meet_url end;
  v_live := v_provider = 'livekit' and v_cs.status = 'live';

  return query select v_cs.id, 'session-' || v_cs.id::text, v_role, v_name,
    v_cs.starts_at - interval '10 minutes', v_cs.ends_at,
    v_open and now() <= v_cs.ends_at
      and case when v_provider = 'google_meet' then v_url is not null
               else v_live or now() >= v_cs.starts_at - interval '10 minutes' end,
    v_provider,
    v_url,
    case when v_provider = 'google_meet' then v_url is not null else v_live end;
end $$;

-- ---------------------------------------------------------------- automatic absences
-- Only in-app classes have a join signal; Meet classes are marked by the QC.
create or replace function public.mark_no_shows()
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark)
  select cs.id, a.attendee, 'absent'
  from public.class_sessions cs
  cross join unnest(array['student', 'teacher', 'qc']::public.attendee_type[]) a(attendee)
  where cs.status in ('scheduled', 'live')
    and now() > cs.starts_at + make_interval(mins => private.setting_int('absent_after_minutes', 20))
    and cs.starts_at > now() - interval '1 day'
    and private.class_provider(cs.id) = 'livekit'
  on conflict (session_id, attendee) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'public.video_options()', 'public.admin_set_video_options(boolean, boolean, text)',
    'public.set_class_link(uuid, text)', 'public.start_in_app_class(uuid)',
    'public.class_join_info(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function public.mark_no_shows() from public, anon;
grant execute on function public.mark_no_shows() to authenticated, service_role;
revoke execute on function private.video_on(text), private.video_default(), private.class_provider(uuid),
  private.check_video_settings(), private.keep_video_settings() from public, anon;

-- ===== supabase/migrations/20261232000200_monitor_in_app_start.sql =====
-- B-067 follow-up: the office's class monitor and QC scorecard count an
-- in-app class as started. Before, "started" meant "has a Meet link", so a
-- class the QC started in the app showed as a late start.
--
-- class_sessions.in_app_started_at: when the QC first started the class in
-- the app (start_in_app_class). Not granted to families or staff: only the
-- office reads it, through the security-definer functions below.

alter table public.class_sessions add column in_app_started_at timestamptz;

-- In-app classes already live before this migration: started at their start.
update public.class_sessions set in_app_started_at = starts_at
 where video_provider = 'livekit' and status = 'live' and in_app_started_at is null;

-- When a class was started, whichever way: the in-app start for an in-app
-- class, else the time the Meet link was set.
create or replace function private.class_started_at(cs public.class_sessions)
returns timestamptz language sql stable security definer set search_path = '' as $$
  select case when cs.video_provider = 'livekit' and cs.in_app_started_at is not null
              then cs.in_app_started_at else cs.meet_url_set_at end
$$;
revoke execute on function private.class_started_at(public.class_sessions) from public, anon;

-- ---------------------------------------------------------------- start in the app
-- As in 20261232000100_video_options, and the first start time is kept.
create or replace function public.start_in_app_class(p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then
    raise exception 'no such class' using errcode = 'P0002';
  end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  if auth.uid() is distinct from v_team.qc_id and not private.is_office() then
    raise exception 'only the class''s QC can start the class' using errcode = '42501';
  end if;
  if not private.video_on('livekit') then
    raise exception 'In-app video is switched off. Start the class on Google Meet instead.' using errcode = '22023';
  end if;
  if v_cs.status not in ('scheduled', 'live') then
    raise exception 'this class is %', v_cs.status using errcode = '22023';
  end if;
  if now() > v_cs.ends_at then
    raise exception 'this class has ended' using errcode = '22023';
  end if;
  if now() < v_cs.starts_at - interval '30 minutes' then
    raise exception 'the class room can be started from 30 minutes before the class' using errcode = '22023';
  end if;

  update public.class_sessions
     set video_provider = 'livekit', status = 'live', video_room = 'session-' || p_session_id,
         in_app_started_at = coalesce(in_app_started_at, now())
   where id = p_session_id;

  perform private.notify(who.user_id, 'class_link', s.full_name || '''s class has started',
                         'Tap Join class to open the class room in the app.',
                         jsonb_build_object('session_id', p_session_id, 'route', '/' || who.area))
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  cross join lateral (values (f.parent_id, 'parent'), (s.user_id, 'learner'), (v_team.teacher_id, 'teacher')) as who(user_id, area)
  where e.id = v_cs.enrollment_id and who.user_id is not null;
end $$;

-- ---------------------------------------------------------------- monitor
-- As in 20261222000200_teacher_workspace, plus how the class runs
-- (provider), whether it was started (a Meet link for a Meet class; started
-- in the app for an in-app class) and when.
drop function if exists public.class_monitor(timestamptz, timestamptz);
create function public.class_monitor(p_from timestamptz, p_to timestamptz)
returns table (
  session_id uuid, starts_at timestamptz, ends_at timestamptz, status public.session_status, is_assessment boolean,
  student_id uuid, student_name text, course public.course,
  team_id uuid, team_name text, teacher_name text, qc_id uuid, qc_name text,
  meet_url text, meet_url_set_at timestamptz, student_mark public.attendance_mark, teacher_mark public.attendance_mark,
  report_sent_at timestamptz, assessment_sent_at timestamptz,
  teacher_accepted_at timestamptz, teacher_checkin_at timestamptz, student_checkin_at timestamptz,
  provider text, started boolean, started_at timestamptz
) language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office sees every class' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
         s.id, s.full_name, s.course,
         t.id, t.name, tp.full_name, t.qc_id, qp.full_name,
         cs.meet_url, cs.meet_url_set_at,
         (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student'),
         (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher'),
         dr.sent_at, asm.sent_at,
         cs.teacher_accepted_at,
         (select min(ci.first_joined_at) from public.class_checkins ci where ci.session_id = cs.id and ci.role = 'teacher'),
         (select min(ci.first_joined_at) from public.class_checkins ci where ci.session_id = cs.id and ci.role in ('learner', 'parent')),
         p.provider,
         case when p.provider = 'livekit' then cs.status = 'live' or cs.in_app_started_at is not null
              else cs.meet_url is not null end,
         private.class_started_at(cs)
  from public.class_sessions cs
  cross join lateral (select private.class_provider(cs.id) as provider) p
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.teams t on t.id = cs.team_id
  left join public.profiles tp on tp.id = t.teacher_id
  left join public.profiles qp on qp.id = t.qc_id
  left join public.daily_reports dr on dr.session_id = cs.id
  left join public.assessments asm on asm.session_id = cs.id
  where cs.starts_at >= p_from and cs.starts_at < p_to
    and cs.status not in ('cancelled', 'rescheduled')
  order by cs.starts_at, t.name;
end $$;

-- ---------------------------------------------------------------- scorecard
-- As in 20261222000100_qc_oversight, with the start time from either way.
create or replace function public.qc_scorecard(p_from date, p_to date)
returns table (
  team_id uuid, team_name text, qc_id uuid, qc_name text,
  classes int, started_on_time int, started_late int, not_started int,
  attendance_marked int, reports_sent int, reports_on_time int, reports_overdue int,
  assessments_pending int, learners int, weekly_sent int,
  complaints_open int, complaints_overdue int, sheet_submitted_at timestamptz
) language plpgsql stable security definer set search_path = '' as $$
declare
  v_late interval := make_interval(mins => private.setting_int('late_start_minutes', 5));
  v_due interval := make_interval(hours => private.setting_int('report_due_hours', 12));
  v_from timestamptz := p_from::timestamp at time zone 'UTC';
  v_to timestamptz := (p_to + 1)::timestamp at time zone 'UTC';
begin
  if not private.is_office() then
    raise exception 'only the office sees QC scorecards' using errcode = '42501';
  end if;
  return query
  with c as (
    select cs.team_id, cs.id, cs.starts_at, cs.ends_at, cs.is_assessment,
           private.class_started_at(cs) as started_at,
           (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as mark,
           dr.sent_at as report_at, asm.sent_at as assessment_at
    from public.class_sessions cs
    left join public.daily_reports dr on dr.session_id = cs.id
    left join public.assessments asm on asm.session_id = cs.id
    where cs.starts_at >= v_from and cs.starts_at < v_to and cs.starts_at < now()
      and cs.status not in ('cancelled', 'rescheduled')
  )
  select t.id, t.name, t.qc_id, qp.full_name,
         (select count(*) from c where c.team_id = t.id)::int,
         (select count(*) from c where c.team_id = t.id and c.started_at <= c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id and c.started_at > c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id and c.started_at is null)::int,
         (select count(*) from c where c.team_id = t.id and c.mark is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at <= c.ends_at + v_due)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is null
                                    and c.ends_at + v_due < now())::int,
         (select count(*) from c where c.team_id = t.id and c.is_assessment and c.assessment_at is null and c.ends_at < now())::int,
         (select count(*) from public.enrollments e where e.team_id = t.id and e.status in ('active', 'paused'))::int,
         (select count(*) from public.weekly_reports w
           join public.enrollments e on e.student_id = w.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where w.week_start between p_from - 6 and p_to and w.sent_at is not null)::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected'))::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected') and r.due_at < now())::int,
         (select am.submitted_at from public.attendance_months am
           where am.team_id = t.id and am.month = date_trunc('month', p_from)::date)
  from public.teams t
  left join public.profiles qp on qp.id = t.qc_id
  order by t.name;
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.class_monitor(timestamptz, timestamptz)', 'public.qc_scorecard(date, date)',
                           'public.start_in_app_class(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261232000300_reader_deletion.sql =====
-- B-072 (QV-01): free reading accounts can be deleted from the app.
--
-- The delete-account Edge Function now accepts parents and readers. For a
-- reader it calls erase_reader, then deletes the login. Bookmarks and the
-- reading place go (they also cascade with the profile). Gifts stay, as the
-- academy must keep money records, but anonymised: donor_id becomes null
-- (the foreign key does that when the profile goes) and the name and message
-- the donor typed are cleared here. A parent's gifts are anonymised the same
-- way.

-- Gifts: keep the amount, cause, fund, dates and Stripe ids; drop who gave.
create or replace function private.anonymise_gifts(p_user_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.donations set donor_name = '', message = null, anonymous = true
   where donor_id = p_user_id
$$;
revoke execute on function private.anonymise_gifts(uuid) from public, anon, authenticated;

-- The reader's own data. Called by the delete-account Edge Function (service
-- role) just before it deletes the login.
create or replace function public.erase_reader(p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if (select role from public.profiles where id = p_user_id) is distinct from 'reader' then
    raise exception 'only free reading accounts are erased here' using errcode = '42501';
  end if;
  delete from public.reader_bookmarks where user_id = p_user_id;
  delete from public.reader_progress where user_id = p_user_id;
  delete from public.notifications where user_id = p_user_id;
  delete from public.device_tokens where user_id = p_user_id;
  delete from public.private_contacts where user_id = p_user_id;
  perform private.anonymise_gifts(p_user_id);
end $$;
revoke execute on function public.erase_reader(uuid) from public, anon, authenticated;
grant execute on function public.erase_reader(uuid) to service_role;

-- As in 20261220000800_notifications_privacy, and gifts are anonymised.
create or replace function public.erase_parent(p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if (select role from public.profiles where id = p_user_id) <> 'parent' then
    raise exception 'only parent accounts can be deleted here; staff are removed by the admin' using errcode = '42501';
  end if;
  delete from public.chat_messages where sender_id = p_user_id;
  delete from public.families where parent_id = p_user_id;
  delete from public.notifications where user_id = p_user_id;
  delete from public.device_tokens where user_id = p_user_id;
  perform private.anonymise_gifts(p_user_id);
end $$;
revoke execute on function public.erase_parent(uuid) from public, anon, authenticated;
grant execute on function public.erase_parent(uuid) to service_role;

-- ===== supabase/migrations/20261233000000_scholar_role.sql =====
-- B-071: scholars answer questions and take calls. A new enum value cannot
-- be used in the transaction that adds it, so it has its own migration
-- (dist/rattil_database.sql folds it into the create type line: B-073).
alter type public.app_role add value if not exists 'scholar';

-- ===== supabase/migrations/20261233000100_scholars.sql =====
-- B-071: Scholars. "Ask a scholar" (questions and answers, one follow-up, an
-- anonymised Q&A library the Admin approves) and "Book a call with a
-- scholar" (weekly availability in the scholar's own time zone, slots shown
-- in the caller's, no double booking, reminders, cancel and reschedule).
--
-- Calls use the B-067 video system: a call runs on Google Meet (the scholar
-- pastes the link, checked like a class link) or in the app (LiveKit room
-- 'scholar-<booking id>'), following the Admin's switches: the call's own
-- way while it is still on, else the default (as for classes).
--
-- Who may ask or book: parents, readers who confirm they are 18 or over,
-- and adult learners. Learners under 18 can't; their parent asks or books,
-- and a call for a child needs the parent to be present. Female askers can
-- ask for a female scholar. Calls are not recorded.
--
-- Switches (app_settings, off on a new server; Admin, Settings, Scholars):
--   ask_scholar_enabled, book_scholar_enabled, qa_library_enabled
--   scholar_answer_due_hours (72), scholar_cancel_hours (12),
--   scholar_call_prices ({"GBP": 0, ...}: 0 = free). Paid calls are not built
--   yet: while a price above 0 is set for the caller's currency, booking is
--   refused with a plain message. These become modules in B-068.
--
-- Every table has row level security and no direct writes: everything goes
-- through the functions below. Readers (and anyone else) read scholars, open
-- slots and the library through functions, never the tables.

-- ---------------------------------------------------------------- settings
insert into public.app_settings (key, value) values
  ('ask_scholar_enabled', 'false'),
  ('book_scholar_enabled', 'false'),
  ('qa_library_enabled', 'false'),
  ('scholar_answer_due_hours', '72'),
  ('scholar_cancel_hours', '12'),
  ('scholar_call_prices', '{"GBP": 0, "EUR": 0, "USD": 0, "CAD": 0}')
on conflict (key) do nothing;

create or replace function private.setting_on(p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select (value #>> '{}') = 'true' from public.app_settings where key = p_key), false)
$$;

create or replace function private.person_name(p_user_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select nullif(trim(full_name), '') from public.profiles where id = p_user_id), 'Someone')
$$;

-- An adult learner signed in with their own login.
create or replace function private.is_adult_learner()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select s.category = 'adult' and (s.date_of_birth is null or s.date_of_birth <= current_date - interval '18 years')
                   from public.students s where s.user_id = auth.uid() and private.my_role() = 'learner'), false)
$$;

-- A Google Meet link as people paste it, cleaned up; the same rule as
-- set_class_link and the app's cleanMeetLink.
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
  return v_url;
end $$;

-- ---------------------------------------------------------------- tables
create table public.scholar_profiles (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  gender public.gender not null,
  languages text[] not null default '{}',
  specialities text[] not null default '{}',
  bio text not null default '' check (length(bio) <= 600),
  photo_url text check (photo_url is null or photo_url ~ '^https://'),
  timezone text not null default 'Europe/London',
  slot_minutes int not null default 30 check (slot_minutes in (15, 30)),
  is_lead boolean not null default false,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Weekly times in the scholar's own time zone (1 = Monday ... 7 = Sunday).
create table public.scholar_availability (
  id uuid primary key default gen_random_uuid(),
  scholar_id uuid not null references public.scholar_profiles (user_id) on delete cascade,
  weekday int not null check (weekday between 1 and 7),
  start_time time not null,
  end_time time not null,
  check (end_time > start_time)
);
create index on public.scholar_availability (scholar_id, weekday);

create table public.scholar_questions (
  id uuid primary key default gen_random_uuid(),
  asker_id uuid not null references public.profiles (id) on delete cascade,
  -- A follow-up points at the question it follows (one each).
  parent_id uuid references public.scholar_questions (id) on delete cascade,
  category text not null check (category in ('quran_tajweed', 'salah', 'fasting', 'zakat', 'family', 'other')),
  body text not null check (length(trim(body)) between 1 and 2000),
  keep_private boolean not null default false,
  prefer_female boolean not null default false,
  allow_publish boolean not null default false,
  scholar_id uuid references public.profiles (id) on delete set null,
  status text not null default 'open' check (status in ('open', 'assigned', 'answered')),
  publish_status text not null default 'none' check (publish_status in ('none', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  assigned_at timestamptz,
  due_at timestamptz not null,
  answered_at timestamptz
);
create unique index scholar_questions_one_follow_up on public.scholar_questions (parent_id) where parent_id is not null;
create index on public.scholar_questions (asker_id, created_at desc);
create index on public.scholar_questions (scholar_id, status);
create index on public.scholar_questions (status, due_at);

create table public.scholar_answers (
  id uuid primary key default gen_random_uuid(),
  question_id uuid not null unique references public.scholar_questions (id) on delete cascade,
  scholar_id uuid references public.profiles (id) on delete set null,
  body text not null check (length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now()
);

-- The public Q&A library: an anonymised copy the Admin approved. It stays
-- when the asker deletes their account (question_id becomes null).
create table public.scholar_qa_library (
  id uuid primary key default gen_random_uuid(),
  question_id uuid unique references public.scholar_questions (id) on delete set null,
  category text not null check (category in ('quran_tajweed', 'salah', 'fasting', 'zakat', 'family', 'other')),
  question text not null check (length(trim(question)) between 1 and 2000),
  answer text not null check (length(trim(answer)) between 1 and 4000),
  approved_by uuid references public.profiles (id) on delete set null,
  approved_at timestamptz not null default now()
);

create table public.scholar_bookings (
  id uuid primary key default gen_random_uuid(),
  scholar_id uuid not null references public.profiles (id) on delete cascade,
  booker_id uuid not null references public.profiles (id) on delete cascade,
  -- A call for a child: the parent books it and is present.
  student_id uuid references public.students (id) on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'booked' check (status in ('booked', 'cancelled')),
  topic text not null default '' check (length(topic) <= 500),
  parent_present boolean not null default false,
  price_cents int not null default 0 check (price_cents >= 0),
  currency public.currency,
  video_provider text check (video_provider in ('google_meet', 'livekit')),
  meet_url text check (meet_url ~ '^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$'),
  meet_url_set_at timestamptz,
  in_app_started_at timestamptz,
  reminder_sent_at timestamptz,
  cancelled_at timestamptz,
  cancelled_by uuid references public.profiles (id) on delete set null,
  cancel_reason text check (cancel_reason is null or length(cancel_reason) <= 500),
  created_at timestamptz not null default now(),
  check (ends_at > starts_at),
  check (student_id is null or parent_present),
  -- No scholar is booked twice at the same time.
  constraint scholar_bookings_no_double_booking
    exclude using gist (scholar_id with =, tstzrange(starts_at, ends_at) with &&) where (status = 'booked')
);
create index on public.scholar_bookings (booker_id, starts_at);
create index on public.scholar_bookings (starts_at) where status = 'booked';

-- "Report a concern" after a call: goes to the Admin.
create table public.scholar_call_concerns (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid references public.scholar_bookings (id) on delete set null,
  reporter_id uuid references public.profiles (id) on delete set null,
  details text not null check (length(trim(details)) between 1 and 2000),
  created_at timestamptz not null default now(),
  handled_at timestamptz,
  handled_by uuid references public.profiles (id) on delete set null,
  outcome text check (outcome is null or length(outcome) <= 2000)
);

-- ---------------------------------------------------------------- access
alter table public.scholar_profiles enable row level security;
alter table public.scholar_availability enable row level security;
alter table public.scholar_questions enable row level security;
alter table public.scholar_answers enable row level security;
alter table public.scholar_qa_library enable row level security;
alter table public.scholar_bookings enable row level security;
alter table public.scholar_call_concerns enable row level security;

create or replace function private.is_scholar()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() = 'scholar', false)
     and exists (select 1 from public.scholar_profiles where user_id = auth.uid() and active)
$$;

create or replace function private.is_lead_scholar()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_scholar() and exists (select 1 from public.scholar_profiles where user_id = auth.uid() and is_lead)
$$;

create or replace function private.my_scholar_gender()
returns public.gender language sql stable security definer set search_path = '' as $$
  select gender from public.scholar_profiles where user_id = auth.uid()
$$;

-- Who sees a question: the asker, its scholar, the queue for active
-- scholars (a "female scholar please" question only for female scholars),
-- lead scholars and the office.
create or replace function private.can_see_question(q public.scholar_questions)
returns boolean language sql stable security definer set search_path = '' as $$
  select q.asker_id = auth.uid()
      or q.scholar_id = auth.uid()
      or private.is_office()
      or private.is_lead_scholar()
      or (private.is_scholar() and q.status = 'open' and (not q.prefer_female or private.my_scholar_gender() = 'female'))
$$;

create policy "own scholar profile or office" on public.scholar_profiles for select to authenticated
  using (user_id = (select auth.uid()) or private.is_office());
create policy "own availability or office" on public.scholar_availability for select to authenticated
  using (scholar_id = (select auth.uid()) or private.is_office());
create policy "see allowed questions" on public.scholar_questions for select to authenticated
  using (private.can_see_question(scholar_questions));
create policy "see answers to allowed questions" on public.scholar_answers for select to authenticated
  using (exists (select 1 from public.scholar_questions q where q.id = question_id and private.can_see_question(q)));
create policy "office reads the library table" on public.scholar_qa_library for select to authenticated
  using (private.is_office());
create policy "caller, scholar or office" on public.scholar_bookings for select to authenticated
  using (booker_id = (select auth.uid()) or scholar_id = (select auth.uid()) or private.is_office());
create policy "reporter or admin" on public.scholar_call_concerns for select to authenticated
  using (reporter_id = (select auth.uid()) or private.is_admin());

revoke insert, update, delete, truncate on public.scholar_profiles, public.scholar_availability, public.scholar_questions,
  public.scholar_answers, public.scholar_qa_library, public.scholar_bookings, public.scholar_call_concerns from authenticated;
revoke all on public.scholar_profiles, public.scholar_availability, public.scholar_questions, public.scholar_answers,
  public.scholar_qa_library, public.scholar_bookings, public.scholar_call_concerns from anon;

-- ---------------------------------------------------------------- settings for the app
create or replace function public.scholar_settings()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'ask_enabled', private.setting_on('ask_scholar_enabled'),
    'book_enabled', private.setting_on('book_scholar_enabled'),
    'library_enabled', private.setting_on('qa_library_enabled'),
    'answer_due_hours', private.setting_int('scholar_answer_due_hours', 72),
    'cancel_hours', private.setting_int('scholar_cancel_hours', 12),
    'call_prices', coalesce((select value from public.app_settings where key = 'scholar_call_prices'), '{}'::jsonb))
$$;

create or replace function public.admin_set_scholar_settings(
  p_ask boolean, p_book boolean, p_library boolean, p_due_hours int, p_cancel_hours int, p_prices jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare k text; v jsonb;
begin
  if not private.is_admin() then
    raise exception 'only the Admin changes the scholar settings' using errcode = '42501';
  end if;
  if p_due_hours is null or p_due_hours not between 1 and 336 then
    raise exception 'Answer within 1 to 336 hours' using errcode = '22023';
  end if;
  if p_cancel_hours is null or p_cancel_hours not between 0 and 168 then
    raise exception 'Cancel up to 0 to 168 hours before' using errcode = '22023';
  end if;
  if jsonb_typeof(coalesce(p_prices, '{}')) <> 'object' then
    raise exception 'Prices must be per currency' using errcode = '22023';
  end if;
  for k, v in select * from jsonb_each(coalesce(p_prices, '{}')) loop
    if k not in ('GBP', 'EUR', 'USD', 'CAD') or jsonb_typeof(v) <> 'number'
       or (v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric) or (v #>> '{}')::numeric not between 0 and 100000 then
      raise exception 'A call price is a whole number of cents from 0 to 100000 in GBP, EUR, USD or CAD' using errcode = '22023';
    end if;
  end loop;
  insert into public.app_settings (key, value, updated_at) values
    ('ask_scholar_enabled', to_jsonb(coalesce(p_ask, false)), now()),
    ('book_scholar_enabled', to_jsonb(coalesce(p_book, false)), now()),
    ('qa_library_enabled', to_jsonb(coalesce(p_library, false)), now()),
    ('scholar_answer_due_hours', to_jsonb(p_due_hours), now()),
    ('scholar_cancel_hours', to_jsonb(p_cancel_hours), now()),
    ('scholar_call_prices', coalesce(p_prices, '{}'), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
  return public.scholar_settings();
end $$;

-- The caller's currency: the family's, else from the country.
create or replace function private.my_currency()
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select f.currency::text from public.families f where f.id = private.my_family_id()),
    (select f.currency::text from public.families f join public.students s on s.family_id = f.id where s.user_id = auth.uid()),
    (select case upper(coalesce(country, '')) when 'IE' then 'EUR' when 'US' then 'USD' when 'CA' then 'CAD' else 'GBP' end
       from public.profiles where id = auth.uid()),
    'GBP')
$$;

create or replace function private.scholar_call_price(p_currency text)
returns int language sql stable security definer set search_path = '' as $$
  select coalesce((select (value ->> p_currency)::int from public.app_settings where key = 'scholar_call_prices'), 0)
$$;

-- ---------------------------------------------------------------- scholars
-- Called by the invite-staff Edge Function (as 20261220000700_admin), and a
-- scholar gets a scholar profile instead of a staff (payroll) one.
create or replace function public.setup_staff(p_user_id uuid, p_full_name text, p_role public.app_role,
                                              p_gender public.gender, p_pay_type public.pay_type, p_pay_rate_cents int)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_role in ('parent', 'learner', 'reader') then
    raise exception 'staff role required' using errcode = '22023';
  end if;
  update public.profiles set role = p_role, full_name = p_full_name where id = p_user_id;
  if p_role = 'scholar' then
    insert into public.scholar_profiles (user_id, gender) values (p_user_id, p_gender)
    on conflict (user_id) do update set gender = excluded.gender, active = true;
    return;
  end if;
  insert into public.staff_profiles (user_id, gender, pay_type, pay_rate_cents)
  values (p_user_id, p_gender, p_pay_type, p_pay_rate_cents)
  on conflict (user_id) do update set gender = excluded.gender, pay_type = excluded.pay_type, pay_rate_cents = excluded.pay_rate_cents;
end $$;
revoke execute on function public.setup_staff(uuid, text, public.app_role, public.gender, public.pay_type, int) from public, anon, authenticated;
grant execute on function public.setup_staff(uuid, text, public.app_role, public.gender, public.pay_type, int) to service_role;

-- Everyone signed in sees the active scholars; the office sees all.
create or replace function public.list_scholars()
returns table (id uuid, full_name text, gender public.gender, languages text[], specialities text[], bio text,
               photo_url text, timezone text, slot_minutes int, is_lead boolean, active boolean)
language sql stable security definer set search_path = '' as $$
  select sp.user_id, p.full_name, sp.gender, sp.languages, sp.specialities, sp.bio, sp.photo_url, sp.timezone,
         sp.slot_minutes, sp.is_lead, sp.active
  from public.scholar_profiles sp join public.profiles p on p.id = sp.user_id
  where auth.uid() is not null and (sp.active or private.is_office() or sp.user_id = auth.uid())
  order by p.full_name
$$;

create or replace function public.save_my_scholar_profile(p_bio text, p_languages text[], p_specialities text[],
                                                          p_slot_minutes int, p_timezone text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.scholar_profiles where user_id = auth.uid()) or private.my_role() <> 'scholar' then
    raise exception 'only a scholar has a scholar profile' using errcode = '42501';
  end if;
  if not exists (select 1 from pg_catalog.pg_timezone_names where name = p_timezone) then
    raise exception 'Pick a time zone, like Europe/London or Asia/Karachi' using errcode = '22023';
  end if;
  if p_slot_minutes not in (15, 30) then
    raise exception 'Calls are 15 or 30 minutes' using errcode = '22023';
  end if;
  update public.scholar_profiles
     set bio = left(trim(coalesce(p_bio, '')), 600), languages = coalesce(p_languages, '{}'),
         specialities = coalesce(p_specialities, '{}'), slot_minutes = p_slot_minutes, timezone = p_timezone
   where user_id = auth.uid();
end $$;

-- The scholar's weekly times: [{weekday, start, end}] replaces them all.
create or replace function public.set_my_scholar_availability(p_rows jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare r jsonb; n int := 0;
begin
  if not exists (select 1 from public.scholar_profiles where user_id = auth.uid()) or private.my_role() <> 'scholar' then
    raise exception 'only a scholar sets call times' using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_rows, '[]')) <> 'array' then
    raise exception 'times must be a list' using errcode = '22023';
  end if;
  delete from public.scholar_availability where scholar_id = auth.uid();
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    begin
      insert into public.scholar_availability (scholar_id, weekday, start_time, end_time)
      values (auth.uid(), (r ->> 'weekday')::int, (r ->> 'start')::time, (r ->> 'end')::time);
    exception when check_violation or invalid_datetime_format or invalid_text_representation or datetime_field_overflow then
      raise exception 'Each time needs a day and an end after its start' using errcode = '22023';
    end;
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function public.admin_save_scholar(p_user_id uuid, p_active boolean, p_is_lead boolean, p_gender public.gender)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin manages scholars' using errcode = '42501';
  end if;
  update public.scholar_profiles
     set active = coalesce(p_active, active), is_lead = coalesce(p_is_lead, is_lead), gender = coalesce(p_gender, gender)
   where user_id = p_user_id;
  if not found then
    raise exception 'no such scholar' using errcode = 'P0002';
  end if;
end $$;

-- ---------------------------------------------------------------- who may ask or book
-- Parents, readers who say they are 18 or over, and adult learners. Learners
-- under 18 and staff can't.
create or replace function private.check_scholar_user(p_adult boolean, p_what text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_role public.app_role := private.my_role();
begin
  if v_role = 'learner' and not private.is_adult_learner() then
    raise exception 'Learners under 18 can''t % directly. Ask your parent to do it.', p_what using errcode = '42501';
  end if;
  if v_role is null or v_role not in ('parent', 'reader', 'learner') then
    raise exception 'Only families and readers can % here', p_what using errcode = '42501';
  end if;
  if v_role = 'reader' and not coalesce(p_adult, false) then
    raise exception 'Please confirm you are 18 or over. Under-18s: a parent can % for you.', p_what using errcode = '22023';
  end if;
end $$;

-- ---------------------------------------------------------------- questions
create or replace function public.ask_scholar(p_category text, p_body text, p_keep_private boolean default false,
                                              p_prefer_female boolean default false, p_allow_publish boolean default false,
                                              p_adult boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not private.setting_on('ask_scholar_enabled') then
    raise exception 'Ask a scholar is turned off' using errcode = '42501';
  end if;
  perform private.check_scholar_user(p_adult, 'ask a scholar');
  if length(trim(coalesce(p_body, ''))) = 0 then
    raise exception 'Write your question' using errcode = '22023';
  end if;
  if length(p_body) > 2000 then
    raise exception 'Keep the question under 2000 characters' using errcode = '22023';
  end if;
  if p_category is null or p_category not in ('quran_tajweed', 'salah', 'fasting', 'zakat', 'family', 'other') then
    raise exception 'Pick a topic' using errcode = '22023';
  end if;
  insert into public.scholar_questions (asker_id, category, body, keep_private, prefer_female, allow_publish, due_at)
  values (auth.uid(), p_category, trim(p_body), coalesce(p_keep_private, false), coalesce(p_prefer_female, false),
          coalesce(p_allow_publish, false), now() + make_interval(hours => private.setting_int('scholar_answer_due_hours', 72)))
  returning id into v_id;
  -- Lead scholars (who assign) are told; the queue shows it to every scholar.
  perform private.notify(sp.user_id, 'scholar_question', 'New question for the scholars',
                         'A new question is waiting in the queue.', jsonb_build_object('question_id', v_id, 'route', '/scholar'))
  from public.scholar_profiles sp where sp.active and sp.is_lead;
  return v_id;
end $$;

-- One follow-up per answered question, to the same scholar.
create or replace function public.ask_scholar_follow_up(p_question_id uuid, p_body text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions; v_id uuid; v_scholar_on boolean;
begin
  select * into q from public.scholar_questions where id = p_question_id;
  if q.id is null or q.asker_id is distinct from auth.uid() then
    raise exception 'not your question' using errcode = '42501';
  end if;
  if not private.setting_on('ask_scholar_enabled') then
    raise exception 'Ask a scholar is turned off' using errcode = '42501';
  end if;
  if q.parent_id is not null then
    raise exception 'A follow-up can''t have its own follow-up. Ask a new question instead.' using errcode = '22023';
  end if;
  if q.status <> 'answered' then
    raise exception 'Wait for the answer before asking a follow-up' using errcode = '22023';
  end if;
  if exists (select 1 from public.scholar_questions where parent_id = p_question_id) then
    raise exception 'You have already asked a follow-up to this question' using errcode = '22023';
  end if;
  if length(trim(coalesce(p_body, ''))) = 0 or length(p_body) > 2000 then
    raise exception 'Write your follow-up (up to 2000 characters)' using errcode = '22023';
  end if;
  v_scholar_on := exists (select 1 from public.scholar_profiles where user_id = q.scholar_id and active);
  insert into public.scholar_questions (asker_id, parent_id, category, body, keep_private, prefer_female, allow_publish,
                                        scholar_id, status, assigned_at, due_at)
  values (auth.uid(), q.id, q.category, trim(p_body), q.keep_private, q.prefer_female, false,
          case when v_scholar_on then q.scholar_id end, case when v_scholar_on then 'assigned' else 'open' end,
          case when v_scholar_on then now() end,
          now() + make_interval(hours => private.setting_int('scholar_answer_due_hours', 72)))
  returning id into v_id;
  if v_scholar_on then
    perform private.notify(q.scholar_id, 'scholar_question', 'A follow-up question',
                           'Someone you answered asked a follow-up.', jsonb_build_object('question_id', v_id, 'route', '/scholar'));
  end if;
  return v_id;
end $$;

create or replace function private.check_scholar_for(q public.scholar_questions, p_scholar_id uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
declare sp public.scholar_profiles;
begin
  select * into sp from public.scholar_profiles where user_id = p_scholar_id;
  if sp.user_id is null or not sp.active or (select role from public.profiles where id = p_scholar_id) <> 'scholar' then
    raise exception 'Pick an active scholar' using errcode = '22023';
  end if;
  if q.prefer_female and sp.gender <> 'female' then
    raise exception 'The asker asked for a female scholar' using errcode = '22023';
  end if;
end $$;

-- The office or a lead scholar gives a question to a scholar.
create or replace function public.assign_scholar_question(p_question_id uuid, p_scholar_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_office() and not private.is_lead_scholar() then
    raise exception 'only the office or a lead scholar assigns questions' using errcode = '42501';
  end if;
  select * into q from public.scholar_questions where id = p_question_id;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status = 'answered' then
    raise exception 'This question is already answered' using errcode = '22023';
  end if;
  perform private.check_scholar_for(q, p_scholar_id);
  update public.scholar_questions set scholar_id = p_scholar_id, status = 'assigned', assigned_at = now() where id = q.id;
  perform private.notify(p_scholar_id, 'scholar_question', 'A question for you',
                         'A question was given to you to answer.', jsonb_build_object('question_id', q.id, 'route', '/scholar'));
end $$;

-- A scholar takes a question from the queue.
create or replace function public.claim_scholar_question(p_question_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar takes questions' using errcode = '42501';
  end if;
  select * into q from public.scholar_questions where id = p_question_id for update;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status <> 'open' then
    raise exception 'Another scholar has this question' using errcode = '22023';
  end if;
  perform private.check_scholar_for(q, auth.uid());
  update public.scholar_questions set scholar_id = auth.uid(), status = 'assigned', assigned_at = now() where id = q.id;
end $$;

-- The scholar answers (taking it from the queue if nobody has it yet).
create or replace function public.answer_scholar_question(p_question_id uuid, p_body text)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar answers questions' using errcode = '42501';
  end if;
  select * into q from public.scholar_questions where id = p_question_id for update;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status = 'answered' then
    raise exception 'This question is already answered' using errcode = '22023';
  end if;
  if q.status = 'open' then
    perform private.check_scholar_for(q, auth.uid());
  elsif q.scholar_id is distinct from auth.uid() then
    raise exception 'This question is given to another scholar' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_body, ''))) = 0 or length(p_body) > 4000 then
    raise exception 'Write the answer (up to 4000 characters)' using errcode = '22023';
  end if;
  insert into public.scholar_answers (question_id, scholar_id, body) values (q.id, auth.uid(), trim(p_body));
  update public.scholar_questions
     set status = 'answered', answered_at = now(), scholar_id = auth.uid(), assigned_at = coalesce(assigned_at, now())
   where id = q.id;
  perform private.notify(q.asker_id, 'scholar_answer', 'Your question has an answer',
                         'A scholar answered your question. Open Scholars to read it.',
                         jsonb_build_object('question_id', q.id, 'route', '/' || (select role::text from public.profiles where id = q.asker_id)));
end $$;

-- The asker allows (or stops) an anonymised copy in the library. Stopping it
-- takes an approved copy out.
create or replace function public.set_question_publish(p_question_id uuid, p_allow boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.scholar_questions set allow_publish = coalesce(p_allow, false),
         publish_status = case when coalesce(p_allow, false) then publish_status else 'none' end
   where id = p_question_id and asker_id = auth.uid();
  if not found then
    raise exception 'not your question' using errcode = '42501';
  end if;
  if not coalesce(p_allow, false) then
    delete from public.scholar_qa_library where question_id = p_question_id;
  end if;
end $$;

-- The Admin approves an anonymised copy (with names and details taken out).
create or replace function public.approve_scholar_publish(p_question_id uuid, p_question text, p_answer text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions; v_id uuid;
begin
  if not private.is_admin() then
    raise exception 'only the Admin publishes to the library' using errcode = '42501';
  end if;
  select * into q from public.scholar_questions where id = p_question_id;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status <> 'answered' then
    raise exception 'Only answered questions can be published' using errcode = '22023';
  end if;
  if not q.allow_publish then
    raise exception 'The asker has not allowed publishing' using errcode = '22023';
  end if;
  if length(trim(coalesce(p_question, ''))) = 0 or length(trim(coalesce(p_answer, ''))) = 0 then
    raise exception 'Write the question and answer as they will appear' using errcode = '22023';
  end if;
  insert into public.scholar_qa_library (question_id, category, question, answer, approved_by, approved_at)
  values (q.id, q.category, trim(p_question), trim(p_answer), auth.uid(), now())
  on conflict (question_id) do update set question = excluded.question, answer = excluded.answer,
    approved_by = excluded.approved_by, approved_at = excluded.approved_at
  returning id into v_id;
  update public.scholar_questions set publish_status = 'approved' where id = q.id;
  return v_id;
end $$;

create or replace function public.reject_scholar_publish(p_question_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin publishes to the library' using errcode = '42501';
  end if;
  update public.scholar_questions set publish_status = 'rejected' where id = p_question_id;
  delete from public.scholar_qa_library where question_id = p_question_id;
end $$;

-- Questions the caller may see, with the names they may see. Scholars see
-- the asker's name only when the asker did not keep it private; the office
-- always does.
create or replace function public.scholar_questions_list()
returns table (id uuid, parent_id uuid, category text, body text, status text, asked_by_me boolean, asker_name text,
               scholar_id uuid, scholar_name text, keep_private boolean, prefer_female boolean, allow_publish boolean,
               publish_status text, answer text, answered_at timestamptz, created_at timestamptz, due_at timestamptz,
               overdue boolean, has_follow_up boolean)
language sql stable security definer set search_path = '' as $$
  select q.id, q.parent_id, q.category, q.body, q.status, q.asker_id = auth.uid(),
         case when q.asker_id = auth.uid() or private.is_office() or not q.keep_private then private.person_name(q.asker_id) end,
         q.scholar_id, case when q.scholar_id is not null then private.person_name(q.scholar_id) end,
         q.keep_private, q.prefer_female, q.allow_publish, q.publish_status,
         a.body, q.answered_at, q.created_at, q.due_at,
         q.status <> 'answered' and now() > q.due_at,
         exists (select 1 from public.scholar_questions f where f.parent_id = q.id)
  from public.scholar_questions q
  left join public.scholar_answers a on a.question_id = q.id
  where auth.uid() is not null and private.can_see_question(q)
  order by q.created_at desc
  limit 500
$$;

-- The library, for anyone signed in while it is on (and the office).
create or replace function public.qa_library(p_category text default null, p_search text default null)
returns table (id uuid, category text, question text, answer text, approved_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select l.id, l.category, l.question, l.answer, l.approved_at
  from public.scholar_qa_library l
  where auth.uid() is not null
    and (private.setting_on('qa_library_enabled') or private.is_office())
    and (p_category is null or l.category = p_category)
    and (coalesce(trim(p_search), '') = '' or l.question ilike '%' || trim(p_search) || '%' or l.answer ilike '%' || trim(p_search) || '%')
  order by l.approved_at desc
  limit 200
$$;

-- ---------------------------------------------------------------- call times
-- A scholar's slots from their weekly times, in their own time zone.
create or replace function private.scholar_slots(p_scholar_id uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.st, s.st + make_interval(mins => sp.slot_minutes)
  from public.scholar_profiles sp
  cross join lateral generate_series(((p_from at time zone sp.timezone)::date - 1)::timestamp,
                                     ((p_to at time zone sp.timezone)::date + 1)::timestamp, interval '1 day') d(day)
  join public.scholar_availability a on a.scholar_id = sp.user_id and a.weekday = extract(isodow from d.day)::int
  cross join lateral generate_series((d.day::date + a.start_time) at time zone sp.timezone,
                                     (d.day::date + a.end_time) at time zone sp.timezone - make_interval(mins => sp.slot_minutes),
                                     make_interval(mins => sp.slot_minutes)) s(st)
  where sp.user_id = p_scholar_id and s.st >= p_from and s.st < p_to
$$;

-- Is this slot free to book (ignoring one booking, when moving it)?
create or replace function private.scholar_slot_open(p_scholar_id uuid, p_starts_at timestamptz, p_ignore uuid default null)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.scholar_profiles where user_id = p_scholar_id and active)
     and p_starts_at >= now() + interval '1 hour'
     and p_starts_at < now() + interval '29 days'
     and exists (select 1 from private.scholar_slots(p_scholar_id, p_starts_at - interval '1 minute', p_starts_at + interval '1 minute') s
                 where s.starts_at = p_starts_at)
     and not exists (select 1 from public.scholar_bookings b
                     where b.scholar_id = p_scholar_id and b.status = 'booked' and b.id is distinct from p_ignore
                       and tstzrange(b.starts_at, b.ends_at) && tstzrange(p_starts_at,
                             p_starts_at + make_interval(mins => (select slot_minutes from public.scholar_profiles where user_id = p_scholar_id))))
$$;

-- Free slots (from an hour ahead, up to 4 weeks), shown in the caller's own
-- time zone by the app.
create or replace function public.scholar_open_slots(p_scholar_id uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.starts_at, s.ends_at
  from private.scholar_slots(p_scholar_id, greatest(p_from, now() + interval '1 hour'), least(p_to, now() + interval '29 days')) s
  where auth.uid() is not null
    and exists (select 1 from public.scholar_profiles where user_id = p_scholar_id and active)
    and not exists (select 1 from public.scholar_bookings b
                    where b.scholar_id = p_scholar_id and b.status = 'booked'
                      and tstzrange(b.starts_at, b.ends_at) && tstzrange(s.starts_at, s.ends_at))
  order by 1
$$;

-- ---------------------------------------------------------------- calls
create or replace function public.book_scholar_call(p_scholar_id uuid, p_starts_at timestamptz, p_topic text default '',
                                                    p_student_id uuid default null, p_parent_present boolean default false,
                                                    p_adult boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_minutes int;
  v_currency text := private.my_currency();
begin
  if not private.setting_on('book_scholar_enabled') then
    raise exception 'Booking a call with a scholar is turned off' using errcode = '42501';
  end if;
  perform private.check_scholar_user(p_adult, 'book a call');
  if p_student_id is not null then
    -- A call for a child: only their parent books it, and is present.
    if private.my_role() <> 'parent' or not exists (select 1 from public.students s
                                                    where s.id = p_student_id and s.family_id = private.my_family_id()) then
      raise exception 'You can book only for your own learners' using errcode = '42501';
    end if;
    -- Under-18s must have their parent there; a parent booking for any of
    -- their learners is there too (adult learners book for themselves).
    if not coalesce(p_parent_present, false) then
      raise exception 'A parent must be present for the whole call with a child' using errcode = '22023';
    end if;
  end if;
  if length(coalesce(p_topic, '')) > 500 then
    raise exception 'Keep the topic under 500 characters' using errcode = '22023';
  end if;
  if private.scholar_call_price(v_currency) > 0 then
    raise exception 'Paid calls are not open yet. Please check again later.' using errcode = '22023';
  end if;
  if not private.scholar_slot_open(p_scholar_id, p_starts_at) then
    raise exception 'That time is not free. Pick another time.' using errcode = '22023';
  end if;
  select slot_minutes into v_minutes from public.scholar_profiles where user_id = p_scholar_id;
  begin
    insert into public.scholar_bookings (scholar_id, booker_id, student_id, starts_at, ends_at, topic, parent_present,
                                         price_cents, currency)
    values (p_scholar_id, auth.uid(), p_student_id, p_starts_at, p_starts_at + make_interval(mins => v_minutes),
            trim(coalesce(p_topic, '')), p_student_id is not null,
            0, v_currency::public.currency)
    returning id into v_id;
  exception when exclusion_violation then
    raise exception 'That time was just taken. Pick another time.' using errcode = '22023';
  end;
  perform private.notify(p_scholar_id, 'scholar_call', 'New call booked',
                         private.person_name(auth.uid()) || ' booked a call with you.',
                         jsonb_build_object('booking_id', v_id, 'route', '/scholar'));
  return v_id;
end $$;

-- The caller may change or cancel up to scholar_cancel_hours before; the
-- scholar and the office may cancel any time before the end.
create or replace function private.caller_may_change(b public.scholar_bookings)
returns boolean language sql stable security definer set search_path = '' as $$
  select b.booker_id = auth.uid() and b.status = 'booked'
     and now() <= b.starts_at - make_interval(hours => private.setting_int('scholar_cancel_hours', 12))
$$;

create or replace function public.cancel_scholar_call(p_booking_id uuid, p_reason text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or b.scholar_id = auth.uid() or private.is_office()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  if b.status <> 'booked' then
    raise exception 'This call is already cancelled' using errcode = '22023';
  end if;
  if now() > b.ends_at then
    raise exception 'This call has ended' using errcode = '22023';
  end if;
  if b.booker_id = auth.uid() and b.scholar_id <> auth.uid() and not private.is_office() and not private.caller_may_change(b) then
    raise exception 'Calls can be cancelled up to % hours before. Contact the academy.',
      private.setting_int('scholar_cancel_hours', 12) using errcode = '22023';
  end if;
  update public.scholar_bookings
     set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason = nullif(trim(coalesce(p_reason, '')), '')
   where id = b.id;
  perform private.notify(who, 'scholar_call', 'Call cancelled',
                         'The call on ' || to_char(b.starts_at at time zone 'UTC', 'DD Mon HH24:MI') || ' UTC was cancelled.',
                         jsonb_build_object('booking_id', b.id))
  from unnest(array[b.booker_id, b.scholar_id]) who where who <> auth.uid();
end $$;

create or replace function public.reschedule_scholar_call(p_booking_id uuid, p_starts_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or b.booker_id is distinct from auth.uid() then
    raise exception 'not your call' using errcode = '42501';
  end if;
  if not private.caller_may_change(b) then
    raise exception 'Calls can be moved up to % hours before. Contact the academy.',
      private.setting_int('scholar_cancel_hours', 12) using errcode = '22023';
  end if;
  if not private.scholar_slot_open(b.scholar_id, p_starts_at, b.id) then
    raise exception 'That time is not free. Pick another time.' using errcode = '22023';
  end if;
  begin
    update public.scholar_bookings
       set starts_at = p_starts_at, ends_at = p_starts_at + (b.ends_at - b.starts_at), reminder_sent_at = null
     where id = b.id;
  exception when exclusion_violation then
    raise exception 'That time was just taken. Pick another time.' using errcode = '22023';
  end;
  perform private.notify(b.scholar_id, 'scholar_call', 'Call moved',
                         private.person_name(auth.uid()) || ' moved their call.', jsonb_build_object('booking_id', b.id, 'route', '/scholar'));
end $$;

-- How a call runs: its own way while that is still on, else the default.
create or replace function private.call_provider(b public.scholar_bookings)
returns text language sql stable security definer set search_path = '' as $$
  select case when b.video_provider is not null and private.video_on(b.video_provider) then b.video_provider
              else private.video_default() end
$$;

-- The scholar pastes the call's Google Meet link (any time before the end).
create or replace function public.set_scholar_call_link(p_booking_id uuid, p_url text)
returns text language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings; v_url text;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or (b.scholar_id is distinct from auth.uid() and not private.is_office()) then
    raise exception 'only the call''s scholar sets its link' using errcode = '42501';
  end if;
  if not private.video_on('google_meet') then
    raise exception 'Google Meet is switched off. Start the call in the app instead.' using errcode = '22023';
  end if;
  if b.status <> 'booked' or now() > b.ends_at then
    raise exception 'This call is cancelled or over' using errcode = '22023';
  end if;
  v_url := private.clean_meet_url(p_url);
  update public.scholar_bookings set meet_url = v_url, meet_url_set_at = now(), video_provider = 'google_meet' where id = b.id;
  return v_url;
end $$;

-- The scholar starts the call in the app (from 30 minutes before).
create or replace function public.start_scholar_call_in_app(p_booking_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or (b.scholar_id is distinct from auth.uid() and not private.is_office()) then
    raise exception 'only the call''s scholar starts it' using errcode = '42501';
  end if;
  if not private.video_on('livekit') then
    raise exception 'In-app video is switched off. Use Google Meet instead.' using errcode = '22023';
  end if;
  if b.status <> 'booked' or now() > b.ends_at then
    raise exception 'This call is cancelled or over' using errcode = '22023';
  end if;
  if now() < b.starts_at - interval '30 minutes' then
    raise exception 'The call can be started from 30 minutes before' using errcode = '22023';
  end if;
  update public.scholar_bookings set video_provider = 'livekit', in_app_started_at = coalesce(in_app_started_at, now()) where id = b.id;
  perform private.notify(b.booker_id, 'scholar_call', 'Your call has started', 'Tap Join call to open it in the app.',
                         jsonb_build_object('booking_id', b.id));
end $$;

-- Join, like class_join_info: Meet opens 10 minutes before once the scholar
-- pasted the link; in-app opens 10 minutes before or once the scholar
-- started it. The livekit-token function gives a room ticket only for an
-- in-app call the caller may join now.
create or replace function public.scholar_call_join_info(p_booking_id uuid)
returns table (booking_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz,
               can_join boolean, provider text, meet_url text, started boolean)
language plpgsql stable security definer set search_path = '' as $$
declare b public.scholar_bookings; v_role text; v_provider text; v_url text; v_open boolean; v_name text;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or b.scholar_id = auth.uid() or private.is_office()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  v_role := case when b.scholar_id = auth.uid() then 'scholar' when b.booker_id = auth.uid() then 'caller' else 'observer' end;
  v_provider := private.call_provider(b);
  v_open := b.status = 'booked' and now() <= b.ends_at;
  v_url := case when v_provider = 'google_meet' and v_open
                     and (v_role in ('scholar', 'observer') or now() >= b.starts_at - interval '10 minutes')
                then b.meet_url end;
  v_name := private.person_name(auth.uid());
  if v_role = 'caller' and b.student_id is not null then
    v_name := v_name || ' with ' || coalesce((select full_name from public.students where id = b.student_id), 'their child');
  end if;
  return query select b.id, 'scholar-' || b.id::text, v_role, v_name, b.starts_at - interval '10 minutes', b.ends_at,
    v_open and case when v_provider = 'google_meet' then v_url is not null
                    else b.in_app_started_at is not null or now() >= b.starts_at - interval '10 minutes' end,
    v_provider, v_url,
    case when v_provider = 'google_meet' then b.meet_url is not null else b.in_app_started_at is not null end;
end $$;

-- Calls the caller may see, with names.
create or replace function public.scholar_calls_list(p_from timestamptz, p_to timestamptz)
returns table (id uuid, scholar_id uuid, scholar_name text, booker_name text, student_name text, starts_at timestamptz,
               ends_at timestamptz, status text, topic text, parent_present boolean, provider text, started boolean,
               mine boolean, i_am_scholar boolean, can_change boolean, cancel_reason text)
language sql stable security definer set search_path = '' as $$
  select b.id, b.scholar_id, private.person_name(b.scholar_id), private.person_name(b.booker_id),
         (select s.full_name from public.students s where s.id = b.student_id),
         b.starts_at, b.ends_at, b.status, b.topic, b.parent_present, private.call_provider(b),
         case when private.call_provider(b) = 'google_meet' then b.meet_url is not null else b.in_app_started_at is not null end,
         b.booker_id = auth.uid(), b.scholar_id = auth.uid(), private.caller_may_change(b), b.cancel_reason
  from public.scholar_bookings b
  where (b.booker_id = auth.uid() or b.scholar_id = auth.uid() or private.is_office())
    and b.ends_at >= p_from and b.starts_at < p_to
  order by b.starts_at
  limit 500
$$;

-- Reminders 15 minutes before (every minute with pg_cron, like class reminders).
create or replace function public.queue_scholar_call_reminders()
returns int language plpgsql security definer set search_path = '' as $$
declare n int := 0; b public.scholar_bookings;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  for b in select * from public.scholar_bookings
           where status = 'booked' and reminder_sent_at is null
             and starts_at > now() and starts_at <= now() + interval '15 minutes' for update skip locked loop
    perform private.notify(who.user_id, 'scholar_call', 'Call in 15 minutes',
                           case when who.is_scholar then 'Your call with ' || private.person_name(b.booker_id) || ' starts soon.'
                                else 'Your call with ' || private.person_name(b.scholar_id) || ' starts soon. Tap Join call.' end,
                           jsonb_build_object('booking_id', b.id))
    from (values (b.booker_id, false), (b.scholar_id, true)) who(user_id, is_scholar);
    update public.scholar_bookings set reminder_sent_at = now() where id = b.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- "Report a concern" after a call: the caller or the scholar; the Admins are told.
create or replace function public.report_scholar_call_concern(p_booking_id uuid, p_details text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings; v_id uuid;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or b.scholar_id = auth.uid()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_details, ''))) = 0 or length(p_details) > 2000 then
    raise exception 'Tell us what happened (up to 2000 characters)' using errcode = '22023';
  end if;
  insert into public.scholar_call_concerns (booking_id, reporter_id, details) values (b.id, auth.uid(), trim(p_details))
  returning id into v_id;
  perform private.notify(p.id, 'concern', 'A concern about a scholar call', 'Open Scholars, Concerns, to read it.',
                         jsonb_build_object('concern_id', v_id, 'route', '/admin'))
  from public.profiles p where p.role = 'admin' and p.status = 'active';
  return v_id;
end $$;

create or replace function public.scholar_call_concerns_list()
returns table (id uuid, booking_id uuid, reporter_name text, scholar_name text, call_at timestamptz, details text,
               created_at timestamptz, handled_at timestamptz, outcome text)
language sql stable security definer set search_path = '' as $$
  select c.id, c.booking_id, case when c.reporter_id is not null then private.person_name(c.reporter_id) end,
         case when b.id is not null then private.person_name(b.scholar_id) end, b.starts_at, c.details, c.created_at,
         c.handled_at, c.outcome
  from public.scholar_call_concerns c left join public.scholar_bookings b on b.id = c.booking_id
  where private.is_admin() or c.reporter_id = auth.uid()
  order by c.created_at desc
$$;

create or replace function public.close_scholar_call_concern(p_concern_id uuid, p_outcome text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin handles concerns' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_outcome, ''))) = 0 then
    raise exception 'Write what was done' using errcode = '22023';
  end if;
  update public.scholar_call_concerns set handled_at = now(), handled_by = auth.uid(), outcome = trim(p_outcome)
   where id = p_concern_id;
end $$;

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'public.scholar_settings()',
    'public.admin_set_scholar_settings(boolean, boolean, boolean, int, int, jsonb)',
    'public.list_scholars()',
    'public.save_my_scholar_profile(text, text[], text[], int, text)',
    'public.set_my_scholar_availability(jsonb)',
    'public.admin_save_scholar(uuid, boolean, boolean, public.gender)',
    'public.ask_scholar(text, text, boolean, boolean, boolean, boolean)',
    'public.ask_scholar_follow_up(uuid, text)',
    'public.assign_scholar_question(uuid, uuid)',
    'public.claim_scholar_question(uuid)',
    'public.answer_scholar_question(uuid, text)',
    'public.set_question_publish(uuid, boolean)',
    'public.approve_scholar_publish(uuid, text, text)',
    'public.reject_scholar_publish(uuid)',
    'public.scholar_questions_list()',
    'public.qa_library(text, text)',
    'public.scholar_open_slots(uuid, timestamptz, timestamptz)',
    'public.book_scholar_call(uuid, timestamptz, text, uuid, boolean, boolean)',
    'public.cancel_scholar_call(uuid, text)',
    'public.reschedule_scholar_call(uuid, timestamptz)',
    'public.set_scholar_call_link(uuid, text)',
    'public.start_scholar_call_in_app(uuid)',
    'public.scholar_call_join_info(uuid)',
    'public.scholar_calls_list(timestamptz, timestamptz)',
    'public.queue_scholar_call_reminders()',
    'public.report_scholar_call_concern(uuid, text)',
    'public.scholar_call_concerns_list()',
    'public.close_scholar_call_concern(uuid, text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

revoke execute on function private.setting_on(text), private.person_name(uuid), private.is_adult_learner(),
  private.clean_meet_url(text), private.is_scholar(), private.is_lead_scholar(), private.my_scholar_gender(),
  private.can_see_question(public.scholar_questions), private.my_currency(), private.scholar_call_price(text),
  private.check_scholar_user(boolean, text), private.check_scholar_for(public.scholar_questions, uuid),
  private.scholar_slots(uuid, timestamptz, timestamptz), private.scholar_slot_open(uuid, timestamptz, uuid),
  private.caller_may_change(public.scholar_bookings), private.call_provider(public.scholar_bookings)
  from public, anon;
-- Used by the row level security policies above, so signed-in people run them.
grant execute on function private.is_scholar(), private.is_lead_scholar(), private.my_scholar_gender(),
  private.can_see_question(public.scholar_questions) to authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('scholar-call-reminders', '* * * * *', $job$select public.queue_scholar_call_reminders()$job$);
  end if;
end $$;

-- ===== supabase/migrations/20261241000100_modules.sql =====
-- B-068: Modules & permissions. The Admin switches every module on or off:
-- for everyone, per role, and per person.
--
--   public.modules          the catalogue: key, name, description, area, the
--                           roles it applies to (text, so roles added later,
--                           such as 'scholar', need no change here),
--                           default_on, locked (always on), gate.
--   public.module_settings  the Admin's choices: scope 'global' | 'role' |
--                           'person'. Resolution: person -> role -> global ->
--                           catalogue default. Locked modules are always on.
--
-- Gated modules: the Read side, donations and video already had global
-- switches in app_settings with their own server rules (reading needs the
-- content review; video keeps at least one way on). Those switches stay the
-- global gate: a gated module's "global" switch IS its app_settings key
-- (admin_set_module writes it, so the old rules still apply), and role and
-- person settings narrow it further. module_on = gate on AND resolution.
--
-- Video per person: one family or team can use a different provider. For a
-- class, private.class_video_on(session, provider) looks for a person
-- setting on the class's parent, then learner, then QC, then Teacher (the
-- first one found decides); without one, every participant's role setting
-- must allow it. If that leaves no way that is on, the global switches decide. private.class_provider uses it, so class_join_info,
-- mark_no_shows and the livekit-token check all follow.
--
-- Server enforcement: triggers on the tables behind each module refuse with
-- 42501 "This feature is turned off for your account" when the person doing
-- it (auth.uid(), whose role the module applies to) has it off. The office
-- acting for a family is not blocked by a family module. Push tokens and
-- class reminders are skipped quietly instead.
-- Direct writes to both tables are refused (no write policies); changes go
-- through admin_set_module / admin_clear_module_override (Admin only; the
-- Coordinator reads) and are written to audit_log.

-- ---------------------------------------------------------------- catalogue
create table public.modules (
  key text primary key check (key ~ '^[a-z][a-z0-9_]*$'),
  area text not null,
  name text not null,
  description text not null default '',
  roles text[] not null,
  default_on boolean not null default true,
  locked boolean not null default false,
  gate text,          -- app_settings key that is this module's global switch
  sort int not null default 0
);
alter table public.modules enable row level security;
revoke all on public.modules from anon, authenticated;
grant select on public.modules to authenticated;
create policy "signed in read the module catalogue" on public.modules for select to authenticated using (true);

insert into public.modules (key, area, name, description, roles, default_on, locked, gate, sort) values
  -- Always on (safety, legal, money records).
  ('sign_in', 'Account', 'Sign in', 'Signing in to Rattil.',
   '{parent,learner,teacher,qc,coordinator,admin,reader,scholar}', true, true, null, 10),
  ('account_privacy', 'Account', 'Delete account and copy my data', 'Required by data protection law.',
   '{parent,learner,teacher,qc,coordinator,admin,reader,scholar}', true, true, null, 11),
  ('safeguarding', 'Account', 'Safeguarding and consent', 'Consent records and reporting a safeguarding concern.',
   '{parent,learner,teacher,qc,coordinator,admin,reader,scholar}', true, true, null, 12),
  ('billing_records', 'Account', 'Billing and payment records', 'The parent''s bill, payments and receipts.',
   '{parent}', true, true, null, 13),
  -- Parent
  ('parent_today', 'Parent', 'Today', 'Today''s classes and Join class.', '{parent}', true, false, null, 100),
  ('parent_timetable', 'Parent', 'Timetable', 'Every class by day.', '{parent}', true, false, null, 101),
  ('parent_reports', 'Parent', 'Reports', 'Daily, weekly and assessment reports.', '{parent}', true, false, null, 102),
  ('parent_messages', 'Parent', 'Messages', 'Chat with the Teacher and QC.', '{parent}', true, false, null, 103),
  ('parent_change_time', 'Parent', 'Change class time', 'Move a learner to another time (twice a month).', '{parent}', true, false, null, 104),
  ('parent_cancel_class', 'Parent', 'Cancel a class', 'Cancel one class (make-up credit if early enough).', '{parent}', true, false, null, 105),
  ('parent_complaints', 'Parent', 'Complaints', 'Raise and follow complaints.', '{parent}', true, false, null, 106),
  ('parent_add_learner', 'Parent', 'Add a learner', 'Enrol another child or adult.', '{parent}', true, false, null, 107),
  ('parent_learner_logins', 'Parent', 'Learner app logins', 'Set up a username and PIN for a learner.', '{parent}', true, false, null, 108),
  ('parent_learner_view', 'Parent', 'Learner view', 'Open one child''s own app on the parent''s phone.', '{parent}', true, false, null, 109),
  -- Learner
  ('learner_home', 'Learner', 'Home', 'Next class, homework and the last remarks.', '{learner}', true, false, null, 200),
  ('learner_homework', 'Learner', 'Homework', 'Homework list and "I''ve done it".', '{learner}', true, false, null, 201),
  ('learner_progress', 'Learner', 'Progress', 'Quran journey, stars and reports.', '{learner}', true, false, null, 202),
  ('learner_timetable', 'Learner', 'Timetable', 'Every class by day.', '{learner}', true, false, null, 203),
  ('learner_messages', 'Learner', 'Messages', 'Chat with the Teacher and QC.', '{learner}', true, false, null, 204),
  -- Teacher
  ('teacher_today', 'Teacher', 'Today', 'Today''s classes.', '{teacher}', true, false, null, 300),
  ('teacher_accept', 'Teacher', 'Accept classes', 'Accept each class before it starts.', '{teacher}', true, false, null, 301),
  ('teacher_remarks', 'Teacher', 'Remarks', 'Write the lesson remarks after class.', '{teacher}', true, false, null, 302),
  ('teacher_timetable', 'Teacher', 'Timetable', 'Every class by day.', '{teacher}', true, false, null, 303),
  ('teacher_students', 'Teacher', 'Students', 'The Teacher''s learners.', '{teacher}', true, false, null, 304),
  ('teacher_pay', 'Teacher', 'Pay', 'Own pay from the payroll.', '{teacher}', true, false, null, 305),
  -- One thread per learner, shared by the family and the learner (no
  -- separate parent and learner threads), so one Messages module.
  ('teacher_messages', 'Teacher', 'Messages', 'Chat with families and learners.', '{teacher}', true, false, null, 306),
  -- QC
  ('qc_today', 'QC', 'Today', 'Today''s classes and starting them.', '{qc}', true, false, null, 400),
  ('qc_timetable', 'QC', 'Timetable', 'Every class by day.', '{qc}', true, false, null, 401),
  ('qc_meet_links', 'QC', 'Meet links', 'Prepare Google Meet rooms ahead.', '{qc}', true, false, null, 402),
  ('qc_assessments', 'QC', 'Assessments', 'Placement assessments.', '{qc}', true, false, null, 403),
  ('qc_daily_reports', 'QC', 'Daily reports', 'Send each class''s daily report.', '{qc}', true, false, null, 404),
  ('qc_weekly_reports', 'QC', 'Weekly reports', 'Send the weekly reports.', '{qc}', true, false, null, 405),
  ('qc_complaints', 'QC', 'Complaints', 'Handle complaints first.', '{qc}', true, false, null, 406),
  ('qc_team', 'QC', 'Team attendance', 'The team''s attendance sheet.', '{qc}', true, false, null, 407),
  ('qc_messages', 'QC', 'Messages', 'Chat with families and learners.', '{qc}', true, false, null, 408),
  -- Coordinator
  ('coord_classes', 'Coordinator', 'Classes monitor', 'Watch every class.', '{coordinator}', true, false, null, 500),
  ('coord_qcs', 'Coordinator', 'QC scorecards', 'How each QC is doing.', '{coordinator}', true, false, null, 501),
  ('coord_allotment', 'Coordinator', 'Allotment', 'Place new learners in a team.', '{coordinator}', true, false, null, 502),
  ('coord_requests', 'Coordinator', 'Requests', 'Time changes and other requests.', '{coordinator}', true, false, null, 503),
  ('coord_complaints', 'Coordinator', 'Complaints', 'Complaints the QC could not settle.', '{coordinator}', true, false, null, 504),
  -- Read side (gates: the Read side switches; reading needs the content review)
  ('read_quran', 'Quran and Adhkar', 'Read Quran', 'The Quran reader, bookmarks and place.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'read_quran_enabled', 600),
  ('quran_audio', 'Quran and Adhkar', 'Listen to the Quran', 'Recitation per ayah.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'quran_audio_enabled', 601),
  ('read_adhkar', 'Quran and Adhkar', 'Adhkar', 'Morning and evening adhkar with a counter.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'read_adhkar_enabled', 602),
  ('tasbeeh', 'Quran and Adhkar', 'Tasbeeh counter', 'A tap counter for dhikr.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'tasbeeh_enabled', 603),
  ('reader_enroll', 'Quran and Adhkar', 'Learn with a teacher', 'Enrol from a free reading account.', '{reader}', true, false, null, 604),
  -- Donations (gate: donations_enabled)
  ('donations', 'Donations', 'Donate', 'Give to the academy''s causes.',
   '{reader,parent,teacher,qc,coordinator,admin,scholar}', true, false, 'donations_enabled', 700),
  -- Video (gates: how classes run)
  ('video_meet', 'Video', 'Google Meet', 'Classes on Google Meet.', '{parent,learner,teacher,qc}', true, false, 'video_meet_enabled', 800),
  ('video_livekit', 'Video', 'In-app video', 'Classes in the Rattil class room.', '{parent,learner,teacher,qc}', true, false, 'video_livekit_enabled', 801),
  -- Notifications
  ('notifications_push', 'Notifications', 'Push notifications', 'Notices on the phone''s lock screen.',
   '{parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, null, 900),
  ('class_reminders', 'Notifications', 'Class reminders', 'A reminder before each class.', '{parent,learner,teacher,qc}', true, false, null, 901),
  -- Scholars (B-071; the role may arrive after this migration)
  ('ask_scholar', 'Scholars', 'Ask a scholar', 'Send a question to a scholar.', '{reader,parent,scholar}', true, false, null, 1000),
  ('book_scholar', 'Scholars', 'Book a call with a scholar', 'Book a video call in a scholar''s free time.', '{reader,parent,scholar}', true, false, null, 1001),
  ('qa_library', 'Scholars', 'Q&A library', 'Answered questions, published without names.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, null, 1002),
  ('scholar_questions', 'Scholars', 'Answer questions', 'The scholar''s question queue.', '{scholar}', true, false, null, 1003),
  ('scholar_calls', 'Scholars', 'Calls and availability', 'The scholar''s free times and booked calls.', '{scholar}', true, false, null, 1004)
on conflict (key) do nothing;

-- ---------------------------------------------------------------- settings
create table public.module_settings (
  id uuid primary key default gen_random_uuid(),
  module_key text not null references public.modules (key) on delete cascade,
  scope text not null check (scope in ('global', 'role', 'person')),
  role text,
  person_id uuid references public.profiles (id) on delete cascade,
  enabled boolean not null,
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now(),
  check ((scope = 'global' and role is null and person_id is null)
      or (scope = 'role' and role is not null and person_id is null)
      or (scope = 'person' and role is null and person_id is not null))
);
create unique index module_settings_global on public.module_settings (module_key) where scope = 'global';
create unique index module_settings_role on public.module_settings (module_key, role) where scope = 'role';
create unique index module_settings_person on public.module_settings (module_key, person_id) where scope = 'person';
create index module_settings_person_id on public.module_settings (person_id) where person_id is not null;

alter table public.module_settings enable row level security;
revoke all on public.module_settings from anon, authenticated;
grant select on public.module_settings to authenticated;
-- The office reads every setting; everyone reads the global and role ones
-- and their own person ones. No write policies: changes go through the RPCs.
create policy "read module settings" on public.module_settings for select to authenticated
  using (scope in ('global', 'role') or person_id = auth.uid() or private.is_office());

create trigger audit_module_settings after insert or update or delete on public.module_settings
  for each row execute function private.audit();

-- ---------------------------------------------------------------- resolution
-- A gate (app_settings switch) is on. Reading and listening also need the
-- content review, as before (B-069); video and donations their own switch.
create or replace function private.module_gate_on(p_gate text)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_gate is null
      or (coalesce((select (value #>> '{}') = 'true' from public.app_settings where key = p_gate), false)
          and (not private.is_reviewed_switch(p_gate) or private.read_content_reviewed()))
$$;

-- The Admin's choice for this person (person -> role -> global -> default),
-- without the gate. Locked modules and unknown keys are on.
create or replace function private.module_choice(p_user uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select case
    when m.key is null then true
    when m.locked then true
    else coalesce(
      (select s.enabled from public.module_settings s where s.module_key = m.key and s.scope = 'person' and s.person_id = p_user),
      (select s.enabled from public.module_settings s
        where s.module_key = m.key and s.scope = 'role'
          and s.role = (select p.role::text from public.profiles p where p.id = p_user)),
      (select s.enabled from public.module_settings s where s.module_key = m.key and s.scope = 'global'),
      m.default_on)
    end
  from (select 1) one
  left join public.modules m on m.key = p_key
$$;

-- Is this module on for this person? Gate and choice.
create or replace function private.module_on(p_user uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.module_choice(p_user, p_key)
     and coalesce((select m.locked or private.module_gate_on(m.gate) from public.modules m where m.key = p_key), true)
$$;

-- Refuse when the caller has this module off. Only for people the module
-- applies to (the office acting for a family is not blocked by a family module).
create or replace function private.require_module(p_key text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_role text := (select role::text from public.profiles where id = auth.uid());
begin
  if auth.uid() is null or v_role is null then
    return;
  end if;
  if not exists (select 1 from public.modules where key = p_key and v_role = any (roles)) then
    return;
  end if;
  if not private.module_on(auth.uid(), p_key) then
    raise exception 'This feature is turned off for your account' using errcode = '42501', hint = p_key;
  end if;
end $$;

-- The caller's modules: { key: on } for every module in the catalogue.
create or replace function public.my_modules()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(m.key, private.module_on(auth.uid(), m.key)), '{}'::jsonb)
  from public.modules m
  where auth.uid() is not null
$$;

-- One person's modules, with where each value comes from (Admin and
-- Coordinator; anyone for themselves).
create or replace function public.person_modules(p_person uuid)
returns table (module_key text, enabled boolean, source text, person_setting boolean)
language plpgsql stable security definer set search_path = '' as $$
declare v_role text := (select role::text from public.profiles where id = p_person);
begin
  if not (private.is_office() or p_person = auth.uid()) then
    raise exception 'only the office sees another person''s modules' using errcode = '42501';
  end if;
  return query
  select m.key,
         private.module_on(p_person, m.key),
         case
           when m.locked then 'locked'
           when ps.enabled is not null then 'person'
           when rs.enabled is not null then 'role'
           when gs.enabled is not null or m.gate is not null then 'global'
           else 'default' end,
         ps.enabled
  from public.modules m
  left join public.module_settings ps on ps.module_key = m.key and ps.scope = 'person' and ps.person_id = p_person
  left join public.module_settings rs on rs.module_key = m.key and rs.scope = 'role' and rs.role = v_role
  left join public.module_settings gs on gs.module_key = m.key and gs.scope = 'global'
  where v_role = any (m.roles)
  order by m.sort;
end $$;

-- Everyone the Admin can set modules for.
create or replace function public.module_people()
returns table (id uuid, full_name text, role text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office lists people' using errcode = '42501';
  end if;
  return query select p.id, p.full_name, p.role::text from public.profiles p order by p.role::text, p.full_name;
end $$;

-- ---------------------------------------------------------------- Admin changes
create or replace function private.check_module_target(p_key text, p_scope text, p_role text, p_person uuid)
returns public.modules language plpgsql stable security definer set search_path = '' as $$
declare v_m public.modules;
begin
  if not private.is_admin() then
    raise exception 'Only the Admin changes modules' using errcode = '42501';
  end if;
  select * into v_m from public.modules where key = p_key;
  if v_m.key is null then
    raise exception 'no such module: %', p_key using errcode = '22023';
  end if;
  if v_m.locked then
    raise exception '% is always on and can''t be changed', v_m.name using errcode = '22023';
  end if;
  if p_scope not in ('global', 'role', 'person') then
    raise exception 'scope must be global, role or person' using errcode = '22023';
  end if;
  if p_scope = 'role' and (p_role is null or not (p_role = any (v_m.roles))) then
    raise exception '% does not apply to %', v_m.name, coalesce(p_role, 'no role') using errcode = '22023';
  end if;
  if p_scope = 'person' and not exists (
       select 1 from public.profiles p where p.id = p_person and p.role::text = any (v_m.roles)) then
    raise exception '% does not apply to this person', v_m.name using errcode = '22023';
  end if;
  return v_m;
end $$;

create or replace function public.admin_set_module(p_key text, p_scope text, p_role text, p_person_id uuid, p_enabled boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_m public.modules := private.check_module_target(p_key, p_scope, p_role, p_person_id);
  v_other text;
begin
  if p_enabled is null then
    raise exception 'say on or off' using errcode = '22023';
  end if;
  if p_scope = 'global' and v_m.gate is not null then
    -- The module's global switch is its old setting, with its old rules.
    if v_m.gate in ('video_meet_enabled', 'video_livekit_enabled') then
      v_other := case v_m.gate when 'video_meet_enabled' then 'livekit' else 'google_meet' end;
      if not p_enabled and not private.video_on(v_other) then
        raise exception 'Keep Google Meet or in-app video switched on' using errcode = '22023';
      end if;
      perform public.admin_set_video_options(
        case when v_m.gate = 'video_meet_enabled' then p_enabled else private.video_on('google_meet') end,
        case when v_m.gate = 'video_livekit_enabled' then p_enabled else private.video_on('livekit') end,
        case when not p_enabled and private.video_default() <> v_other then v_other else private.video_default() end);
    else
      insert into public.app_settings (key, value, updated_at) values (v_m.gate, to_jsonb(p_enabled), now())
      on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
    end if;
    insert into public.audit_log (actor_id, table_name, row_id, action, new_data)
    values (auth.uid(), 'app_settings', v_m.gate, 'UPDATE', jsonb_build_object('module', p_key, 'enabled', p_enabled));
    return public.my_modules();
  end if;

  if p_scope = 'global' then
    insert into public.module_settings (module_key, scope, enabled, updated_by)
    values (p_key, 'global', p_enabled, auth.uid())
    on conflict (module_key) where scope = 'global'
    do update set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
  elsif p_scope = 'role' then
    insert into public.module_settings (module_key, scope, role, enabled, updated_by)
    values (p_key, 'role', p_role, p_enabled, auth.uid())
    on conflict (module_key, role) where scope = 'role'
    do update set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
  else
    insert into public.module_settings (module_key, scope, person_id, enabled, updated_by)
    values (p_key, 'person', p_person_id, p_enabled, auth.uid())
    on conflict (module_key, person_id) where scope = 'person'
    do update set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
  end if;
  return public.my_modules();
end $$;

-- Back to "inherit": the role follows everyone, the person follows the role.
create or replace function public.admin_clear_module_override(p_key text, p_scope text, p_role text, p_person_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_m public.modules := private.check_module_target(p_key, p_scope, p_role, p_person_id);
begin
  if p_scope = 'global' and v_m.gate is not null then
    raise exception 'switch % on or off instead', v_m.name using errcode = '22023';
  end if;
  delete from public.module_settings s
   where s.module_key = p_key and s.scope = p_scope
     and (p_scope <> 'role' or s.role = p_role)
     and (p_scope <> 'person' or s.person_id = p_person_id);
  return public.my_modules();
end $$;

-- ---------------------------------------------------------------- video per class
-- The people's side of a class's video: the first person setting among the
-- parent, learner, QC and Teacher; without one, every participant's role
-- choice must allow it.
create or replace function private.class_video_people(p_session_id uuid, p_provider text)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare
  v_key text := case p_provider when 'google_meet' then 'video_meet' when 'livekit' then 'video_livekit' end;
  v_people uuid[];
  v_person boolean;
begin
  if v_key is null then
    return false;
  end if;
  select array[f.parent_id, s.user_id, t.qc_id, t.teacher_id] into v_people
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  left join public.teams t on t.id = cs.team_id
  where cs.id = p_session_id;
  if v_people is null then
    return true;
  end if;
  select ms.enabled into v_person
  from unnest(v_people) with ordinality as p(id, n)
  join public.module_settings ms on ms.module_key = v_key and ms.scope = 'person' and ms.person_id = p.id
  where p.id is not null
  order by p.n limit 1;
  if v_person is not null then
    return v_person;
  end if;
  return not exists (select 1 from unnest(v_people) p(id) where p.id is not null and not private.module_choice(p.id, v_key));
end $$;

-- Is this way of running classes allowed for this class? Its global switch
-- and the people's side. If the people's side leaves no way that is on, the
-- global switches decide (a class always has a way to run).
create or replace function private.class_video_on(p_session_id uuid, p_provider text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.video_on(p_provider)
     and (private.class_video_people(p_session_id, p_provider)
          or not (private.video_on(o) and private.class_video_people(p_session_id, o)))
  from (select case p_provider when 'google_meet' then 'livekit' else 'google_meet' end as o) s
$$;

-- What this class uses when its QC has not chosen: the default if allowed,
-- else the other way if allowed, else the default (never nothing).
create or replace function private.class_default(p_session_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when private.class_video_on(p_session_id, d) then d
    when private.class_video_on(p_session_id, o) then o
    else d end
  from (select private.video_default() as d,
               case private.video_default() when 'google_meet' then 'livekit' else 'google_meet' end as o) s
$$;

-- Same contract as 20261232000100_video_options: the class's own choice
-- while it is still allowed, else the default; now per family or team.
create or replace function private.class_provider(p_session_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case when cs.video_provider is not null and private.class_video_on(cs.id, cs.video_provider)
              then cs.video_provider else private.class_default(cs.id) end
  from public.class_sessions cs where cs.id = p_session_id
$$;

-- What the QC's Start sheet offers for this class.
create or replace function public.class_video_options(p_session_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.can_see_session(p_session_id) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'meet_enabled', private.class_video_on(p_session_id, 'google_meet'),
    'livekit_enabled', private.class_video_on(p_session_id, 'livekit'),
    'default', private.class_default(p_session_id));
end $$;

-- ---------------------------------------------------------------- enforcement
-- Generic: the trigger's argument is the module key.
create or replace function private.enforce_module()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_module(tg_argv[0]);
  return coalesce(new, old);
end $$;

create trigger module_time_changes before insert on public.time_changes
  for each row execute function private.enforce_module('parent_change_time');
create trigger module_homework_checks before insert or update on public.homework_checks
  for each row execute function private.enforce_module('learner_homework');
create trigger module_lesson_logs before insert or update on public.lesson_logs
  for each row execute function private.enforce_module('teacher_remarks');
create trigger module_daily_reports before insert or update on public.daily_reports
  for each row execute function private.enforce_module('qc_daily_reports');
create trigger module_weekly_reports before insert or update on public.weekly_reports
  for each row execute function private.enforce_module('qc_weekly_reports');
create trigger module_assessments before insert or update on public.assessments
  for each row execute function private.enforce_module('qc_assessments');
create trigger module_meeting_rooms before insert on public.meeting_rooms
  for each row execute function private.enforce_module('qc_meet_links');
create trigger module_reader_bookmarks before insert on public.reader_bookmarks
  for each row execute function private.enforce_module('read_quran');
create trigger module_reader_progress before insert or update on public.reader_progress
  for each row execute function private.enforce_module('read_quran');
create trigger module_donations before insert on public.donations
  for each row execute function private.enforce_module('donations');
create trigger module_teacher_accept before update of teacher_accepted_at on public.class_sessions
  for each row when (old.teacher_accepted_at is null and new.teacher_accepted_at is not null)
  execute function private.enforce_module('teacher_accept');
create trigger module_learner_logins before update of user_id on public.students
  for each row when (new.user_id is distinct from old.user_id and new.user_id is not null)
  execute function private.enforce_module('parent_learner_logins');

-- Requests: cancelling a class and complaints are separate modules.
create or replace function private.enforce_request_module()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.type = 'complaint' then
    perform private.require_module('parent_complaints');
  elsif new.type = 'cancel_class' then
    perform private.require_module('parent_cancel_class');
  elsif new.type = 'reschedule' then
    perform private.require_module('parent_change_time');
  end if;
  return new;
end $$;
create trigger module_requests before insert on public.requests
  for each row execute function private.enforce_request_module();

-- Cancelling a class marks it before the request row is written: check first.
create or replace function private.enforce_cancel_module()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status in ('cancelled', 'missed') and old.status is distinct from new.status then
    perform private.require_module('parent_cancel_class');
  end if;
  return new;
end $$;
create trigger module_cancel_class before update of status on public.class_sessions
  for each row when (new.status in ('cancelled', 'missed') and old.status is distinct from new.status)
  execute function private.enforce_cancel_module();

-- Messages: per role.
create or replace function private.enforce_chat_module()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_role text := (select role::text from public.profiles where id = auth.uid());
begin
  perform private.require_module(case v_role
    when 'parent' then 'parent_messages'
    when 'learner' then 'learner_messages'
    when 'qc' then 'qc_messages'
    when 'teacher' then 'teacher_messages'
    else 'none' end);
  return new;
end $$;
create trigger module_chat_messages before insert on public.chat_messages
  for each row execute function private.enforce_chat_module();

-- Video per class: Google Meet or the in-app room must be allowed for this
-- family / team when the QC starts the class that way.
create or replace function private.enforce_class_video()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.video_provider = 'google_meet' and new.meet_url is distinct from old.meet_url and new.meet_url is not null
     and not private.class_video_on(new.id, 'google_meet') then
    raise exception 'Google Meet is switched off for this class. Start it in the app instead.' using errcode = '22023';
  end if;
  if new.video_provider = 'livekit' and new.status = 'live'
     and (old.video_provider is distinct from 'livekit' or old.status <> 'live')
     and not private.class_video_on(new.id, 'livekit') then
    raise exception 'In-app video is switched off for this class. Start it on Google Meet instead.' using errcode = '22023';
  end if;
  return new;
end $$;
create trigger module_class_video before update of meet_url, video_provider, status on public.class_sessions
  for each row execute function private.enforce_class_video();

-- Push and reminders: skipped quietly (no error for the phone or the cron job).
create or replace function private.skip_push_token()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not private.module_on(new.user_id, 'notifications_push') then
    return null;
  end if;
  return new;
end $$;
create trigger module_device_tokens before insert or update on public.device_tokens
  for each row execute function private.skip_push_token();

create or replace function private.skip_class_reminder()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.kind = 'class_reminder' and exists (
       select 1 from public.profiles p, public.modules m
        where p.id = new.user_id and m.key = 'class_reminders' and p.role::text = any (m.roles))
     and not private.module_on(new.user_id, 'class_reminders') then
    return null;
  end if;
  return new;
end $$;
create trigger module_class_reminders before insert on public.notifications
  for each row execute function private.skip_class_reminder();

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'public.my_modules()', 'public.person_modules(uuid)', 'public.module_people()',
    'public.admin_set_module(text, text, text, uuid, boolean)',
    'public.admin_clear_module_override(text, text, text, uuid)',
    'public.class_video_options(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function private.module_gate_on(text), private.module_choice(uuid, text), private.module_on(uuid, text),
  private.require_module(text), private.check_module_target(text, text, text, uuid),
  private.class_video_people(uuid, text), private.class_video_on(uuid, text), private.class_default(uuid),
  private.enforce_module(), private.enforce_request_module(), private.enforce_cancel_module(),
  private.enforce_chat_module(), private.enforce_class_video(), private.skip_push_token(),
  private.skip_class_reminder() from public, anon;

-- ===== supabase/migrations/20261250000100_companion.sql =====
-- B-078: the public Islamic companion (prayer times, Qibla, Hijri calendar,
-- Zakat, 99 Names, Hadith, plus the B-069 Quran and Adhkar) for guests and
-- signed-in people.
--
-- Prayer times, the Qibla and the Hijri date are worked out on the phone; the
-- server only keeps the Admin's switches, the Hijri day correction and the
-- metal prices for the Zakat nisab, and each signed-in person's ayah notes.
--
-- Guests have no account, so they cannot read app_settings. One function,
-- companion_settings(), gives anyone (anon included) a fixed list of
-- non-secret keys. This is the one deliberate exception to "no function for
-- anon": it reads nothing else and writes nothing.

-- ---------------------------------------------------------------- settings
insert into public.app_settings (key, value) values
  ('companion_guest_enabled', 'true'),
  ('companion_prayer_enabled', 'true'),
  ('companion_qibla_enabled', 'true'),
  ('companion_hijri_enabled', 'true'),
  ('companion_zakat_enabled', 'false'),
  ('companion_names_enabled', 'false'),
  ('companion_hadith_enabled', 'false'),
  ('hijri_adjust_days', '0'),
  ('zakat_metal_prices', '{}')
on conflict (key) do nothing;

-- Values must have the right shape (the Admin writes them directly).
create or replace function private.guard_companion_settings()
returns trigger language plpgsql set search_path = '' as $$
declare cur text; v jsonb;
begin
  if new.key like 'companion\_%\_enabled' and jsonb_typeof(new.value) <> 'boolean' then
    raise exception '% must be true or false', new.key using errcode = '22023';
  end if;
  if new.key = 'hijri_adjust_days' and (jsonb_typeof(new.value) <> 'number'
      or (new.value #>> '{}')::numeric not in (-2, -1, 0, 1, 2)) then
    raise exception 'The Hijri correction must be a whole number of days from -2 to 2.' using errcode = '22023';
  end if;
  if new.key = 'zakat_metal_prices' then
    if jsonb_typeof(new.value) <> 'object' then
      raise exception 'Metal prices must be an object of currencies.' using errcode = '22023';
    end if;
    for cur, v in select * from jsonb_each(new.value) loop
      if cur !~ '^[A-Z]{3}$' or jsonb_typeof(v) <> 'object'
         or jsonb_typeof(v -> 'gold_per_gram') <> 'number' or jsonb_typeof(v -> 'silver_per_gram') <> 'number'
         or (v ->> 'gold_per_gram')::numeric <= 0 or (v ->> 'silver_per_gram')::numeric <= 0 then
        raise exception 'Metal prices for % need positive gold_per_gram and silver_per_gram.', cur using errcode = '22023';
      end if;
    end loop;
  end if;
  return new;
end $$;

create trigger app_settings_guard_companion
  before insert or update on public.app_settings
  for each row execute function private.guard_companion_settings();

-- The switches the companion needs, for anyone (guests included). Never a
-- secret: only these keys.
create or replace function public.companion_settings()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
  from public.app_settings
  where key in (
    'companion_guest_enabled', 'companion_prayer_enabled', 'companion_qibla_enabled', 'companion_hijri_enabled',
    'companion_zakat_enabled', 'companion_names_enabled', 'companion_hadith_enabled',
    'hijri_adjust_days', 'zakat_metal_prices', 'donations_enabled',
    'read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled', 'tasbeeh_enabled',
    'content_reviewed_by', 'content_reviewed_at', 'quran_audio_sources')
$$;

revoke execute on function public.companion_settings() from public;
grant execute on function public.companion_settings() to anon, authenticated, service_role;

-- ---------------------------------------------------------------- notes
-- A private note on an ayah, one per ayah per person.
create table public.companion_notes (
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  surah int not null check (surah between 1 and 114),
  ayah int not null,
  note text not null check (char_length(btrim(note)) between 1 and 2000),
  updated_at timestamptz not null default now(),
  primary key (user_id, surah, ayah),
  check (ayah between 1 and private.surah_ayahs(surah))
);

alter table public.companion_notes enable row level security;
revoke all on public.companion_notes from anon;
grant select, insert, update, delete on public.companion_notes to authenticated;

create policy "own notes" on public.companion_notes for select to authenticated
  using (user_id = auth.uid());
create policy "add own note" on public.companion_notes for insert to authenticated
  with check (user_id = auth.uid() and private.read_side_on('quran'));
create policy "edit own note" on public.companion_notes for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and private.read_side_on('quran'));
create policy "remove own note" on public.companion_notes for delete to authenticated
  using (user_id = auth.uid());

-- ===== supabase/migrations/20261251000100_revoke_public_execute.sql =====
-- QA-R2-08: functions that were only revoked "from anon" (or not revoked at
-- all) could still be run by anon through PUBLIC, which every role belongs
-- to. pause_overdue_families() was one: anyone could trigger the pause job.
--
-- Charter rule: revoke from public and anon, grant to authenticated and
-- service_role. Each function still checks who is calling (office only,
-- own family, and so on); this only stops signed-out callers reaching them.
-- companion_settings() stays open to anon on purpose (Explore Islam free,
-- B-078). supabase/tests/rls_check.sql fails if anything else is open to anon.
do $$
declare f text;
begin
  foreach f in array array[
    'public.add_pay_adjustment(date, uuid, integer, text)',
    'public.admin_dashboard()',
    'public.admin_set_role(uuid, public.app_role)',
    'public.available_slots(uuid)',
    'public.book_makeup(uuid, timestamptz)',
    'public.build_monthly_reports(date)',
    'public.build_payroll(date)',
    'public.cancel_class(uuid, text)',
    'public.change_class_time(uuid, uuid)',
    'public.chat_participants(uuid)',
    'public.confirm_allotment(uuid, uuid, uuid)',
    'public.currency_for_country(text)',
    'public.export_my_data()',
    'public.generate_sessions(date)',
    'public.mark_all_notifications_read()',
    'public.mark_report_read(uuid)',
    'public.open_chat(uuid)',
    -- The pause job: the Admin from the app, pg_cron as the database owner.
    'public.pause_overdue_families()',
    'public.quote_family(uuid)',
    'public.register_device(text, text)',
    'public.remove_pay_adjustment(uuid)',
    'public.save_lesson_log(uuid, text, text, text, text, text, text)',
    'public.set_staff_pay(uuid, public.pay_type, integer, integer, integer)',
    'public.submit_onboarding(text, text, text, jsonb)',
    'public.suggest_teams(uuid, uuid)',
    'public.time_changes_left(uuid)',
    'public.unregister_device(text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261251000200_modules_everywhere.sql =====
-- QA verify round 2 (docs/team/qa_verify_r2.md): B-068 modules made real,
-- B-078 sections as modules, and the scholar findings QA-R2-06, -07, -13, -14.
--
-- 1. Scholars: one switch per feature. Settings, Scholars keeps the switch
--    for everyone (ask_scholar_enabled, book_scholar_enabled,
--    qa_library_enabled) and those keys become the gates of the
--    ask_scholar, book_scholar and qa_library modules, as the Read side,
--    donations and video are. Role and person settings narrow them. Every
--    scholar RPC checks its module (ask, follow-up, book, move, library;
--    the scholar's take/answer, profile, weekly times, Meet link, start in
--    the app). A scholar with "Answer questions" off is not given questions;
--    one with "Calls and availability" off has no free slots.
-- 2. Companion sections (prayer, qibla, hijri, zakat, names, hadith, guest)
--    are modules whose gate is their companion_*_enabled setting.
-- 3. Writes behind a module that did not check it: companion notes
--    (read_quran), attendance (qc_team), become_parent (reader_enroll), and
--    learner logins linked by the learner-login Edge Function as
--    service_role (parent_learner_logins, checked for the parent explicitly;
--    module_on_for() lets the function check before a PIN reset too).
-- 4. QA-R2-06: a switched-off scholar sees no questions or calls. Switching
--    them off puts their unanswered questions back in the queue and cancels
--    their booked calls (callers and the Admins are told).
-- 5. QA-R2-07: scholar calls follow per-person video settings: a way is
--    used only if the caller's and the scholar's modules allow it (if that
--    leaves none, the global switches decide, as for classes).
-- 6. QA-R2-14: the cancel notice gives the time in each person's own time
--    zone. QA-R2-13: when a caller deletes their account, the scholar is told
--    that the call is off (the slot is free again as the booking goes).

-- ---------------------------------------------------------------- catalogue changes
update public.modules set gate = 'ask_scholar_enabled', roles = '{reader,parent,learner,scholar}',
  description = 'Send a question to a scholar. The switch for everyone is in Settings, Scholars.'
 where key = 'ask_scholar';
update public.modules set gate = 'book_scholar_enabled', roles = '{reader,parent,learner,scholar}',
  description = 'Book a video call in a scholar''s free time. The switch for everyone is in Settings, Scholars.'
 where key = 'book_scholar';
update public.modules set gate = 'qa_library_enabled',
  description = 'Answered questions, published without names. The switch for everyone is in Settings, Scholars.'
 where key = 'qa_library';
-- Scholar calls use the video modules too (QA-R2-07).
update public.modules set roles = '{parent,learner,teacher,qc,reader,scholar}', description = 'Classes and scholar calls on Google Meet.'
 where key = 'video_meet';
update public.modules set roles = '{parent,learner,teacher,qc,reader,scholar}', description = 'Classes and scholar calls in the Rattil room.'
 where key = 'video_livekit';

insert into public.modules (key, area, name, description, roles, default_on, locked, gate, sort) values
  -- Guests have no account, so this one is only for everyone.
  ('companion_guest', 'Islamic companion', 'Explore without an account', '"Explore Islam free" on the start screen.',
   '{}', true, false, 'companion_guest_enabled', 650),
  ('companion_prayer', 'Islamic companion', 'Prayer times', 'Prayer times for a city or the phone''s place.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_prayer_enabled', 651),
  ('companion_qibla', 'Islamic companion', 'Qibla', 'The direction of the Kaaba.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_qibla_enabled', 652),
  ('companion_hijri', 'Islamic companion', 'Hijri calendar', 'Today''s Hijri date and the month.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_hijri_enabled', 653),
  ('companion_zakat', 'Islamic companion', 'Zakat calculator', 'Work out Zakat on savings, gold and silver.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_zakat_enabled', 654),
  ('companion_names', 'Islamic companion', '99 Names', 'The names of Allah.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_names_enabled', 655),
  ('companion_hadith', 'Islamic companion', 'Hadith', 'Hadith collections.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'companion_hadith_enabled', 656)
on conflict (key) do nothing;

-- ---------------------------------------------------------------- helpers
-- Is this module on for a person? For Edge Functions, which run as
-- service_role and so have no auth.uid() for private.require_module.
create or replace function public.module_on_for(p_person uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.module_on(p_person, p_key)
$$;
revoke execute on function public.module_on_for(uuid, text) from public, anon, authenticated;
grant execute on function public.module_on_for(uuid, text) to service_role;

-- A time as one person reads it: their own zone (a scholar's call zone,
-- else their profile's), e.g. "Mon 21 Dec 18:00 (Europe/London time)".
create or replace function private.time_for(p_user uuid, p_at timestamptz)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_tz text := coalesce((select timezone from public.scholar_profiles where user_id = p_user),
                              (select timezone from public.profiles where id = p_user), 'Europe/London');
begin
  return to_char(p_at at time zone v_tz, 'Dy DD Mon HH24:MI') || ' (' || replace(v_tz, '_', ' ') || ' time)';
exception when others then
  return to_char(p_at at time zone 'Europe/London', 'Dy DD Mon HH24:MI') || ' (UK time)';
end $$;

-- ---------------------------------------------------------------- notes, attendance, become_parent, learner logins
create trigger module_companion_notes before insert or update on public.companion_notes
  for each row execute function private.enforce_module('read_quran');
create trigger module_attendance before insert or update on public.attendance
  for each row execute function private.enforce_module('qc_team');

create or replace function public.become_parent()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or private.my_role() is distinct from 'reader' then
    raise exception 'only a free reading account can become a parent account' using errcode = '42501';
  end if;
  perform private.require_module('reader_enroll');
  update public.profiles set role = 'parent' where id = auth.uid();
end $$;

-- Called by the learner-login Edge Function (service_role, no auth.uid()),
-- so the parent's module is checked here by id.
create or replace function public.link_learner_login(p_parent_id uuid, p_student_id uuid, p_user_id uuid, p_username text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_student public.students;
begin
  select s.* into v_student from public.students s
  join public.families f on f.id = s.family_id
  where s.id = p_student_id and f.parent_id = p_parent_id;
  if v_student.id is null then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  if not private.module_on(p_parent_id, 'parent_learner_logins') then
    raise exception 'This feature is turned off for your account' using errcode = '42501', hint = 'parent_learner_logins';
  end if;
  if v_student.user_id is not null and v_student.user_id <> p_user_id then
    raise exception 'this learner already has a login' using errcode = '23505';
  end if;
  update public.profiles
     set role = 'learner', full_name = v_student.full_name,
         timezone = (select p.timezone from public.profiles p where p.id = p_parent_id),
         country = (select p.country from public.profiles p where p.id = p_parent_id)
   where id = p_user_id;
  update public.students set user_id = p_user_id, login_username = p_username where id = p_student_id;
end $$;

-- ---------------------------------------------------------------- scholars: who sees what (QA-R2-06)
-- The question's own scholar sees it only while they are an active scholar.
create or replace function private.can_see_question(q public.scholar_questions)
returns boolean language sql stable security definer set search_path = '' as $$
  select q.asker_id = auth.uid()
      or private.is_office()
      or (private.is_scholar() and (
            q.scholar_id = auth.uid()
         or private.is_lead_scholar()
         or (q.status = 'open' and private.module_on(auth.uid(), 'scholar_questions')
             and (not q.prefer_female or private.my_scholar_gender() = 'female'))))
$$;

create or replace function private.is_my_call_as_scholar(b public.scholar_bookings)
returns boolean language sql stable security definer set search_path = '' as $$
  select b.scholar_id = auth.uid() and private.is_scholar()
$$;
grant execute on function private.is_my_call_as_scholar(public.scholar_bookings) to authenticated, service_role;

drop policy "caller, scholar or office" on public.scholar_bookings;
create policy "caller, active scholar or office" on public.scholar_bookings for select to authenticated
  using (booker_id = (select auth.uid()) or private.is_my_call_as_scholar(scholar_bookings) or private.is_office());

-- A scholar given questions must be active and have "Answer questions" on.
create or replace function private.check_scholar_for(q public.scholar_questions, p_scholar_id uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
declare sp public.scholar_profiles;
begin
  select * into sp from public.scholar_profiles where user_id = p_scholar_id;
  if sp.user_id is null or not sp.active or (select role from public.profiles where id = p_scholar_id) <> 'scholar' then
    raise exception 'Pick an active scholar' using errcode = '22023';
  end if;
  if not private.module_on(p_scholar_id, 'scholar_questions') then
    raise exception 'This scholar is not taking questions' using errcode = '22023';
  end if;
  if q.prefer_female and sp.gender <> 'female' then
    raise exception 'The asker asked for a female scholar' using errcode = '22023';
  end if;
end $$;

-- Switching a scholar off hands their work back: unanswered questions to
-- the queue, booked calls cancelled with a notice to the caller, and one
-- notice to the Admins (and the lead scholars for the questions).
create or replace function public.admin_save_scholar(p_user_id uuid, p_active boolean, p_is_lead boolean, p_gender public.gender)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_was boolean;
  v_questions int := 0;
  v_calls int := 0;
  b public.scholar_bookings;
begin
  if not private.is_admin() then
    raise exception 'only the Admin manages scholars' using errcode = '42501';
  end if;
  select active into v_was from public.scholar_profiles where user_id = p_user_id;
  update public.scholar_profiles
     set active = coalesce(p_active, active), is_lead = coalesce(p_is_lead, is_lead), gender = coalesce(p_gender, gender)
   where user_id = p_user_id;
  if not found then
    raise exception 'no such scholar' using errcode = 'P0002';
  end if;
  if v_was and p_active is false then
    update public.scholar_questions set status = 'open', scholar_id = null, assigned_at = null
     where scholar_id = p_user_id and status = 'assigned';
    get diagnostics v_questions = row_count;
    for b in select * from public.scholar_bookings
              where scholar_id = p_user_id and status = 'booked' and ends_at > now() for update loop
      update public.scholar_bookings
         set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(),
             cancel_reason = 'The scholar is no longer available. Please book another time.'
       where id = b.id;
      perform private.notify(b.booker_id, 'scholar_call', 'Call cancelled',
                             'Your call on ' || private.time_for(b.booker_id, b.starts_at)
                             || ' was cancelled: the scholar is no longer available. Please book another time.',
                             jsonb_build_object('booking_id', b.id));
      v_calls := v_calls + 1;
    end loop;
    if v_questions + v_calls > 0 then
      perform private.notify(p.id, 'scholar_question', 'A scholar was switched off',
                             private.person_name(p_user_id) || ': ' || v_questions || ' question(s) back in the queue, '
                             || v_calls || ' booked call(s) cancelled and the callers told.',
                             jsonb_build_object('scholar_id', p_user_id, 'route', '/' || p.role::text))
      from public.profiles p
      where (p.role = 'admin' and p.status = 'active')
         or (v_questions > 0 and p.id <> p_user_id
             and exists (select 1 from public.scholar_profiles sp where sp.user_id = p.id and sp.active and sp.is_lead));
    end if;
  end if;
end $$;

-- ---------------------------------------------------------------- scholars: questions
create or replace function public.ask_scholar(p_category text, p_body text, p_keep_private boolean default false,
                                              p_prefer_female boolean default false, p_allow_publish boolean default false,
                                              p_adult boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not private.setting_on('ask_scholar_enabled') then
    raise exception 'Ask a scholar is turned off' using errcode = '42501';
  end if;
  perform private.require_module('ask_scholar');
  perform private.check_scholar_user(p_adult, 'ask a scholar');
  if length(trim(coalesce(p_body, ''))) = 0 then
    raise exception 'Write your question' using errcode = '22023';
  end if;
  if length(p_body) > 2000 then
    raise exception 'Keep the question under 2000 characters' using errcode = '22023';
  end if;
  if p_category is null or p_category not in ('quran_tajweed', 'salah', 'fasting', 'zakat', 'family', 'other') then
    raise exception 'Pick a topic' using errcode = '22023';
  end if;
  insert into public.scholar_questions (asker_id, category, body, keep_private, prefer_female, allow_publish, due_at)
  values (auth.uid(), p_category, trim(p_body), coalesce(p_keep_private, false), coalesce(p_prefer_female, false),
          coalesce(p_allow_publish, false), now() + make_interval(hours => private.setting_int('scholar_answer_due_hours', 72)))
  returning id into v_id;
  perform private.notify(sp.user_id, 'scholar_question', 'New question for the scholars',
                         'A new question is waiting in the queue.', jsonb_build_object('question_id', v_id, 'route', '/scholar'))
  from public.scholar_profiles sp where sp.active and sp.is_lead;
  return v_id;
end $$;

create or replace function public.ask_scholar_follow_up(p_question_id uuid, p_body text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions; v_id uuid; v_scholar_on boolean;
begin
  select * into q from public.scholar_questions where id = p_question_id;
  if q.id is null or q.asker_id is distinct from auth.uid() then
    raise exception 'not your question' using errcode = '42501';
  end if;
  if not private.setting_on('ask_scholar_enabled') then
    raise exception 'Ask a scholar is turned off' using errcode = '42501';
  end if;
  perform private.require_module('ask_scholar');
  if q.parent_id is not null then
    raise exception 'A follow-up can''t have its own follow-up. Ask a new question instead.' using errcode = '22023';
  end if;
  if q.status <> 'answered' then
    raise exception 'Wait for the answer before asking a follow-up' using errcode = '22023';
  end if;
  if exists (select 1 from public.scholar_questions where parent_id = p_question_id) then
    raise exception 'You have already asked a follow-up to this question' using errcode = '22023';
  end if;
  if length(trim(coalesce(p_body, ''))) = 0 or length(p_body) > 2000 then
    raise exception 'Write your follow-up (up to 2000 characters)' using errcode = '22023';
  end if;
  v_scholar_on := exists (select 1 from public.scholar_profiles where user_id = q.scholar_id and active)
                  and private.module_on(q.scholar_id, 'scholar_questions');
  insert into public.scholar_questions (asker_id, parent_id, category, body, keep_private, prefer_female, allow_publish,
                                        scholar_id, status, assigned_at, due_at)
  values (auth.uid(), q.id, q.category, trim(p_body), q.keep_private, q.prefer_female, false,
          case when v_scholar_on then q.scholar_id end, case when v_scholar_on then 'assigned' else 'open' end,
          case when v_scholar_on then now() end,
          now() + make_interval(hours => private.setting_int('scholar_answer_due_hours', 72)))
  returning id into v_id;
  if v_scholar_on then
    perform private.notify(q.scholar_id, 'scholar_question', 'A follow-up question',
                           'Someone you answered asked a follow-up.', jsonb_build_object('question_id', v_id, 'route', '/scholar'));
  end if;
  return v_id;
end $$;

create or replace function public.claim_scholar_question(p_question_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar takes questions' using errcode = '42501';
  end if;
  perform private.require_module('scholar_questions');
  select * into q from public.scholar_questions where id = p_question_id for update;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status <> 'open' then
    raise exception 'Another scholar has this question' using errcode = '22023';
  end if;
  perform private.check_scholar_for(q, auth.uid());
  update public.scholar_questions set scholar_id = auth.uid(), status = 'assigned', assigned_at = now() where id = q.id;
end $$;

create or replace function public.answer_scholar_question(p_question_id uuid, p_body text)
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar answers questions' using errcode = '42501';
  end if;
  perform private.require_module('scholar_questions');
  select * into q from public.scholar_questions where id = p_question_id for update;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status = 'answered' then
    raise exception 'This question is already answered' using errcode = '22023';
  end if;
  if q.status = 'open' then
    perform private.check_scholar_for(q, auth.uid());
  elsif q.scholar_id is distinct from auth.uid() then
    raise exception 'This question is given to another scholar' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_body, ''))) = 0 or length(p_body) > 4000 then
    raise exception 'Write the answer (up to 4000 characters)' using errcode = '22023';
  end if;
  insert into public.scholar_answers (question_id, scholar_id, body) values (q.id, auth.uid(), trim(p_body));
  update public.scholar_questions
     set status = 'answered', answered_at = now(), scholar_id = auth.uid(), assigned_at = coalesce(assigned_at, now())
   where id = q.id;
  perform private.notify(q.asker_id, 'scholar_answer', 'Your question has an answer',
                         'A scholar answered your question. Open Scholars to read it.',
                         jsonb_build_object('question_id', q.id, 'route', '/' || (select role::text from public.profiles where id = q.asker_id)));
end $$;

-- The library: the qa_library module (its gate is qa_library_enabled) for
-- this person; the office always (to review).
create or replace function public.qa_library(p_category text default null, p_search text default null)
returns table (id uuid, category text, question text, answer text, approved_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select l.id, l.category, l.question, l.answer, l.approved_at
  from public.scholar_qa_library l
  where auth.uid() is not null
    and (private.is_office() or private.module_on(auth.uid(), 'qa_library'))
    and (p_category is null or l.category = p_category)
    and (coalesce(trim(p_search), '') = '' or l.question ilike '%' || trim(p_search) || '%' or l.answer ilike '%' || trim(p_search) || '%')
  order by l.approved_at desc
  limit 200
$$;

-- ---------------------------------------------------------------- scholars: profile and times
create or replace function public.save_my_scholar_profile(p_bio text, p_languages text[], p_specialities text[],
                                                          p_slot_minutes int, p_timezone text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.scholar_profiles where user_id = auth.uid()) or private.my_role() <> 'scholar' then
    raise exception 'only a scholar has a scholar profile' using errcode = '42501';
  end if;
  perform private.require_module('scholar_calls');
  if not exists (select 1 from pg_catalog.pg_timezone_names where name = p_timezone) then
    raise exception 'Pick a time zone, like Europe/London or Asia/Karachi' using errcode = '22023';
  end if;
  if p_slot_minutes not in (15, 30) then
    raise exception 'Calls are 15 or 30 minutes' using errcode = '22023';
  end if;
  update public.scholar_profiles
     set bio = left(trim(coalesce(p_bio, '')), 600), languages = coalesce(p_languages, '{}'),
         specialities = coalesce(p_specialities, '{}'), slot_minutes = p_slot_minutes, timezone = p_timezone
   where user_id = auth.uid();
end $$;

create or replace function public.set_my_scholar_availability(p_rows jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare r jsonb; n int := 0;
begin
  if not exists (select 1 from public.scholar_profiles where user_id = auth.uid()) or private.my_role() <> 'scholar' then
    raise exception 'only a scholar sets call times' using errcode = '42501';
  end if;
  perform private.require_module('scholar_calls');
  if jsonb_typeof(coalesce(p_rows, '[]')) <> 'array' then
    raise exception 'times must be a list' using errcode = '22023';
  end if;
  delete from public.scholar_availability where scholar_id = auth.uid();
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    begin
      insert into public.scholar_availability (scholar_id, weekday, start_time, end_time)
      values (auth.uid(), (r ->> 'weekday')::int, (r ->> 'start')::time, (r ->> 'end')::time);
    exception when check_violation or invalid_datetime_format or invalid_text_representation or datetime_field_overflow then
      raise exception 'Each time needs a day and an end after its start' using errcode = '22023';
    end;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------- scholars: slots and booking
-- Bookable only while the scholar is active with "Calls and availability" on.
create or replace function private.scholar_takes_calls(p_scholar_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.scholar_profiles where user_id = p_scholar_id and active)
     and private.module_on(p_scholar_id, 'scholar_calls')
$$;

create or replace function private.scholar_slot_open(p_scholar_id uuid, p_starts_at timestamptz, p_ignore uuid default null)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.scholar_takes_calls(p_scholar_id)
     and p_starts_at >= now() + interval '1 hour'
     and p_starts_at < now() + interval '29 days'
     and exists (select 1 from private.scholar_slots(p_scholar_id, p_starts_at - interval '1 minute', p_starts_at + interval '1 minute') s
                 where s.starts_at = p_starts_at)
     and not exists (select 1 from public.scholar_bookings b
                     where b.scholar_id = p_scholar_id and b.status = 'booked' and b.id is distinct from p_ignore
                       and tstzrange(b.starts_at, b.ends_at) && tstzrange(p_starts_at,
                             p_starts_at + make_interval(mins => (select slot_minutes from public.scholar_profiles where user_id = p_scholar_id))))
$$;

create or replace function public.scholar_open_slots(p_scholar_id uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.starts_at, s.ends_at
  from private.scholar_slots(p_scholar_id, greatest(p_from, now() + interval '1 hour'), least(p_to, now() + interval '29 days')) s
  where auth.uid() is not null
    and private.scholar_takes_calls(p_scholar_id)
    and not exists (select 1 from public.scholar_bookings b
                    where b.scholar_id = p_scholar_id and b.status = 'booked'
                      and tstzrange(b.starts_at, b.ends_at) && tstzrange(s.starts_at, s.ends_at))
  order by 1
$$;

create or replace function public.book_scholar_call(p_scholar_id uuid, p_starts_at timestamptz, p_topic text default '',
                                                    p_student_id uuid default null, p_parent_present boolean default false,
                                                    p_adult boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_minutes int;
  v_currency text := private.my_currency();
begin
  if not private.setting_on('book_scholar_enabled') then
    raise exception 'Booking a call with a scholar is turned off' using errcode = '42501';
  end if;
  perform private.require_module('book_scholar');
  perform private.check_scholar_user(p_adult, 'book a call');
  if p_student_id is not null then
    if private.my_role() <> 'parent' or not exists (select 1 from public.students s
                                                    where s.id = p_student_id and s.family_id = private.my_family_id()) then
      raise exception 'You can book only for your own learners' using errcode = '42501';
    end if;
    if not coalesce(p_parent_present, false) then
      raise exception 'A parent must be present for the whole call with a child' using errcode = '22023';
    end if;
  end if;
  if length(coalesce(p_topic, '')) > 500 then
    raise exception 'Keep the topic under 500 characters' using errcode = '22023';
  end if;
  if private.scholar_call_price(v_currency) > 0 then
    raise exception 'Paid calls are not open yet. Please check again later.' using errcode = '22023';
  end if;
  if not private.scholar_slot_open(p_scholar_id, p_starts_at) then
    raise exception 'That time is not free. Pick another time.' using errcode = '22023';
  end if;
  select slot_minutes into v_minutes from public.scholar_profiles where user_id = p_scholar_id;
  begin
    insert into public.scholar_bookings (scholar_id, booker_id, student_id, starts_at, ends_at, topic, parent_present,
                                         price_cents, currency)
    values (p_scholar_id, auth.uid(), p_student_id, p_starts_at, p_starts_at + make_interval(mins => v_minutes),
            trim(coalesce(p_topic, '')), p_student_id is not null,
            0, v_currency::public.currency)
    returning id into v_id;
  exception when exclusion_violation then
    raise exception 'That time was just taken. Pick another time.' using errcode = '22023';
  end;
  perform private.notify(p_scholar_id, 'scholar_call', 'New call booked',
                         private.person_name(auth.uid()) || ' booked a call with you for '
                         || private.time_for(p_scholar_id, p_starts_at) || '.',
                         jsonb_build_object('booking_id', v_id, 'route', '/scholar'));
  return v_id;
end $$;

create or replace function public.reschedule_scholar_call(p_booking_id uuid, p_starts_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or b.booker_id is distinct from auth.uid() then
    raise exception 'not your call' using errcode = '42501';
  end if;
  perform private.require_module('book_scholar');
  if not private.caller_may_change(b) then
    raise exception 'Calls can be moved up to % hours before. Contact the academy.',
      private.setting_int('scholar_cancel_hours', 12) using errcode = '22023';
  end if;
  if not private.scholar_slot_open(b.scholar_id, p_starts_at, b.id) then
    raise exception 'That time is not free. Pick another time.' using errcode = '22023';
  end if;
  begin
    update public.scholar_bookings
       set starts_at = p_starts_at, ends_at = p_starts_at + (b.ends_at - b.starts_at), reminder_sent_at = null
     where id = b.id;
  exception when exclusion_violation then
    raise exception 'That time was just taken. Pick another time.' using errcode = '22023';
  end;
  perform private.notify(b.scholar_id, 'scholar_call', 'Call moved',
                         private.person_name(auth.uid()) || ' moved their call to ' || private.time_for(b.scholar_id, p_starts_at) || '.',
                         jsonb_build_object('booking_id', b.id, 'route', '/scholar'));
end $$;

-- QA-R2-14: each person reads the time in their own zone.
create or replace function public.cancel_scholar_call(p_booking_id uuid, p_reason text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or private.is_my_call_as_scholar(b) or private.is_office()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  if b.status <> 'booked' then
    raise exception 'This call is already cancelled' using errcode = '22023';
  end if;
  if now() > b.ends_at then
    raise exception 'This call has ended' using errcode = '22023';
  end if;
  if b.booker_id = auth.uid() and b.scholar_id <> auth.uid() and not private.is_office() and not private.caller_may_change(b) then
    raise exception 'Calls can be cancelled up to % hours before. Contact the academy.',
      private.setting_int('scholar_cancel_hours', 12) using errcode = '22023';
  end if;
  update public.scholar_bookings
     set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason = nullif(trim(coalesce(p_reason, '')), '')
   where id = b.id;
  perform private.notify(who, 'scholar_call', 'Call cancelled',
                         'The call on ' || private.time_for(who, b.starts_at) || ' was cancelled.',
                         jsonb_build_object('booking_id', b.id))
  from unnest(array[b.booker_id, b.scholar_id]) who where who <> auth.uid();
end $$;

-- QA-R2-13: a booking goes with the caller's (or scholar's) account. Tell
-- the other person; the slot is free again as the row is gone.
create or replace function private.tell_when_booking_goes()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'booked' and old.ends_at > now() then
    if not exists (select 1 from public.profiles where id = old.booker_id)
       and exists (select 1 from public.profiles where id = old.scholar_id) then
      perform private.notify(old.scholar_id, 'scholar_call', 'Call cancelled',
                             'The caller deleted their account, so the call on ' || private.time_for(old.scholar_id, old.starts_at)
                             || ' is cancelled. The time is free again.', jsonb_build_object('route', '/scholar'));
    elsif not exists (select 1 from public.profiles where id = old.scholar_id)
       and exists (select 1 from public.profiles where id = old.booker_id) then
      perform private.notify(old.booker_id, 'scholar_call', 'Call cancelled',
                             'Your call on ' || private.time_for(old.booker_id, old.starts_at)
                             || ' is cancelled: the scholar is no longer with the academy. Please book another time.', '{}');
    end if;
  end if;
  return old;
end $$;
create trigger tell_when_booking_goes before delete on public.scholar_bookings
  for each row execute function private.tell_when_booking_goes();

-- ---------------------------------------------------------------- scholars: video per person (QA-R2-07)
-- The people's side: the caller's and the scholar's modules both allow it.
create or replace function private.call_video_people(b public.scholar_bookings, p_provider text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.module_choice(b.booker_id, k) and private.module_choice(b.scholar_id, k)
  from (select case p_provider when 'google_meet' then 'video_meet' else 'video_livekit' end as k) x
$$;

-- A way is on for this call: switched on for everyone and allowed by both
-- people; if the people allow no way that is on, the global switches decide.
create or replace function private.call_video_on(b public.scholar_bookings, p_provider text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.video_on(p_provider)
     and (private.call_video_people(b, p_provider)
          or not ((private.video_on('google_meet') and private.call_video_people(b, 'google_meet'))
               or (private.video_on('livekit') and private.call_video_people(b, 'livekit'))))
$$;

create or replace function private.call_provider(b public.scholar_bookings)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when b.video_provider is not null and private.call_video_on(b, b.video_provider) then b.video_provider
    when private.call_video_on(b, private.video_default()) then private.video_default()
    when private.call_video_on(b, 'google_meet') then 'google_meet'
    when private.call_video_on(b, 'livekit') then 'livekit'
    else private.video_default() end
$$;

create or replace function public.set_scholar_call_link(p_booking_id uuid, p_url text)
returns text language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings; v_url text;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (private.is_my_call_as_scholar(b) or private.is_office()) then
    raise exception 'only the call''s scholar sets its link' using errcode = '42501';
  end if;
  perform private.require_module('scholar_calls');
  if not private.call_video_on(b, 'google_meet') then
    raise exception 'Google Meet is switched off for this call. Start it in the app instead.' using errcode = '22023';
  end if;
  if b.status <> 'booked' or now() > b.ends_at then
    raise exception 'This call is cancelled or over' using errcode = '22023';
  end if;
  v_url := private.clean_meet_url(p_url);
  update public.scholar_bookings set meet_url = v_url, meet_url_set_at = now(), video_provider = 'google_meet' where id = b.id;
  return v_url;
end $$;

create or replace function public.start_scholar_call_in_app(p_booking_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (private.is_my_call_as_scholar(b) or private.is_office()) then
    raise exception 'only the call''s scholar starts it' using errcode = '42501';
  end if;
  perform private.require_module('scholar_calls');
  if not private.call_video_on(b, 'livekit') then
    raise exception 'In-app video is switched off for this call. Use Google Meet instead.' using errcode = '22023';
  end if;
  if b.status <> 'booked' or now() > b.ends_at then
    raise exception 'This call is cancelled or over' using errcode = '22023';
  end if;
  if now() < b.starts_at - interval '30 minutes' then
    raise exception 'The call can be started from 30 minutes before' using errcode = '22023';
  end if;
  update public.scholar_bookings set video_provider = 'livekit', in_app_started_at = coalesce(in_app_started_at, now()) where id = b.id;
  perform private.notify(b.booker_id, 'scholar_call', 'Your call has started', 'Tap Join call to open it in the app.',
                         jsonb_build_object('booking_id', b.id));
end $$;

create or replace function public.scholar_call_join_info(p_booking_id uuid)
returns table (booking_id uuid, room text, role text, display_name text, opens_at timestamptz, closes_at timestamptz,
               can_join boolean, provider text, meet_url text, started boolean)
language plpgsql stable security definer set search_path = '' as $$
declare b public.scholar_bookings; v_role text; v_provider text; v_url text; v_open boolean; v_name text;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or private.is_my_call_as_scholar(b) or private.is_office()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  v_role := case when b.scholar_id = auth.uid() then 'scholar' when b.booker_id = auth.uid() then 'caller' else 'observer' end;
  v_provider := private.call_provider(b);
  v_open := b.status = 'booked' and now() <= b.ends_at;
  v_url := case when v_provider = 'google_meet' and v_open
                     and (v_role in ('scholar', 'observer') or now() >= b.starts_at - interval '10 minutes')
                then b.meet_url end;
  v_name := private.person_name(auth.uid());
  if v_role = 'caller' and b.student_id is not null then
    v_name := v_name || ' with ' || coalesce((select full_name from public.students where id = b.student_id), 'their child');
  end if;
  return query select b.id, 'scholar-' || b.id::text, v_role, v_name, b.starts_at - interval '10 minutes', b.ends_at,
    v_open and case when v_provider = 'google_meet' then v_url is not null
                    else b.in_app_started_at is not null or now() >= b.starts_at - interval '10 minutes' end,
    v_provider, v_url,
    case when v_provider = 'google_meet' then b.meet_url is not null else b.in_app_started_at is not null end;
end $$;

-- Now also says which ways this call may use (meet_on, in_app_on), for the
-- scholar's buttons.
drop function public.scholar_calls_list(timestamptz, timestamptz);
create function public.scholar_calls_list(p_from timestamptz, p_to timestamptz)
returns table (id uuid, scholar_id uuid, scholar_name text, booker_name text, student_name text, starts_at timestamptz,
               ends_at timestamptz, status text, topic text, parent_present boolean, provider text, started boolean,
               mine boolean, i_am_scholar boolean, can_change boolean, cancel_reason text, meet_on boolean, in_app_on boolean)
language sql stable security definer set search_path = '' as $$
  select b.id, b.scholar_id, private.person_name(b.scholar_id), private.person_name(b.booker_id),
         (select s.full_name from public.students s where s.id = b.student_id),
         b.starts_at, b.ends_at, b.status, b.topic, b.parent_present, private.call_provider(b),
         case when private.call_provider(b) = 'google_meet' then b.meet_url is not null else b.in_app_started_at is not null end,
         b.booker_id = auth.uid(), b.scholar_id = auth.uid(), private.caller_may_change(b), b.cancel_reason,
         private.call_video_on(b, 'google_meet'), private.call_video_on(b, 'livekit')
  from public.scholar_bookings b
  where (b.booker_id = auth.uid() or private.is_my_call_as_scholar(b) or private.is_office())
    and b.ends_at >= p_from and b.starts_at < p_to
  order by b.starts_at
  limit 500
$$;

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'public.become_parent()',
    'public.admin_save_scholar(uuid, boolean, boolean, public.gender)',
    'public.ask_scholar(text, text, boolean, boolean, boolean, boolean)',
    'public.ask_scholar_follow_up(uuid, text)',
    'public.claim_scholar_question(uuid)',
    'public.answer_scholar_question(uuid, text)',
    'public.qa_library(text, text)',
    'public.save_my_scholar_profile(text, text[], text[], int, text)',
    'public.set_my_scholar_availability(jsonb)',
    'public.scholar_open_slots(uuid, timestamptz, timestamptz)',
    'public.book_scholar_call(uuid, timestamptz, text, uuid, boolean, boolean)',
    'public.reschedule_scholar_call(uuid, timestamptz)',
    'public.cancel_scholar_call(uuid, text)',
    'public.set_scholar_call_link(uuid, text)',
    'public.start_scholar_call_in_app(uuid)',
    'public.scholar_call_join_info(uuid)',
    'public.scholar_calls_list(timestamptz, timestamptz)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function public.link_learner_login(uuid, uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.link_learner_login(uuid, uuid, uuid, text) to service_role;

revoke execute on function private.time_for(uuid, timestamptz), private.check_scholar_for(public.scholar_questions, uuid),
  private.scholar_takes_calls(uuid), private.scholar_slot_open(uuid, timestamptz, uuid),
  private.tell_when_booking_goes(), private.call_video_people(public.scholar_bookings, text),
  private.call_video_on(public.scholar_bookings, text), private.call_provider(public.scholar_bookings)
  from public, anon;
revoke execute on function private.is_my_call_as_scholar(public.scholar_bookings) from public, anon;

-- ===== supabase/migrations/20261252000100_recordings_off.sql =====
-- B-008 (R1-8): the class recording add-on is off, and not charged, until
-- recordings exist.
--
-- * app_settings `recordings_enabled` (false) is the switch for everyone. It
--   is the gate of a new module, `class_recordings` (parents), so the Admin
--   turns it on in Settings ("Class recordings") or in Modules, and can still
--   narrow it per person (B-068).
-- * quote_family adds the recording price only while the module is on for
--   the family's parent; otherwise 0, even for an enrollment that asked for
--   it (recording_addon stays true, so turning it on later charges again).
-- * submit_onboarding (20261252000300) stores recording_addon only while it
--   is on.

insert into public.app_settings (key, value) values ('recordings_enabled', 'false')
on conflict (key) do nothing;

insert into public.modules (key, area, name, description, roles, default_on, locked, gate, sort) values
  ('class_recordings', 'Video', 'Class recordings',
   'The "Record classes" add-on (coming soon). Off: not offered and not charged. The switch for everyone is in Settings.',
   '{parent}', true, false, 'recordings_enabled', 802)
on conflict (key) do nothing;

-- Is the recording add-on charged for this family? quote_family runs as the
-- caller, who can't run private.module_on, so this asks for it.
create or replace function private.recording_charged(p_family_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select private.module_on(f.parent_id, 'class_recordings') from public.families f where f.id = p_family_id), false)
$$;
revoke execute on function private.recording_charged(uuid) from public, anon;
grant execute on function private.recording_charged(uuid) to authenticated, service_role;

-- As 20261220000500_billing, with the recording add-on only while it is on.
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
revoke execute on function public.quote_family(uuid) from public, anon;
grant execute on function public.quote_family(uuid) to authenticated, service_role;

-- ===== supabase/migrations/20261252000200_meet_room_family.sql =====
-- B-009 (R1-9): a Google Meet room belongs to one family.
--
-- A QC keeps their Meet rooms and may reuse one, but a room another family
-- used in the last 60 days must not be given to this family: people from
-- the other family may still have the link, or be let in from the lobby.
--
-- * Any write of a class's meet_url (set_class_link, its Meet links screen,
--   the office) is refused with "This room belongs to another family. Make a
--   new meeting." when that link was on another family's class that was set
--   up or held in the last 60 days. A trigger, so every way in is covered.
-- * last_class_link offers only a link this family used (with this team).

create index if not exists class_sessions_meet_url on public.class_sessions (meet_url) where meet_url is not null;

-- The family a class belongs to.
create or replace function private.session_family(p_session_id uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select s.family_id from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  where cs.id = p_session_id
$$;

-- Was this link on another family's class in the last 60 days?
create or replace function private.meet_link_used_by_other_family(p_session_id uuid, p_url text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    where cs.meet_url = p_url
      and cs.id <> p_session_id
      and s.family_id is distinct from private.session_family(p_session_id)
      and greatest(coalesce(cs.meet_url_set_at, cs.starts_at), cs.starts_at) > now() - interval '60 days')
$$;

create or replace function private.guard_meet_room_family()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.meet_url is not null and new.meet_url is distinct from old.meet_url
     and private.meet_link_used_by_other_family(new.id, new.meet_url) then
    raise exception 'This room belongs to another family. Make a new meeting.' using errcode = '22023';
  end if;
  return new;
end $$;
create trigger meet_room_one_family before update of meet_url on public.class_sessions
  for each row execute function private.guard_meet_room_family();

-- As 20261223000500_report_and_link_reads: the link this team used last,
-- now only from this family's classes.
create or replace function public.last_class_link(p_session_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_class_qc(p_session_id) then
    return null;
  end if;
  return (select cs.meet_url from public.class_sessions cs
          join public.enrollments e on e.id = cs.enrollment_id
          join public.students s on s.id = e.student_id
          where cs.team_id = (select team_id from public.class_sessions where id = p_session_id)
            and s.family_id = private.session_family(p_session_id)
            and cs.meet_url is not null and cs.id <> p_session_id
            and not private.meet_link_used_by_other_family(p_session_id, cs.meet_url)
          order by cs.meet_url_set_at desc nulls last
          limit 1);
end $$;

revoke execute on function public.last_class_link(uuid) from public, anon;
grant execute on function public.last_class_link(uuid) to authenticated, service_role;
revoke execute on function private.session_family(uuid), private.meet_link_used_by_other_family(uuid, text),
  private.guard_meet_room_family() from public, anon;

-- ===== supabase/migrations/20261252000300_consents.sql =====
-- B-010 (R1-10): consent is stored, required and visible.
-- B-011 (R1-11): a learner's gender is required; girls 10+ and women must
-- choose their Teacher and QC gender (Decision D1: nothing preselected,
-- female recommended, the premium shown).
--
-- * public.consents: one row per learner and kind (data_processing,
--   recording, express_start), who gave it, the policy version (from the
--   app_settings key `policy_version`, the one place it is kept), the app
--   version, when, and when it was withdrawn. The family's parent and the
--   office read; nobody writes directly (only submit_onboarding and
--   withdraw_consent, through private.give_consent).
-- * submit_onboarding takes the consents the parent ticked and refuses
--   without data_processing (and without recording when a learner has the
--   recording add-on). Its old 4-argument version is dropped, so there is
--   no way round it.
-- * withdraw_consent: the parent (or the office for them) withdraws one;
--   withdrawing recording turns the learner's recording add-on off;
--   withdrawing data processing tells the Admins, who contact the family.
-- * export_my_data ("Copy my data") includes the consents.
-- * express_start is a kind already; B-020 asks for it.

insert into public.app_settings (key, value) values ('policy_version', '"2026-12-01"')
on conflict (key) do nothing;

create table public.consents (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  family_id uuid not null references public.families (id) on delete cascade,
  given_by uuid references public.profiles (id) on delete set null,
  kind text not null check (kind in ('data_processing', 'recording', 'express_start')),
  policy_version text not null,
  app_version text,
  given_at timestamptz not null default now(),
  withdrawn_at timestamptz,
  withdrawn_by uuid references public.profiles (id) on delete set null
);
create index consents_student on public.consents (student_id);
create index consents_family on public.consents (family_id);
-- One live consent of a kind per learner.
create unique index consents_one_live on public.consents (student_id, kind) where withdrawn_at is null;

alter table public.consents enable row level security;
revoke all on public.consents from anon, authenticated;
grant select on public.consents to authenticated;
create policy "family parent or office reads consents" on public.consents for select to authenticated
  using (private.is_office()
         or exists (select 1 from public.families f where f.id = family_id and f.parent_id = auth.uid()));

create trigger audit_consents after insert or update or delete on public.consents
  for each row execute function private.audit();

-- Records one consent for a learner of the caller's family (or the office).
-- Already given and not withdrawn: kept as it is.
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
  if p_kind not in ('data_processing', 'recording', 'express_start') then
    raise exception 'unknown consent: %', p_kind using errcode = '22023';
  end if;
  insert into public.consents (student_id, family_id, given_by, kind, policy_version, app_version)
  values (p_student_id, v_family, auth.uid(), p_kind,
          coalesce(nullif(private.setting_text('policy_version'), ''), 'unversioned'),
          nullif(left(trim(coalesce(p_app_version, '')), 40), ''))
  on conflict (student_id, kind) where withdrawn_at is null do nothing;
end $$;
revoke execute on function private.give_consent(uuid, text, text) from public, anon;
grant execute on function private.give_consent(uuid, text, text) to authenticated, service_role;

-- ---------------------------------------------------------------- onboarding
-- As 20261220000000_onboarding, plus: consents (required), the learner's
-- gender (required), the Teacher and QC gender (required), the recording
-- add-on only while it is on (B-008).
--
-- p_consents: the boxes the parent ticked, e.g. ["data_processing", "recording"].
-- p_app_version: the app's version, stored with each consent.
drop function public.submit_onboarding(text, text, text, jsonb);
create function public.submit_onboarding(
  p_country text,
  p_timezone text,
  p_phone text,
  p_learners jsonb,
  p_consents jsonb default null,
  p_app_version text default null
) returns uuid
language plpgsql security invoker set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_currency public.currency := public.currency_for_country(p_country);
  v_family uuid;
  v_learner jsonb;
  v_student uuid;
  v_plan uuid;
  v_age int;
  v_recording boolean;
  v_consents text[];
begin
  if v_uid is null or private.my_role() is distinct from 'parent' then
    raise exception 'only a parent account can do onboarding' using errcode = '42501';
  end if;
  if v_currency is null then
    raise exception 'country must be GB, IE, US or CA' using errcode = '22023';
  end if;
  if jsonb_typeof(p_learners) <> 'array' or jsonb_array_length(p_learners) not between 1 and 10 then
    raise exception 'add between 1 and 10 learners' using errcode = '22023';
  end if;
  v_consents := case when jsonb_typeof(p_consents) = 'array'
                     then array(select jsonb_array_elements_text(p_consents)) else '{}' end;
  if not ('data_processing' = any (v_consents)) then
    raise exception 'Tick the consent box to agree to the terms and privacy policy' using errcode = '22023';
  end if;

  -- Check every learner before anything is saved.
  for v_learner in select * from jsonb_array_elements(p_learners) loop
    if coalesce(trim(v_learner ->> 'full_name'), '') = '' then
      raise exception 'every learner needs a name' using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'gender', '') not in ('male', 'female') then
      raise exception 'Choose %''s gender', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'teacher_gender', '') not in ('male', 'female')
       or coalesce(v_learner ->> 'qc_gender', '') not in ('male', 'female') then
      raise exception 'Choose a female or male Teacher and QC for %', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
  end loop;

  update public.profiles
     set country = upper(p_country),
         timezone = coalesce(nullif(p_timezone, ''), timezone)
   where id = v_uid;

  if nullif(trim(p_phone), '') is not null then
    insert into public.private_contacts (user_id, phone) values (v_uid, trim(p_phone))
    on conflict (user_id) do update set phone = excluded.phone, updated_at = now();
  end if;

  select id into v_family from public.families where parent_id = v_uid;
  if v_family is null then
    insert into public.families (parent_id, country, currency)
    values (v_uid, upper(p_country), v_currency)
    returning id into v_family;
  end if;

  for v_learner in select * from jsonb_array_elements(p_learners) loop
    v_age := (v_learner ->> 'age')::int;
    if v_age is not null and v_age not between 3 and 100 then
      raise exception 'age must be between 3 and 100' using errcode = '22023';
    end if;
    -- B-008: the add-on is taken only while recordings are on.
    v_recording := coalesce((v_learner ->> 'recording_addon')::boolean, false) and private.recording_charged(v_family);
    if v_recording and not ('recording' = any (v_consents)) then
      raise exception 'Tick the recording consent box, or turn Record classes off' using errcode = '22023';
    end if;

    select id into v_plan from public.plans
     where active and not is_family_package
       and category = (v_learner ->> 'category')::public.learner_category
       and class_minutes = (v_learner ->> 'class_minutes')::smallint
     limit 1;
    if v_plan is null then
      raise exception 'no plan for % / % min', v_learner ->> 'category', v_learner ->> 'class_minutes'
        using errcode = '22023';
    end if;

    insert into public.students (family_id, full_name, category, birth_year, gender, course, level)
    values (v_family,
            trim(v_learner ->> 'full_name'),
            (v_learner ->> 'category')::public.learner_category,
            case when v_age is not null then extract(year from now())::int - v_age end,
            (v_learner ->> 'gender')::public.gender,
            (v_learner ->> 'course')::public.course,
            nullif(v_learner ->> 'level', ''))
    returning id into v_student;

    insert into public.enrollments (student_id, plan_id, preferred_slot_id, teacher_gender, qc_gender,
                                    recording_addon, start_date, status)
    values (v_student, v_plan,
            nullif(v_learner ->> 'preferred_slot_id', '')::uuid,
            (v_learner ->> 'teacher_gender')::public.gender,
            (v_learner ->> 'qc_gender')::public.gender,
            v_recording,
            current_date, 'awaiting_team');

    perform private.give_consent(v_student, 'data_processing', p_app_version);
    if v_recording then
      perform private.give_consent(v_student, 'recording', p_app_version);
    end if;
  end loop;

  return v_family;
end $$;

-- ---------------------------------------------------------------- withdraw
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

-- ---------------------------------------------------------------- Copy my data
-- As 20261220000800_notifications_privacy, with the consents.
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
                          where sub.family_id = v_family), '[]')
  );
end $$;

-- ---------------------------------------------------------------- the office's view
-- Every learner's consents, for the Admin and Coordinator.
create or replace function public.consent_records()
returns table (id uuid, student_id uuid, learner text, family text, kind text, policy_version text, app_version text,
               given_at timestamptz, withdrawn_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office sees every consent' using errcode = '42501';
  end if;
  return query
  select c.id, c.student_id, s.full_name, p.full_name, c.kind, c.policy_version, c.app_version, c.given_at, c.withdrawn_at
  from public.consents c
  join public.students s on s.id = c.student_id
  join public.families f on f.id = c.family_id
  left join public.profiles p on p.id = f.parent_id
  order by s.full_name, c.given_at;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.submit_onboarding(text, text, text, jsonb, jsonb, text)',
    'public.withdraw_consent(uuid)', 'public.export_my_data()', 'public.consent_records()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261252000400_attendance_evidence.sql =====
-- B-012 (R1-12): payroll flags classes marked present with no evidence.
--
-- Pay comes from attendance, which the QC marks. A class is flagged for the
-- Admin when someone (Teacher, QC or learner) is marked present or late but
-- there is no join record for them and no Google Meet link was set:
--   * join record: their Join class tap (class_checkins: the Teacher, the
--     QC, or the learner or parent for the learner), or the in-app room's
--     own join record (attendance.joined_at written by the LiveKit webhook,
--     which leaves marked_by empty);
--   * a Meet class can't be checked beyond its link, so a link counts.
-- This only flags: approval is not blocked (the reason on override is B-031).

create or replace function public.attendance_evidence_flags(p_month date)
returns table (session_id uuid, starts_at timestamptz, team_name text, learner text, attendee text, person_name text, mark text)
language plpgsql stable security definer set search_path = '' as $$
declare v_from timestamptz := date_trunc('month', p_month)::date;
begin
  if not private.is_office() then
    raise exception 'only the office sees payroll checks' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, t.name, s.full_name, a.attendee::text,
         case a.attendee when 'teacher' then tp.full_name when 'qc' then qp.full_name else s.full_name end,
         a.mark::text
  from public.attendance a
  join public.class_sessions cs on cs.id = a.session_id
  join public.teams t on t.id = cs.team_id
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  left join public.profiles tp on tp.id = t.teacher_id
  left join public.profiles qp on qp.id = t.qc_id
  where cs.starts_at >= v_from and cs.starts_at < (v_from::date + interval '1 month')
    and a.mark in ('present', 'late')
    and cs.meet_url is null
    and not (a.joined_at is not null and a.marked_by is null)
    and not exists (
      select 1 from public.class_checkins ci
      where ci.session_id = cs.id
        and case a.attendee
              when 'teacher' then ci.user_id = t.teacher_id
              when 'qc' then ci.user_id = t.qc_id
              else ci.user_id = s.user_id or ci.user_id = f.parent_id end)
  order by cs.starts_at, t.name, a.attendee;
end $$;

revoke execute on function public.attendance_evidence_flags(date) from public, anon;
grant execute on function public.attendance_evidence_flags(date) to authenticated, service_role;

-- ===== supabase/migrations/20261253000100_team_first_then_pay.sql =====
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

-- ===== supabase/migrations/20261253000200_class_people.sql =====
-- B-015 (R1-15): payroll and class history follow the Teacher and QC who
-- actually taught each class, not the team's current members.
--
-- * class_sessions.teacher_id and qc_id: a snapshot per class, filled from the
--   team when the class is made (trigger), and kept for past classes.
-- * When a team's Teacher or QC changes (admin_update_team or a direct
--   update), only classes that have not started yet move to the new person.
--   A class that moves to another team (change of time) takes that team's
--   people if it has not started.
-- * staff_month_activity (payroll), attendance_evidence_flags and the
--   class_reports names use the per-class people, so a mid-month change
--   splits pay at the change.
-- * Who may see and work a class (works_session, can_see_session,
--   is_class_qc) is the class's own Teacher and QC. So a Teacher who left a
--   team still sees the classes she taught (and their reports), and does not
--   see the team's future classes. can_see_student also lets her see the
--   learners of classes she taught since the start of last month (names in
--   her history), not later.

alter table public.class_sessions
  add column teacher_id uuid references public.profiles (id),
  add column qc_id uuid references public.profiles (id);
grant select (teacher_id, qc_id) on public.class_sessions to authenticated;
create index class_sessions_teacher on public.class_sessions (teacher_id, starts_at);
create index class_sessions_qc on public.class_sessions (qc_id, starts_at);

update public.class_sessions cs set teacher_id = t.teacher_id, qc_id = t.qc_id
from public.teams t where t.id = cs.team_id;

-- New classes take the team's people; a class moved to another team before
-- it starts takes the new team's people.
create or replace function private.class_people_fill()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if new.teacher_id is null or new.qc_id is null then
      select coalesce(new.teacher_id, t.teacher_id), coalesce(new.qc_id, t.qc_id)
        into new.teacher_id, new.qc_id
      from public.teams t where t.id = new.team_id;
    end if;
  elsif new.team_id is distinct from old.team_id and new.starts_at > now() then
    select t.teacher_id, t.qc_id into new.teacher_id, new.qc_id from public.teams t where t.id = new.team_id;
  end if;
  return new;
end $$;
create trigger class_sessions_people before insert or update of team_id on public.class_sessions
  for each row execute function private.class_people_fill();

-- A team's new Teacher or QC takes its classes from now on; past ones stay.
create or replace function private.team_people_follow()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.teacher_id is distinct from old.teacher_id then
    update public.class_sessions set teacher_id = new.teacher_id
     where team_id = new.id and starts_at > now() and teacher_id is distinct from new.teacher_id;
  end if;
  if new.qc_id is distinct from old.qc_id then
    update public.class_sessions set qc_id = new.qc_id
     where team_id = new.id and starts_at > now() and qc_id is distinct from new.qc_id;
  end if;
  return new;
end $$;
create trigger teams_people_follow after update of teacher_id, qc_id on public.teams
  for each row execute function private.team_people_follow();

revoke execute on function private.class_people_fill() from public, anon;
revoke execute on function private.team_people_follow() from public, anon;

-- ---------------------------------------------------------------- who may see and work a class
create or replace function private.works_session(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs
                 where cs.id = p_session_id and auth.uid() in (cs.teacher_id, cs.qc_id))
$$;

-- As 20261221000100_learners (family and learner), with the class's own people.
create or replace function private.can_see_session(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs
                 where cs.id = p_session_id and auth.uid() in (cs.teacher_id, cs.qc_id))
      or exists (select 1 from public.class_sessions cs
                 join public.enrollments e on e.id = cs.enrollment_id
                 join public.students s on s.id = e.student_id
                 where cs.id = p_session_id
                   and (s.family_id = private.my_family_id() or s.id = private.my_student_id()))
$$;

create or replace function private.is_class_qc(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs where cs.id = p_session_id and cs.qc_id = auth.uid())
$$;

-- As 20261221000100_learners, plus learners of classes the person taught
-- since the start of last month.
create or replace function private.can_see_student(p_student_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.students s
                 where s.id = p_student_id and s.family_id = private.my_family_id())
      or p_student_id = private.my_student_id()
      or exists (select 1 from public.enrollments e
                 where e.student_id = p_student_id
                   and e.status in ('active', 'paused')
                   and e.team_id in (select private.my_team_ids()))
      or exists (select 1 from public.class_sessions cs
                 join public.enrollments e on e.id = cs.enrollment_id
                 where e.student_id = p_student_id
                   and auth.uid() in (cs.teacher_id, cs.qc_id)
                   and cs.starts_at <= now()
                   and cs.starts_at >= date_trunc('month', now()) - interval '1 month')
$$;

-- ---------------------------------------------------------------- payroll
create or replace view public.staff_month_activity with (security_invoker = true) as
select date_trunc('month', cs.starts_at)::date as month, x.staff_id,
       count(*) filter (where a.mark in ('present', 'late')) as classes_taken,
       count(*) filter (where a.mark = 'absent') as absences,
       count(*) filter (where a.mark in ('present', 'late') and cs.is_makeup) as makeups
from public.class_sessions cs
cross join lateral (values (cs.teacher_id, 'teacher'::public.attendee_type), (cs.qc_id, 'qc'::public.attendee_type)) x(staff_id, kind)
join public.attendance a on a.session_id = cs.id and a.attendee = x.kind
where cs.status not in ('cancelled', 'rescheduled')
  and x.staff_id is not null
  and (x.staff_id = auth.uid() or private.is_office())
group by 1, 2;

-- As 20261252000400_attendance_evidence, with the class's own people.
create or replace function public.attendance_evidence_flags(p_month date)
returns table (session_id uuid, starts_at timestamptz, team_name text, learner text, attendee text, person_name text, mark text)
language plpgsql stable security definer set search_path = '' as $$
declare v_from timestamptz := date_trunc('month', p_month)::date;
begin
  if not private.is_office() then
    raise exception 'only the office sees payroll checks' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, t.name, s.full_name, a.attendee::text,
         case a.attendee when 'teacher' then tp.full_name when 'qc' then qp.full_name else s.full_name end,
         a.mark::text
  from public.attendance a
  join public.class_sessions cs on cs.id = a.session_id
  join public.teams t on t.id = cs.team_id
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  left join public.profiles tp on tp.id = coalesce(cs.teacher_id, t.teacher_id)
  left join public.profiles qp on qp.id = coalesce(cs.qc_id, t.qc_id)
  where cs.starts_at >= v_from and cs.starts_at < (v_from::date + interval '1 month')
    and a.mark in ('present', 'late')
    and cs.meet_url is null
    and not (a.joined_at is not null and a.marked_by is null)
    and not exists (
      select 1 from public.class_checkins ci
      where ci.session_id = cs.id
        and case a.attendee
              when 'teacher' then ci.user_id = coalesce(cs.teacher_id, t.teacher_id)
              when 'qc' then ci.user_id = coalesce(cs.qc_id, t.qc_id)
              else ci.user_id = s.user_id or ci.user_id = f.parent_id end)
  order by cs.starts_at, t.name, a.attendee;
end $$;

-- As 20261223000500_report_and_link_reads, with the names of who taught.
create or replace view public.class_reports with (security_invoker = true) as
select cs.id as session_id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
       s.id as student_id, s.full_name as student_name, s.course,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_mark,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher') as teacher_mark,
       ll.lesson, ll.from_ref, ll.to_ref, ll.mistakes, ll.homework, ll.teacher_notes,
       dr.qc_notes, dr.minutes_taught, dr.sent_at, dr.read_at,
       (select a.joined_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_joined_at,
       (select a.left_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_left_at,
       dr.recitation, dr.tajweed, dr.focus, dr.homework_status,
       cs.team_id,
       (select p.full_name from public.profiles p
         where p.id = coalesce(cs.teacher_id, (select t.teacher_id from public.teams t where t.id = cs.team_id))) as teacher_name,
       (select p.full_name from public.profiles p
         where p.id = coalesce(cs.qc_id, (select t.qc_id from public.teams t where t.id = cs.team_id))) as qc_name
from public.class_sessions cs
join public.enrollments e on e.id = cs.enrollment_id
join public.students s on s.id = e.student_id
left join public.lesson_logs ll on ll.session_id = cs.id
left join public.daily_reports dr on dr.session_id = cs.id
where dr.sent_at is not null or private.works_session(cs.id);

-- ===== supabase/migrations/20261253000300_cancel_and_notices.sql =====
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

-- ===== supabase/migrations/20261253000400_cooling_off_refunds.sql =====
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

-- ===== supabase/migrations/20261254000100_qa_r3_fixes.sql =====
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

-- ===== supabase/migrations/20261256000100_learner_keeps_parent_unread.sql =====
-- Screen audit: a learner opening a daily report must not clear the
-- parent's "unread" mark. Only the parent of the family marks it read.
create or replace function public.mark_report_read(p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role() is distinct from 'parent' then
    return; -- learners and staff read reports without marking them read
  end if;
  update public.daily_reports r set read_at = coalesce(r.read_at, now())
  where r.session_id = p_session_id
    and r.sent_at is not null
    and exists (select 1 from public.class_sessions cs
                join public.enrollments e on e.id = cs.enrollment_id
                join public.students s on s.id = e.student_id
                where cs.id = p_session_id and s.family_id = private.my_family_id());
end $$;

revoke execute on function public.mark_report_read(uuid) from public, anon;
grant execute on function public.mark_report_read(uuid) to authenticated, service_role;

-- ===== supabase/migrations/20261257000100_enrol_keeps_reader.sql =====
-- B-118: "Learn with a teacher" keeps the reading account until the
-- onboarding is sent.
--
-- Before: the app called become_parent() as soon as a reader tapped Continue,
-- so a reader who stopped half way had lost the reading tabs. Now the app
-- opens the onboarding while the account is still a reader, and
-- submit_onboarding turns a reader into a parent in the same transaction as
-- the family and learners: if anything in the onboarding is refused, the
-- account is still a reader. become_parent() stays for older app versions.
--
-- The checks and writes are unchanged: they move to
-- private.submit_onboarding_checked (still security invoker, so row level
-- security applies as before), and public.submit_onboarding is a thin
-- wrapper with the same arguments.

alter function public.submit_onboarding(text, text, text, jsonb, jsonb, text) rename to submit_onboarding_checked;
alter function public.submit_onboarding_checked(text, text, text, jsonb, jsonb, text) set schema private;
revoke execute on function private.submit_onboarding_checked(text, text, text, jsonb, jsonb, text) from public, anon;
grant execute on function private.submit_onboarding_checked(text, text, text, jsonb, jsonb, text) to authenticated, service_role;

-- A reader who sends the onboarding becomes a parent (the reader_enroll
-- module must be on for them, as for become_parent).
create or replace function private.enrol_reader_as_parent()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or private.my_role() is distinct from 'reader' then
    raise exception 'only a free reading account can become a parent account' using errcode = '42501';
  end if;
  perform private.require_module('reader_enroll');
  update public.profiles set role = 'parent' where id = auth.uid();
end $$;
revoke execute on function private.enrol_reader_as_parent() from public, anon;
grant execute on function private.enrol_reader_as_parent() to authenticated, service_role;

create function public.submit_onboarding(
  p_country text,
  p_timezone text,
  p_phone text,
  p_learners jsonb,
  p_consents jsonb default null,
  p_app_version text default null
) returns uuid
language plpgsql security invoker set search_path = '' as $$
begin
  if private.my_role() = 'reader' then
    perform private.enrol_reader_as_parent();
  end if;
  return private.submit_onboarding_checked(p_country, p_timezone, p_phone, p_learners, p_consents, p_app_version);
end $$;
revoke execute on function public.submit_onboarding(text, text, text, jsonb, jsonb, text) from public, anon;
grant execute on function public.submit_onboarding(text, text, text, jsonb, jsonb, text) to authenticated, service_role;

-- ===== supabase/migrations/20261257000200_scholar_answers_and_links.sql =====
-- Scholars, UX batch 1.
--
-- B-233: an answer can carry optional references (Quran, hadith, books),
--   shown to the asker under the answer. answer_scholar_question takes
--   p_references (default '', so older apps still work) and
--   scholar_questions_list returns answer_references.
-- B-235: a booked Google Meet call that still has no link is flagged to its
--   scholar 24 hours and 1 hour before (queue_scholar_missing_link_notices,
--   every 5 minutes with pg_cron). Moving a call sends them again.
-- B-236: a question that asks for a female scholar while no female scholar
--   is active and taking questions tells the Admins.

-- ---------------------------------------------------------------- B-233 references
alter table public.scholar_answers
  add column answer_references text not null default '' check (length(answer_references) <= 1000);

drop function public.answer_scholar_question(uuid, text);
create function public.answer_scholar_question(p_question_id uuid, p_body text, p_references text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar answers questions' using errcode = '42501';
  end if;
  perform private.require_module('scholar_questions');
  select * into q from public.scholar_questions where id = p_question_id for update;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status = 'answered' then
    raise exception 'This question is already answered' using errcode = '22023';
  end if;
  if q.status = 'open' then
    perform private.check_scholar_for(q, auth.uid());
  elsif q.scholar_id is distinct from auth.uid() then
    raise exception 'This question is given to another scholar' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_body, ''))) = 0 or length(p_body) > 4000 then
    raise exception 'Write the answer (up to 4000 characters)' using errcode = '22023';
  end if;
  if length(coalesce(p_references, '')) > 1000 then
    raise exception 'Keep the references under 1000 characters' using errcode = '22023';
  end if;
  insert into public.scholar_answers (question_id, scholar_id, body, answer_references)
  values (q.id, auth.uid(), trim(p_body), trim(coalesce(p_references, '')));
  update public.scholar_questions
     set status = 'answered', answered_at = now(), scholar_id = auth.uid(), assigned_at = coalesce(assigned_at, now())
   where id = q.id;
  perform private.notify(q.asker_id, 'scholar_answer', 'Your question has an answer',
                         'A scholar answered your question. Open Scholars to read it.',
                         jsonb_build_object('question_id', q.id, 'route', '/' || (select role::text from public.profiles where id = q.asker_id)));
end $$;

drop function public.scholar_questions_list();
create function public.scholar_questions_list()
returns table (id uuid, parent_id uuid, category text, body text, status text, asked_by_me boolean, asker_name text,
               scholar_id uuid, scholar_name text, keep_private boolean, prefer_female boolean, allow_publish boolean,
               publish_status text, answer text, answered_at timestamptz, created_at timestamptz, due_at timestamptz,
               overdue boolean, has_follow_up boolean, answer_references text)
language sql stable security definer set search_path = '' as $$
  select q.id, q.parent_id, q.category, q.body, q.status, q.asker_id = auth.uid(),
         case when q.asker_id = auth.uid() or private.is_office() or not q.keep_private then private.person_name(q.asker_id) end,
         q.scholar_id, case when q.scholar_id is not null then private.person_name(q.scholar_id) end,
         q.keep_private, q.prefer_female, q.allow_publish, q.publish_status,
         a.body, q.answered_at, q.created_at, q.due_at,
         q.status <> 'answered' and now() > q.due_at,
         exists (select 1 from public.scholar_questions f where f.parent_id = q.id),
         a.answer_references
  from public.scholar_questions q
  left join public.scholar_answers a on a.question_id = q.id
  where auth.uid() is not null and private.can_see_question(q)
  order by q.created_at desc
  limit 500
$$;

-- ---------------------------------------------------------------- B-235 no Meet link yet
alter table public.scholar_bookings
  add column no_link_24h_sent_at timestamptz,
  add column no_link_1h_sent_at timestamptz;

-- A moved call is a new time: the reminders go again.
create or replace function private.reset_no_link_notices()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.starts_at is distinct from old.starts_at then
    new.no_link_24h_sent_at := null;
    new.no_link_1h_sent_at := null;
  end if;
  return new;
end $$;
create trigger scholar_bookings_reset_no_link_notices
  before update of starts_at on public.scholar_bookings
  for each row execute function private.reset_no_link_notices();

create or replace function public.queue_scholar_missing_link_notices()
returns int language plpgsql security definer set search_path = '' as $$
declare n int := 0; b public.scholar_bookings; v_hour boolean;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  for b in select * from public.scholar_bookings
           where status = 'booked' and meet_url is null and starts_at > now()
             and ((starts_at <= now() + interval '1 hour' and no_link_1h_sent_at is null)
               or (starts_at <= now() + interval '24 hours' and no_link_24h_sent_at is null))
           for update skip locked loop
    if private.call_provider(b) <> 'google_meet' then
      continue;
    end if;
    v_hour := b.starts_at <= now() + interval '1 hour';
    perform private.notify(b.scholar_id, 'scholar_call', 'No Meet link yet',
                           'Your call with ' || private.person_name(b.booker_id) || ' on ' || private.time_for(b.scholar_id, b.starts_at)
                           || ' has no Google Meet link. Open Calls and tap Add link.',
                           jsonb_build_object('booking_id', b.id, 'route', '/scholar'));
    update public.scholar_bookings
       set no_link_24h_sent_at = coalesce(no_link_24h_sent_at, now()),
           no_link_1h_sent_at = case when v_hour then now() else no_link_1h_sent_at end
     where id = b.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------- B-236 no female scholar
create or replace function private.tell_admin_no_female_scholar()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.prefer_female and new.parent_id is null and not exists (
       select 1 from public.scholar_profiles sp
        where sp.active and sp.gender = 'female' and private.module_on(sp.user_id, 'scholar_questions')) then
    perform private.notify(p.id, 'scholar_question', 'No female scholar for a question',
                           'A question asks for a female scholar, and none is active. Add or turn on a female scholar in Scholars.',
                           jsonb_build_object('question_id', new.id, 'route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
  return new;
end $$;
create trigger scholar_questions_no_female_scholar
  after insert on public.scholar_questions
  for each row execute function private.tell_admin_no_female_scholar();

-- ---------------------------------------------------------------- grants
revoke execute on function public.answer_scholar_question(uuid, text, text) from public, anon;
grant execute on function public.answer_scholar_question(uuid, text, text) to authenticated, service_role;
revoke execute on function public.scholar_questions_list() from public, anon;
grant execute on function public.scholar_questions_list() to authenticated, service_role;
revoke execute on function public.queue_scholar_missing_link_notices() from public, anon;
grant execute on function public.queue_scholar_missing_link_notices() to authenticated, service_role;
revoke execute on function private.reset_no_link_notices(), private.tell_admin_no_female_scholar() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('scholar-missing-link-notices', '*/5 * * * *', $job$select public.queue_scholar_missing_link_notices()$job$);
  end if;
end $$;

-- ===== supabase/migrations/20261258000100_class_flow.sql =====
-- Batch 1, class flow (UX backlog B-124, B-130, B-038, B-133, B-131, B-134).
--
-- * learner_home_zones: the family's time zone for the staff's class cards.
-- * check_in: a Teacher who joins a class has accepted it.
-- * class_alerts: one row per class and alert, so a job or a reminder is
--   sent once (or once every 5 minutes for reminders).
-- * alert_late_classes: the Coordinator hears about a class the QC has not
--   started (late_start_minutes) and a Teacher who has not joined
--   (late_after_minutes). Runs every minute.
-- * remind_qc: a waiting Teacher reminds the QC (from the start time).
-- * remind_teacher_remarks: the QC asks the Teacher for missing remarks.
-- * send_daily_report: refuses a class that has not ended yet.

-- ---------------------------------------------------------------- B-124
create or replace function public.learner_home_zones(p_student_ids uuid[])
returns table (student_id uuid, timezone text)
language sql stable security definer set search_path = '' as $$
  select s.id, p.timezone
  from public.students s
  join public.families f on f.id = s.family_id
  join public.profiles p on p.id = f.parent_id
  where s.id = any (p_student_ids) and private.can_see_student(s.id)
$$;

-- ---------------------------------------------------------------- B-130
-- As in 20261222000200_teacher_workspace, and the Teacher's join accepts.
create or replace function public.check_in(p_session_id uuid)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare
  v_role text;
  v_at timestamptz;
  cs record;
begin
  if not private.can_see_session(p_session_id) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  select c.starts_at, c.ends_at, t.teacher_id, t.qc_id, s.user_id as learner_id
    into cs
  from public.class_sessions c
  join public.teams t on t.id = c.team_id
  join public.enrollments e on e.id = c.enrollment_id
  join public.students s on s.id = e.student_id
  where c.id = p_session_id;
  if now() < cs.starts_at - interval '15 minutes' or now() > cs.ends_at + interval '30 minutes' then
    return null;
  end if;
  v_role := case
    when auth.uid() = cs.teacher_id then 'teacher'
    when auth.uid() = cs.qc_id then 'qc'
    when auth.uid() = cs.learner_id then 'learner'
    when private.is_office() then 'office'
    else 'parent' end;
  insert into public.class_checkins (session_id, user_id, role)
  values (p_session_id, auth.uid(), v_role)
  on conflict (session_id, user_id) do update set last_joined_at = now(), joins = public.class_checkins.joins + 1
  returning first_joined_at into v_at;
  if v_role = 'teacher' then
    update public.class_sessions set teacher_accepted_at = coalesce(teacher_accepted_at, now())
     where id = p_session_id and status not in ('cancelled', 'rescheduled');
  end if;
  return v_at;
end $$;

-- ---------------------------------------------------------------- alerts
create table public.class_alerts (
  session_id uuid not null references public.class_sessions (id) on delete cascade,
  kind text not null check (kind in ('late_start', 'teacher_not_joined', 'teacher_waiting', 'remarks_missing')),
  sent_at timestamptz not null default now(),
  primary key (session_id, kind)
);
alter table public.class_alerts enable row level security;
create policy "office and the class's staff see alerts" on public.class_alerts for select to authenticated
  using (private.works_session(session_id));
revoke all on public.class_alerts from anon;
grant select on public.class_alerts to authenticated;

-- B-133 and B-038: one notice per class to every Coordinator.
create or replace function public.alert_late_classes()
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_late interval := make_interval(mins => private.setting_int('late_start_minutes', 5));
  v_teacher interval := make_interval(mins => private.setting_int('late_after_minutes', 10));
  r record;
  n int := 0;
begin
  for r in
    select cs.id, cs.starts_at, s.full_name as student, t.name as team, qp.full_name as qc, tp.full_name as teacher, t.teacher_id,
           private.class_started_at(cs) as started_at,
           exists (select 1 from public.class_checkins c where c.session_id = cs.id and c.user_id = t.teacher_id) as teacher_in
    from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    join public.teams t on t.id = cs.team_id
    left join public.profiles qp on qp.id = t.qc_id
    left join public.profiles tp on tp.id = t.teacher_id
    where cs.status in ('scheduled', 'live')
      and cs.starts_at <= now() and cs.ends_at > now()
  loop
    if r.started_at is null and now() >= r.starts_at + v_late then
      insert into public.class_alerts (session_id, kind) values (r.id, 'late_start') on conflict do nothing;
      if found then
        perform private.notify(p.id, 'late_start', 'Late start: ' || r.student || '''s class',
                               coalesce(r.qc, 'The QC') || ' has not started it (' || r.team || ', '
                               || extract(epoch from now() - r.starts_at)::int / 60 || ' min). Send a cover QC.',
                               jsonb_build_object('session_id', r.id, 'route', '/coordinator'))
        from public.profiles p where p.role = 'coordinator';
        n := n + 1;
      end if;
    end if;
    if not r.teacher_in and r.teacher_id is not null and now() >= r.starts_at + v_teacher then
      insert into public.class_alerts (session_id, kind) values (r.id, 'teacher_not_joined') on conflict do nothing;
      if found then
        perform private.notify(p.id, 'teacher_not_joined', 'Teacher not in ' || r.student || '''s class',
                               coalesce(r.teacher, 'The Teacher') || ' has not joined (' || r.team || ').',
                               jsonb_build_object('session_id', r.id, 'route', '/coordinator'))
        from public.profiles p where p.role = 'coordinator';
        n := n + 1;
      end if;
    end if;
  end loop;
  return n;
end $$;
revoke execute on function public.alert_late_classes() from public, anon, authenticated;
grant execute on function public.alert_late_classes() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('alert-late-classes', '* * * * *', $job$select public.alert_late_classes()$job$);
  end if;
end $$;

-- Sends a reminder at most once every 5 minutes per class and kind.
-- Returns false when one was sent less than 5 minutes ago.
create or replace function private.claim_reminder(p_session_id uuid, p_kind text)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  insert into public.class_alerts (session_id, kind) values (p_session_id, p_kind)
  on conflict (session_id, kind) do update set sent_at = now()
   where public.class_alerts.sent_at < now() - interval '5 minutes';
  return found;
end $$;
revoke execute on function private.claim_reminder(uuid, text) from public, anon;

-- ---------------------------------------------------------------- B-131
create or replace function public.remind_qc(p_session_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  select cs.starts_at, cs.ends_at, cs.status, t.teacher_id, t.qc_id, tp.full_name as teacher, s.full_name as student,
         private.class_started_at(cs) as started_at
    into r
  from public.class_sessions cs
  join public.teams t on t.id = cs.team_id
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  left join public.profiles tp on tp.id = t.teacher_id
  where cs.id = p_session_id;
  if r.teacher_id is distinct from auth.uid() then
    raise exception 'only this class''s Teacher can remind the QC' using errcode = '42501';
  end if;
  if r.status not in ('scheduled', 'live') or now() > r.ends_at then
    raise exception 'this class is over' using errcode = '22023';
  end if;
  if now() < r.starts_at then
    raise exception 'you can remind the QC from the start time' using errcode = '22023';
  end if;
  if r.started_at is not null then
    raise exception 'the QC has started this class: tap Join class' using errcode = '22023';
  end if;
  if not private.claim_reminder(p_session_id, 'teacher_waiting') then
    return false;
  end if;
  perform private.notify(r.qc_id, 'teacher_waiting', coalesce(r.teacher, 'Your Teacher') || ' is waiting for ' || r.student || '''s class',
                         'Start the class so everyone can join.', jsonb_build_object('session_id', p_session_id, 'route', '/qc'));
  return true;
end $$;

-- ---------------------------------------------------------------- B-134
create or replace function public.remind_teacher_remarks(p_session_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  select t.teacher_id, t.qc_id, s.full_name as student
    into r
  from public.class_sessions cs
  join public.teams t on t.id = cs.team_id
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  where cs.id = p_session_id;
  if r.qc_id is distinct from auth.uid() and not private.is_office() then
    raise exception 'only this class''s QC can remind the Teacher' using errcode = '42501';
  end if;
  if r.teacher_id is null then
    raise exception 'this class has no Teacher' using errcode = '22023';
  end if;
  if not private.claim_reminder(p_session_id, 'remarks_missing') then
    return false;
  end if;
  perform private.notify(r.teacher_id, 'remarks_missing', 'Please write remarks for ' || r.student || '''s class',
                         'The QC is waiting for them to send the daily report.',
                         jsonb_build_object('session_id', p_session_id, 'route', '/teacher'));
  return true;
end $$;

-- As in 20261223000200_class_and_report_writes, and only after the class.
create or replace function public.send_daily_report(p_session_id uuid, p_qc_notes text, p_minutes_taught int)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_mark public.attendance_mark;
  v_parent uuid;
  v_student text;
  v_ends timestamptz;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC can send the report' using errcode = '42501';
  end if;
  select ends_at into v_ends from public.class_sessions where id = p_session_id;
  if v_ends > now() then
    raise exception 'the class has not ended yet: send the report after %', to_char(v_ends, 'HH24:MI "UTC"')
      using errcode = '22023';
  end if;
  select mark into v_mark from public.attendance where session_id = p_session_id and attendee = 'student';
  if v_mark is null then
    raise exception 'mark the learner''s attendance first' using errcode = '22023';
  end if;

  insert into public.daily_reports (session_id, qc_notes, minutes_taught, sent_at)
  values (p_session_id, nullif(trim(p_qc_notes), ''), p_minutes_taught, now())
  on conflict (session_id) do update set
    qc_notes = excluded.qc_notes, minutes_taught = excluded.minutes_taught, sent_at = now();

  update public.class_sessions
     set status = case when v_mark = 'absent' then 'missed'::public.session_status else 'done'::public.session_status end
   where id = p_session_id;

  select f.parent_id, s.full_name into v_parent, v_student
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where cs.id = p_session_id;
  perform private.notify(v_parent, 'daily_report', 'Daily report for ' || v_student,
                         'Today''s class report is ready.', jsonb_build_object('session_id', p_session_id));
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.learner_home_zones(uuid[])', 'public.check_in(uuid)', 'public.remind_qc(uuid)',
    'public.remind_teacher_remarks(uuid)', 'public.send_daily_report(uuid, text, int)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261258000200_team_room.sql =====
-- B-138: the QC starts classes with the team's Meet room.
--
-- meeting_rooms.team_room: one of the QC's saved rooms is the team room.
-- use_room_for_classes: puts that room on every class of the QC's in a
-- time range (tonight's shift) in one step. Each class goes through
-- set_class_link, so the B-009 rule still holds: a room another family
-- used in the last 60 days is refused for that class, and the result says
-- which classes were skipped and why.

alter table public.meeting_rooms add column team_room boolean not null default false;
create unique index meeting_rooms_one_team_room on public.meeting_rooms (owner_id) where team_room;

create or replace function public.use_room_for_classes(p_url text, p_from timestamptz, p_to timestamptz)
returns table (session_id uuid, student_name text, attached boolean, reason text)
language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  if private.my_role() is distinct from 'qc' then
    raise exception 'only a QC attaches a room to their classes' using errcode = '42501';
  end if;
  if p_to <= p_from or p_to - p_from > interval '26 hours' then
    raise exception 'pick one shift' using errcode = '22023';
  end if;
  for r in
    select cs.id, s.full_name
    from public.class_sessions cs
    join public.teams t on t.id = cs.team_id and t.qc_id = auth.uid()
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    where cs.starts_at >= p_from and cs.starts_at < p_to and cs.ends_at > now()
      and cs.status in ('scheduled', 'live')
    order by cs.starts_at
  loop
    begin
      perform public.set_class_link(r.id, p_url);
      session_id := r.id; student_name := r.full_name; attached := true; reason := null;
    exception when others then
      session_id := r.id; student_name := r.full_name; attached := false; reason := sqlerrm;
    end;
    return next;
  end loop;
end $$;

revoke execute on function public.use_room_for_classes(text, timestamptz, timestamptz) from public, anon;
grant execute on function public.use_room_for_classes(text, timestamptz, timestamptz) to authenticated, service_role;

-- ===== supabase/migrations/20261258000300_live_tables.sql =====
-- B-156: office screens update by themselves. Supabase Realtime sends row
-- changes of these tables to the app (Row Level Security still decides who
-- sees which row); the app also fetches again every 30 seconds.
do $$
declare t text;
begin
  if exists (select 1 from pg_catalog.pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['class_sessions', 'requests', 'notifications'] loop
      if not exists (select 1 from pg_catalog.pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ===== supabase/migrations/20261259000100_office_batch1.sql =====
-- UX batch 1, office part (Coordinator and Admin):
--
-- * "Late" is 10 minutes (docs/03): the default and the seed say 10. An
--   existing database keeps a value the Admin changed; a value still at the
--   old seed's 15 that was never saved since is moved to 10 (see below).
-- * B-162, B-242: pay lines count the same classes as the team's attendance
--   sheet. A class on the sheet (held or due, not cancelled or moved, already
--   started) counts for the class's Teacher and QC unless they are marked
--   absent (or excused, Q-27). payroll_items.classes is the sheet's number.
-- * B-163: the QC scorecard counts a class still not started past the
--   "QC started late" minutes as a late start (as the class monitor shows
--   it); "not started" is a class that ended without being started.
-- * B-176: one Quran Teacher teaches in one active team.
-- * B-173, B-125: makeup_slots lists the team's free slots before the
--   credit's use-by date (weekdays in the family's time, no past times, no
--   clashes with the team or the learner); book_makeup refuses past times
--   and clashes in words, and tells the family as well as the team.
-- * B-120: staff_accounts (Admin only) says who is Invited or Active and
--   gives the email for "Resend invite"; admin_set_staff_role changes a
--   role (not while the person is on a team), audited.

-- ---------------------------------------------------------------- late after 10 minutes
insert into public.app_settings (key, value) values ('late_after_minutes', '10')
on conflict (key) do nothing;

-- A database seeded before this change has 15. Change it only if nobody
-- saved it since: the row still has the timestamp of the seed insert, shared
-- by the other settings that the same insert wrote. The Admin's Save sets
-- updated_at, so a value the Admin chose (even 15) is kept.
update public.app_settings s set value = '10'
 where s.key = 'late_after_minutes' and s.value = '15'::jsonb
   and exists (select 1 from public.app_settings o
               where o.key in ('grace_days', 'time_changes_per_month', 'makeup_credits_per_month', 'cancel_notice_hours',
                               'absent_after_minutes', 'recording_retention_days', 'reminder_minutes_before',
                               'payroll_classes_per_month', 'max_learners_per_team_shift', 'sibling_discount_pct',
                               'recording_addon_prices')
                 and o.updated_at = s.updated_at);

-- As in 20261221000100_learners, with 10 minutes when the setting is missing.
create or replace function public.record_video_presence(p_session_id uuid, p_user_id uuid, p_event text, p_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_cs public.class_sessions;
  v_team public.teams;
  v_attendee public.attendee_type;
  v_mark public.attendance_mark;
begin
  select * into v_cs from public.class_sessions where id = p_session_id;
  if v_cs.id is null then return; end if;
  select * into v_team from public.teams where id = v_cs.team_id;
  v_attendee := case
    when p_user_id = v_team.teacher_id then 'teacher'
    when p_user_id = v_team.qc_id then 'qc'
    when exists (select 1 from public.enrollments e join public.students s on s.id = e.student_id
                 join public.families f on f.id = s.family_id
                 where e.id = v_cs.enrollment_id and (f.parent_id = p_user_id or s.user_id = p_user_id)) then 'student'
    end::public.attendee_type;
  if v_attendee is null then return; end if;   -- office observers are not counted

  if p_event = 'participant_joined' then
    v_mark := case
      when v_attendee = 'student' and p_at > v_cs.starts_at + make_interval(mins => private.setting_int('late_after_minutes', 10))
        then 'late' else 'present' end;
    insert into public.attendance (session_id, attendee, person_id, joined_at, mark)
    values (p_session_id, v_attendee, p_user_id, p_at, v_mark)
    on conflict (session_id, attendee) do update set
      joined_at = coalesce(public.attendance.joined_at, excluded.joined_at),
      person_id = coalesce(public.attendance.person_id, excluded.person_id),
      mark = coalesce(public.attendance.mark, excluded.mark);
    update public.class_sessions set status = 'live', video_room = 'session-' || p_session_id
     where id = p_session_id and status = 'scheduled';
  elsif p_event = 'participant_left' then
    update public.attendance set left_at = p_at where session_id = p_session_id and attendee = v_attendee;
  end if;
end $$;
revoke execute on function public.record_video_presence(uuid, uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function public.record_video_presence(uuid, uuid, text, timestamptz) to service_role;

-- ---------------------------------------------------------------- pay = attendance sheet
alter table public.payroll_items add column classes integer not null default 0;

-- The month (UTC, as the attendance sheet) of every class on the sheet, for
-- the class's own Teacher and QC (B-015). classes: on the sheet;
-- classes_taken: not marked absent or excused (a learner no-show is still
-- taken: the staff member was there); classes = taken + absences + excused.
create or replace view public.staff_month_activity with (security_invoker = true) as
select date_trunc('month', cs.starts_at at time zone 'UTC')::date as month, x.staff_id,
       count(*) filter (where a.mark is null or a.mark in ('present', 'late')) as classes_taken,
       count(*) filter (where a.mark = 'absent') as absences,
       count(*) filter (where (a.mark is null or a.mark in ('present', 'late')) and cs.is_makeup) as makeups,
       count(*) as classes,
       count(*) filter (where a.mark = 'excused') as excused
from public.class_sessions cs
cross join lateral (values (cs.teacher_id, 'teacher'::public.attendee_type), (cs.qc_id, 'qc'::public.attendee_type)) x(staff_id, kind)
left join public.attendance a on a.session_id = cs.id and a.attendee = x.kind
where cs.status not in ('cancelled', 'rescheduled')
  and cs.starts_at < now()
  and x.staff_id is not null
  and (x.staff_id = auth.uid() or private.is_office())
group by 1, 2;

-- As in 20261220000900_custom_pay, and the sheet's class count is kept.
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

  insert into public.payroll_items (run_id, staff_id, classes, classes_taken, absences, makeups,
                                    base_cents, deduction_cents, adjustment_cents, amount_cents)
  select v_run, x.user_id, x.classes, x.taken, x.absences, x.makeups, x.base, x.deduction, x.adjustment,
         greatest(x.base - x.deduction + x.adjustment, 0)
  from (
    select sp.user_id, coalesce(m.classes, 0) as classes,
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
revoke execute on function public.build_payroll(date) from public, anon;
grant execute on function public.build_payroll(date) to authenticated, service_role;

create or replace view public.payroll_sheet with (security_invoker = true) as
select r.month, r.status as run_status, pi.staff_id, p.full_name, p.role,
       pi.classes_taken, pi.absences, pi.makeups, pi.amount_cents, sp.pay_type, sp.pay_rate_cents,
       pi.base_cents, pi.deduction_cents, pi.adjustment_cents, pi.classes
from public.payroll_items pi
join public.payroll_runs r on r.id = pi.run_id
join public.profiles p on p.id = pi.staff_id
join public.staff_profiles sp on sp.user_id = pi.staff_id;

-- ---------------------------------------------------------------- QC scorecard (B-163)
-- As in 20261232000200_monitor_in_app_start. Late start: started after the
-- "QC started late" minutes, or still not started past them while the class
-- runs (the monitor's "Late start"). Not started: ended and never started.
-- A class in its first minutes, not started yet, is in neither.
create or replace function public.qc_scorecard(p_from date, p_to date)
returns table (
  team_id uuid, team_name text, qc_id uuid, qc_name text,
  classes int, started_on_time int, started_late int, not_started int,
  attendance_marked int, reports_sent int, reports_on_time int, reports_overdue int,
  assessments_pending int, learners int, weekly_sent int,
  complaints_open int, complaints_overdue int, sheet_submitted_at timestamptz
) language plpgsql stable security definer set search_path = '' as $$
declare
  v_late interval := make_interval(mins => private.setting_int('late_start_minutes', 5));
  v_due interval := make_interval(hours => private.setting_int('report_due_hours', 12));
  v_from timestamptz := p_from::timestamp at time zone 'UTC';
  v_to timestamptz := (p_to + 1)::timestamp at time zone 'UTC';
begin
  if not private.is_office() then
    raise exception 'only the office sees QC scorecards' using errcode = '42501';
  end if;
  return query
  with c as (
    select cs.team_id, cs.id, cs.starts_at, cs.ends_at, cs.is_assessment,
           private.class_started_at(cs) as started_at,
           (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as mark,
           dr.sent_at as report_at, asm.sent_at as assessment_at
    from public.class_sessions cs
    left join public.daily_reports dr on dr.session_id = cs.id
    left join public.assessments asm on asm.session_id = cs.id
    where cs.starts_at >= v_from and cs.starts_at < v_to and cs.starts_at < now()
      and cs.status not in ('cancelled', 'rescheduled')
  )
  select t.id, t.name, t.qc_id, qp.full_name,
         (select count(*) from c where c.team_id = t.id)::int,
         (select count(*) from c where c.team_id = t.id and c.started_at <= c.starts_at + v_late)::int,
         (select count(*) from c where c.team_id = t.id
                                    and (c.started_at > c.starts_at + v_late
                                         or (c.started_at is null and now() >= c.starts_at + v_late and now() < c.ends_at)))::int,
         (select count(*) from c where c.team_id = t.id and c.started_at is null and c.ends_at <= now())::int,
         (select count(*) from c where c.team_id = t.id and c.mark is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is not null)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at <= c.ends_at + v_due)::int,
         (select count(*) from c where c.team_id = t.id and not c.is_assessment and c.report_at is null
                                    and c.ends_at + v_due < now())::int,
         (select count(*) from c where c.team_id = t.id and c.is_assessment and c.assessment_at is null and c.ends_at < now())::int,
         (select count(*) from public.enrollments e where e.team_id = t.id and e.status in ('active', 'paused'))::int,
         (select count(*) from public.weekly_reports w
           join public.enrollments e on e.student_id = w.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where w.week_start between p_from - 6 and p_to and w.sent_at is not null)::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected'))::int,
         (select count(*) from public.requests r
           join public.enrollments e on e.student_id = r.student_id and e.team_id = t.id and e.status in ('active', 'paused')
           where r.type = 'complaint' and r.status not in ('resolved', 'rejected') and r.due_at < now())::int,
         (select am.submitted_at from public.attendance_months am
           where am.team_id = t.id and am.month = date_trunc('month', p_from)::date)
  from public.teams t
  left join public.profiles qp on qp.id = t.qc_id
  order by t.name;
end $$;
revoke execute on function public.qc_scorecard(date, date) from public, anon;
grant execute on function public.qc_scorecard(date, date) to authenticated, service_role;

-- ---------------------------------------------------------------- one team per Teacher (B-176)
create or replace function private.guard_one_team_per_teacher()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_other text;
begin
  if not new.active then return new; end if;
  select t.name into v_other from public.teams t
   where t.active and t.id <> new.id and t.teacher_id = new.teacher_id
   limit 1;
  if v_other is not null then
    raise exception '% already teaches %. Move them off that team first.',
      coalesce((select full_name from public.profiles where id = new.teacher_id), 'This Teacher'), v_other
      using errcode = '22023';
  end if;
  return new;
end $$;
revoke execute on function private.guard_one_team_per_teacher() from public, anon;

-- Named after teams_guard_genders, so the gender rule (B-005) answers first.
create trigger teams_guard_one_team before insert or update of teacher_id, active on public.teams
  for each row execute function private.guard_one_team_per_teacher();

-- ---------------------------------------------------------------- makeups from free slots (B-173)
-- The family's home time zone (the parent's profile), else the shift's.
create or replace function private.enrollment_zone(p_enrollment_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(p.timezone, ''),
                  (select sh.timezone from public.slots sl join public.shifts sh on sh.id = sl.shift_id
                    where sl.id = coalesce(e.slot_id, e.preferred_slot_id)),
                  'Europe/London')
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  join public.profiles p on p.id = f.parent_id
  where e.id = p_enrollment_id
$$;
revoke execute on function private.enrollment_zone(uuid) from public, anon;

-- The team's free slots for a makeup credit: each slot time of the learner's
-- shift (or every shift, if the learner has none), on weekdays in the
-- family's time, from now to the use-by date, where neither the team nor the
-- learner has a class. timezone is the family's, for "Wed 23 Dec, 5:30 PM UK".
create or replace function public.makeup_slots(p_credit_id uuid)
returns table (starts_at timestamptz, ends_at timestamptz, timezone text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_c public.makeup_credits;
  v_team uuid;
  v_student uuid;
  v_minutes int;
  v_shift uuid;
  v_zone text;
begin
  if not private.is_office() then
    raise exception 'only the office books makeups' using errcode = '42501';
  end if;
  select * into v_c from public.makeup_credits where id = p_credit_id;
  if v_c.id is null or v_c.used_session_id is not null or v_c.expires_at < now() then
    raise exception 'this credit is used or expired' using errcode = '22023';
  end if;
  select e.team_id, e.student_id, p.class_minutes, sl.shift_id
    into v_team, v_student, v_minutes, v_shift
  from public.enrollments e
  join public.plans p on p.id = e.plan_id
  left join public.slots sl on sl.id = coalesce(e.slot_id, e.preferred_slot_id)
  where e.id = v_c.enrollment_id;
  v_zone := private.enrollment_zone(v_c.enrollment_id);

  return query
  select distinct x.s, x.s + make_interval(mins => v_minutes), v_zone
  from (
    select ((d::date + sl.start_time)::timestamp at time zone sh.timezone) as s
    from public.slots sl
    join public.shifts sh on sh.id = sl.shift_id
    cross join generate_series((now() at time zone 'UTC')::date - 1, (v_c.expires_at at time zone 'UTC')::date, interval '1 day') d
    where v_shift is null or sl.shift_id = v_shift
  ) x
  where x.s > now()
    and x.s + make_interval(mins => v_minutes) <= v_c.expires_at
    and extract(isodow from x.s at time zone v_zone) <= 5
    and not exists (select 1 from public.class_sessions cs
                    where cs.team_id = v_team and cs.status not in ('cancelled', 'rescheduled')
                      and tstzrange(cs.starts_at, cs.ends_at) && tstzrange(x.s, x.s + make_interval(mins => v_minutes)))
    and not exists (select 1 from public.class_sessions cs
                    join public.enrollments e2 on e2.id = cs.enrollment_id
                    where e2.student_id = v_student and cs.status not in ('cancelled', 'rescheduled')
                      and tstzrange(cs.starts_at, cs.ends_at) && tstzrange(x.s, x.s + make_interval(mins => v_minutes)))
  order by 1
  limit 60;
end $$;

-- As in 20261220000300_requests: refuses a past time and a clash (the
-- team's, or the learner's own class) in words, and tells the family too.
create or replace function public.book_makeup(p_credit_id uuid, p_starts_at timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_c public.makeup_credits;
  v_team uuid;
  v_student uuid;
  v_name text;
  v_parent uuid;
  v_learner uuid;
  v_minutes int;
  v_zone text;
  v_id uuid;
begin
  if not private.is_office() then
    raise exception 'only a coordinator can book makeups' using errcode = '42501';
  end if;
  select * into v_c from public.makeup_credits where id = p_credit_id for update;
  if v_c.id is null or v_c.used_session_id is not null or v_c.expires_at < now() then
    raise exception 'this credit is used or expired' using errcode = '22023';
  end if;
  if p_starts_at <= now() then
    raise exception 'pick a time that has not passed' using errcode = '22023';
  end if;
  select e.team_id, e.student_id, s.full_name, f.parent_id, s.user_id, p.class_minutes
    into v_team, v_student, v_name, v_parent, v_learner, v_minutes
  from public.enrollments e
  join public.plans p on p.id = e.plan_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where e.id = v_c.enrollment_id;
  if exists (select 1 from public.class_sessions cs
             where cs.team_id = v_team and cs.status not in ('cancelled', 'rescheduled')
               and tstzrange(cs.starts_at, cs.ends_at) && tstzrange(p_starts_at, p_starts_at + make_interval(mins => v_minutes))) then
    raise exception 'The team has another class at that time. Pick another slot.' using errcode = '23P01';
  end if;
  if exists (select 1 from public.class_sessions cs
             join public.enrollments e2 on e2.id = cs.enrollment_id
             where e2.student_id = v_student and cs.status not in ('cancelled', 'rescheduled')
               and tstzrange(cs.starts_at, cs.ends_at) && tstzrange(p_starts_at, p_starts_at + make_interval(mins => v_minutes))) then
    raise exception '% has another class at that time. Pick another slot.', v_name using errcode = '23P01';
  end if;

  insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, is_makeup)
  values (v_c.enrollment_id, v_team, p_starts_at, p_starts_at + make_interval(mins => v_minutes), true)
  returning id into v_id;
  update public.makeup_credits set used_session_id = v_id where id = p_credit_id;
  perform private.notify_team(v_team, 'makeup_booked', 'Makeup class booked', 'A makeup class was added to your timetable.',
                              jsonb_build_object('session_id', v_id));
  v_zone := private.enrollment_zone(v_c.enrollment_id);
  perform private.notify(u, 'makeup_booked', 'Makeup class booked',
                         v_name || '''s makeup class is on ' || to_char(p_starts_at at time zone v_zone, 'Dy FMDD Mon, FMHH12:MI AM') || '.',
                         jsonb_build_object('session_id', v_id))
  from unnest(array[v_parent, v_learner]) u
  where u is not null;
  return v_id;
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.makeup_slots(uuid)', 'public.book_makeup(uuid, timestamptz)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- staff lifecycle (B-120)
-- Admin only: each staff member's sign-in email and whether they ever
-- signed in. Invited: never signed in and the email not confirmed. Ended:
-- the profile is inactive. Read through to_jsonb so the columns this reads
-- need not exist on a test database.
create or replace function public.staff_accounts()
returns table (user_id uuid, email text, state text, invited_at timestamptz, last_sign_in_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  return query
  select p.id, u.email,
         case when p.status = 'inactive' then 'ended'
              when coalesce(to_jsonb(u) ->> 'last_sign_in_at', to_jsonb(u) ->> 'email_confirmed_at') is null then 'invited'
              else 'active' end,
         coalesce((to_jsonb(u) ->> 'invited_at')::timestamptz, (to_jsonb(u) ->> 'created_at')::timestamptz),
         (to_jsonb(u) ->> 'last_sign_in_at')::timestamptz
  from public.profiles p
  left join auth.users u on u.id = p.id
  where p.role in ('teacher', 'qc', 'coordinator', 'admin');
end $$;

-- Admin changes a staff member's role (Teacher, QC, Coordinator, Admin).
-- Someone on a team keeps their role until they are moved off it.
create or replace function public.admin_set_staff_role(p_user_id uuid, p_role public.app_role)
returns void language plpgsql security definer set search_path = '' as $$
declare v_old public.app_role; v_team text;
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if p_role not in ('teacher', 'qc', 'coordinator', 'admin') then
    raise exception 'pick Teacher, QC, Coordinator or Admin' using errcode = '22023';
  end if;
  select p.role into v_old from public.profiles p where p.id = p_user_id;
  if v_old is null or v_old not in ('teacher', 'qc', 'coordinator', 'admin') then
    raise exception 'not a staff member' using errcode = 'P0002';
  end if;
  if v_old = p_role then return; end if;
  if p_user_id = auth.uid() then
    raise exception 'you cannot change your own role' using errcode = '22023';
  end if;
  select t.name into v_team from public.teams t where t.active and p_user_id in (t.teacher_id, t.qc_id) limit 1;
  if v_team is not null then
    raise exception 'Move them off % first.', v_team using errcode = '22023';
  end if;
  update public.profiles set role = p_role where id = p_user_id;
  insert into public.audit_log (actor_id, table_name, row_id, action, old_data, new_data)
  values (auth.uid(), 'profiles', p_user_id::text, 'change_role',
          jsonb_build_object('role', v_old), jsonb_build_object('role', p_role));
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.staff_accounts()', 'public.admin_set_staff_role(uuid, public.app_role)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- allot sheet: payment trouble (B-174)
-- As in 20261253000100_team_first_then_pay, plus the family, so the allot
-- sheet can show that the family is on the Overdue list, and the family's
-- time zone, so time chips show the family's time and Pakistan time (B-125).
create or replace view public.allotment_queue with (security_invoker = true) as
select e.id as enrollment_id, e.created_at, s.id as student_id, s.full_name, s.category, s.course,
       s.level, s.birth_year, e.teacher_gender, e.qc_gender, e.preferred_slot_id, e.recording_addon,
       p.class_minutes, f.country,
       coalesce(sub.status = 'active', false) as paid,
       f.id as family_id,
       (select pr.timezone from public.profiles pr where pr.id = f.parent_id) as family_timezone
from public.enrollments e
join public.students s on s.id = e.student_id
join public.families f on f.id = s.family_id
join public.plans p on p.id = e.plan_id
left join public.subscriptions sub on sub.family_id = f.id
where e.status = 'awaiting_team'
  and not (e.team_id is not null and coalesce(e.team_held_until > now(), false));

-- ===== supabase/migrations/20261260000100_team_told_on_cancel.sql =====
-- B-158: when a parent cancels a class, the Teacher and the QC each get one
-- notice that names the learner and the class time (in their own zone), and
-- opens the class (data.session_id). Same rules as before (docs/03): 12
-- hours' notice and a monthly limit give a makeup credit; otherwise the class
-- counts as taken.
create or replace function public.cancel_class(p_session_id uuid, p_reason text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_family uuid;
  v_student uuid;
  v_name text;
  v_credits int;
  v_result text;
  v_staff uuid;
begin
  select * into v_s from public.class_sessions where id = p_session_id for update;
  if v_s.id is null or not (private.is_office() or private.owns_enrollment(v_s.enrollment_id)) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  if v_s.status <> 'scheduled' or v_s.starts_at <= now() then
    raise exception 'only an upcoming class can be cancelled' using errcode = '22023';
  end if;

  select s.family_id, s.id, s.full_name into v_family, v_student, v_name
  from public.enrollments e join public.students s on s.id = e.student_id where e.id = v_s.enrollment_id;
  select count(*) into v_credits from public.makeup_credits
   where enrollment_id = v_s.enrollment_id and reason = 'parent_cancelled'
     and created_at >= date_trunc('month', now());

  if v_s.starts_at - now() >= make_interval(hours => private.setting_int('cancel_notice_hours', 12))
     and v_credits < private.setting_int('makeup_credits_per_month', 2) then
    update public.class_sessions set status = 'cancelled' where id = p_session_id;
    insert into public.makeup_credits (enrollment_id, source_session_id, reason, expires_at)
    values (v_s.enrollment_id, p_session_id, 'parent_cancelled', date_trunc('month', now()) + interval '1 month');
    v_result := 'makeup_credit';
  else
    -- Late notice, or no credits left: the class counts as taken and staff are paid.
    update public.class_sessions set status = 'missed' where id = p_session_id;
    insert into public.attendance (session_id, attendee, mark, marked_by)
    values (p_session_id, 'student', 'absent', auth.uid())
    on conflict (session_id, attendee) do update set mark = 'absent';
    v_result := 'counts_as_taken';
  end if;

  insert into public.requests (family_id, student_id, session_id, type, status, details, resolution, resolved_at)
  values (v_family, v_student, p_session_id, 'cancel_class', 'resolved', nullif(trim(p_reason), ''), v_result, now());

  -- One notice each for the Teacher and the QC, with the time as they read it.
  for v_staff in
    select distinct u from public.teams t, unnest(array[t.teacher_id, t.qc_id]) u
     where t.id = v_s.team_id and u is not null
  loop
    perform private.notify(v_staff, 'class_cancelled', 'Class cancelled by the family',
      v_name || '''s class on ' || private.time_for(v_staff, v_s.starts_at) || ' was cancelled. '
      || case v_result when 'makeup_credit' then 'A makeup class will be booked.'
                       else 'Late cancellation: the class counts as taken.' end,
      jsonb_build_object('session_id', p_session_id));
  end loop;
  return v_result;
end $$;

revoke execute on function public.cancel_class(uuid, text) from public, anon;
grant execute on function public.cancel_class(uuid, text) to authenticated, service_role;

-- ===== supabase/migrations/20261260000200_report_history.sql =====
-- B-137: the QC can edit and resend a daily report. The family sees the
-- latest (marked unread again), and the earlier version is kept.
create table public.daily_report_versions (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.daily_reports (session_id) on delete cascade,
  qc_notes text,
  minutes_taught smallint,
  recitation smallint,
  tajweed smallint,
  focus smallint,
  homework_status text,
  sent_at timestamptz not null,       -- when this version went to the family
  replaced_at timestamptz not null default now()
);
create index on public.daily_report_versions (session_id, sent_at desc);
alter table public.daily_report_versions enable row level security;

-- Whoever may read the report may read its earlier versions (the policy's
-- subquery runs under the reader's own rights on daily_reports). Rows are
-- written only by the trigger below.
create policy "see earlier versions of a report I can see" on public.daily_report_versions for select to authenticated
  using (exists (select 1 from public.daily_reports d where d.session_id = daily_report_versions.session_id and d.sent_at is not null));
revoke insert, update, delete on public.daily_report_versions from anon, authenticated;

create or replace function private.keep_report_version()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- A new send of a report that was already sent: keep the old one.
  if old.sent_at is not null and new.sent_at is distinct from old.sent_at then
    insert into public.daily_report_versions
      (session_id, qc_notes, minutes_taught, recitation, tajweed, focus, homework_status, sent_at)
    values (old.session_id, old.qc_notes, old.minutes_taught, old.recitation, old.tajweed, old.focus,
            old.homework_status, old.sent_at);
    new.read_at := null;   -- the family sees the update as new
  end if;
  return new;
end $$;
revoke execute on function private.keep_report_version() from public, anon, authenticated;

create trigger keep_report_version before update on public.daily_reports
  for each row execute function private.keep_report_version();

-- ===== supabase/migrations/20261261000100_quran_mushaf.sql =====
-- The printed mushaf (Page view) and the translations: files the app
-- downloads once and keeps on the phone (app/assets/quran/MUSHAF_SOURCE.md).
--
-- 1. A storage bucket, quran-mushaf, that anyone may read (the app and
--    signed-out guests download from it). No policy lets anon or
--    authenticated write to it: only the service role, used once by
--    scripts/upload_quran_mushaf.sh, uploads the files.
-- 2. app_settings.quran_mushaf_base_url: where the app downloads from. Empty
--    means this project's own bucket; the Admin can point it elsewhere
--    without a new release. It must be empty or an https:// address.
-- 3. app_settings.quran_audio_host_permission (B-249, Q-03): the Admin
--    ticks it once the recitation site has allowed streaming in the app.
--    Listening stays off until then. A plain true/false.
-- 4. companion_settings() also returns both keys, so guests use them too
--    (and the Hadith keys hadith_licence_on_file and hadith_base_url).

-- ---------------------------------------------------------------- bucket
insert into storage.buckets (id, name, public)
values ('quran-mushaf', 'quran-mushaf', true)
on conflict (id) do update set public = true;

-- ---------------------------------------------------------------- setting
insert into public.app_settings (key, value) values
  ('quran_mushaf_base_url', '""'),
  ('quran_audio_host_permission', 'false')
on conflict (key) do nothing;

create or replace function private.guard_quran_mushaf_url()
returns trigger language plpgsql set search_path = '' as $$
declare v text;
begin
  if new.key = 'quran_mushaf_base_url' then
    if jsonb_typeof(new.value) <> 'string' then
      raise exception 'The pages address must be text.' using errcode = '22023';
    end if;
    v := new.value #>> '{}';
    if v <> '' and (v !~ '^https://[^[:space:]]+$' or char_length(v) > 500) then
      raise exception 'The pages address must start with https:// and have no spaces.' using errcode = '22023';
    end if;
  elsif new.key = 'quran_audio_host_permission' and jsonb_typeof(new.value) <> 'boolean' then
    raise exception 'The recitation permission is on or off.' using errcode = '22023';
  end if;
  return new;
end $$;

revoke execute on function private.guard_quran_mushaf_url() from public, anon;

create trigger app_settings_guard_quran_mushaf
  before insert or update on public.app_settings
  for each row execute function private.guard_quran_mushaf_url();

-- ---------------------------------------------------------------- guests
-- Same list as before, plus quran_mushaf_base_url (not a secret: it is the
-- public address the files are read from).
create or replace function public.companion_settings()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
  from public.app_settings
  where key in (
    'companion_guest_enabled', 'companion_prayer_enabled', 'companion_qibla_enabled', 'companion_hijri_enabled',
    'companion_zakat_enabled', 'companion_names_enabled', 'companion_hadith_enabled',
    'hijri_adjust_days', 'zakat_metal_prices', 'donations_enabled',
    'read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled', 'tasbeeh_enabled',
    'content_reviewed_by', 'content_reviewed_at', 'quran_audio_sources',
    'quran_mushaf_base_url', 'quran_audio_host_permission',
    -- Added by the Hadith work (migration 20261267000100, which runs later and
    -- inserts the rows); listed here so this one definition serves both.
    'hadith_licence_on_file', 'hadith_base_url')
$$;

revoke execute on function public.companion_settings() from public;
grant execute on function public.companion_settings() to anon, authenticated, service_role;

-- ===== supabase/migrations/20261262000100_guest_side.sql =====
-- The free Islamic side without a sign-in (owner request, welcome screen).
--
-- * Quran, Dhikr, Hadith and Qibla need no account (kept on the phone).
-- * Scholars: a guest browses the scholars and their free times, and writes
--   the question or picks the time; sign-in comes only at "Send question" or
--   "Book call". So the scholar list, the free times and the switches are
--   open to signed-out callers, and asking or booking still needs a real
--   (not anonymous) account.
-- * Donate: a guest gives through Supabase's anonymous sign-in (the app does
--   it in the background). Such a login is a reader with no email: it sees
--   only its own gifts, never academy data, and cannot become a parent or
--   ask a scholar. Turn on "Anonymous sign-ins" in the Supabase dashboard.

-- ---------------------------------------------------------------- anonymous logins
create or replace function private.is_anonymous_user(p_user uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select u.is_anonymous from auth.users u where u.id = p_user), false)
$$;
revoke execute on function private.is_anonymous_user(uuid) from public, anon, authenticated;

-- A new login: anonymous ones are readers (never parents), as are reading
-- sign-ups; every other sign-up is a parent, as before.
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''),
          case when coalesce(new.is_anonymous, false) or new.raw_user_meta_data ->> 'account_type' = 'reader'
               then 'reader'::public.app_role else 'parent'::public.app_role end);
  return new;
end $$;

-- An anonymous login keeps the reader role: it cannot enrol (become a
-- parent) or be given a staff role. It signs up properly first.
create or replace function private.keep_anonymous_reader()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.role is distinct from old.role and private.is_anonymous_user(new.id) then
    raise exception 'Create an account first' using errcode = '42501';
  end if;
  return new;
end $$;
revoke execute on function private.keep_anonymous_reader() from public, anon, authenticated;

create trigger keep_anonymous_reader before update of role on public.profiles
  for each row execute function private.keep_anonymous_reader();

-- Asking a scholar and booking a call need a real account (the asker is
-- told when the answer comes; the scholar knows who they speak to).
create or replace function private.check_scholar_user(p_adult boolean, p_what text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_role public.app_role := private.my_role();
begin
  if private.is_anonymous_user(auth.uid()) then
    raise exception 'Sign in to % with a scholar', p_what using errcode = '42501';
  end if;
  if v_role = 'learner' and not private.is_adult_learner() then
    raise exception 'Learners under 18 can''t % directly. Ask your parent to do it.', p_what using errcode = '42501';
  end if;
  if v_role is null or v_role not in ('parent', 'reader', 'learner') then
    raise exception 'Only families and readers can % here', p_what using errcode = '42501';
  end if;
  if v_role = 'reader' and not coalesce(p_adult, false) then
    raise exception 'Please confirm you are 18 or over. Under-18s: a parent can % for you.', p_what using errcode = '22023';
  end if;
end $$;

-- ---------------------------------------------------------------- scholars for guests
-- The switches (ask, book, library, answer time, prices) are not secret.
grant execute on function public.scholar_settings() to anon;

-- The active scholars who take calls, while booking is on: what a guest
-- needs to choose one. No email, no availability rows, no bookings.
create or replace function public.guest_scholars()
returns table (id uuid, full_name text, gender public.gender, languages text[], specialities text[], bio text,
               photo_url text, timezone text, slot_minutes int, is_lead boolean, active boolean)
language sql stable security definer set search_path = '' as $$
  select sp.user_id, p.full_name, sp.gender, sp.languages, sp.specialities, sp.bio, sp.photo_url, sp.timezone,
         sp.slot_minutes, sp.is_lead, sp.active
  from public.scholar_profiles sp join public.profiles p on p.id = sp.user_id
  where sp.active and private.setting_on('book_scholar_enabled') and private.scholar_takes_calls(sp.user_id)
  order by p.full_name
$$;

-- A scholar's free times (start and end only), while booking is on.
create or replace function public.guest_scholar_slots(p_scholar_id uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.starts_at, s.ends_at
  from private.scholar_slots(p_scholar_id, greatest(p_from, now() + interval '1 hour'), least(p_to, now() + interval '29 days')) s
  where private.setting_on('book_scholar_enabled')
    and private.scholar_takes_calls(p_scholar_id)
    and not exists (select 1 from public.scholar_bookings b
                    where b.scholar_id = p_scholar_id and b.status = 'booked'
                      and tstzrange(b.starts_at, b.ends_at) && tstzrange(s.starts_at, s.ends_at))
  order by 1
$$;

revoke execute on function public.guest_scholars() from public;
revoke execute on function public.guest_scholar_slots(uuid, timestamptz, timestamptz) from public;
grant execute on function public.guest_scholars() to anon, authenticated, service_role;
grant execute on function public.guest_scholar_slots(uuid, timestamptz, timestamptz) to anon, authenticated, service_role;

-- ===== supabase/migrations/20261263000100_teaching_fixes.sql =====
-- Teacher and QC fixes from the UX reviews.
--
-- * B-137 / B-052: the daily report is due 2 hours after the class (docs/03:
--   "QC ... sends it within 2 hours of the class"; backlog D4 and B-052).
--   The setting report_due_hours was seeded at 12. It moves to 2 only where
--   nobody has saved it since: the row still has the timestamp of the insert
--   that also wrote late_start_minutes (20261222000100_qc_oversight). The
--   Admin's Save sets updated_at on the one row, so an Admin's value (even
--   12) is kept.
-- * B-144: a late cancellation is stored as a 'missed' class plus a resolved
--   cancel_class request. Teachers and QCs cannot read the family's requests
--   under RLS, so their Timetable said "Missed" instead of "Cancelled · counts
--   as taken". class_cancel_outcomes(ids) returns only the outcome of each
--   cancellation, for classes the caller may see.

-- ---------------------------------------------------------------- B-137 report due after 2 hours
insert into public.app_settings (key, value) values ('report_due_hours', '2')
on conflict (key) do nothing;

update public.app_settings s set value = '2'
 where s.key = 'report_due_hours' and s.value = '12'::jsonb
   and exists (select 1 from public.app_settings o
                where o.key = 'late_start_minutes' and o.updated_at = s.updated_at);

-- ---------------------------------------------------------------- B-144 cancellation outcome for staff
create or replace function public.class_cancel_outcomes(p_session_ids uuid[])
returns table (session_id uuid, outcome text)
language sql stable security definer set search_path = '' as $$
  select distinct on (r.session_id) r.session_id, r.resolution
    from public.requests r
   where r.session_id = any(p_session_ids)
     and r.type = 'cancel_class'
     and r.resolution in ('makeup_credit', 'counts_as_taken')
     and private.can_see_session(r.session_id)
   order by r.session_id, r.created_at desc
$$;
revoke execute on function public.class_cancel_outcomes(uuid[]) from public, anon;
grant execute on function public.class_cancel_outcomes(uuid[]) to authenticated, service_role;

-- ===== supabase/migrations/20261264000100_office_ux.sql =====
-- Office UX pass (Coordinator and Admin): payroll status time and payslip
-- detail, setting limits, "Reminder sent" on the monitor, complaints
-- resolved with what was done, the dashboard money cards, the facts the
-- team-change and price-change confirmations show, and ending a staff
-- member's employment (B-030, finishing B-120).

-- ---------------------------------------------------------------- payroll (B-166, B-168)
-- When the draft was last built, for "Draft, built 9:01 PM".
alter table public.payroll_runs add column built_at timestamptz;

create or replace function private.stamp_payroll_built()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.status = 'draft' then
    new.built_at := now();
  end if;
  return new;
end $$;

create trigger payroll_runs_built before insert or update on public.payroll_runs
  for each row execute function private.stamp_payroll_built();

-- As in 20261259000100_office_batch1, with when it was built and approved.
create or replace view public.payroll_sheet with (security_invoker = true) as
select r.month, r.status as run_status, pi.staff_id, p.full_name, p.role,
       pi.classes_taken, pi.absences, pi.makeups, pi.amount_cents, sp.pay_type, sp.pay_rate_cents,
       pi.base_cents, pi.deduction_cents, pi.adjustment_cents, pi.classes,
       r.built_at, r.approved_at
from public.payroll_items pi
join public.payroll_runs r on r.id = pi.run_id
join public.profiles p on p.id = pi.staff_id
join public.staff_profiles sp on sp.user_id = pi.staff_id;

-- The classes a staff member was marked absent for in a month (UTC, as the
-- attendance sheet), with the learner's name: the payslip's deductions.
-- Staff see their own; the office anyone's.
create or replace function public.pay_absences(p_month date, p_staff_id uuid default null)
returns table (session_id uuid, starts_at timestamptz, learner text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_staff uuid := coalesce(p_staff_id, auth.uid());
  v_from timestamptz := date_trunc('month', p_month)::timestamp at time zone 'UTC';
begin
  if v_staff is distinct from auth.uid() and not private.is_office() then
    raise exception 'you can only see your own pay' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, s.full_name
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.attendance a on a.session_id = cs.id
   and a.attendee = case when cs.teacher_id = v_staff then 'teacher'::public.attendee_type else 'qc'::public.attendee_type end
  where v_staff in (cs.teacher_id, cs.qc_id)
    and cs.starts_at >= v_from and cs.starts_at < v_from + interval '1 month'
    and cs.status not in ('cancelled', 'rescheduled')
    and a.mark = 'absent'
  order by cs.starts_at;
end $$;

-- ---------------------------------------------------------------- setting limits (B-111)
-- Each number rule has a range; the app shows it under the field.
create or replace function private.setting_range(p_key text)
returns int[] language sql immutable set search_path = '' as $$
  select case p_key
    when 'cancel_notice_hours' then array[0, 72]
    when 'grace_days' then array[0, 30]
    when 'late_after_minutes' then array[1, 60]
    when 'absent_after_minutes' then array[1, 120]
    when 'makeup_credits_per_month' then array[0, 10]
    when 'time_changes_per_month' then array[0, 10]
    when 'sibling_discount_pct' then array[0, 100]
    when 'reminder_minutes_before' then array[0, 240]
    when 'recording_retention_days' then array[1, 365]
    when 'max_learners_per_team_shift' then array[1, 50]
    when 'payroll_classes_per_month' then array[1, 1000]
    when 'max_learners_per_family' then array[1, 20]
    when 'complaint_ack_hours' then array[1, 168]
    when 'complaint_resolve_hours' then array[1, 336]
    when 'complaint_reopen_days' then array[0, 90]
    when 'report_due_hours' then array[1, 72]
    when 'late_start_minutes' then array[1, 60]
    when 'team_hold_hours' then array[1, 168]
    when 'team_wait_days' then array[1, 60]
  end
$$;

create or replace function private.check_setting_range()
returns trigger language plpgsql set search_path = '' as $$
declare v_range int[] := private.setting_range(new.key); v numeric;
begin
  if v_range is null then return new; end if;
  if jsonb_typeof(new.value) <> 'number' then
    raise exception 'Enter a whole number for this setting.' using errcode = '22023';
  end if;
  v := (new.value #>> '{}')::numeric;
  if v <> trunc(v) or v < v_range[1] or v > v_range[2] then
    raise exception 'Enter a whole number from % to %.', v_range[1], v_range[2] using errcode = '22023';
  end if;
  return new;
end $$;

create trigger app_settings_range before insert or update on public.app_settings
  for each row execute function private.check_setting_range();

-- ---------------------------------------------------------------- "Reminder sent" (B-159)
-- Every reminder the office sends a QC, so every office screen shows it.
create table public.office_nudges (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  session_id uuid references public.class_sessions (id) on delete cascade,
  sent_by uuid references public.profiles (id) on delete set null,
  message text not null,
  sent_at timestamptz not null default now()
);
create index on public.office_nudges (session_id, sent_at);
alter table public.office_nudges enable row level security;
create policy "office sees reminders" on public.office_nudges for select to authenticated using (private.is_office());

-- As in 20261222000100_qc_oversight, and the class it is about is kept.
drop function public.nudge_qc(uuid, text);
create function public.nudge_qc(p_team_id uuid, p_message text, p_session_id uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_qc uuid;
begin
  if not private.is_office() then
    raise exception 'only the office sends reminders' using errcode = '42501';
  end if;
  if coalesce(trim(p_message), '') = '' then
    raise exception 'write the reminder' using errcode = '22023';
  end if;
  select qc_id into v_qc from public.teams where id = p_team_id;
  if v_qc is null then
    raise exception 'team not found' using errcode = 'P0002';
  end if;
  if p_session_id is not null
     and not exists (select 1 from public.class_sessions where id = p_session_id and team_id = p_team_id) then
    raise exception 'that class is not this team''s' using errcode = '22023';
  end if;
  insert into public.office_nudges (team_id, session_id, sent_by, message)
  values (p_team_id, p_session_id, auth.uid(), trim(p_message));
  perform private.notify(v_qc, 'reminder', 'Reminder from the office', trim(p_message),
                         jsonb_build_object('team_id', p_team_id, 'from', auth.uid(), 'session_id', p_session_id));
end $$;

-- The last reminder for each class starting in [p_from, p_to), and who sent it.
create or replace function public.class_nudges(p_from timestamptz, p_to timestamptz)
returns table (session_id uuid, sent_at timestamptz, sent_by_name text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'office staff only' using errcode = '42501';
  end if;
  return query
  select distinct on (n.session_id) n.session_id, n.sent_at, p.full_name
  from public.office_nudges n
  join public.class_sessions cs on cs.id = n.session_id
  left join public.profiles p on p.id = n.sent_by
  where cs.starts_at >= p_from and cs.starts_at < p_to
  order by n.session_id, n.sent_at desc;
end $$;

-- ---------------------------------------------------------------- a complaint is resolved with what was done (B-180)
create or replace function private.complaint_resolution_needed()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.type = 'complaint' and new.status = 'resolved' and old.status is distinct from 'resolved'
     and coalesce(trim(new.resolution), '') = '' then
    raise exception 'Write what was done before resolving.' using errcode = '22023';
  end if;
  return new;
end $$;

create trigger requests_resolution_needed before update of status on public.requests
  for each row execute function private.complaint_resolution_needed();

-- ---------------------------------------------------------------- dashboard money (B-181)
-- Per currency: paid this month and last month (less refunds), and
-- payments that failed this month.
create or replace function public.admin_money_summary()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_this timestamptz := date_trunc('month', now());
  v_last timestamptz := date_trunc('month', now()) - interval '1 month';
  v jsonb;
begin
  if not private.is_office() then
    raise exception 'office staff only' using errcode = '42501';
  end if;
  select coalesce(jsonb_object_agg(currency, jsonb_build_object('this_month', this_month, 'last_month', last_month,
                                                                'failed', failed)), '{}')
  into v
  from (
    select m.currency,
           coalesce(sum(m.cents) filter (where m.at >= v_this), 0)::int as this_month,
           coalesce(sum(m.cents) filter (where m.at >= v_last and m.at < v_this), 0)::int as last_month,
           coalesce(sum(m.failed), 0)::int as failed
    from (
      select currency::text, amount_cents as cents, paid_at as at, 0 as failed
        from public.payments where status = 'paid' and paid_at >= v_last
      union all
      select currency::text, -amount_cents, settled_at, 0
        from public.refunds where status = 'succeeded' and settled_at >= v_last
      union all
      select currency::text, 0, created_at, 1
        from public.payments where status in ('open', 'uncollectible', 'failed') and created_at >= v_this
    ) m
    group by m.currency
  ) x;
  return v;
end $$;

-- ---------------------------------------------------------------- confirmation facts (B-171)
-- What changing a team's Teacher or QC touches: its learners and the
-- families who asked for a female Teacher or QC.
create or replace function public.team_change_impact(p_team_id uuid)
returns table (learners int, families_female_teacher int, families_female_qc int)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  return query
  select count(*)::int,
         count(distinct s.family_id) filter (where e.teacher_gender = 'female')::int,
         count(distinct s.family_id) filter (where e.qc_gender = 'female')::int
  from public.enrollments e
  join public.students s on s.id = e.student_id
  where e.team_id = p_team_id and e.status in ('awaiting_team', 'active', 'paused');
end $$;

-- How many families pay for a plan now (they get the price-change notice).
create or replace function public.plan_families(p_plan_id uuid)
returns int language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  return (select count(distinct s.family_id)::int
          from public.enrollments e join public.students s on s.id = e.student_id
          where e.plan_id = p_plan_id and e.status in ('active', 'paused'));
end $$;

-- ---------------------------------------------------------------- end employment (B-030, B-120)
-- An ended staff member's profile is 'inactive'. Their role no longer
-- counts (so every role check refuses), and a restrictive policy on every
-- table hides all rows from them. The deactivate-staff function also bans
-- the login and deletes their device tokens. History stays.
create or replace function private.account_active()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select status <> 'inactive' from public.profiles where id = auth.uid()), true)
$$;

create or replace function private.my_role()
returns public.app_role language sql stable security definer set search_path = '' as $$
  select role from public.profiles where id = auth.uid() and status <> 'inactive'
$$;

do $$
declare t text;
begin
  for t in select tablename from pg_tables
           where schemaname = 'public' and rowsecurity and tablename <> 'profiles' loop
    execute format('create policy "ended accounts see nothing" on public.%I as restrictive for all to authenticated '
                   'using ((select private.account_active())) with check ((select private.account_active()))', t);
  end loop;
end $$;

create or replace function public.admin_set_staff_active(p_user_id uuid, p_active boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_role public.app_role; v_old public.record_status; v_team text;
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  select p.role, p.status into v_role, v_old from public.profiles p where p.id = p_user_id;
  if v_role is null or v_role not in ('teacher', 'qc', 'coordinator', 'admin') then
    raise exception 'not a staff member' using errcode = 'P0002';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'you cannot end your own employment' using errcode = '22023';
  end if;
  if not p_active then
    select t.name into v_team from public.teams t where t.active and p_user_id in (t.teacher_id, t.qc_id) limit 1;
    if v_team is not null then
      raise exception 'Move them off % first.', v_team using errcode = '22023';
    end if;
  end if;
  update public.profiles set status = case when p_active then 'active' else 'inactive' end::public.record_status
   where id = p_user_id;
  if not p_active then
    delete from public.device_tokens where user_id = p_user_id;
  end if;
  insert into public.audit_log (actor_id, table_name, row_id, action, old_data, new_data)
  values (auth.uid(), 'profiles', p_user_id::text, case when p_active then 'reactivate' else 'end_employment' end,
          jsonb_build_object('status', v_old), jsonb_build_object('status', case when p_active then 'active' else 'inactive' end));
end $$;

-- As in 20261259000100_office_batch1: someone whose employment ended gets a
-- pay line only for a month they still had classes in.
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

  insert into public.payroll_items (run_id, staff_id, classes, classes_taken, absences, makeups,
                                    base_cents, deduction_cents, adjustment_cents, amount_cents)
  select v_run, x.user_id, x.classes, x.taken, x.absences, x.makeups, x.base, x.deduction, x.adjustment,
         greatest(x.base - x.deduction + x.adjustment, 0)
  from (
    select sp.user_id, coalesce(m.classes, 0) as classes,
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
    where p.status <> 'inactive' or coalesce(m.classes, 0) > 0
  ) x;
  return v_run;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.pay_absences(date, uuid)', 'public.nudge_qc(uuid, text, uuid)', 'public.class_nudges(timestamptz, timestamptz)',
    'public.admin_money_summary()', 'public.team_change_impact(uuid)', 'public.plan_families(uuid)',
    'public.admin_set_staff_active(uuid, boolean)', 'public.build_payroll(date)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261264000200_overdue_message.sql =====
-- Office UX pass, part 2 (backlog_ux B-178).
--
-- * Overdue families shows how much failed and since when: overdue_families
--   gains amount_cents, currency and failed_at (the latest failed payment).
-- * "Message" on an overdue family: the office sends the parent a notice
--   (Account, Notices, plus a push), only while the family is overdue.

create or replace view public.overdue_families with (security_invoker = true) as
select f.id as family_id, p.full_name as parent_name, f.country, sub.status, sub.grace_until,
       (select string_agg(s.full_name, ', ' order by s.full_name) from public.students s where s.family_id = f.id) as learners,
       lp.amount_cents, lp.currency, lp.created_at as failed_at
from public.subscriptions sub
join public.families f on f.id = sub.family_id
join public.profiles p on p.id = f.parent_id
left join lateral (select pay.amount_cents, pay.currency, pay.created_at from public.payments pay
                   where pay.subscription_id = sub.id and pay.status = 'failed'
                   order by pay.created_at desc limit 1) lp on true
where sub.status = 'past_due' and private.is_office();

alter table public.notices drop constraint notices_kind_check;
alter table public.notices add constraint notices_kind_check
  check (kind in ('renewal', 'price_change', 'cancellation', 'cancellation_undone',
                  'subscription_ended', 'payment_failed', 'refund', 'office_message'));

create or replace function public.message_overdue_family(p_family_id uuid, p_text text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_text text := btrim(coalesce(p_text, ''));
begin
  if not private.is_office() then
    raise exception 'Only the office can message a family about payment.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.subscriptions where family_id = p_family_id and status = 'past_due') then
    raise exception 'This family is not overdue.' using errcode = 'P0002';
  end if;
  if length(v_text) < 2 or length(v_text) > 500 then
    raise exception 'Write a message of 2 to 500 characters.' using errcode = '22023';
  end if;
  perform private.add_notice(p_family_id, 'office_message', 'office:' || gen_random_uuid(), 'Message from Rattil', v_text);
end $$;
revoke execute on function public.message_overdue_family(uuid, text) from public, anon;
grant execute on function public.message_overdue_family(uuid, text) to authenticated, service_role;

-- ===== supabase/migrations/20261267000100_hadith_source.sql =====
-- Hadith books: the Admin chooses where the app downloads them from.
--
-- The books are the open hadith-api dataset (app/assets/hadith/SOURCE.md),
-- downloaded by each phone from a pinned commit and checked against the
-- SHA-256 in the app's bundled index, so this address can only change where
-- the same files come from, never what they say. Signed-in people read it
-- through the existing "read settings" policy; guests use the app's default.
-- Only the Admin writes app_settings (existing policy).

-- hadith_licence_on_file: the Admin ticks it once the permission for the
-- hadith text and translations is on file (owner decision Q-12). Until then
-- a live build shows the books as "Coming soon".
insert into public.app_settings (key, value) values
  ('hadith_licence_on_file', 'false'),
  ('hadith_base_url', '"https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@df57907be35291c91ad6a6691180e22ca9920784"')
on conflict (key) do nothing;

-- The address must be an https URL with no spaces, at most 300 characters;
-- the licence flag true or false.
create or replace function private.guard_hadith_settings()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.key = 'hadith_base_url' and (
      jsonb_typeof(new.value) <> 'string'
      or (new.value #>> '{}') !~ '^https://[^\s/]+(/\S*)?$'
      or char_length(new.value #>> '{}') > 300) then
    raise exception 'The hadith books address must be an https address.' using errcode = '22023';
  end if;
  if new.key = 'hadith_licence_on_file' and jsonb_typeof(new.value) <> 'boolean' then
    raise exception 'hadith_licence_on_file must be true or false' using errcode = '22023';
  end if;
  return new;
end $$;

revoke execute on function private.guard_hadith_settings() from public, anon;

create trigger app_settings_guard_hadith
  before insert or update on public.app_settings
  for each row execute function private.guard_hadith_settings();

-- ===== supabase/migrations/20261268000100_pkr_currency.sql =====
-- Pakistani rupees for gifts through the Pakistani gateway (donations v2).
-- In a file of its own: Postgres can't use an enum value in the transaction
-- that added it (scripts/build_database_file.sh folds it into the create
-- line for the one-file install).
alter type public.currency add value if not exists 'PKR';

-- ===== supabase/migrations/20261268000200_donations_v2.sql =====
-- Donations v2: a proper Donate page, guests, the Admin's funds and payment
-- settings, and a Pakistani gateway next to Stripe.
--
-- 1. Funds (donation_causes) get an icon, a short impact line set by the
--    Admin, suggested amounts per currency, which currencies and gateways
--    each fund takes, an order and archiving. The owner's default funds are
--    added once, only where no fund exists yet (private.seed_default_funds).
-- 2. Guests give without an account: the app signs them in anonymously
--    (Supabase "Anonymous sign-ins") only at the moment of payment. An
--    anonymous login gets NO profile (handle_new_user skips it), so the gift
--    stores guest_id = auth.uid() instead of donor_id, and the guest sees
--    only that gift. Guests must give an email for the receipt, and their
--    Gift Aid details when Gift Aid is ticked.
-- 3. The fund list and payment options are read through donation_catalog(),
--    which guests (anon) may call, like companion_settings(). It holds no
--    gifts and no payment keys.
-- 4. Gateways: 'stripe' (GBP, EUR, USD, CAD; unchanged) and 'pk' (PKR, the
--    Pakistani gateway). The currency decides the gateway: PKR -> pk, every
--    other currency -> stripe. payment_routes lets the Admin choose, per
--    country, which gateway (and so which currency) the Donate page starts
--    with. Keys are never in the database: they are Edge Function secrets,
--    and the Admin sees only "Key set / not set" from the payment-status
--    function.
-- 5. Gifts through pk are one-off only (monthly PKR gifts are not offered).
--    Their result comes from the pk-webhook function (service role) through
--    gateway_donation_result(); a repeat changes nothing, and a paid amount
--    that is not the gift's amount is not marked paid.

-- ---------------------------------------------------------------- guests have no profile
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- Anonymous sign-ins (guest donors) are not people in the academy.
  if coalesce((to_jsonb(new) ->> 'is_anonymous')::boolean, false) then
    return new;
  end if;
  insert into public.profiles (id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''),
          case when new.raw_user_meta_data ->> 'account_type' = 'reader'
               then 'reader'::public.app_role else 'parent'::public.app_role end);
  return new;
end $$;

-- ---------------------------------------------------------------- gateways
create table public.payment_gateways (
  id text primary key check (id in ('stripe', 'pk')),
  name text not null,
  currencies text[] not null,
  enabled boolean not null default false,
  mode text not null default 'test' check (mode in ('test', 'live')),
  updated_at timestamptz not null default now()
);
insert into public.payment_gateways (id, name, currencies, enabled, mode) values
  ('stripe', 'Stripe', '{GBP,EUR,USD,CAD}', true, 'test'),
  ('pk', 'Safepay (Pakistan)', '{PKR}', false, 'test')
on conflict (id) do nothing;

-- The Admin's choice of gateway per country (ISO code). Without a row:
-- Pakistan uses pk, every other country Stripe.
create table public.payment_routes (
  country text primary key check (country ~ '^[A-Z]{2}$'),
  gateway text not null references public.payment_gateways (id),
  updated_at timestamptz not null default now()
);

alter table public.payment_gateways enable row level security;
alter table public.payment_routes enable row level security;
create policy "admin reads gateways" on public.payment_gateways for select to authenticated using (private.is_admin());
create policy "admin reads routes" on public.payment_routes for select to authenticated using (private.is_admin());
revoke all on public.payment_gateways, public.payment_routes from anon;
revoke insert, update, delete on public.payment_gateways, public.payment_routes from authenticated;

create trigger audit_payment_gateways after insert or update or delete on public.payment_gateways
  for each row execute function private.audit();
create trigger audit_payment_routes after insert or update or delete on public.payment_routes
  for each row execute function private.audit();

create or replace function private.gateway_for_currency(p_currency text)
returns text language sql immutable set search_path = '' as $$
  select case when p_currency = 'PKR' then 'pk' else 'stripe' end
$$;

create or replace function private.gateway_on(p_id text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select enabled from public.payment_gateways where id = p_id), false)
$$;

-- ---------------------------------------------------------------- funds
alter table public.donation_causes
  add column icon text not null default 'heart'
    check (icon in ('heart', 'hands', 'well', 'mosque', 'meal', 'water', 'quran', 'student', 'teacher', 'coins', 'star')),
  add column impact_line text not null default '' check (length(impact_line) <= 120),
  add column suggested_amounts jsonb not null default '{}'::jsonb check (jsonb_typeof(suggested_amounts) = 'object'),
  add column currencies text[] not null default '{}' check (currencies <@ array['GBP', 'EUR', 'USD', 'CAD', 'PKR']),
  add column gateways text[] not null default '{}' check (gateways <@ array['stripe', 'pk']),
  add column archived_at timestamptz;

-- Donors see open, not archived funds while donations are on (Zakat only
-- with the Zakat policy); the Admin sees all.
create or replace function private.fund_open(c public.donation_causes)
returns boolean language sql stable security definer set search_path = '' as $$
  select c.active and c.archived_at is null and private.donations_on() and (not c.is_zakat or private.zakat_on())
$$;

drop policy "see causes" on public.donation_causes;
create policy "see causes" on public.donation_causes for select to authenticated
  using (private.is_admin() or private.fund_open(donation_causes));

create or replace function public.donation_cause_progress()
returns table (cause_id uuid, raised_cents bigint, gifts bigint)
language sql stable security definer set search_path = '' as $$
  select c.id,
         coalesce(sum(d.amount_cents) filter (where d.currency = c.currency), 0),
         count(d.id)
  from public.donation_causes c
  left join public.donations d on d.cause_id = c.id and d.status = 'paid'
  where private.is_admin() or private.fund_open(c)
  group by c.id
$$;

-- The owner's default funds (in this order), only while no fund exists.
-- Short, factual lines; amounts and impact lines are left to the Admin.
create or replace function private.seed_default_funds()
returns void language sql security definer set search_path = '' as $$
  insert into public.donation_causes (id, name, description, icon, is_zakat, sort)
  select v.id::uuid, v.name, v.line, v.icon, v.zakat, v.sort
  from (values
    ('fd000000-0000-4000-8000-000000000001', 'Sadaqah Jariyah', 'Ongoing charity', 'hands', false, 1),
    ('fd000000-0000-4000-8000-000000000002', 'Build a water well', 'Help build a water well', 'well', false, 2),
    ('fd000000-0000-4000-8000-000000000003', 'Masjid', 'Support a masjid', 'mosque', false, 3),
    ('fd000000-0000-4000-8000-000000000004', 'Feed the poor', 'Give a meal to someone in need', 'meal', false, 4),
    ('fd000000-0000-4000-8000-000000000005', 'Give water', 'Clean water for a family', 'water', false, 5),
    ('fd000000-0000-4000-8000-000000000006', 'Gift a Quran', 'A copy of the Quran for someone', 'quran', false, 6),
    ('fd000000-0000-4000-8000-000000000007', 'Sponsor a student', 'A student''s Quran learning', 'student', false, 7),
    ('fd000000-0000-4000-8000-000000000008', 'Help teach the Quran', 'Support teachers and the academy', 'teacher', false, 8),
    ('fd000000-0000-4000-8000-000000000009', 'General Sadaqah', 'Used where it is needed most', 'heart', false, 9),
    ('fd000000-0000-4000-8000-000000000010', 'Zakat', 'Kept apart, given only to those eligible', 'coins', true, 10)
  ) as v (id, name, line, icon, zakat, sort)
  where not exists (select 1 from public.donation_causes)
$$;
revoke execute on function private.seed_default_funds() from public, anon, authenticated;
do $$ begin perform private.seed_default_funds(); end $$;

-- ---------------------------------------------------------------- gifts
alter table public.donations
  add column gateway text not null default 'stripe' check (gateway in ('stripe', 'pk')),
  -- The gateway's own id for the checkout (Safepay: the tracker).
  add column provider_ref text,
  add column provider_payment_ref text,
  add column provider_status text,
  -- A guest's anonymous login (no profile); donor_id stays null.
  add column guest_id uuid,
  add column receipt_email text check (receipt_email is null or (length(receipt_email) <= 254 and receipt_email like '%_@_%')),
  add column in_name_of text check (in_name_of is null or length(in_name_of) <= 80),
  add column country text check (country is null or country ~ '^[A-Z]{2}$'),
  add column gift_aid_name text check (gift_aid_name is null or length(gift_aid_name) <= 120),
  add column gift_aid_address text check (gift_aid_address is null or length(gift_aid_address) <= 300),
  add column gift_aid_postcode text check (gift_aid_postcode is null or length(gift_aid_postcode) <= 12);
create unique index donations_provider_ref_idx on public.donations (gateway, provider_ref) where provider_ref is not null;
create index donations_guest_idx on public.donations (guest_id) where guest_id is not null;

-- Rupee gifts are larger numbers: Rs 100 to Rs 1,000,000.
alter table public.donations drop constraint donations_amount_cents_check;
alter table public.donations add constraint donations_amount_cents_check check (
  case when currency::text = 'PKR' then amount_cents between 10000 and 100000000
       else amount_cents between 100 and 1000000 end);
alter table public.donations add constraint donations_pk_is_pkr check ((gateway = 'pk') = (currency::text = 'PKR'));
alter table public.donations add constraint donations_pk_one_off check (gateway <> 'pk' or not recurring);

drop policy "donor or admin sees donations" on public.donations;
create policy "donor or admin sees donations" on public.donations for select to authenticated
  using (donor_id = (select auth.uid()) or guest_id = (select auth.uid()) or private.is_admin());

-- ---------------------------------------------------------------- the Donate page's data (guests too)
create or replace function public.donation_catalog()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'settings', jsonb_build_object(
      'enabled', private.donations_on(),
      'zakat_enabled', private.zakat_on(),
      'zakat_switch', private.zakat_on(),
      'zakat_policy', case when private.zakat_on() then private.setting_text('donations_zakat_policy') else '' end,
      'charity_number', private.setting_text('charity_number')),
    'funds', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'name', c.name, 'description', c.description, 'icon', c.icon,
               'impact_line', c.impact_line, 'suggested_amounts', c.suggested_amounts,
               'currencies', to_jsonb(c.currencies), 'gateways', to_jsonb(c.gateways),
               'target_cents', c.target_cents, 'currency', c.currency, 'is_zakat', c.is_zakat,
               'active', c.active, 'sort', c.sort,
               'raised_cents', (select coalesce(sum(d.amount_cents), 0) from public.donations d
                                 where d.cause_id = c.id and d.status = 'paid' and d.currency = c.currency))
             order by c.sort, c.name)
      from public.donation_causes c where private.fund_open(c)), '[]'::jsonb),
    'gateways', (select jsonb_object_agg(g.id, g.enabled) from public.payment_gateways g),
    'routes', coalesce((select jsonb_object_agg(r.country, r.gateway) from public.payment_routes r), '{}'::jsonb))
$$;

-- ---------------------------------------------------------------- giving
drop function public.start_donation(uuid, int, text, boolean, boolean, text, boolean);
create function public.start_donation(
  p_cause_id uuid, p_amount_cents int, p_currency text, p_recurring boolean,
  p_anonymous boolean default false, p_message text default null, p_gift_aid boolean default false,
  p_email text default null, p_in_name_of text default null, p_country text default null,
  p_gift_aid_name text default null, p_gift_aid_address text default null, p_gift_aid_postcode text default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_cause public.donation_causes;
  v_id uuid;
  v_guest boolean;
  v_gateway text;
  v_email text := nullif(lower(trim(coalesce(p_email, ''))), '');
  v_gift_aid boolean;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  v_guest := not exists (select 1 from public.profiles where id = auth.uid());
  if not private.donations_on() then
    raise exception 'Donations are turned off' using errcode = '42501';
  end if;
  if private.my_role() = 'learner' then
    raise exception 'Ask a parent to give' using errcode = '42501';
  end if;
  select * into v_cause from public.donation_causes where id = p_cause_id;
  if v_cause.id is null or not private.fund_open(v_cause) then
    raise exception 'This cause is not open for gifts' using errcode = '22023';
  end if;
  if p_currency is null or p_currency not in ('GBP', 'EUR', 'USD', 'CAD', 'PKR') then
    raise exception 'Choose a currency' using errcode = '22023';
  end if;
  v_gateway := private.gateway_for_currency(p_currency);
  if not private.gateway_on(v_gateway)
     or (cardinality(v_cause.currencies) > 0 and not p_currency = any (v_cause.currencies))
     or (cardinality(v_cause.gateways) > 0 and not v_gateway = any (v_cause.gateways)) then
    raise exception 'Gifts in % are not open for this cause', p_currency using errcode = '22023';
  end if;
  if coalesce(p_recurring, false) and v_gateway = 'pk' then
    raise exception 'Monthly gifts in PKR are not available yet. Give once instead.' using errcode = '22023';
  end if;
  if p_currency = 'PKR' then
    if p_amount_cents is null or p_amount_cents < 10000 or p_amount_cents > 100000000 then
      raise exception 'Give between Rs 100 and Rs 1,000,000' using errcode = '22023';
    end if;
  elsif p_amount_cents is null or p_amount_cents < 100 or p_amount_cents > 1000000 then
    raise exception 'Give between 1 and 10,000' using errcode = '22023';
  end if;
  if length(coalesce(p_message, '')) > 500 then
    raise exception 'Keep the message under 500 letters' using errcode = '22023';
  end if;
  if length(coalesce(p_in_name_of, '')) > 80 then
    raise exception 'Keep the name under 80 letters' using errcode = '22023';
  end if;
  if v_email is not null and v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'Check the email address' using errcode = '22023';
  end if;
  if v_guest and v_email is null then
    raise exception 'Enter your email for the receipt' using errcode = '22023';
  end if;
  -- Gift Aid only exists with a charity number, and only in pounds.
  v_gift_aid := coalesce(p_gift_aid, false) and p_currency = 'GBP' and length(private.setting_text('charity_number')) > 0;
  if v_gift_aid and v_guest and (length(trim(coalesce(p_gift_aid_name, ''))) = 0
       or length(trim(coalesce(p_gift_aid_address, ''))) = 0 or length(trim(coalesce(p_gift_aid_postcode, ''))) = 0) then
    raise exception 'Gift Aid needs your full name, home address and postcode' using errcode = '22023';
  end if;
  insert into public.donations (donor_id, guest_id, donor_name, cause_id, fund, amount_cents, currency, recurring,
                                anonymous, message, gift_aid, gateway, receipt_email, in_name_of, country,
                                gift_aid_name, gift_aid_address, gift_aid_postcode)
  values (case when v_guest then null else auth.uid() end,
          case when v_guest then auth.uid() end,
          coalesce((select full_name from public.profiles where id = auth.uid()),
                   case when v_gift_aid then trim(p_gift_aid_name) end, ''),
          v_cause.id, case when v_cause.is_zakat then 'zakat' else 'general' end, p_amount_cents,
          p_currency::public.currency, coalesce(p_recurring, false), coalesce(p_anonymous, false),
          nullif(trim(coalesce(p_message, '')), ''), v_gift_aid, v_gateway, v_email,
          nullif(trim(coalesce(p_in_name_of, '')), ''),
          case when upper(coalesce(p_country, '')) ~ '^[A-Z]{2}$' then upper(p_country) end,
          case when v_gift_aid then nullif(trim(coalesce(p_gift_aid_name, '')), '') end,
          case when v_gift_aid then nullif(trim(coalesce(p_gift_aid_address, '')), '') end,
          case when v_gift_aid then nullif(upper(trim(coalesce(p_gift_aid_postcode, ''))), '') end)
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------- gateway results (service role)
-- The checkout was made: store the gateway's id for it.
create or replace function public.gateway_donation_session(p_donation_id uuid, p_gateway text, p_ref text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.donations set provider_ref = p_ref, provider_status = 'created'
   where id = p_donation_id and gateway = p_gateway and status = 'pending';
  if not found then
    raise exception 'no pending % gift %', p_gateway, p_donation_id using errcode = 'P0002';
  end if;
end $$;

-- What the gateway reported (after the webhook's signature was checked).
-- p_status: paid, failed, refunded, or anything else (kept as is, pending).
-- Returns: paid, failed, refunded, pending, repeat, mismatch or unknown.
create or replace function public.gateway_donation_result(
  p_gateway text, p_ref text, p_status text, p_payment_ref text default null,
  p_amount_cents int default null, p_currency text default null
) returns text language plpgsql security definer set search_path = '' as $$
declare v public.donations;
begin
  select * into v from public.donations where gateway = p_gateway and provider_ref = p_ref for update;
  if v.id is null then
    return 'unknown';
  end if;
  if p_status = 'paid' then
    if v.status in ('paid', 'refunded') then
      return 'repeat';
    end if;
    if p_amount_cents is distinct from v.amount_cents or upper(coalesce(p_currency, '')) <> v.currency::text then
      update public.donations set provider_status = 'amount_mismatch' where id = v.id;
      return 'mismatch';
    end if;
    update public.donations set status = 'paid', paid_at = now(), receipt_no = private.next_receipt_no(),
           provider_payment_ref = coalesce(p_payment_ref, provider_payment_ref), provider_status = 'paid'
     where id = v.id;
    if v.donor_id is not null then
      perform private.notify(v.donor_id, 'donation', 'Thank you for your gift',
        'Your receipt is in Account, My donations.', jsonb_build_object('donation_id', v.id));
    end if;
    return 'paid';
  elsif p_status = 'failed' then
    if v.status <> 'pending' then
      return 'repeat';
    end if;
    update public.donations set status = 'failed', provider_status = 'failed' where id = v.id;
    return 'failed';
  elsif p_status = 'refunded' then
    if v.status <> 'paid' then
      return 'repeat';
    end if;
    update public.donations set status = 'refunded', provider_status = 'refunded' where id = v.id;
    return 'refunded';
  end if;
  update public.donations set provider_status = left(coalesce(p_status, ''), 40) where id = v.id and status = 'pending';
  return 'pending';
end $$;

-- ---------------------------------------------------------------- the Admin: funds
create or replace function private.check_fund_options(p_icon text, p_suggested jsonb, p_currencies text[], p_gateways text[])
returns void language plpgsql immutable set search_path = '' as $$
begin
  if p_icon not in ('heart', 'hands', 'well', 'mosque', 'meal', 'water', 'quran', 'student', 'teacher', 'coins', 'star') then
    raise exception 'Choose an icon from the list' using errcode = '22023';
  end if;
  if not coalesce(p_currencies, '{}') <@ array['GBP', 'EUR', 'USD', 'CAD', 'PKR']
     or not coalesce(p_gateways, '{}') <@ array['stripe', 'pk'] then
    raise exception 'Unknown currency or gateway' using errcode = '22023';
  end if;
  if p_suggested is not null and (jsonb_typeof(p_suggested) <> 'object' or exists (
       select 1 from jsonb_each(p_suggested) e
        where e.key not in ('GBP', 'EUR', 'USD', 'CAD', 'PKR') or jsonb_typeof(e.value) <> 'array'
           or jsonb_array_length(e.value) > 6
           or exists (select 1 from jsonb_array_elements(e.value) a
                       where jsonb_typeof(a) <> 'number' or (a #>> '{}')::numeric <= 0
                          or (a #>> '{}')::numeric <> trunc((a #>> '{}')::numeric)))) then
    raise exception 'Suggested amounts are up to 6 whole amounts per currency' using errcode = '22023';
  end if;
end $$;

create or replace function public.admin_save_fund(
  p_id uuid, p_name text, p_description text, p_icon text, p_impact_line text, p_suggested_amounts jsonb,
  p_currencies text[], p_gateways text[], p_target_cents int, p_currency text, p_is_zakat boolean, p_active boolean
) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not private.is_admin() then
    raise exception 'Only the Admin manages funds' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_name, ''))) = 0 then
    raise exception 'Give the fund a name' using errcode = '22023';
  end if;
  if length(coalesce(p_impact_line, '')) > 120 then
    raise exception 'Keep the impact line under 120 letters' using errcode = '22023';
  end if;
  if p_target_cents is not null and p_currency is null then
    raise exception 'A target needs a currency' using errcode = '22023';
  end if;
  perform private.check_fund_options(coalesce(p_icon, 'heart'), p_suggested_amounts, p_currencies, p_gateways);
  if p_id is null then
    insert into public.donation_causes (name, description, icon, impact_line, suggested_amounts, currencies, gateways,
                                        target_cents, currency, is_zakat, active, sort)
    values (trim(p_name), trim(coalesce(p_description, '')), coalesce(p_icon, 'heart'), trim(coalesce(p_impact_line, '')),
            coalesce(p_suggested_amounts, '{}'), coalesce(p_currencies, '{}'), coalesce(p_gateways, '{}'),
            p_target_cents, p_currency::public.currency, coalesce(p_is_zakat, false), coalesce(p_active, true),
            coalesce((select max(sort) from public.donation_causes), 0) + 1)
    returning id into v_id;
  else
    if exists (select 1 from public.donation_causes c where c.id = p_id and c.is_zakat <> coalesce(p_is_zakat, false))
       and exists (select 1 from public.donations d where d.cause_id = p_id) then
      raise exception 'This fund already has gifts; make a new fund instead of changing Zakat' using errcode = '22023';
    end if;
    update public.donation_causes set
      name = trim(p_name), description = trim(coalesce(p_description, '')), icon = coalesce(p_icon, 'heart'),
      impact_line = trim(coalesce(p_impact_line, '')), suggested_amounts = coalesce(p_suggested_amounts, '{}'),
      currencies = coalesce(p_currencies, '{}'), gateways = coalesce(p_gateways, '{}'),
      target_cents = p_target_cents, currency = p_currency::public.currency,
      is_zakat = coalesce(p_is_zakat, false), active = coalesce(p_active, true)
    where id = p_id returning id into v_id;
    if v_id is null then
      raise exception 'No such fund' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end $$;

-- Archived funds leave the Donate page; their gifts and totals stay.
create or replace function public.admin_archive_fund(p_id uuid, p_archived boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin manages funds' using errcode = '42501';
  end if;
  update public.donation_causes set
    archived_at = case when p_archived then coalesce(archived_at, now()) end
  where id = p_id;
  if not found then
    raise exception 'No such fund' using errcode = 'P0002';
  end if;
end $$;

-- The funds in the order given (others keep their place after them).
create or replace function public.admin_order_funds(p_ids uuid[])
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin manages funds' using errcode = '42501';
  end if;
  with ordered as (
    select c.id, row_number() over (order by coalesce(o.n, 1000000 + c.sort), c.name) as n
    from public.donation_causes c
    left join unnest(p_ids) with ordinality as o (id, n) on o.id = c.id)
  update public.donation_causes c set sort = ordered.n from ordered where ordered.id = c.id;
end $$;

-- ---------------------------------------------------------------- the Admin: payment settings
create or replace function public.admin_payment_settings()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin sees payment settings' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'gateways', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'currencies', to_jsonb(g.currencies),
                                                     'enabled', g.enabled, 'mode', g.mode) order by g.id desc)
                 from public.payment_gateways g),
    'routes', coalesce((select jsonb_object_agg(r.country, r.gateway) from public.payment_routes r), '{}'::jsonb));
end $$;

create or replace function public.admin_set_gateway(p_id text, p_enabled boolean, p_mode text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin changes payment settings' using errcode = '42501';
  end if;
  if p_mode not in ('test', 'live') then
    raise exception 'Mode is test or live' using errcode = '22023';
  end if;
  update public.payment_gateways set enabled = coalesce(p_enabled, false), mode = p_mode, updated_at = now()
   where id = p_id;
  if not found then
    raise exception 'No such gateway' using errcode = 'P0002';
  end if;
end $$;

-- p_gateway null: back to the default for that country.
create or replace function public.admin_set_route(p_country text, p_gateway text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only the Admin changes payment settings' using errcode = '42501';
  end if;
  if upper(coalesce(p_country, '')) !~ '^[A-Z]{2}$' then
    raise exception 'Use the two-letter country code, for example PK' using errcode = '22023';
  end if;
  if p_gateway is null then
    delete from public.payment_routes where country = upper(p_country);
  else
    insert into public.payment_routes (country, gateway) values (upper(p_country), p_gateway)
    on conflict (country) do update set gateway = excluded.gateway, updated_at = now();
  end if;
end $$;

-- What the payment functions need (service role): which gateways are on and
-- their mode. Never any key.
create or replace function public.gateway_config(p_id text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', g.id, 'enabled', g.enabled, 'mode', g.mode)
  from public.payment_gateways g where g.id = p_id
$$;

-- ---------------------------------------------------------------- grants
revoke execute on function private.gateway_on(text) from public, anon;
revoke execute on function private.fund_open(public.donation_causes) from public, anon;
grant execute on function private.gateway_on(text) to authenticated, service_role;
grant execute on function private.fund_open(public.donation_causes) to authenticated, service_role;

-- Guests read the Donate page (like companion_settings): no gifts, no keys.
revoke execute on function public.donation_catalog() from public;
grant execute on function public.donation_catalog() to anon, authenticated, service_role;

revoke execute on function public.start_donation(uuid, int, text, boolean, boolean, text, boolean, text, text, text, text, text, text)
  from public, anon;
grant execute on function public.start_donation(uuid, int, text, boolean, boolean, text, boolean, text, text, text, text, text, text)
  to authenticated, service_role;

revoke execute on function public.admin_save_fund(uuid, text, text, text, text, jsonb, text[], text[], int, text, boolean, boolean)
  from public, anon;
revoke execute on function public.admin_archive_fund(uuid, boolean) from public, anon;
revoke execute on function public.admin_order_funds(uuid[]) from public, anon;
revoke execute on function public.admin_payment_settings() from public, anon;
revoke execute on function public.admin_set_gateway(text, boolean, text) from public, anon;
revoke execute on function public.admin_set_route(text, text) from public, anon;
grant execute on function public.admin_save_fund(uuid, text, text, text, text, jsonb, text[], text[], int, text, boolean, boolean)
  to authenticated, service_role;
grant execute on function public.admin_archive_fund(uuid, boolean) to authenticated, service_role;
grant execute on function public.admin_order_funds(uuid[]) to authenticated, service_role;
grant execute on function public.admin_payment_settings() to authenticated, service_role;
grant execute on function public.admin_set_gateway(text, boolean, text) to authenticated, service_role;
grant execute on function public.admin_set_route(text, text) to authenticated, service_role;

revoke execute on function public.gateway_donation_session(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.gateway_donation_result(text, text, text, text, int, text) from public, anon, authenticated;
revoke execute on function public.gateway_config(text) from public, anon, authenticated;
grant execute on function public.gateway_donation_session(uuid, text, text) to service_role;
grant execute on function public.gateway_donation_result(text, text, text, text, int, text) to service_role;
grant execute on function public.gateway_config(text) to service_role;

-- ===== supabase/migrations/20261269000100_safeguarding.sql =====
-- B-026 (R1-26): report a safeguarding concern, to a named lead.
--
-- * public.safeguarding_concerns: one row per concern. Anyone signed in
--   (QC, Teacher, Coordinator, Admin, scholar, parent, learner, reader) can
--   report through report_concern(). The row keeps the reporter, the time,
--   what was seen and when, and the learner's name as written at the time.
--   Deleting a family, a learner or the reporter never deletes a concern
--   (the links are set to null; the words stay).
-- * The Designated Safeguarding Lead (DSL) and the deputy are named by the
--   Admin (app_settings safeguarding_lead_id / safeguarding_deputy_id,
--   through admin_set_safeguarding_leads). Only they read concerns: not the
--   family, the team, other staff, the Admin (unless named) or the reporter
--   after sending. There are no direct writes for anyone signed in.
-- * The lead and deputy are told at once, with a title that names no
--   learner ("New safeguarding concern"), because it shows on a lock screen.
--   With no lead named, the concern is still stored and every Admin is told
--   "A concern was reported. Name a safeguarding lead in Settings."
-- * The scholar call's "Report a concern" now goes here too: the old
--   scholar_call_concerns rows are copied in, the old table and its Admin
--   list are gone.
-- * The `safeguarding` module stays locked on (B-068): reporting can never be
--   switched off.

insert into public.app_settings (key, value) values
  ('safeguarding_lead_id', 'null'),
  ('safeguarding_deputy_id', 'null')
on conflict (key) do nothing;

create table public.safeguarding_concerns (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid references public.profiles (id) on delete set null,
  reporter_name text not null default '',
  reporter_role text not null default '',
  student_id uuid references public.students (id) on delete set null,
  family_id uuid references public.families (id) on delete set null,
  learner_name text,
  what text not null check (length(trim(what)) between 1 and 4000),
  happened text not null default '' check (length(happened) <= 200),
  source text not null default 'app' check (source ~ '^[a-z_]{1,40}$'),
  context jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index safeguarding_concerns_created on public.safeguarding_concerns (created_at desc);
alter table public.safeguarding_concerns enable row level security;
revoke all on public.safeguarding_concerns from anon, authenticated;
grant select on public.safeguarding_concerns to authenticated;

-- The named lead or deputy (never null for anyone else).
create or replace function private.safeguarding_lead_ids()
returns uuid[] language sql stable security definer set search_path = '' as $$
  select array_remove(array[
    nullif(private.setting_text('safeguarding_lead_id'), '')::uuid,
    nullif(private.setting_text('safeguarding_deputy_id'), '')::uuid], null)
$$;

create or replace function private.is_safeguarding_lead()
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and auth.uid() = any (private.safeguarding_lead_ids())
$$;

create policy "only the safeguarding lead and deputy read concerns" on public.safeguarding_concerns
  for select to authenticated using ((select private.is_safeguarding_lead()));

-- Who the lead and deputy are, and whether the caller is one of them.
create or replace function public.safeguarding_status()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'lead_named', nullif(private.setting_text('safeguarding_lead_id'), '') is not null,
    'is_lead', private.is_safeguarding_lead(),
    'lead_id', case when private.is_admin() then nullif(private.setting_text('safeguarding_lead_id'), '') end,
    'deputy_id', case when private.is_admin() then nullif(private.setting_text('safeguarding_deputy_id'), '') end,
    'lead_name', (select full_name from public.profiles
                   where id = nullif(private.setting_text('safeguarding_lead_id'), '')::uuid),
    'deputy_name', (select full_name from public.profiles
                     where id = nullif(private.setting_text('safeguarding_deputy_id'), '')::uuid))
$$;

-- The Admin names the lead and the deputy (staff only; null clears).
create or replace function public.admin_set_safeguarding_leads(p_lead_id uuid, p_deputy_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin names the safeguarding lead' using errcode = '42501';
  end if;
  if p_lead_id is null and p_deputy_id is not null then
    raise exception 'Name the lead first' using errcode = '22023';
  end if;
  if p_lead_id is not null and p_lead_id = p_deputy_id then
    raise exception 'The lead and the deputy must be two different people' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(array[p_lead_id, p_deputy_id]) x(id)
             where x.id is not null
               and not exists (select 1 from public.profiles p
                               where p.id = x.id and p.role in ('admin', 'coordinator', 'qc', 'teacher'))) then
    raise exception 'The lead and deputy must be staff (Admin, Coordinator, QC or Teacher)' using errcode = '22023';
  end if;
  perform set_config('rattil.safeguarding_rpc', 'on', true);
  update public.app_settings set value = coalesce(to_jsonb(p_lead_id::text), 'null'::jsonb), updated_at = now()
   where key = 'safeguarding_lead_id';
  update public.app_settings set value = coalesce(to_jsonb(p_deputy_id::text), 'null'::jsonb), updated_at = now()
   where key = 'safeguarding_deputy_id';
  perform set_config('rattil.safeguarding_rpc', 'off', true);
  insert into public.audit_log (actor_id, table_name, row_id, action, new_data)
  values (auth.uid(), 'app_settings', 'safeguarding_leads', 'UPDATE',
          jsonb_build_object('lead_id', p_lead_id, 'deputy_id', p_deputy_id));
end $$;

-- The lead's settings cannot be changed by a direct write (only the RPC).
create or replace function private.guard_safeguarding_settings()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and coalesce(current_setting('rattil.safeguarding_rpc', true), '') <> 'on'
     and new.value is distinct from old.value then
    raise exception 'Name the safeguarding lead in Settings, Safeguarding' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger app_settings_safeguarding_guard before update on public.app_settings
  for each row when (old.key in ('safeguarding_lead_id', 'safeguarding_deputy_id'))
  execute function private.guard_safeguarding_settings();

-- Report a concern. Every signed-in person may; nothing is returned that
-- lets the reporter read it again.
create or replace function public.report_concern(
  p_what text, p_happened text default '', p_student_id uuid default null, p_learner_name text default null,
  p_source text default 'app', p_context jsonb default '{}'
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_student public.students;
  v_name text := nullif(trim(coalesce(p_learner_name, '')), '');
  v_leads uuid[] := private.safeguarding_lead_ids();
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_what, ''))) = 0 or length(p_what) > 4000 then
    raise exception 'Write what you saw or heard (up to 4000 characters)' using errcode = '22023';
  end if;
  if length(coalesce(p_happened, '')) > 200 then
    raise exception 'Keep "when" short (up to 200 characters)' using errcode = '22023';
  end if;
  if p_student_id is not null then
    select * into v_student from public.students where id = p_student_id;
    -- Only a learner the reporter may see is linked; otherwise the name typed is kept.
    if v_student.id is not null and private.can_see_student(v_student.id) then
      v_name := coalesce(v_name, v_student.full_name);
    else
      v_student := null;
    end if;
  end if;
  insert into public.safeguarding_concerns (reporter_id, reporter_name, reporter_role, student_id, family_id, learner_name,
                                            what, happened, source, context)
  values (auth.uid(), coalesce(private.person_name(auth.uid()), ''), coalesce(private.my_role()::text, ''),
          v_student.id, v_student.family_id, left(v_name, 200), trim(p_what), trim(coalesce(p_happened, '')),
          case when coalesce(p_source, '') ~ '^[a-z_]{1,40}$' then p_source else 'app' end,
          case when jsonb_typeof(p_context) = 'object' then p_context else '{}'::jsonb end)
  returning id into v_id;

  if cardinality(v_leads) > 0 then
    perform private.notify(x.id, 'safeguarding', 'New safeguarding concern', 'Open Safeguarding in Rattil to read it.',
                           jsonb_build_object('concern_id', v_id))
    from unnest(v_leads) x(id);
  else
    perform private.notify(p.id, 'safeguarding', 'A concern was reported. Name a safeguarding lead in Settings.',
                           'Only the named lead and deputy can read concerns.', jsonb_build_object('route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
  return v_id;
end $$;

-- The scholar call's "Report a concern": the caller or the scholar of that call.
create or replace function public.report_scholar_call_concern(p_booking_id uuid, p_details text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or b.scholar_id = auth.uid()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  return public.report_concern(p_details, to_char(b.starts_at at time zone 'UTC', 'DD Mon YYYY HH24:MI') || ' UTC (scholar call)',
                               b.student_id, null, 'scholar_call',
                               jsonb_build_object('booking_id', b.id, 'scholar_name', private.person_name(b.scholar_id)));
end $$;

-- Old scholar call concerns move into the one list.
insert into public.safeguarding_concerns (reporter_id, reporter_name, reporter_role, what, happened, source, context, created_at)
select c.reporter_id, coalesce(private.person_name(c.reporter_id), ''), coalesce((select role::text from public.profiles where id = c.reporter_id), ''),
       c.details, coalesce(to_char(b.starts_at at time zone 'UTC', 'DD Mon YYYY HH24:MI') || ' UTC (scholar call)', ''),
       'scholar_call',
       jsonb_strip_nulls(jsonb_build_object('booking_id', c.booking_id,
                                            'scholar_name', case when b.id is not null then private.person_name(b.scholar_id) end,
                                            'earlier_outcome', c.outcome)),
       c.created_at
from public.scholar_call_concerns c left join public.scholar_bookings b on b.id = c.booking_id;

drop function public.scholar_call_concerns_list();
drop function public.close_scholar_call_concern(uuid, text);
drop table public.scholar_call_concerns;

-- The lead and deputy read the list (the reporter's name, the learner's name
-- as written, the scholar for a call).
create or replace function public.safeguarding_concerns_list()
returns setof public.safeguarding_concerns language sql stable security invoker set search_path = '' as $$
  select * from public.safeguarding_concerns order by created_at desc
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.safeguarding_status()',
    'public.admin_set_safeguarding_leads(uuid, uuid)',
    'public.report_concern(text, text, uuid, text, text, jsonb)',
    'public.report_scholar_call_concern(uuid, text)',
    'public.safeguarding_concerns_list()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
  foreach f in array array['private.safeguarding_lead_ids()', 'private.is_safeguarding_lead()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function private.guard_safeguarding_settings() from public, anon;

-- ===== supabase/migrations/20261269000200_safeguarding_active_leads.sql =====
-- QA-R4-02: a safeguarding lead whose account has ended (or whose profile is
-- gone) is no lead at all.
-- * Only an active account counts as the lead or deputy: an ended lead reads
--   nothing, and a new concern then goes to every active Admin, as if no lead
--   were named (the Admin dashboard asks for one again).
-- * The Admin can name only active staff.
-- * Ending someone's employment takes them off the lead or deputy role; a
--   deputy becomes the lead when the lead leaves.
-- * Ended accounts see no concern rows (the restrictive policy every other
--   table already has; this table came after it).

create or replace function private.safeguarding_lead_ids()
returns uuid[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(p.id), '{}')
  from public.profiles p
  where p.status <> 'inactive'
    and p.id in (nullif(private.setting_text('safeguarding_lead_id'), '')::uuid,
                 nullif(private.setting_text('safeguarding_deputy_id'), '')::uuid)
$$;

create policy "ended accounts see nothing" on public.safeguarding_concerns as restrictive for all to authenticated
  using ((select private.account_active())) with check ((select private.account_active()));

create or replace function public.safeguarding_status()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'lead_named', exists (select 1 from public.profiles
                           where id = nullif(private.setting_text('safeguarding_lead_id'), '')::uuid
                             and status <> 'inactive'),
    'is_lead', private.is_safeguarding_lead(),
    'lead_id', case when private.is_admin() then nullif(private.setting_text('safeguarding_lead_id'), '') end,
    'deputy_id', case when private.is_admin() then nullif(private.setting_text('safeguarding_deputy_id'), '') end,
    'lead_name', (select full_name from public.profiles
                   where id = nullif(private.setting_text('safeguarding_lead_id'), '')::uuid and status <> 'inactive'),
    'deputy_name', (select full_name from public.profiles
                     where id = nullif(private.setting_text('safeguarding_deputy_id'), '')::uuid and status <> 'inactive'))
$$;

create or replace function public.admin_set_safeguarding_leads(p_lead_id uuid, p_deputy_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin names the safeguarding lead' using errcode = '42501';
  end if;
  if p_lead_id is null and p_deputy_id is not null then
    raise exception 'Name the lead first' using errcode = '22023';
  end if;
  if p_lead_id is not null and p_lead_id = p_deputy_id then
    raise exception 'The lead and the deputy must be two different people' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(array[p_lead_id, p_deputy_id]) x(id)
             where x.id is not null
               and not exists (select 1 from public.profiles p
                               where p.id = x.id and p.role in ('admin', 'coordinator', 'qc', 'teacher')
                                 and p.status <> 'inactive')) then
    raise exception 'The lead and deputy must be current staff (Admin, Coordinator, QC or Teacher)' using errcode = '22023';
  end if;
  perform set_config('rattil.safeguarding_rpc', 'on', true);
  update public.app_settings set value = coalesce(to_jsonb(p_lead_id::text), 'null'::jsonb), updated_at = now()
   where key = 'safeguarding_lead_id';
  update public.app_settings set value = coalesce(to_jsonb(p_deputy_id::text), 'null'::jsonb), updated_at = now()
   where key = 'safeguarding_deputy_id';
  perform set_config('rattil.safeguarding_rpc', 'off', true);
  insert into public.audit_log (actor_id, table_name, row_id, action, new_data)
  values (auth.uid(), 'app_settings', 'safeguarding_leads', 'UPDATE',
          jsonb_build_object('lead_id', p_lead_id, 'deputy_id', p_deputy_id));
end $$;

-- Ending employment also takes the person off the safeguarding role.
create or replace function private.drop_ended_safeguarding_lead()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_lead text := nullif(private.setting_text('safeguarding_lead_id'), '');
  v_deputy text := nullif(private.setting_text('safeguarding_deputy_id'), '');
begin
  if new.status = 'inactive' and old.status is distinct from 'inactive'
     and new.id::text in (coalesce(v_lead, ''), coalesce(v_deputy, '')) then
    perform set_config('rattil.safeguarding_rpc', 'on', true);
    if new.id::text = v_lead then
      -- The deputy steps up; with no deputy, nobody is named and the Admins are asked.
      update public.app_settings set value = coalesce(to_jsonb(v_deputy), 'null'::jsonb), updated_at = now()
       where key = 'safeguarding_lead_id';
    end if;
    update public.app_settings set value = 'null'::jsonb, updated_at = now() where key = 'safeguarding_deputy_id';
    perform set_config('rattil.safeguarding_rpc', 'off', true);
    perform private.notify(p.id, 'safeguarding',
                           case when new.id::text = v_lead and v_deputy is null
                                then 'Name a safeguarding lead in Settings.'
                                else 'Check the safeguarding lead in Settings.' end,
                           'The person named left the academy.', jsonb_build_object('route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status <> 'inactive' and p.id <> new.id;
  end if;
  return new;
end $$;

create trigger profiles_drop_ended_safeguarding_lead after update of status on public.profiles
  for each row execute function private.drop_ended_safeguarding_lead();

revoke all on function public.safeguarding_status() from public, anon;
grant execute on function public.safeguarding_status() to authenticated;
revoke all on function public.admin_set_safeguarding_leads(uuid, uuid) from public, anon;
grant execute on function public.admin_set_safeguarding_leads(uuid, uuid) to authenticated;
revoke all on function private.drop_ended_safeguarding_lead() from public, anon, authenticated;

-- ===== supabase/migrations/20261269000300_guest_gifts_one_off.sql =====
-- QA-R4-03: a guest (no account) gives once only. A monthly gift needs an
-- account, because only the donor's own account can stop it.
create or replace function private.guest_gift_one_off()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.recurring and new.donor_id is null then
    raise exception 'Monthly gifts need a free account, so you can stop them any time. Give once instead.'
      using errcode = '22023';
  end if;
  return new;
end $$;
revoke all on function private.guest_gift_one_off() from public, anon, authenticated;

create trigger donations_guest_one_off before insert on public.donations
  for each row execute function private.guest_gift_one_off();

-- ===== supabase/migrations/20261270000100_family_timezone_guard.sql =====
-- R4-2 (B-275): a family's time zone is always one Postgres knows.
-- Any text could be saved as a profile's time zone; checkout_plan, the
-- Stripe webhooks, allotment and makeups then failed for the family with
-- 'time zone "..." not recognized'. Now an unknown zone is refused on the
-- profile, onboarding falls back to the country's zone, and
-- family_timezone falls back too for any value stored before this guard.

-- True only for a zone name Postgres knows (false for null and '').
create or replace function private.valid_tz(p text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(p <> '' and exists (select 1 from pg_catalog.pg_timezone_names where name = p), false)
$$;

-- The zone used when a family's own zone is unknown.
create or replace function private.country_timezone(p_country text)
returns text language sql immutable security definer set search_path = '' as $$
  select case upper(coalesce(p_country, ''))
           when 'GB' then 'Europe/London'
           when 'IE' then 'Europe/Dublin'
           when 'US' then 'America/New_York'
           when 'CA' then 'America/Toronto'
           else 'Europe/London' end
$$;

-- One data fix: unknown zones already stored get the family's country zone
-- (the parent's own family, else the learner's family), else Europe/London.
update public.profiles p
   set timezone = private.country_timezone(coalesce(
         (select f.country from public.families f where f.parent_id = p.id limit 1),
         (select f.country from public.students s join public.families f on f.id = s.family_id
           where s.user_id = p.id limit 1),
         p.country))
 where not private.valid_tz(p.timezone);

-- The profile refuses a zone Postgres does not know.
create or replace function private.profiles_guard_timezone()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not private.valid_tz(new.timezone) then
    raise exception 'Unknown time zone.' using errcode = '22023';
  end if;
  return new;
end $$;
drop trigger if exists profiles_guard_timezone on public.profiles;
create trigger profiles_guard_timezone
  before insert or update of timezone on public.profiles
  for each row execute function private.profiles_guard_timezone();

-- The family's time zone: the stored one when known, else the country's.
create or replace function private.family_timezone(p_family_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case when private.valid_tz(p.timezone) then p.timezone
              else private.country_timezone(f.country) end
  from public.families f join public.profiles p on p.id = f.parent_id where f.id = p_family_id
$$;

-- Onboarding: the latest body (20261252000300_consents.sql, moved to private
-- by 20261257000100_enrol_keeps_reader.sql), copied exactly; only the zone
-- changes: p_timezone when known, else the country's zone.
create or replace function private.submit_onboarding_checked(p_country text, p_timezone text, p_phone text, p_learners jsonb, p_consents jsonb DEFAULT NULL::jsonb, p_app_version text DEFAULT NULL::text)
returns uuid language plpgsql set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_currency public.currency := public.currency_for_country(p_country);
  v_family uuid;
  v_learner jsonb;
  v_student uuid;
  v_plan uuid;
  v_age int;
  v_recording boolean;
  v_consents text[];
begin
  if v_uid is null or private.my_role() is distinct from 'parent' then
    raise exception 'only a parent account can do onboarding' using errcode = '42501';
  end if;
  if v_currency is null then
    raise exception 'country must be GB, IE, US or CA' using errcode = '22023';
  end if;
  if jsonb_typeof(p_learners) <> 'array' or jsonb_array_length(p_learners) not between 1 and 10 then
    raise exception 'add between 1 and 10 learners' using errcode = '22023';
  end if;
  v_consents := case when jsonb_typeof(p_consents) = 'array'
                     then array(select jsonb_array_elements_text(p_consents)) else '{}' end;
  if not ('data_processing' = any (v_consents)) then
    raise exception 'Tick the consent box to agree to the terms and privacy policy' using errcode = '22023';
  end if;

  -- Check every learner before anything is saved.
  for v_learner in select * from jsonb_array_elements(p_learners) loop
    if coalesce(trim(v_learner ->> 'full_name'), '') = '' then
      raise exception 'every learner needs a name' using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'gender', '') not in ('male', 'female') then
      raise exception 'Choose %''s gender', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'teacher_gender', '') not in ('male', 'female')
       or coalesce(v_learner ->> 'qc_gender', '') not in ('male', 'female') then
      raise exception 'Choose a female or male Teacher and QC for %', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
  end loop;

  update public.profiles
     set country = upper(p_country),
         timezone = case when private.valid_tz(p_timezone) then p_timezone
                         else private.country_timezone(p_country) end
   where id = v_uid;

  if nullif(trim(p_phone), '') is not null then
    insert into public.private_contacts (user_id, phone) values (v_uid, trim(p_phone))
    on conflict (user_id) do update set phone = excluded.phone, updated_at = now();
  end if;

  select id into v_family from public.families where parent_id = v_uid;
  if v_family is null then
    insert into public.families (parent_id, country, currency)
    values (v_uid, upper(p_country), v_currency)
    returning id into v_family;
  end if;

  for v_learner in select * from jsonb_array_elements(p_learners) loop
    v_age := (v_learner ->> 'age')::int;
    if v_age is not null and v_age not between 3 and 100 then
      raise exception 'age must be between 3 and 100' using errcode = '22023';
    end if;
    -- B-008: the add-on is taken only while recordings are on.
    v_recording := coalesce((v_learner ->> 'recording_addon')::boolean, false) and private.recording_charged(v_family);
    if v_recording and not ('recording' = any (v_consents)) then
      raise exception 'Tick the recording consent box, or turn Record classes off' using errcode = '22023';
    end if;

    select id into v_plan from public.plans
     where active and not is_family_package
       and category = (v_learner ->> 'category')::public.learner_category
       and class_minutes = (v_learner ->> 'class_minutes')::smallint
     limit 1;
    if v_plan is null then
      raise exception 'no plan for % / % min', v_learner ->> 'category', v_learner ->> 'class_minutes'
        using errcode = '22023';
    end if;

    insert into public.students (family_id, full_name, category, birth_year, gender, course, level)
    values (v_family,
            trim(v_learner ->> 'full_name'),
            (v_learner ->> 'category')::public.learner_category,
            case when v_age is not null then extract(year from now())::int - v_age end,
            (v_learner ->> 'gender')::public.gender,
            (v_learner ->> 'course')::public.course,
            nullif(v_learner ->> 'level', ''))
    returning id into v_student;

    insert into public.enrollments (student_id, plan_id, preferred_slot_id, teacher_gender, qc_gender,
                                    recording_addon, start_date, status)
    values (v_student, v_plan,
            nullif(v_learner ->> 'preferred_slot_id', '')::uuid,
            (v_learner ->> 'teacher_gender')::public.gender,
            (v_learner ->> 'qc_gender')::public.gender,
            v_recording,
            current_date, 'awaiting_team');

    perform private.give_consent(v_student, 'data_processing', p_app_version);
    if v_recording then
      perform private.give_consent(v_student, 'recording', p_app_version);
    end if;
  end loop;

  return v_family;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'private.valid_tz(text)', 'private.country_timezone(text)', 'private.profiles_guard_timezone()',
    'private.family_timezone(uuid)',
    'private.submit_onboarding_checked(text, text, text, jsonb, jsonb, text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261270000150_uk_billing_gate_r4.sql =====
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

-- ===== supabase/migrations/20261270000200_attendance_month_rules.sql =====
-- R4-5 (B-278): attendance month rules on the server.
--
-- The QC marks attendance and submits each month's sheet to the Admin for
-- payroll. Three rules were missing:
-- 1. record_attendance and mark_attendance took a mark for a class that had
--    not happened (it counted for pay). Now a mark is refused until 15
--    minutes before the class starts (when the app's Attendance button opens).
-- 2. submit_attendance_month took the current month before it ended, which
--    locked the rest of the month. Now only a month that has ended submits.
-- 3. After a QC change mid-month the new QC could never submit the month:
--    the old QC's unmarked past classes still counted and the new QC could not
--    mark them. Now the team's past classes in months not yet submitted that
--    have no learner mark move to the new QC too. Classes with a learner mark
--    stay with the old QC; Teacher ids of past classes do not change (B-015).
--
-- Each body is copied from its latest version (20261223000100_attendance_qc_only,
-- 20261222000000_qc_workspace, 20261253000200_class_people) with only the new
-- check added. create or replace keeps every grant and revoke.

create or replace function public.mark_attendance(p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.class_sessions cs
             where cs.id = p_session_id and now() < cs.starts_at - interval '15 minutes') then
    raise exception 'Mark attendance once the class starts.' using errcode = '22023';
  end if;
  if not private.is_class_qc(p_session_id) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark, marked_by)
  values (p_session_id, p_attendee, p_mark, auth.uid())
  on conflict (session_id, attendee) do update set mark = excluded.mark, marked_by = excluded.marked_by;
end $$;

create or replace function public.record_attendance(
  p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark,
  p_joined_at timestamptz default null, p_left_at timestamptz default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.class_sessions cs
             where cs.id = p_session_id and now() < cs.starts_at - interval '15 minutes') then
    raise exception 'Mark attendance once the class starts.' using errcode = '22023';
  end if;
  if not private.is_class_qc(p_session_id) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  if p_mark in ('absent', 'excused') then
    p_joined_at := null;
    p_left_at := null;
  end if;
  if p_joined_at is not null and p_left_at is not null and p_left_at < p_joined_at then
    raise exception 'left before joining' using errcode = '22023';
  end if;
  insert into public.attendance (session_id, attendee, mark, joined_at, left_at, marked_by)
  values (p_session_id, p_attendee, p_mark, p_joined_at, p_left_at, auth.uid())
  on conflict (session_id, attendee) do update set
    mark = excluded.mark, joined_at = excluded.joined_at, left_at = excluded.left_at, marked_by = excluded.marked_by;
end $$;

-- Months are UTC months, as the lock (private.attendance_locked) uses.
create or replace function public.submit_attendance_month(p_team_id uuid, p_month date)
returns void language plpgsql security definer set search_path = '' as $$
declare v_missing int; v_team text;
begin
  if not (private.is_office() or exists (select 1 from public.teams where id = p_team_id and qc_id = auth.uid())) then
    raise exception 'only this team''s QC submits attendance' using errcode = '42501';
  end if;
  if date_trunc('month', p_month)::date >= date_trunc('month', now() at time zone 'UTC')::date then
    raise exception '%', 'This month can be submitted from '
      || to_char(date_trunc('month', p_month::timestamp) + interval '1 month', 'FMDD FMMonth') || '.'
      using errcode = '22023';
  end if;
  select unmarked, team_name into v_missing, v_team from public.attendance_month_status(p_month) where team_id = p_team_id;
  if coalesce(v_missing, 0) > 0 then
    raise exception '% classes still need attendance', v_missing using errcode = '22023';
  end if;
  insert into public.attendance_months (team_id, month, submitted_by)
  values (p_team_id, date_trunc('month', p_month)::date, auth.uid())
  on conflict (team_id, month) do update set submitted_by = excluded.submitted_by, submitted_at = now();
  perform private.notify(p.id, 'attendance_submitted', 'Attendance submitted',
                         v_team || ' sent the attendance for ' || to_char(p_month, 'FMMonth YYYY') || '.',
                         jsonb_build_object('team_id', p_team_id, 'month', date_trunc('month', p_month)::date))
  from public.profiles p where p.role = 'admin';
end $$;

-- A team's new Teacher or QC takes its classes from now on; past ones stay,
-- except that the new QC also takes the past classes of months not yet
-- submitted that have no learner mark, so they can mark them and submit.
create or replace function private.team_people_follow()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.teacher_id is distinct from old.teacher_id then
    update public.class_sessions set teacher_id = new.teacher_id
     where team_id = new.id and starts_at > now() and teacher_id is distinct from new.teacher_id;
  end if;
  if new.qc_id is distinct from old.qc_id then
    update public.class_sessions set qc_id = new.qc_id
     where team_id = new.id and starts_at > now() and qc_id is distinct from new.qc_id;
    update public.class_sessions cs set qc_id = new.qc_id
     where cs.team_id = new.id and cs.starts_at <= now() and cs.qc_id is distinct from new.qc_id
       and not private.attendance_locked(cs.id)
       and not exists (select 1 from public.attendance a where a.session_id = cs.id and a.attendee = 'student');
  end if;
  return new;
end $$;

-- ===== supabase/migrations/20261270000300_academy_missed_class.sql =====
-- R4-11 (B-037): a class the academy misses gives a makeup and tells the family.
--
-- When the academy fails to run a class the family paid for, they now get one
-- makeup credit (a Coordinator books it within 7 days) and a plain apology:
-- 1. cancel_by_academy: the office (Coordinator or Admin) cancels a class
--    that has not ended. Reason academy_cancelled.
-- 2. mark_academy_missed (every 10 minutes, beside mark_no_shows): a class
--    still scheduled after its end that was never started (no Meet link, not
--    started in the app) becomes missed. Reason academy_missed. The
--    Coordinators get one notice.
-- 3. record_attendance / mark_attendance: the QC marks the Teacher absent or
--    excused. Reason academy_teacher_absent. The Teacher's pay rule does not
--    change (the mark still counts as an absence or an excused class).
-- No new session_status value (dist/rattil_database.sql installs in one
-- transaction): an office cancel is 'cancelled' and a never-started class is
-- 'missed'; the credit's reason (academy_*) tells them apart.
-- class_cancel_outcomes returns 'academy' for these classes; payroll does not
-- count them as taught and the cooling-off refund does not count them as
-- taken. The late-start alert no longer says "Send a cover QC" (there is no
-- cover yet: B-036).

-- ---------------------------------------------------------------- one academy credit per class
create unique index if not exists makeup_credits_one_academy
  on public.makeup_credits (source_session_id) where starts_with(reason, 'academy_');

-- True when the academy owes the family a makeup for this class.
create or replace function private.academy_missed(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.makeup_credits mc
                  where mc.source_session_id = p_session_id and starts_with(mc.reason, 'academy_'))
$$;

-- Adds the class's one academy credit (7 days) and tells the family (the
-- parent and the learner's own login), with the time in the family's zone.
-- Returns false when the class already has one (nothing is sent again).
create or replace function private.give_academy_makeup(p_session_id uuid, p_reason text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_id uuid;
  v_name text;
  v_family uuid;
  v_parent uuid;
  v_learner uuid;
  v_when text;
begin
  select * into v_s from public.class_sessions where id = p_session_id;
  if v_s.id is null then
    return false;
  end if;
  insert into public.makeup_credits (enrollment_id, source_session_id, reason, expires_at)
  values (v_s.enrollment_id, p_session_id, p_reason, now() + interval '7 days')
  on conflict (source_session_id) where starts_with(reason, 'academy_') do nothing
  returning id into v_id;
  if v_id is null then
    return false;
  end if;

  select s.full_name, s.family_id, f.parent_id, s.user_id into v_name, v_family, v_parent, v_learner
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where e.id = v_s.enrollment_id;
  v_when := to_char(v_s.starts_at at time zone coalesce(private.family_timezone(v_family), 'Europe/London'),
                    'Dy FMDD Mon, FMHH12:MI AM');
  perform private.notify(u, 'academy_makeup',
    case when p_reason = 'academy_cancelled' then 'Class cancelled by the academy' else 'Class missed by the academy' end,
    v_name || '''s class on ' || v_when
      || case when p_reason = 'academy_cancelled' then ' is cancelled by the academy.' else ' did not run.' end
      || ' We''re sorry. A coordinator will book a free makeup class within 7 days.',
    jsonb_build_object('session_id', p_session_id, 'credit_id', v_id))
  from unnest(array[v_parent, v_learner]) u
  where u is not null;
  return true;
end $$;

revoke execute on function private.academy_missed(uuid), private.give_academy_makeup(uuid, text) from public, anon;
-- staff_month_activity runs as the caller (security_invoker), so staff need it.
grant execute on function private.academy_missed(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------- 1. the office cancels a class
create or replace function public.cancel_by_academy(p_session_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_name text;
  v_staff uuid;
begin
  if not private.is_office() then
    raise exception 'only the office cancels a class for the academy' using errcode = '42501';
  end if;
  select * into v_s from public.class_sessions where id = p_session_id for update;
  if v_s.id is null then
    raise exception 'class not found' using errcode = '22023';
  end if;
  if v_s.status not in ('scheduled', 'live') or v_s.ends_at <= now() then
    raise exception 'Only a class that has not ended can be cancelled.' using errcode = '22023';
  end if;

  update public.class_sessions set status = 'cancelled' where id = p_session_id;
  perform private.give_academy_makeup(p_session_id, 'academy_cancelled');

  select s.full_name into v_name
  from public.enrollments e join public.students s on s.id = e.student_id where e.id = v_s.enrollment_id;
  -- The class's own Teacher and QC, each with the time as they read it.
  for v_staff in
    select distinct u from unnest(array[v_s.teacher_id, v_s.qc_id]) u where u is not null
  loop
    perform private.notify(v_staff, 'class_cancelled', 'Class cancelled by the academy',
      v_name || '''s class on ' || private.time_for(v_staff, v_s.starts_at) || ' is cancelled by the academy.',
      jsonb_build_object('session_id', p_session_id, 'reason', nullif(trim(coalesce(p_reason, '')), '')));
  end loop;
end $$;

revoke execute on function public.cancel_by_academy(uuid, text) from public, anon;
grant execute on function public.cancel_by_academy(uuid, text) to authenticated, service_role;

-- ---------------------------------------------------------------- 2. a class that never started
-- Classes that ended in the last day, still scheduled, never started (no
-- Meet link, not started in the app) and with nobody marked present or
-- late. A class that started is never touched; a second run adds nothing.
create or replace function public.mark_academy_missed()
returns int language plpgsql security definer set search_path = '' as $$
declare
  r record;
  n int := 0;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  for r in
    select cs.id, s.full_name as student, t.name as team, qp.full_name as qc
    from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    join public.teams t on t.id = cs.team_id
    left join public.profiles qp on qp.id = cs.qc_id
    where cs.status = 'scheduled'
      and cs.ends_at <= now() and cs.ends_at > now() - interval '1 day'
      and cs.meet_url is null
      and private.class_started_at(cs) is null
      and not exists (select 1 from public.attendance a
                       where a.session_id = cs.id and a.mark in ('present', 'late'))
    for update of cs skip locked
  loop
    update public.class_sessions set status = 'missed' where id = r.id;
    if private.give_academy_makeup(r.id, 'academy_missed') then
      perform private.notify(p.id, 'academy_missed', 'Class did not run: ' || r.student || '''s class',
                             coalesce(r.qc, 'The QC') || ' did not start it (' || r.team || '). '
                             || 'The family has a free makeup class to book within 7 days.',
                             jsonb_build_object('session_id', r.id, 'route', '/coordinator'))
      from public.profiles p where p.role = 'coordinator';
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

revoke execute on function public.mark_academy_missed() from public, anon;
grant execute on function public.mark_academy_missed() to authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('mark-academy-missed', '*/10 * * * *', $job$select public.mark_academy_missed()$job$);
  end if;
end $$;

-- ---------------------------------------------------------------- 3. the Teacher was absent or excused
-- As in 20261270000200_attendance_month_rules, plus the family's makeup when
-- the QC marks the Teacher absent or excused (once per class).
create or replace function public.mark_attendance(p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.class_sessions cs
             where cs.id = p_session_id and now() < cs.starts_at - interval '15 minutes') then
    raise exception 'Mark attendance once the class starts.' using errcode = '22023';
  end if;
  if not private.is_class_qc(p_session_id) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark, marked_by)
  values (p_session_id, p_attendee, p_mark, auth.uid())
  on conflict (session_id, attendee) do update set mark = excluded.mark, marked_by = excluded.marked_by;
  if p_attendee = 'teacher' and p_mark in ('absent', 'excused')
     and exists (select 1 from public.class_sessions cs
                  where cs.id = p_session_id and cs.status not in ('cancelled', 'rescheduled')) then
    perform private.give_academy_makeup(p_session_id, 'academy_teacher_absent');
  end if;
end $$;

create or replace function public.record_attendance(
  p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark,
  p_joined_at timestamptz default null, p_left_at timestamptz default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.class_sessions cs
             where cs.id = p_session_id and now() < cs.starts_at - interval '15 minutes') then
    raise exception 'Mark attendance once the class starts.' using errcode = '22023';
  end if;
  if not private.is_class_qc(p_session_id) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  if p_mark in ('absent', 'excused') then
    p_joined_at := null;
    p_left_at := null;
  end if;
  if p_joined_at is not null and p_left_at is not null and p_left_at < p_joined_at then
    raise exception 'left before joining' using errcode = '22023';
  end if;
  insert into public.attendance (session_id, attendee, mark, joined_at, left_at, marked_by)
  values (p_session_id, p_attendee, p_mark, p_joined_at, p_left_at, auth.uid())
  on conflict (session_id, attendee) do update set
    mark = excluded.mark, joined_at = excluded.joined_at, left_at = excluded.left_at, marked_by = excluded.marked_by;
  if p_attendee = 'teacher' and p_mark in ('absent', 'excused')
     and exists (select 1 from public.class_sessions cs
                  where cs.id = p_session_id and cs.status not in ('cancelled', 'rescheduled')) then
    perform private.give_academy_makeup(p_session_id, 'academy_teacher_absent');
  end if;
end $$;

-- ---------------------------------------------------------------- the outcome staff and families see
-- As in 20261263000100_teaching_fixes, plus 'academy' for a class with an
-- academy credit (it comes first).
create or replace function public.class_cancel_outcomes(p_session_ids uuid[])
returns table (session_id uuid, outcome text)
language sql stable security definer set search_path = '' as $$
  select distinct on (x.session_id) x.session_id, x.outcome
    from (
      select mc.source_session_id as session_id, 'academy'::text as outcome, 0 as rank, mc.created_at
        from public.makeup_credits mc
       where mc.source_session_id = any(p_session_ids) and starts_with(mc.reason, 'academy_')
      union all
      select r.session_id, r.resolution, 1, r.created_at
        from public.requests r
       where r.session_id = any(p_session_ids)
         and r.type = 'cancel_class'
         and r.resolution in ('makeup_credit', 'counts_as_taken')
    ) x
   where private.can_see_session(x.session_id)
   order by x.session_id, x.rank, x.created_at desc
$$;

-- ---------------------------------------------------------------- payroll
-- As in 20261259000100_office_batch1. A class the academy owes a makeup for
-- is not taught: it is not in classes_taken or makeups. Absent and excused
-- marks count as before (the Teacher's pay rule is unchanged), so classes =
-- taken + absences + excused still holds.
create or replace view public.staff_month_activity with (security_invoker = true) as
select date_trunc('month', cs.starts_at at time zone 'UTC')::date as month, x.staff_id,
       count(*) filter (where (a.mark is null or a.mark in ('present', 'late')) and not z.academy) as classes_taken,
       count(*) filter (where a.mark = 'absent') as absences,
       count(*) filter (where (a.mark is null or a.mark in ('present', 'late')) and cs.is_makeup and not z.academy) as makeups,
       count(*) filter (where not z.academy or a.mark in ('absent', 'excused')) as classes,
       count(*) filter (where a.mark = 'excused') as excused
from public.class_sessions cs
cross join lateral (values (cs.teacher_id, 'teacher'::public.attendee_type), (cs.qc_id, 'qc'::public.attendee_type)) x(staff_id, kind)
cross join lateral (select private.academy_missed(cs.id) as academy) z
left join public.attendance a on a.session_id = cs.id and a.attendee = x.kind
where cs.status not in ('cancelled', 'rescheduled')
  and cs.starts_at < now()
  and x.staff_id is not null
  and (x.staff_id = auth.uid() or private.is_office())
group by 1, 2;

-- ---------------------------------------------------------------- cooling-off refund
-- As in 20261254000100_qa_r3_fixes: a class that was held. A class the
-- academy owes a makeup for was not held, so it is not charged.
create or replace function private.class_held(p_session_id uuid, p_status public.session_status)
returns boolean language sql stable security definer set search_path = '' as $$
  select not private.academy_missed(p_session_id)
     and (p_status = 'done'
          or (p_status in ('scheduled', 'live')
              and exists (select 1 from public.attendance a where a.session_id = p_session_id
                            and a.attendee = 'student' and a.mark in ('present', 'late'))))
$$;

-- ---------------------------------------------------------------- the late alert
-- As in 20261258000100_class_flow; only the late-start text changes.
create or replace function public.alert_late_classes()
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_late interval := make_interval(mins => private.setting_int('late_start_minutes', 5));
  v_teacher interval := make_interval(mins => private.setting_int('late_after_minutes', 10));
  r record;
  n int := 0;
begin
  for r in
    select cs.id, cs.starts_at, s.full_name as student, t.name as team, qp.full_name as qc, tp.full_name as teacher, t.teacher_id,
           private.class_started_at(cs) as started_at,
           exists (select 1 from public.class_checkins c where c.session_id = cs.id and c.user_id = t.teacher_id) as teacher_in
    from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    join public.teams t on t.id = cs.team_id
    left join public.profiles qp on qp.id = t.qc_id
    left join public.profiles tp on tp.id = t.teacher_id
    where cs.status in ('scheduled', 'live')
      and cs.starts_at <= now() and cs.ends_at > now()
  loop
    if r.started_at is null and now() >= r.starts_at + v_late then
      insert into public.class_alerts (session_id, kind) values (r.id, 'late_start') on conflict do nothing;
      if found then
        perform private.notify(p.id, 'late_start', 'Late start: ' || r.student || '''s class',
                               coalesce(r.qc, 'The QC') || ' has not started it (' || r.team || ', '
                               || extract(epoch from now() - r.starts_at)::int / 60 || ' min). Remind the QC, or cancel by the academy.',
                               jsonb_build_object('session_id', r.id, 'route', '/coordinator'))
        from public.profiles p where p.role = 'coordinator';
        n := n + 1;
      end if;
    end if;
    if not r.teacher_in and r.teacher_id is not null and now() >= r.starts_at + v_teacher then
      insert into public.class_alerts (session_id, kind) values (r.id, 'teacher_not_joined') on conflict do nothing;
      if found then
        perform private.notify(p.id, 'teacher_not_joined', 'Teacher not in ' || r.student || '''s class',
                               coalesce(r.teacher, 'The Teacher') || ' has not joined (' || r.team || ').',
                               jsonb_build_object('session_id', r.id, 'route', '/coordinator'))
        from public.profiles p where p.role = 'coordinator';
        n := n + 1;
      end if;
    end if;
  end loop;
  return n;
end $$;

-- ===== supabase/migrations/20261270000400_staff_checks.sql =====
-- R4-12 (B-028): staff vetting checks on record.
--
-- Teachers and QCs are alone on video with children. For each of them the
-- academy keeps, in one place, the date each check was done and who recorded
-- it: ID seen, two references, a teaching test, a police certificate (issued
-- and expiry dates) and safeguarding training (date and expiry dates).
-- 1. public.staff_checks: one row per staff member. Staff read their own row,
--    the office (Coordinator, Admin) reads all. Nobody writes directly.
-- 2. admin_save_staff_checks: the only way to write. Admin only (42501).
--    Check dates cannot be in the future (expiry dates can). "Who recorded
--    it and when" is kept per check in `recorded`, changed only for the
--    checks whose dates changed.
-- 3. Every staff_profiles row gets a staff_checks row (now, and when a staff
--    member is added later). The old vetting_checked_at and vetting_notes are
--    moved in; the old columns stay for now (a later clean-up drops them).
-- Nothing is blocked yet: the placement gate that uses these checks is B-029.

-- ---------------------------------------------------------------- table
create table if not exists public.staff_checks (
  staff_id uuid primary key references public.staff_profiles (user_id) on delete cascade,
  started_on date not null,
  id_seen_on date,
  reference_1_on date,
  reference_2_on date,
  teaching_test_on date,
  police_issued_on date,
  police_expires_on date,
  safeguarding_trained_on date,
  safeguarding_expires_on date,
  notes text,
  -- {"id_seen": {"by": uuid, "at": timestamptz}, ...}; written only by
  -- admin_save_staff_checks. Keys: id_seen, reference_1, reference_2,
  -- teaching_test, police, safeguarding.
  recorded jsonb not null default '{}',
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now()
);

comment on table public.staff_checks is
  'Safer-hiring checks per Teacher and QC (R4-12). Written only through admin_save_staff_checks.';
comment on column public.staff_checks.started_on is 'Start date; probation ends three months later.';
comment on column public.staff_profiles.vetting_checked_at is 'Moved to staff_checks (R4-12); do not use.';
comment on column public.staff_profiles.vetting_notes is 'Moved to staff_checks (R4-12); do not use.';

alter table public.staff_checks enable row level security;
drop policy if exists "staff sees own checks, office sees all" on public.staff_checks;
create policy "staff sees own checks, office sees all" on public.staff_checks for select to authenticated
  using (staff_id = auth.uid() or private.is_office());
revoke insert, update, delete, truncate on public.staff_checks from authenticated, anon;
revoke all on public.staff_checks from anon;
grant select on public.staff_checks to authenticated;
grant all on public.staff_checks to service_role;

-- ---------------------------------------------------------------- one row per staff member
-- Adds the missing rows, moving the old one-date-and-a-note values in. Does
-- not touch rows already there. The start date defaults to the sign-up date.
create or replace function private.add_staff_checks_rows()
returns integer language plpgsql security definer set search_path = '' as $$
declare v_n integer;
begin
  insert into public.staff_checks (staff_id, started_on, id_seen_on, notes)
  select sp.user_id, p.created_at::date, sp.vetting_checked_at, sp.vetting_notes
    from public.staff_profiles sp
    join public.profiles p on p.id = sp.user_id
  on conflict (staff_id) do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke execute on function private.add_staff_checks_rows() from public, anon, authenticated;
grant execute on function private.add_staff_checks_rows() to service_role;

do $$ begin perform private.add_staff_checks_rows(); end $$;

-- A staff member added later gets a blank row (no checks recorded).
create or replace function private.staff_profiles_add_checks()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.staff_checks (staff_id, started_on, id_seen_on, notes)
  select new.user_id, coalesce(p.created_at::date, current_date), new.vetting_checked_at, new.vetting_notes
    from (select 1) one
    left join public.profiles p on p.id = new.user_id
  on conflict (staff_id) do nothing;
  return new;
end $$;
revoke execute on function private.staff_profiles_add_checks() from public, anon, authenticated;

drop trigger if exists staff_profiles_add_checks on public.staff_profiles;
create trigger staff_profiles_add_checks after insert on public.staff_profiles
  for each row execute function private.staff_profiles_add_checks();

-- ---------------------------------------------------------------- the Admin records checks
-- p_checks: any of id_seen_on, reference_1_on, reference_2_on,
-- teaching_test_on, police_issued_on, police_expires_on,
-- safeguarding_trained_on, safeguarding_expires_on (ISO dates or null) and
-- notes. A key left out keeps its value; null clears it.
create or replace function public.admin_save_staff_checks(p_staff_id uuid, p_checks jsonb)
returns public.staff_checks language plpgsql security definer set search_path = '' as $$
declare
  v_old public.staff_checks;
  v_new public.staff_checks;
  v_key text;
  v_check text;
  v_today date := ((now() at time zone 'UTC') + interval '14 hours')::date; -- today anywhere in the world
  v_stamp jsonb := jsonb_build_object('by', auth.uid(), 'at', now());
  v_cols constant text[] := array['id_seen_on', 'reference_1_on', 'reference_2_on', 'teaching_test_on',
                                  'police_issued_on', 'police_expires_on',
                                  'safeguarding_trained_on', 'safeguarding_expires_on'];
begin
  if not private.is_admin() then
    raise exception 'Only the Admin can record staff checks.' using errcode = '42501';
  end if;
  if p_checks is null or jsonb_typeof(p_checks) <> 'object' then
    raise exception 'Send the checks as an object.' using errcode = '22023';
  end if;
  for v_key in select jsonb_object_keys(p_checks) loop
    if not (v_key = any (v_cols) or v_key = 'notes') then
      raise exception 'Unknown check: %.', v_key using errcode = '22023';
    end if;
  end loop;
  if not exists (select 1 from public.staff_profiles where user_id = p_staff_id) then
    raise exception 'No such staff member.' using errcode = 'P0002';
  end if;

  insert into public.staff_checks (staff_id, started_on, id_seen_on, notes)
  select sp.user_id, p.created_at::date, sp.vetting_checked_at, sp.vetting_notes
    from public.staff_profiles sp join public.profiles p on p.id = sp.user_id
   where sp.user_id = p_staff_id
  on conflict (staff_id) do nothing;
  select * into v_old from public.staff_checks where staff_id = p_staff_id for update;
  v_new := v_old;

  begin
    if p_checks ? 'id_seen_on' then v_new.id_seen_on := (p_checks ->> 'id_seen_on')::date; end if;
    if p_checks ? 'reference_1_on' then v_new.reference_1_on := (p_checks ->> 'reference_1_on')::date; end if;
    if p_checks ? 'reference_2_on' then v_new.reference_2_on := (p_checks ->> 'reference_2_on')::date; end if;
    if p_checks ? 'teaching_test_on' then v_new.teaching_test_on := (p_checks ->> 'teaching_test_on')::date; end if;
    if p_checks ? 'police_issued_on' then v_new.police_issued_on := (p_checks ->> 'police_issued_on')::date; end if;
    if p_checks ? 'police_expires_on' then v_new.police_expires_on := (p_checks ->> 'police_expires_on')::date; end if;
    if p_checks ? 'safeguarding_trained_on' then
      v_new.safeguarding_trained_on := (p_checks ->> 'safeguarding_trained_on')::date;
    end if;
    if p_checks ? 'safeguarding_expires_on' then
      v_new.safeguarding_expires_on := (p_checks ->> 'safeguarding_expires_on')::date;
    end if;
  exception when invalid_datetime_format or datetime_field_overflow then
    raise exception 'A check date is not a date.' using errcode = '22023';
  end;
  if p_checks ? 'notes' then v_new.notes := nullif(btrim(p_checks ->> 'notes'), ''); end if;

  if v_new.id_seen_on > v_today or v_new.reference_1_on > v_today or v_new.reference_2_on > v_today
     or v_new.teaching_test_on > v_today or v_new.police_issued_on > v_today or v_new.safeguarding_trained_on > v_today then
    raise exception 'A check date cannot be in the future.' using errcode = '22023';
  end if;
  if v_new.police_expires_on < v_new.police_issued_on or v_new.safeguarding_expires_on < v_new.safeguarding_trained_on then
    raise exception 'An expiry date cannot be before the date it starts from.' using errcode = '22023';
  end if;

  -- Who recorded each check and when: only for the checks that changed.
  for v_check in select unnest(array['id_seen', 'reference_1', 'reference_2', 'teaching_test', 'police', 'safeguarding']) loop
    if (v_check = 'id_seen' and v_new.id_seen_on is distinct from v_old.id_seen_on)
       or (v_check = 'reference_1' and v_new.reference_1_on is distinct from v_old.reference_1_on)
       or (v_check = 'reference_2' and v_new.reference_2_on is distinct from v_old.reference_2_on)
       or (v_check = 'teaching_test' and v_new.teaching_test_on is distinct from v_old.teaching_test_on)
       or (v_check = 'police' and (v_new.police_issued_on is distinct from v_old.police_issued_on
                                   or v_new.police_expires_on is distinct from v_old.police_expires_on))
       or (v_check = 'safeguarding' and (v_new.safeguarding_trained_on is distinct from v_old.safeguarding_trained_on
                                         or v_new.safeguarding_expires_on is distinct from v_old.safeguarding_expires_on)) then
      v_new.recorded := v_new.recorded || jsonb_build_object(v_check, v_stamp);
    end if;
  end loop;

  update public.staff_checks
     set id_seen_on = v_new.id_seen_on,
         reference_1_on = v_new.reference_1_on,
         reference_2_on = v_new.reference_2_on,
         teaching_test_on = v_new.teaching_test_on,
         police_issued_on = v_new.police_issued_on,
         police_expires_on = v_new.police_expires_on,
         safeguarding_trained_on = v_new.safeguarding_trained_on,
         safeguarding_expires_on = v_new.safeguarding_expires_on,
         notes = v_new.notes,
         recorded = v_new.recorded,
         updated_by = auth.uid(),
         updated_at = now()
   where staff_id = p_staff_id
  returning * into v_new;
  return v_new;
end $$;

revoke execute on function public.admin_save_staff_checks(uuid, jsonb) from public, anon;
grant execute on function public.admin_save_staff_checks(uuid, jsonb) to authenticated, service_role;

-- ===== supabase/migrations/20261270000500_attendance_one_call.sql =====
-- R5-1 (B-378, B-403, B-405): the QC's attendance is saved in one call, and an
-- assessment class the academy misses is booked again, not given a makeup.
--
-- 1. record_class_attendance: the learner's mark (with when they joined and
--    left) and the Teacher's mark in one call, so both save or neither does.
--    It runs record_attendance for each, so every rule still applies: the
--    class must have started, only the class's QC, the month lock, and the
--    academy's makeup when the Teacher is absent or excused.
-- 2. give_academy_makeup: an assessment class gets no makeup credit (there
--    is nothing to make up: a new assessment time is booked). The family and
--    every Coordinator are told once (kind assessment_missed). The miss is
--    kept in public.assessment_misses (one row per class), and
--    private.academy_missed() reads it as well as the academy credit, so
--    payroll does not count the class as taught and the cooling-off refund
--    does not count it as held, as for any class the academy misses.
-- 3. cancel_by_academy refuses an assessment (it is moved by booking a new
--    time). mark_academy_missed is unchanged: an assessment that never
--    started still becomes missed, and now gets the notices above.

-- ---------------------------------------------------------------- 1. one call
create or replace function public.record_class_attendance(
  p_session_id uuid, p_student_mark public.attendance_mark,
  p_joined_at timestamptz, p_left_at timestamptz,
  p_teacher_mark public.attendance_mark default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_student_mark is null then
    raise exception 'Mark the learner first' using errcode = '22023';
  end if;
  -- One function call is one transaction: if the Teacher's mark fails, the
  -- learner's mark is undone with it.
  perform public.record_attendance(p_session_id, 'student', p_student_mark, p_joined_at, p_left_at);
  if p_teacher_mark is not null then
    perform public.record_attendance(p_session_id, 'teacher', p_teacher_mark);
  end if;
end $$;

revoke execute on function public.record_class_attendance(uuid, public.attendance_mark, timestamptz, timestamptz, public.attendance_mark)
  from public, anon;
grant execute on function public.record_class_attendance(uuid, public.attendance_mark, timestamptz, timestamptz, public.attendance_mark)
  to authenticated, service_role;

-- ---------------------------------------------------------------- 2. an assessment that did not run
-- One row per assessment class the academy missed (never started, or the
-- Teacher absent or excused). Written only by the functions below.
create table if not exists public.assessment_misses (
  session_id uuid primary key references public.class_sessions (id) on delete cascade,
  reason text not null check (reason in ('academy_missed', 'academy_teacher_absent', 'academy_cancelled')),
  created_at timestamptz not null default now()
);
alter table public.assessment_misses enable row level security;
create policy "office sees assessment misses" on public.assessment_misses for select to authenticated
  using (private.is_office());
revoke all on public.assessment_misses from anon;
revoke insert, update, delete, truncate on public.assessment_misses from authenticated;

-- True when the academy missed this class: an academy makeup credit, or a
-- missed assessment (which has no credit). Payroll and the cooling-off
-- refund read this.
create or replace function private.academy_missed(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.makeup_credits mc
                  where mc.source_session_id = p_session_id and starts_with(mc.reason, 'academy_'))
      or exists (select 1 from public.assessment_misses am where am.session_id = p_session_id)
$$;

-- Records the missed assessment and tells the family (the parent and the
-- learner's own login) and every Coordinator, once per class. Returns false
-- when it was already recorded (nothing is sent again).
create or replace function private.tell_assessment_missed(p_session_id uuid, p_reason text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_name text;
  v_family uuid;
  v_parent uuid;
  v_learner uuid;
  v_when text;
begin
  select * into v_s from public.class_sessions where id = p_session_id;
  if v_s.id is null then
    return false;
  end if;
  -- The primary key makes this once per class, even for two calls at once.
  insert into public.assessment_misses (session_id, reason) values (p_session_id, p_reason)
  on conflict (session_id) do nothing;
  if not found then
    return false;
  end if;

  select s.full_name, s.family_id, f.parent_id, s.user_id into v_name, v_family, v_parent, v_learner
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where e.id = v_s.enrollment_id;
  v_when := to_char(v_s.starts_at at time zone coalesce(private.family_timezone(v_family), 'Europe/London'),
                    'Dy FMDD Mon, FMHH12:MI AM');
  perform private.notify(u, 'assessment_missed', 'Assessment class did not run',
    v_name || '''s assessment class on ' || v_when
      || ' did not run. We''re sorry. A coordinator will book a new time with you.',
    jsonb_build_object('session_id', p_session_id))
  from (select distinct u from unnest(array[v_parent, v_learner]) u where u is not null) x;
  perform private.notify(p.id, 'assessment_missed', 'Book a new assessment time',
    v_name || '''s assessment class on ' || private.time_for(p.id, v_s.starts_at)
      || ' did not run. Book a new assessment time.',
    jsonb_build_object('session_id', p_session_id, 'route', '/coordinator'))
  from public.profiles p where p.role = 'coordinator';
  return true;
end $$;

-- As in 20261270000300_academy_missed_class, except an assessment class: no
-- credit, the family and the Coordinators are told to book a new time.
-- Returns false for an assessment, so callers send no makeup notice.
create or replace function private.give_academy_makeup(p_session_id uuid, p_reason text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_id uuid;
  v_name text;
  v_family uuid;
  v_parent uuid;
  v_learner uuid;
  v_when text;
begin
  select * into v_s from public.class_sessions where id = p_session_id;
  if v_s.id is null then
    return false;
  end if;
  if v_s.is_assessment then
    perform private.tell_assessment_missed(p_session_id, p_reason);
    return false;
  end if;
  insert into public.makeup_credits (enrollment_id, source_session_id, reason, expires_at)
  values (v_s.enrollment_id, p_session_id, p_reason, now() + interval '7 days')
  on conflict (source_session_id) where starts_with(reason, 'academy_') do nothing
  returning id into v_id;
  if v_id is null then
    return false;
  end if;

  select s.full_name, s.family_id, f.parent_id, s.user_id into v_name, v_family, v_parent, v_learner
  from public.enrollments e
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where e.id = v_s.enrollment_id;
  v_when := to_char(v_s.starts_at at time zone coalesce(private.family_timezone(v_family), 'Europe/London'),
                    'Dy FMDD Mon, FMHH12:MI AM');
  perform private.notify(u, 'academy_makeup',
    case when p_reason = 'academy_cancelled' then 'Class cancelled by the academy' else 'Class missed by the academy' end,
    v_name || '''s class on ' || v_when
      || case when p_reason = 'academy_cancelled' then ' is cancelled by the academy.' else ' did not run.' end
      || ' We''re sorry. A coordinator will book a free makeup class within 7 days.',
    jsonb_build_object('session_id', p_session_id, 'credit_id', v_id))
  from unnest(array[v_parent, v_learner]) u
  where u is not null;
  return true;
end $$;

revoke execute on function private.tell_assessment_missed(uuid, text), private.give_academy_makeup(uuid, text) from public, anon;
-- staff_month_activity runs as the caller (security_invoker), so staff need it.
revoke execute on function private.academy_missed(uuid) from public, anon;
grant execute on function private.academy_missed(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------- 3. the office cancels a class
-- As in 20261270000300_academy_missed_class, except an assessment.
create or replace function public.cancel_by_academy(p_session_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_name text;
  v_staff uuid;
begin
  if not private.is_office() then
    raise exception 'only the office cancels a class for the academy' using errcode = '42501';
  end if;
  select * into v_s from public.class_sessions where id = p_session_id for update;
  if v_s.id is null then
    raise exception 'class not found' using errcode = '22023';
  end if;
  if v_s.is_assessment then
    raise exception 'An assessment is moved by booking a new time, not cancelled by the academy.' using errcode = '22023';
  end if;
  if v_s.status not in ('scheduled', 'live') or v_s.ends_at <= now() then
    raise exception 'Only a class that has not ended can be cancelled.' using errcode = '22023';
  end if;

  update public.class_sessions set status = 'cancelled' where id = p_session_id;
  perform private.give_academy_makeup(p_session_id, 'academy_cancelled');

  select s.full_name into v_name
  from public.enrollments e join public.students s on s.id = e.student_id where e.id = v_s.enrollment_id;
  -- The class's own Teacher and QC, each with the time as they read it.
  for v_staff in
    select distinct u from unnest(array[v_s.teacher_id, v_s.qc_id]) u where u is not null
  loop
    perform private.notify(v_staff, 'class_cancelled', 'Class cancelled by the academy',
      v_name || '''s class on ' || private.time_for(v_staff, v_s.starts_at) || ' is cancelled by the academy.',
      jsonb_build_object('session_id', p_session_id, 'reason', nullif(trim(coalesce(p_reason, '')), '')));
  end loop;
end $$;

revoke execute on function public.cancel_by_academy(uuid, text) from public, anon;
grant execute on function public.cancel_by_academy(uuid, text) to authenticated, service_role;

-- ===== supabase/migrations/20261270000600_health_alerts.sql =====
-- R5-3 (B-301): the Admin is told when payments, pushes or scheduled jobs fail.
--
-- public.run_health_check() runs every 15 minutes (pg_cron, when it exists).
-- It looks for each problem below and keeps one row per problem in
-- public.health_alerts:
--   - a problem not open yet: a row is opened and every active Admin gets one
--     notice (kind 'health', data {"problem": key});
--   - an open problem seen again: last_seen moves on, nothing is sent;
--   - an open problem no longer found: cleared_at is set;
--   - a cleared problem that comes back: it opens again and alerts again.
-- It returns the number of new alerts. Only the service role (the cron job)
-- runs it.
--
-- cron.*, net.* and auth.audit_log_entries are read with dynamic SQL behind
-- to_regclass(...) checks, so this works on a server without pg_cron, pg_net
-- or the Auth audit log (such as the Postgres the checks run on).

-- ---------------------------------------------------------------- table
create table public.health_alerts (
  problem text primary key,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  cleared_at timestamptz,
  detail text
);
alter table public.health_alerts enable row level security;
create policy "admins read health alerts" on public.health_alerts for select to authenticated
  using (private.is_admin());
-- No write policy: only run_health_check (security definer) writes.
revoke all on public.health_alerts from anon;
revoke insert, update, delete, truncate on public.health_alerts from authenticated;

-- ---------------------------------------------------------------- problems
-- Failed password sign-ins in the last 15 minutes, from the Auth audit log.
-- Kept in this one function so it is easy to fix.
--
-- The real shape: auth.audit_log_entries (instance_id uuid, id uuid,
-- payload json, created_at timestamptz, ip_address varchar). A sign-in is
-- payload->>'action' = 'login' (with actor_id, actor_username, log_type
-- 'account', traits {"provider": ...}). A failed one is counted when the
-- payload carries an error, at the top level or in traits. Some Auth
-- versions do not write failed sign-ins to this table at all; then this
-- count stays 0 and the Auth logs in the dashboard are the place to look.
create or replace function private.health_failed_sign_ins()
returns int language plpgsql stable security definer set search_path = '' as $$
declare v_n int := 0;
begin
  if to_regclass('auth.audit_log_entries') is null then
    return 0;
  end if;
  execute $q$
    select count(*)::int from auth.audit_log_entries a
     where a.created_at > now() - interval '15 minutes'
       and a.payload::jsonb ->> 'action' = 'login'
       and (a.payload::jsonb ? 'error' or coalesce(a.payload::jsonb -> 'traits', '{}'::jsonb) ? 'error')
  $q$ into v_n;
  return coalesce(v_n, 0);
end $$;

-- Every problem found now: its key, a short detail, and the notice's words.
create or replace function private.health_problems()
returns table (problem text, detail text, title text, body text)
language plpgsql stable security definer set search_path = '' as $$
declare
  r record;
  v_n int;
begin
  -- Scheduled jobs that failed in the last hour (pg_cron). The job's name is
  -- in cron.job; job_run_details has its jobid.
  if to_regclass('cron.job_run_details') is not null and to_regclass('cron.job') is not null then
    for r in execute $q$
      select coalesce(j.jobname, 'job ' || d.jobid::text) as jobname, max(d.start_time) as at
        from cron.job_run_details d
        left join cron.job j on j.jobid = d.jobid
       where d.status = 'failed' and d.start_time > now() - interval '1 hour'
       group by 1
    $q$ loop
      problem := 'cron_failed:' || r.jobname;
      detail := 'failed at ' || r.at::text;
      title := 'A scheduled job failed';
      body := 'The job ' || r.jobname || ' failed at '
              || to_char(r.at at time zone 'Asia/Karachi', 'Dy FMDD Mon, FMHH12:MI AM') || ' PKT. '
              || 'Reminders or payments may be late.';
      return next;
    end loop;
  end if;

  -- Calls from pg_net (the push sender) that failed in the last hour.
  if to_regclass('net._http_response') is not null then
    execute $q$
      select count(*)::int from net._http_response
       where created > now() - interval '1 hour' and status_code >= 400
    $q$ into v_n;
    if v_n > 0 then
      problem := 'push_http_errors';
      detail := v_n || ' calls';
      title := 'Push messages are failing';
      body := v_n || ' push calls failed in the last hour. Families may not get reminders.';
      return next;
    end if;
  end if;

  -- Notices that should have been pushed by now (the user has a device).
  select count(*)::int into v_n
    from public.notifications n
   where n.pushed_at is null
     and n.created_at < now() - interval '10 minutes'
     and n.created_at > now() - interval '1 day'
     and exists (select 1 from public.device_tokens d where d.user_id = n.user_id);
  if v_n > 0 then
    problem := 'notifications_stuck';
    detail := v_n || ' notices';
    title := 'Notices are not being sent';
    body := v_n || ' notices have waited more than 10 minutes. Check the push sender.';
    return next;
  end if;

  -- Someone may be guessing passwords.
  v_n := private.health_failed_sign_ins();
  if v_n > 20 then
    problem := 'failed_sign_ins';
    detail := v_n || ' in 15 minutes';
    title := 'Many failed sign-ins';
    body := v_n || ' failed sign-ins in 15 minutes. Someone may be guessing passwords.';
    return next;
  end if;

  -- The demo accounts must never be on the live server.
  select count(*)::int into v_n from auth.users u where u.email like '%@rattil.demo';
  if v_n > 0 then
    problem := 'demo_accounts';
    detail := v_n || ' accounts';
    title := 'Demo accounts are on this server';
    body := v_n || ' demo accounts exist. Remove them before families use the app.';
    return next;
  end if;
end $$;

-- ---------------------------------------------------------------- the check
create or replace function public.run_health_check()
returns int language plpgsql security definer set search_path = '' as $$
declare
  r record;
  v_found text[] := '{}';
  v_new int := 0;
begin
  -- One run at a time.
  perform pg_advisory_xact_lock(hashtext('rattil.run_health_check'));

  for r in select * from private.health_problems() loop
    v_found := v_found || r.problem;
    if exists (select 1 from public.health_alerts a where a.problem = r.problem and a.cleared_at is null) then
      update public.health_alerts set last_seen = now(), detail = r.detail where problem = r.problem;
    else
      insert into public.health_alerts (problem, first_seen, last_seen, cleared_at, detail)
      values (r.problem, now(), now(), null, r.detail)
      on conflict (problem) do update
        set first_seen = now(), last_seen = now(), cleared_at = null, detail = excluded.detail;
      perform private.notify(p.id, 'health', r.title, r.body, jsonb_build_object('problem', r.problem))
         from public.profiles p where p.role = 'admin' and p.status = 'active';
      v_new := v_new + 1;
    end if;
  end loop;

  update public.health_alerts set cleared_at = now()
   where cleared_at is null and not (problem = any (v_found));
  return v_new;
end $$;

revoke execute on function private.health_failed_sign_ins() from public, anon, authenticated;
revoke execute on function private.health_problems() from public, anon, authenticated;
revoke execute on function public.run_health_check() from public, anon, authenticated;
grant execute on function public.run_health_check() to service_role;

-- ---------------------------------------------------------------- schedule
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('health-check', '*/15 * * * *', $job$select public.run_health_check()$job$);
  end if;
end $$;

-- ===== supabase/migrations/20261270000700_payroll_approve_reason.sql =====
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

-- ===== supabase/migrations/20261270000800_office_mfa.sql =====
-- R5-7 (B-299 part 1, review round 4 F-37): office sign-in needs a code
-- from an authenticator app.
--
-- The Admin and the Coordinators see every family, change pay and refund
-- money. Once the Admin turns on `office_mfa_required` (Admin > Settings),
-- their office rights hold only in a session that has passed the second
-- step (Supabase Auth TOTP: the access token's `aal` claim is 'aal2').
-- The setting is OFF by default, so a fresh install and every existing
-- check keep working; the go-live checklist says when to turn it on.
--
-- Parents, Learners, Teachers, QCs, Scholars and Readers are not affected.
--
-- Direct role checks that do not go through is_office()/is_admin() (found
-- with grep in the migrations):
-- * meeting_rooms "own meeting rooms" (20261222000300): the insert check
--   named coordinator/admin directly. Redefined below with is_office().
-- * requests "staff handles request" (20261219000100): dropped already in
--   20261223000400 (updates go through the RPCs below). Nothing to do.
-- * request_action / handle_request (20261223000400): they also need
--   can_see_family() / can_handle_request(), which go through is_office().
--   Covered; not changed.
-- * refund_to_issue(p_refund_id, p_admin_id): run by the billing-portal
--   edge function with the service role; that function now refuses a
--   session without the code when the setting is on (and so does
--   invite-staff, which checks the role with the service role too).
-- * "notify every Admin" lookups (p.role = 'admin' ...) pick who is told,
--   not who may act. Not changed.

-- The assurance level of this request's session: 'aal2' after the code.
-- Read from the request's JWT claims (PostgREST sets request.jwt.claims);
-- none (service role jobs, plain Postgres) counts as 'aal1'.
create or replace function private.session_aal()
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', 'aal1')
$$;

-- True when office rights may be used in this session.
create or replace function private.office_mfa_ok()
returns boolean language sql stable security definer set search_path = '' as $$
  select not private.setting_on('office_mfa_required') or private.session_aal() = 'aal2'
$$;

create or replace function private.is_office()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() in ('coordinator', 'admin'), false) and private.office_mfa_ok()
$$;

create or replace function private.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() = 'admin', false) and private.office_mfa_ok()
$$;

revoke execute on function private.session_aal(), private.office_mfa_ok() from public, anon;
grant execute on function private.session_aal(), private.office_mfa_ok() to authenticated, service_role;

-- Direct role checks, now through is_office().
drop policy if exists "own meeting rooms" on public.meeting_rooms;
create policy "own meeting rooms" on public.meeting_rooms for all to authenticated
  using (owner_id = auth.uid())
  with check (owner_id = auth.uid() and (private.my_role() = 'qc' or private.is_office()));

-- Off by default. Only the Admin writes app_settings ("admin writes
-- settings"), so only the Admin turns it on or off, and once it is on only
-- from a session with the code.
insert into public.app_settings (key, value) values ('office_mfa_required', 'false') on conflict do nothing;

-- ===== supabase/migrations/20261270000900_parent_erase_keeps_records.sql =====
-- R5-9 (B-033, design #782 part 1): deleting a parent account erases the
-- people and keeps the records the academy must keep.
--
-- Before this, erase_parent deleted the families row and the database
-- cascaded to the learners, classes, attendance, payments, refunds, notices,
-- consents and contract records. The academy must keep:
-- * payments, refunds and notices (accounts and disputes);
-- * consents and contract records (to prove what was agreed);
-- * attendance (staff pay came from it);
-- * safeguarding concerns (the children's safety; only the DSL sees them).
--
-- Now erase_parent removes what names or identifies the family and keeps
-- those records under the family id, with no personal data:
-- * learners: 'Deleted learner', no date of birth, gender, level, login or
--   login name, status inactive; their enrollments end and future classes
--   are cancelled (so the Teacher's time is free again);
-- * the parent's and the learners' profiles: name blank, time zone UTC, no
--   country; the phone row goes. The rows go when the logins are deleted;
-- * chat: every message in the family's threads reads '(deleted)' (the row
--   and its time stay for the staff side of the record);
-- * free text: request details and replies, request event notes, lesson-log
--   teacher notes, daily-report (and kept versions) QC notes and homework
--   notes are blanked; other free text about the learners (lesson and
--   homework lines, weekly and monthly reports, assessments, staff
--   notifications about them, office nudges) has the names replaced;
-- * kept: payments (the learner names in the charged lines are replaced),
--   refunds, subscriptions (marked cancelled), notices (names in the text
--   replaced with "the family"), consents, attendance, makeup credits and
--   safeguarding concerns (unchanged);
-- * the audit log keeps its rows; names in the old copies of the family's
--   rows (profiles, learners, refunds, consents, ...) are removed;
-- * the family row stays with parent_id null and erased_at set. The Stripe
--   customer id is kept for refunds and disputes.
-- How long the kept records are kept is the owner's question (Q5-4): no
-- purge job here.

-- ---------------------------------------------------------------- the family outlives its parent
alter table public.families alter column parent_id drop not null;
alter table public.families add column if not exists erased_at timestamptz;

do $$
declare v_name text;
begin
  select c.conname into v_name
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
  where c.conrelid = 'public.families'::regclass and c.contype = 'f'
    and c.confrelid = 'public.profiles'::regclass and a.attname = 'parent_id';
  execute format('alter table public.families drop constraint %I', v_name);
  execute format('alter table public.families add constraint %I foreign key (parent_id) '
                 'references public.profiles (id) on delete set null', v_name);
end $$;

-- A kept chat message outlives the login that sent it.
alter table public.chat_messages alter column sender_id drop not null;
do $$
declare v_name text;
begin
  select c.conname into v_name
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
  where c.conrelid = 'public.chat_messages'::regclass and c.contype = 'f'
    and c.confrelid = 'public.profiles'::regclass and a.attname = 'sender_id';
  execute format('alter table public.chat_messages drop constraint %I', v_name);
  execute format('alter table public.chat_messages add constraint %I foreign key (sender_id) '
                 'references public.profiles (id) on delete set null', v_name);
end $$;

-- ---------------------------------------------------------------- names out of kept text
-- Replaces each name (and each word of it, 2 letters or more) as a whole
-- word, any case, with p_with.
create or replace function private.strip_names(p_text text, p_names text[], p_with text)
returns text language plpgsql immutable set search_path = '' as $$
declare
  v text := p_text;
  n text;
  w text;
  v_words text[] := '{}';
begin
  if v is null or p_names is null then
    return v;
  end if;
  foreach n in array p_names loop
    if coalesce(trim(n), '') = '' then continue; end if;
    v_words := v_words || trim(n);
    foreach w in array regexp_split_to_array(trim(n), '\s+') loop
      if length(w) >= 2 then v_words := v_words || w; end if;
    end loop;
  end loop;
  -- Longest first, so a full name goes before its parts.
  for w in select x from unnest(v_words) x order by length(x) desc loop
    v := regexp_replace(v, '\m' || regexp_replace(w, '([.^$*+?()\[\]{}|\\-])', '\\\1', 'g') || '\M', p_with, 'gi');
  end loop;
  return v;
end $$;
revoke execute on function private.strip_names(text, text[], text) from public, anon, authenticated;

-- ---------------------------------------------------------------- learner logins
-- As in 20261221000100_learners, but erase_parent may take a learner's login
-- off (it sets rattil.erasing for its own transaction), even when the
-- service role's call carries a user id.
create or replace function private.guard_learner_login()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and coalesce(current_setting('rattil.erasing', true), '') <> 'on'
     and (tg_op = 'INSERT' and (new.user_id is not null or new.login_username is not null)
          or tg_op = 'UPDATE' and (new.user_id, new.login_username) is distinct from (old.user_id, old.login_username)) then
    raise exception 'learner logins are set up from the parent''s Account screen' using errcode = '42501';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- erase_parent
create or replace function public.erase_parent(p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_family uuid;
  v_parent_names text[];
  v_learner_names text[];
  v_students uuid[];
  v_logins uuid[];
  v_people uuid[];
  v_threads uuid[];
  v_requests uuid[];
  v_enrollments uuid[];
  v_sessions uuid[];
  v_ids text[];
  v_keys text[] := array['full_name', 'learner_name', 'student_name', 'date_of_birth', 'gender', 'level',
                         'login_username', 'phone', 'email', 'timezone', 'country', 'donor_name'];
begin
  -- 1. Only parents. Staff are removed by the admin; readers by erase_reader.
  if (select role from public.profiles where id = p_user_id) is distinct from 'parent' then
    raise exception 'only parent accounts can be deleted here; staff are removed by the admin' using errcode = '42501';
  end if;

  select id into v_family from public.families where parent_id = p_user_id;
  select array_agg(full_name) into v_parent_names from public.profiles where id = p_user_id;

  if v_family is not null then
    select coalesce(array_agg(s.id), '{}'), coalesce(array_agg(s.full_name), '{}'),
           coalesce(array_agg(s.user_id) filter (where s.user_id is not null), '{}')
      into v_students, v_learner_names, v_logins
    from public.students s where s.family_id = v_family;
    -- Learner logins' profile names too (they may differ from the learner's name).
    v_learner_names := v_learner_names
      || coalesce((select array_agg(p.full_name) from public.profiles p where p.id = any (v_logins)), '{}');
    select coalesce(array_agg(id), '{}') into v_threads from public.chat_threads where family_id = v_family;
    select coalesce(array_agg(id), '{}') into v_requests from public.requests where family_id = v_family;
    select coalesce(array_agg(id), '{}') into v_enrollments from public.enrollments where student_id = any (v_students);
    select coalesce(array_agg(id), '{}') into v_sessions from public.class_sessions where enrollment_id = any (v_enrollments);
  else
    v_students := '{}'; v_learner_names := '{}'; v_logins := '{}';
    v_threads := '{}'; v_requests := '{}'; v_enrollments := '{}'; v_sessions := '{}';
  end if;
  v_people := array[p_user_id] || v_logins;
  v_ids := array[v_family::text] || v_students::text[] || v_threads::text[] || v_requests::text[]
           || v_enrollments::text[] || v_sessions::text[]
           || coalesce((select array_agg(id::text) from public.subscriptions where family_id = v_family), '{}')
           || coalesce((select array_agg(p.id::text) from public.payments p
                         join public.subscriptions s on s.id = p.subscription_id where s.family_id = v_family), '{}')
           || coalesce((select array_agg(id::text) from public.refunds where family_id = v_family), '{}')
           || coalesce((select array_agg(id::text) from public.consents where family_id = v_family), '{}')
           || coalesce((select array_agg(id::text) from public.notices where family_id = v_family), '{}');

  -- 2. Learners: no name, birth date, gender, level or login.
  perform set_config('rattil.erasing', 'on', true);
  update public.students
     set full_name = 'Deleted learner', date_of_birth = null, gender = null, level = null,
         user_id = null, login_username = null, status = 'inactive'
   where family_id = v_family;
  perform set_config('rattil.erasing', 'off', true);
  -- Their places end and future classes are cancelled (the records stay).
  update public.enrollments set status = 'ended', end_date = coalesce(end_date, current_date)
   where id = any (v_enrollments) and status <> 'ended';
  update public.class_sessions set status = 'cancelled'
   where id = any (v_sessions) and status = 'scheduled' and starts_at > now();
  update public.subscriptions set status = 'cancelled'
   where family_id = v_family and status <> 'cancelled';

  -- 3. The people's profiles: no name, time zone or country; no phone.
  update public.profiles set full_name = '', timezone = 'UTC', country = null where id = any (v_people);
  delete from public.private_contacts where user_id = any (v_people);
  -- Staff-only references that would keep a deleted login alive.
  update public.attendance set marked_by = null where marked_by = any (v_people);

  -- 4. Chat: the text goes, the row and its time stay.
  update public.chat_messages set body = '(deleted)' where thread_id = any (v_threads);

  -- 5. Free text that may name the family.
  update public.requests
     set details = case when details is null then null else '(deleted)' end,
         resolution = case when resolution is null then null else '(deleted)' end
   where id = any (v_requests);
  update public.request_events set note = null where request_id = any (v_requests);
  update public.lesson_logs
     set teacher_notes = null,
         lesson = private.strip_names(lesson, v_learner_names || v_parent_names, 'Deleted learner'),
         mistakes = private.strip_names(mistakes, v_learner_names || v_parent_names, 'Deleted learner'),
         homework = private.strip_names(homework, v_learner_names || v_parent_names, 'Deleted learner')
   where session_id = any (v_sessions);
  update public.daily_reports set qc_notes = null where session_id = any (v_sessions);
  update public.daily_report_versions set qc_notes = null where session_id = any (v_sessions);
  update public.homework_checks set note = null where session_id = any (v_sessions);
  update public.weekly_reports
     set summary = private.strip_names(summary, v_learner_names || v_parent_names, 'Deleted learner'),
         next_target = private.strip_names(next_target, v_learner_names || v_parent_names, 'Deleted learner'),
         covered = (select coalesce(array_agg(private.strip_names(c, v_learner_names || v_parent_names, 'Deleted learner')), '{}')
                    from unnest(covered) c)
   where student_id = any (v_students);
  update public.monthly_reports
     set summary = private.strip_names(summary::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
   where student_id = any (v_students);
  update public.assessments
     set notes = private.strip_names(notes, v_learner_names || v_parent_names, 'Deleted learner'),
         strengths = private.strip_names(strengths, v_learner_names || v_parent_names, 'Deleted learner'),
         focus_areas = private.strip_names(focus_areas, v_learner_names || v_parent_names, 'Deleted learner'),
         start_point = private.strip_names(start_point, v_learner_names || v_parent_names, 'Deleted learner')
   where student_id = any (v_students);
  update public.office_nudges
     set message = private.strip_names(message, v_learner_names || v_parent_names, 'Deleted learner')
   where session_id = any (v_sessions);
  -- Staff notifications about the family (they point at its rows).
  update public.notifications n
     set title = private.strip_names(title, v_learner_names || v_parent_names, 'Deleted learner'),
         body = private.strip_names(body, v_learner_names || v_parent_names, 'Deleted learner')
   where not (n.user_id = any (v_people))
     and exists (select 1 from jsonb_each_text(n.data) e where e.value = any (v_ids));

  -- 6. Kept as they are, without names: payments, refunds, notices.
  update public.payments
     set lines = private.strip_names(lines::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
   where lines is not null
     and subscription_id in (select id from public.subscriptions where family_id = v_family);
  update public.refunds
     set details = private.strip_names(details::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb,
         payments = private.strip_names(payments::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
   where family_id = v_family;
  update public.notices
     set title = private.strip_names(title, v_learner_names || v_parent_names, 'the family'),
         body = private.strip_names(body, v_learner_names || v_parent_names, 'the family')
   where family_id = v_family;
  -- Consents, attendance, makeup credits and safeguarding concerns: unchanged.

  -- 7. Notices and push tokens of the parent and the learners' logins.
  delete from public.notifications where user_id = any (v_people);
  delete from public.device_tokens where user_id = any (v_people);

  -- 8. Gifts: kept for the accounts, without the donor.
  perform private.anonymise_gifts(p_user_id);

  -- Older audit copies of the family's rows lose the names (the people's
  -- and learners' rows lose their personal fields too).
  update public.audit_log
     set old_data = case when old_data is null then null
                         else private.strip_names(old_data::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
                              - case when table_name in ('profiles', 'students') then v_keys else '{}'::text[] end end,
         new_data = case when new_data is null then null
                         else private.strip_names(new_data::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
                              - case when table_name in ('profiles', 'students') then v_keys else '{}'::text[] end end
   where row_id = any (v_ids || v_people::text[]);

  -- 9. The family row stays, without its parent.
  update public.families set parent_id = null, erased_at = now() where id = v_family;

  -- 10. One line in the audit log: which family, who asked, when. No names.
  insert into public.audit_log (actor_id, table_name, row_id, action, new_data)
  values (auth.uid(), 'families', v_family::text, 'erase_parent',
          jsonb_build_object('who', coalesce((select role::text from public.profiles where id = auth.uid()), 'self'),
                             'learners', coalesce(array_length(v_students, 1), 0)));
end $$;
revoke execute on function public.erase_parent(uuid) from public, anon, authenticated;
grant execute on function public.erase_parent(uuid) to service_role;

-- ---------------------------------------------------------------- office screens: "Deleted family"
create or replace function public.consent_records()
returns table (id uuid, student_id uuid, learner text, family text, kind text, policy_version text,
               app_version text, given_at timestamptz, withdrawn_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office sees every consent' using errcode = '42501';
  end if;
  return query
  select c.id, c.student_id, s.full_name, coalesce(p.full_name, 'Deleted family'), c.kind, c.policy_version,
         c.app_version, c.given_at, c.withdrawn_at
  from public.consents c
  join public.students s on s.id = c.student_id
  join public.families f on f.id = c.family_id
  left join public.profiles p on p.id = f.parent_id
  order by s.full_name, c.given_at;
end $$;

create or replace function public.refund_list()
returns table (id uuid, family text, status text, paid_cents integer, charge_cents integer, amount_cents integer,
               currency text, classes_taken integer, requested_at timestamptz, issued_at timestamptz,
               settled_at timestamptz, details jsonb, refund_sent_at timestamptz, subscription_ended_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only an Admin sees refunds' using errcode = '42501';
  end if;
  return query
  select r.id, coalesce(p.full_name, 'Deleted family'), r.status, r.paid_cents, r.charge_cents, r.amount_cents,
         r.currency::text, r.classes_taken, r.requested_at, r.issued_at, r.settled_at, r.details, r.refund_sent_at,
         r.subscription_ended_at
  from public.refunds r
  join public.families f on f.id = r.family_id
  left join public.profiles p on p.id = f.parent_id
  order by (r.status in ('requested', 'pending')) desc, r.requested_at desc;
end $$;

create or replace view public.overdue_families with (security_invoker = true) as
select f.id as family_id,
       coalesce(p.full_name, 'Deleted family') as parent_name,
       f.country,
       sub.status,
       sub.grace_until,
       (select string_agg(s.full_name, ', ' order by s.full_name) from public.students s where s.family_id = f.id) as learners,
       lp.amount_cents,
       lp.currency,
       lp.created_at as failed_at
from public.subscriptions sub
join public.families f on f.id = sub.family_id
left join public.profiles p on p.id = f.parent_id
left join lateral (
  select pay.amount_cents, pay.currency, pay.created_at
  from public.payments pay
  where pay.subscription_id = sub.id and pay.status = 'failed'
  order by pay.created_at desc
  limit 1) lp on true
where sub.status = 'past_due' and private.is_office();

-- ===== supabase/migrations/20261270001000_input_limits.sql =====
-- R5-11 (B-404, B-377, B-402): the server checks what it is sent.
-- * Time zones: old names some phones send (US/Pacific, Canada/Pacific, GB,
--   Eire, Europe/Kiev ...) are stored as their real names. Before, a server
--   that did not know the old name stored the country's zone, so a family in
--   California got Eastern time. Profiles already stored through that
--   fallback cannot be told apart from a real choice, so they are left alone.
-- * Minutes taught: empty is null (not 0), the report takes 1 to 180, the
--   column 0 to 300. "Send after ..." is in the QC's own time, not UTC.
--   Data fix: reports with 0 minutes (sent from an empty field) or outside
--   0-300 get null, so families never read "0 minutes taught".
-- * Free text: names 120, refs 200, lesson 200, homework 2000, notes and
--   request text 4000, a concern's context under 8 KB. A trigger refuses a
--   longer text with a plain message (22023); the check constraints back it
--   up. Data fix: any longer value already stored is cut to the limit.

-- ---------------------------------------------------------------- time zones
-- The real name of a zone: an old name is mapped (when the real one is known
-- here), a known name is kept, anything else is null.
create or replace function private.canonical_tz(p text)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select m.real_name
       from (values ('US/Eastern', 'America/New_York'), ('US/Central', 'America/Chicago'),
                    ('US/Mountain', 'America/Denver'), ('US/Arizona', 'America/Phoenix'),
                    ('US/Pacific', 'America/Los_Angeles'), ('US/Alaska', 'America/Anchorage'),
                    ('US/Hawaii', 'Pacific/Honolulu'),
                    ('Canada/Newfoundland', 'America/St_Johns'), ('Canada/Atlantic', 'America/Halifax'),
                    ('Canada/Eastern', 'America/Toronto'), ('Canada/Central', 'America/Winnipeg'),
                    ('Canada/Saskatchewan', 'America/Regina'), ('Canada/Mountain', 'America/Edmonton'),
                    ('Canada/Pacific', 'America/Vancouver'),
                    ('GB', 'Europe/London'), ('GB-Eire', 'Europe/London'), ('Eire', 'Europe/Dublin'),
                    ('Europe/Kiev', 'Europe/Kyiv')) as m(old_name, real_name)
      where m.old_name = trim(p) and private.valid_tz(m.real_name)),
    case when private.valid_tz(p) then p end)
$$;

-- The profile maps an old name, then refuses a zone Postgres does not know.
create or replace function private.profiles_guard_timezone()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.timezone := coalesce(private.canonical_tz(new.timezone), new.timezone);
  if not private.valid_tz(new.timezone) then
    raise exception 'Unknown time zone.' using errcode = '22023';
  end if;
  return new;
end $$;

-- Onboarding: the latest body (20261270000100_family_timezone_guard.sql),
-- copied exactly; only the zone changes: canonical_tz(p_timezone) first,
-- else the country's zone.
create or replace function private.submit_onboarding_checked(p_country text, p_timezone text, p_phone text, p_learners jsonb, p_consents jsonb DEFAULT NULL::jsonb, p_app_version text DEFAULT NULL::text)
returns uuid language plpgsql set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_currency public.currency := public.currency_for_country(p_country);
  v_family uuid;
  v_learner jsonb;
  v_student uuid;
  v_plan uuid;
  v_age int;
  v_recording boolean;
  v_consents text[];
begin
  if v_uid is null or private.my_role() is distinct from 'parent' then
    raise exception 'only a parent account can do onboarding' using errcode = '42501';
  end if;
  if v_currency is null then
    raise exception 'country must be GB, IE, US or CA' using errcode = '22023';
  end if;
  if jsonb_typeof(p_learners) <> 'array' or jsonb_array_length(p_learners) not between 1 and 10 then
    raise exception 'add between 1 and 10 learners' using errcode = '22023';
  end if;
  v_consents := case when jsonb_typeof(p_consents) = 'array'
                     then array(select jsonb_array_elements_text(p_consents)) else '{}' end;
  if not ('data_processing' = any (v_consents)) then
    raise exception 'Tick the consent box to agree to the terms and privacy policy' using errcode = '22023';
  end if;

  -- Check every learner before anything is saved.
  for v_learner in select * from jsonb_array_elements(p_learners) loop
    if coalesce(trim(v_learner ->> 'full_name'), '') = '' then
      raise exception 'every learner needs a name' using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'gender', '') not in ('male', 'female') then
      raise exception 'Choose %''s gender', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'teacher_gender', '') not in ('male', 'female')
       or coalesce(v_learner ->> 'qc_gender', '') not in ('male', 'female') then
      raise exception 'Choose a female or male Teacher and QC for %', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
  end loop;

  update public.profiles
     set country = upper(p_country),
         timezone = coalesce(private.canonical_tz(p_timezone), private.country_timezone(p_country))
   where id = v_uid;

  if nullif(trim(p_phone), '') is not null then
    insert into public.private_contacts (user_id, phone) values (v_uid, trim(p_phone))
    on conflict (user_id) do update set phone = excluded.phone, updated_at = now();
  end if;

  select id into v_family from public.families where parent_id = v_uid;
  if v_family is null then
    insert into public.families (parent_id, country, currency)
    values (v_uid, upper(p_country), v_currency)
    returning id into v_family;
  end if;

  for v_learner in select * from jsonb_array_elements(p_learners) loop
    v_age := (v_learner ->> 'age')::int;
    if v_age is not null and v_age not between 3 and 100 then
      raise exception 'age must be between 3 and 100' using errcode = '22023';
    end if;
    -- B-008: the add-on is taken only while recordings are on.
    v_recording := coalesce((v_learner ->> 'recording_addon')::boolean, false) and private.recording_charged(v_family);
    if v_recording and not ('recording' = any (v_consents)) then
      raise exception 'Tick the recording consent box, or turn Record classes off' using errcode = '22023';
    end if;

    select id into v_plan from public.plans
     where active and not is_family_package
       and category = (v_learner ->> 'category')::public.learner_category
       and class_minutes = (v_learner ->> 'class_minutes')::smallint
     limit 1;
    if v_plan is null then
      raise exception 'no plan for % / % min', v_learner ->> 'category', v_learner ->> 'class_minutes'
        using errcode = '22023';
    end if;

    insert into public.students (family_id, full_name, category, birth_year, gender, course, level)
    values (v_family,
            trim(v_learner ->> 'full_name'),
            (v_learner ->> 'category')::public.learner_category,
            case when v_age is not null then extract(year from now())::int - v_age end,
            (v_learner ->> 'gender')::public.gender,
            (v_learner ->> 'course')::public.course,
            nullif(v_learner ->> 'level', ''))
    returning id into v_student;

    insert into public.enrollments (student_id, plan_id, preferred_slot_id, teacher_gender, qc_gender,
                                    recording_addon, start_date, status)
    values (v_student, v_plan,
            nullif(v_learner ->> 'preferred_slot_id', '')::uuid,
            (v_learner ->> 'teacher_gender')::public.gender,
            (v_learner ->> 'qc_gender')::public.gender,
            v_recording,
            current_date, 'awaiting_team');

    perform private.give_consent(v_student, 'data_processing', p_app_version);
    if v_recording then
      perform private.give_consent(v_student, 'recording', p_app_version);
    end if;
  end loop;

  return v_family;
end $$;

-- ---------------------------------------------------------------- minutes taught
update public.daily_reports set minutes_taught = null
 where minutes_taught = 0 or minutes_taught not between 0 and 300;
update public.daily_report_versions set minutes_taught = null
 where minutes_taught = 0 or minutes_taught not between 0 and 300;
alter table public.daily_reports add constraint daily_reports_minutes_range
  check (minutes_taught is null or minutes_taught between 0 and 300) not valid;
alter table public.daily_reports validate constraint daily_reports_minutes_range;

-- The latest body (20261258000100_class_flow.sql), copied; changes: minutes
-- may be null, else 1 to 180; "send after" is in the caller's own time.
create or replace function public.send_daily_report(p_session_id uuid, p_qc_notes text, p_minutes_taught int)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_mark public.attendance_mark;
  v_parent uuid;
  v_student text;
  v_ends timestamptz;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC can send the report' using errcode = '42501';
  end if;
  if p_minutes_taught is not null and p_minutes_taught not between 1 and 180 then
    raise exception 'Minutes taught must be between 1 and 180.' using errcode = '22023';
  end if;
  select ends_at into v_ends from public.class_sessions where id = p_session_id;
  if v_ends > now() then
    raise exception 'the class has not ended yet: send the report after %', private.time_for(auth.uid(), v_ends)
      using errcode = '22023';
  end if;
  select mark into v_mark from public.attendance where session_id = p_session_id and attendee = 'student';
  if v_mark is null then
    raise exception 'mark the learner''s attendance first' using errcode = '22023';
  end if;

  insert into public.daily_reports (session_id, qc_notes, minutes_taught, sent_at)
  values (p_session_id, nullif(trim(p_qc_notes), ''), p_minutes_taught, now())
  on conflict (session_id) do update set
    qc_notes = excluded.qc_notes, minutes_taught = excluded.minutes_taught, sent_at = now();

  update public.class_sessions
     set status = case when v_mark = 'absent' then 'missed'::public.session_status else 'done'::public.session_status end
   where id = p_session_id;

  select f.parent_id, s.full_name into v_parent, v_student
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where cs.id = p_session_id;
  perform private.notify(v_parent, 'daily_report', 'Daily report for ' || v_student,
                         'Today''s class report is ready.', jsonb_build_object('session_id', p_session_id));
end $$;

-- ---------------------------------------------------------------- free text
-- Refuses a text longer than its limit, with a plain message. Arguments come
-- in threes: column, limit, the words for it ("Keep the QC notes to 4,000
-- characters or fewer.").
create or replace function private.guard_text_lengths()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_row jsonb := to_jsonb(new);
  v_max int;
  i int := 0;
begin
  while i + 2 < tg_nargs loop
    v_max := tg_argv[i + 1]::int;
    if char_length(v_row ->> tg_argv[i]) > v_max then
      raise exception 'Keep the % to % characters or fewer.', tg_argv[i + 2], to_char(v_max, 'FM9,999')
        using errcode = '22023';
    end if;
    i := i + 3;
  end loop;
  return new;
end $$;

-- A new account's name (from sign-up) is cut to 120, so sign-up never fails.
create or replace function private.profiles_clip_name()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.full_name := left(new.full_name, 120);
  return new;
end $$;

-- Data fix: values already longer than the limit are cut to it.
update public.profiles set full_name = left(full_name, 120) where char_length(full_name) > 120;
update public.students set full_name = left(full_name, 120) where char_length(full_name) > 120;
update public.lesson_logs set lesson = left(lesson, 200) where char_length(lesson) > 200;
update public.lesson_logs set from_ref = left(from_ref, 200) where char_length(from_ref) > 200;
update public.lesson_logs set to_ref = left(to_ref, 200) where char_length(to_ref) > 200;
update public.lesson_logs set mistakes = left(mistakes, 4000) where char_length(mistakes) > 4000;
update public.lesson_logs set homework = left(homework, 2000) where char_length(homework) > 2000;
update public.lesson_logs set teacher_notes = left(teacher_notes, 4000) where char_length(teacher_notes) > 4000;
update public.daily_reports set qc_notes = left(qc_notes, 4000) where char_length(qc_notes) > 4000;
update public.requests set details = left(details, 4000) where char_length(details) > 4000;
update public.requests set resolution = left(resolution, 4000) where char_length(resolution) > 4000;
update public.request_events set note = left(note, 4000) where char_length(note) > 4000;

alter table public.profiles add constraint profiles_full_name_length check (char_length(full_name) <= 120) not valid;
alter table public.students add constraint students_full_name_length check (char_length(full_name) <= 120) not valid;
alter table public.lesson_logs add constraint lesson_logs_text_length check (
  char_length(lesson) <= 200 and char_length(from_ref) <= 200 and char_length(to_ref) <= 200
  and char_length(mistakes) <= 4000 and char_length(homework) <= 2000 and char_length(teacher_notes) <= 4000) not valid;
alter table public.daily_reports add constraint daily_reports_qc_notes_length check (char_length(qc_notes) <= 4000) not valid;
alter table public.requests add constraint requests_text_length check (
  char_length(details) <= 4000 and char_length(resolution) <= 4000) not valid;
alter table public.request_events add constraint request_events_note_length check (char_length(note) <= 4000) not valid;

alter table public.profiles validate constraint profiles_full_name_length;
alter table public.students validate constraint students_full_name_length;
alter table public.lesson_logs validate constraint lesson_logs_text_length;
alter table public.daily_reports validate constraint daily_reports_qc_notes_length;
alter table public.requests validate constraint requests_text_length;
alter table public.request_events validate constraint request_events_note_length;

drop trigger if exists profiles_clip_name on public.profiles;
create trigger profiles_clip_name before insert on public.profiles
  for each row execute function private.profiles_clip_name();
drop trigger if exists profiles_text_limits on public.profiles;
create trigger profiles_text_limits before insert or update of full_name on public.profiles
  for each row execute function private.guard_text_lengths('full_name', '120', 'name');
drop trigger if exists students_text_limits on public.students;
create trigger students_text_limits before insert or update of full_name on public.students
  for each row execute function private.guard_text_lengths('full_name', '120', 'learner''s name');
drop trigger if exists lesson_logs_text_limits on public.lesson_logs;
create trigger lesson_logs_text_limits before insert or update on public.lesson_logs
  for each row execute function private.guard_text_lengths(
    'lesson', '200', 'lesson', 'from_ref', '200', '"from" place', 'to_ref', '200', '"to" place',
    'mistakes', '4000', 'mistakes', 'homework', '2000', 'homework', 'teacher_notes', '4000', 'Teacher''s notes');
drop trigger if exists daily_reports_text_limits on public.daily_reports;
create trigger daily_reports_text_limits before insert or update of qc_notes on public.daily_reports
  for each row execute function private.guard_text_lengths('qc_notes', '4000', 'QC notes');
drop trigger if exists requests_text_limits on public.requests;
create trigger requests_text_limits before insert or update of details, resolution on public.requests
  for each row execute function private.guard_text_lengths('details', '4000', 'details', 'resolution', '4000', 'reply');
drop trigger if exists request_events_text_limits on public.request_events;
create trigger request_events_text_limits before insert or update of note on public.request_events
  for each row execute function private.guard_text_lengths('note', '4000', 'note');

-- A safeguarding concern: the latest body (20261269000100_safeguarding.sql),
-- copied; the change: its context must stay under 8 KB.
create or replace function public.report_concern(
  p_what text, p_happened text default '', p_student_id uuid default null, p_learner_name text default null,
  p_source text default 'app', p_context jsonb default '{}'
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_student public.students;
  v_name text := nullif(trim(coalesce(p_learner_name, '')), '');
  v_leads uuid[] := private.safeguarding_lead_ids();
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_what, ''))) = 0 or length(p_what) > 4000 then
    raise exception 'Write what you saw or heard (up to 4000 characters)' using errcode = '22023';
  end if;
  if length(coalesce(p_happened, '')) > 200 then
    raise exception 'Keep "when" short (up to 200 characters)' using errcode = '22023';
  end if;
  if pg_column_size(p_context) >= 8192 then
    raise exception 'Please keep this under 8,000 characters.' using errcode = '22023';
  end if;
  if p_student_id is not null then
    select * into v_student from public.students where id = p_student_id;
    -- Only a learner the reporter may see is linked; otherwise the name typed is kept.
    if v_student.id is not null and private.can_see_student(v_student.id) then
      v_name := coalesce(v_name, v_student.full_name);
    else
      v_student := null;
    end if;
  end if;
  insert into public.safeguarding_concerns (reporter_id, reporter_name, reporter_role, student_id, family_id, learner_name,
                                            what, happened, source, context)
  values (auth.uid(), coalesce(private.person_name(auth.uid()), ''), coalesce(private.my_role()::text, ''),
          v_student.id, v_student.family_id, left(v_name, 200), trim(p_what), trim(coalesce(p_happened, '')),
          case when coalesce(p_source, '') ~ '^[a-z_]{1,40}$' then p_source else 'app' end,
          case when jsonb_typeof(p_context) = 'object' then p_context else '{}'::jsonb end)
  returning id into v_id;

  if cardinality(v_leads) > 0 then
    perform private.notify(x.id, 'safeguarding', 'New safeguarding concern', 'Open Safeguarding in Rattil to read it.',
                           jsonb_build_object('concern_id', v_id))
    from unnest(v_leads) x(id);
  else
    perform private.notify(p.id, 'safeguarding', 'A concern was reported. Name a safeguarding lead in Settings.',
                           'Only the named lead and deputy can read concerns.', jsonb_build_object('route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
  return v_id;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'private.canonical_tz(text)', 'private.profiles_guard_timezone()',
    'private.submit_onboarding_checked(text, text, text, jsonb, jsonb, text)',
    'public.send_daily_report(uuid, text, int)',
    'private.guard_text_lengths()', 'private.profiles_clip_name()',
    'public.report_concern(text, text, uuid, text, text, jsonb)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/migrations/20261270001100_lesson_ayah_ranges.sql =====
-- R6-1: the lesson and the homework as ayah ranges (surah:ayah from and to,
-- e.g. 3:12 to 3:21, or across two surahs, 2:280 to 3:5).
--
-- The Teacher (lesson log) and the QC (daily report) record them so the
-- learner can listen to the ayahs and memorise them (R6-3). Numbers only:
-- the text and the audio come from the app's licensed sources.
--
-- * lesson_logs gains surah_from, ayah_from, surah_to, ayah_to (the lesson)
--   and hw_surah_from, hw_ayah_from, hw_surah_to, hw_ayah_to (the homework).
--   All four of a range are set, or none. Checked against each surah's
--   number of ayahs.
-- * A trigger refuses a bad range with a plain message ("Lesson ayahs:
--   Aal-i-Imraan has 200 ayahs.") and keeps the old text columns readable:
--   an empty from_ref / to_ref becomes "3:12" / "3:21", an empty homework
--   becomes "Ayahs 3:12–3:21".
-- * save_lesson_log and send_class_report take the ranges as new optional
--   parameters (default null). p_set_ayahs says the caller sends them: old
--   callers leave the ranges as they are.
-- * class_reports, student_progress and export_my_data ("Copy my data")
--   return them. RLS is unchanged.

-- ---------------------------------------------------------------- surahs
-- Ayahs in each surah (the standard Hafs count, 6,236 in all) and the
-- surah's transliterated name, generated from the app's bundled data
-- (app/assets/quran/quran_uthmani_v1.json, app/assets/quran/surah_names_en.json).
create or replace function private.surah_ayah_count(p_surah int)
returns int language sql immutable parallel safe set search_path = '' as $$
  select (array[
    7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98,
    135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88,
    75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29,
    22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52, 44, 28, 28, 20, 56, 40, 31,
    50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15, 21, 11, 8, 8,
    19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6
  ]::int[])[p_surah]
$$;

create or replace function private.surah_name(p_surah int)
returns text language sql immutable parallel safe set search_path = '' as $$
  select coalesce((array[
    'Al-Faatiha', 'Al-Baqara', 'Aal-i-Imraan', 'An-Nisaa', 'Al-Maaida', 'Al-An''aam', 'Al-A''raaf', 'Al-Anfaal',
    'At-Tawba', 'Yunus', 'Hud', 'Yusuf', 'Ar-Ra''d', 'Ibrahim', 'Al-Hijr', 'An-Nahl',
    'Al-Israa', 'Al-Kahf', 'Maryam', 'Taa-Haa', 'Al-Anbiyaa', 'Al-Hajj', 'Al-Muminoon', 'An-Noor',
    'Al-Furqaan', 'Ash-Shu''araa', 'An-Naml', 'Al-Qasas', 'Al-Ankaboot', 'Ar-Room', 'Luqman', 'As-Sajda',
    'Al-Ahzaab', 'Saba', 'Faatir', 'Yaseen', 'As-Saaffaat', 'Saad', 'Az-Zumar', 'Al-Ghaafir',
    'Fussilat', 'Ash-Shura', 'Az-Zukhruf', 'Ad-Dukhaan', 'Al-Jaathiya', 'Al-Ahqaf', 'Muhammad', 'Al-Fath',
    'Al-Hujuraat', 'Qaaf', 'Adh-Dhaariyat', 'At-Tur', 'An-Najm', 'Al-Qamar', 'Ar-Rahmaan', 'Al-Waaqia',
    'Al-Hadid', 'Al-Mujaadila', 'Al-Hashr', 'Al-Mumtahana', 'As-Saff', 'Al-Jumu''a', 'Al-Munaafiqoon', 'At-Taghaabun',
    'At-Talaaq', 'At-Tahrim', 'Al-Mulk', 'Al-Qalam', 'Al-Haaqqa', 'Al-Ma''aarij', 'Nooh', 'Al-Jinn',
    'Al-Muzzammil', 'Al-Muddaththir', 'Al-Qiyaama', 'Al-Insaan', 'Al-Mursalaat', 'An-Naba', 'An-Naazi''aat', 'Abasa',
    'At-Takwir', 'Al-Infitaar', 'Al-Mutaffifin', 'Al-Inshiqaaq', 'Al-Burooj', 'At-Taariq', 'Al-A''laa', 'Al-Ghaashiya',
    'Al-Fajr', 'Al-Balad', 'Ash-Shams', 'Al-Lail', 'Ad-Dhuhaa', 'Ash-Sharh', 'At-Tin', 'Al-Alaq',
    'Al-Qadr', 'Al-Bayyina', 'Az-Zalzala', 'Al-Aadiyaat', 'Al-Qaari''a', 'At-Takaathur', 'Al-Asr', 'Al-Humaza',
    'Al-Fil', 'Quraish', 'Al-Maa''un', 'Al-Kawthar', 'Al-Kaafiroon', 'An-Nasr', 'Al-Masad', 'Al-Ikhlaas',
    'Al-Falaq', 'An-Naas'
  ]::text[])[p_surah], 'Surah ' || p_surah)
$$;

-- "3:12–3:21", or "3:12" for one ayah.
create or replace function private.ayah_range_label(p_sf int, p_af int, p_st int, p_at int)
returns text language sql immutable parallel safe set search_path = '' as $$
  select case
    when num_nulls(p_sf, p_af, p_st, p_at) > 0 then null
    when p_sf = p_st and p_af = p_at then p_sf || ':' || p_af
    else p_sf || ':' || p_af || '–' || p_st || ':' || p_at end
$$;

-- What is wrong with a range, in plain words, or null when it is fine (or
-- all four are empty).
create or replace function private.ayah_range_problem(p_sf int, p_af int, p_st int, p_at int)
returns text language plpgsql immutable parallel safe set search_path = '' as $$
begin
  if num_nulls(p_sf, p_af, p_st, p_at) = 4 then
    return null;
  end if;
  if num_nulls(p_sf, p_af, p_st, p_at) > 0 then
    return 'choose the surah and both ayahs, or clear them';
  end if;
  if p_sf not between 1 and 114 or p_st not between 1 and 114 then
    return 'choose a surah from 1 to 114';
  end if;
  if p_af < 1 or p_at < 1 then
    return 'ayahs start at 1';
  end if;
  if p_af > private.surah_ayah_count(p_sf) then
    return private.surah_name(p_sf) || ' has ' || private.surah_ayah_count(p_sf) || ' ayahs';
  end if;
  if p_at > private.surah_ayah_count(p_st) then
    return private.surah_name(p_st) || ' has ' || private.surah_ayah_count(p_st) || ' ayahs';
  end if;
  if (p_sf, p_af) > (p_st, p_at) then
    return 'the range ends before it starts (' || p_st || ':' || p_at || ' comes before ' || p_sf || ':' || p_af || ')';
  end if;
  return null;
end $$;

-- ---------------------------------------------------------------- columns
alter table public.lesson_logs
  add column surah_from smallint,
  add column ayah_from smallint,
  add column surah_to smallint,
  add column ayah_to smallint,
  add column hw_surah_from smallint,
  add column hw_ayah_from smallint,
  add column hw_surah_to smallint,
  add column hw_ayah_to smallint;

alter table public.lesson_logs
  add constraint lesson_logs_lesson_ayahs_whole check (num_nulls(surah_from, ayah_from, surah_to, ayah_to) in (0, 4)),
  add constraint lesson_logs_lesson_ayahs_surah check (surah_from between 1 and 114 and surah_to between 1 and 114),
  add constraint lesson_logs_lesson_ayahs_ayah check (
    ayah_from between 1 and private.surah_ayah_count(surah_from) and ayah_to between 1 and private.surah_ayah_count(surah_to)),
  add constraint lesson_logs_lesson_ayahs_order check ((surah_from, ayah_from) <= (surah_to, ayah_to)),
  add constraint lesson_logs_homework_ayahs_whole check (num_nulls(hw_surah_from, hw_ayah_from, hw_surah_to, hw_ayah_to) in (0, 4)),
  add constraint lesson_logs_homework_ayahs_surah check (hw_surah_from between 1 and 114 and hw_surah_to between 1 and 114),
  add constraint lesson_logs_homework_ayahs_ayah check (
    hw_ayah_from between 1 and private.surah_ayah_count(hw_surah_from) and hw_ayah_to between 1 and private.surah_ayah_count(hw_surah_to)),
  add constraint lesson_logs_homework_ayahs_order check ((hw_surah_from, hw_ayah_from) <= (hw_surah_to, hw_ayah_to));

-- Plain messages for a bad range (before the constraints see it), and the
-- old text columns filled in so screens that read only them still read well.
-- Runs before lesson_logs_text_limits (triggers run in name order), so the
-- filled text is length-checked too.
create or replace function private.lesson_logs_ayah_ranges()
returns trigger language plpgsql set search_path = '' as $$
declare v text;
begin
  v := private.ayah_range_problem(new.surah_from, new.ayah_from, new.surah_to, new.ayah_to);
  if v is not null then
    raise exception 'Lesson ayahs: %.', v using errcode = '22023';
  end if;
  v := private.ayah_range_problem(new.hw_surah_from, new.hw_ayah_from, new.hw_surah_to, new.hw_ayah_to);
  if v is not null then
    raise exception 'Homework ayahs: %.', v using errcode = '22023';
  end if;
  if new.surah_from is not null then
    if coalesce(trim(new.from_ref), '') = '' then
      new.from_ref := new.surah_from || ':' || new.ayah_from;
    end if;
    if coalesce(trim(new.to_ref), '') = '' then
      new.to_ref := new.surah_to || ':' || new.ayah_to;
    end if;
  end if;
  if new.hw_surah_from is not null and coalesce(trim(new.homework), '') = '' then
    new.homework := 'Ayahs ' || private.ayah_range_label(new.hw_surah_from, new.hw_ayah_from, new.hw_surah_to, new.hw_ayah_to);
  end if;
  return new;
end $$;

drop trigger if exists lesson_logs_ayah_ranges on public.lesson_logs;
create trigger lesson_logs_ayah_ranges before insert or update on public.lesson_logs
  for each row execute function private.lesson_logs_ayah_ranges();

-- ---------------------------------------------------------------- writes
-- The Teacher (or QC) writes the lesson log. The body of
-- 20261220000200_class_day.sql, copied; the change: the two ranges. With
-- p_set_ayahs false (old callers) the ranges already saved are kept.
drop function if exists public.save_lesson_log(uuid, text, text, text, text, text, text);
create or replace function public.save_lesson_log(
  p_session_id uuid, p_lesson text, p_from_ref text, p_to_ref text,
  p_mistakes text, p_homework text, p_teacher_notes text,
  p_set_ayahs boolean default false,
  p_surah_from int default null, p_ayah_from int default null, p_surah_to int default null, p_ayah_to int default null,
  p_hw_surah_from int default null, p_hw_ayah_from int default null, p_hw_surah_to int default null, p_hw_ayah_to int default null
) returns void language plpgsql security invoker set search_path = '' as $$
declare
  v_course public.course;
  v_set boolean := coalesce(p_set_ayahs, false);
begin
  if not private.works_session(p_session_id) then
    raise exception 'only this class''s Teacher or QC can log the lesson' using errcode = '42501';
  end if;
  select s.course into v_course
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  where cs.id = p_session_id;

  insert into public.lesson_logs (session_id, course, lesson, from_ref, to_ref, mistakes, homework, teacher_notes, created_by,
                                  surah_from, ayah_from, surah_to, ayah_to,
                                  hw_surah_from, hw_ayah_from, hw_surah_to, hw_ayah_to)
  values (p_session_id, v_course, nullif(trim(p_lesson), ''), nullif(trim(p_from_ref), ''), nullif(trim(p_to_ref), ''),
          nullif(trim(p_mistakes), ''), nullif(trim(p_homework), ''), nullif(trim(p_teacher_notes), ''), auth.uid(),
          case when v_set then p_surah_from end, case when v_set then p_ayah_from end,
          case when v_set then p_surah_to end, case when v_set then p_ayah_to end,
          case when v_set then p_hw_surah_from end, case when v_set then p_hw_ayah_from end,
          case when v_set then p_hw_surah_to end, case when v_set then p_hw_ayah_to end)
  on conflict (session_id) do update set
    lesson = excluded.lesson, from_ref = excluded.from_ref, to_ref = excluded.to_ref,
    mistakes = excluded.mistakes, homework = excluded.homework,
    teacher_notes = excluded.teacher_notes, updated_at = now(),
    surah_from = case when v_set then excluded.surah_from else public.lesson_logs.surah_from end,
    ayah_from = case when v_set then excluded.ayah_from else public.lesson_logs.ayah_from end,
    surah_to = case when v_set then excluded.surah_to else public.lesson_logs.surah_to end,
    ayah_to = case when v_set then excluded.ayah_to else public.lesson_logs.ayah_to end,
    hw_surah_from = case when v_set then excluded.hw_surah_from else public.lesson_logs.hw_surah_from end,
    hw_ayah_from = case when v_set then excluded.hw_ayah_from else public.lesson_logs.hw_ayah_from end,
    hw_surah_to = case when v_set then excluded.hw_surah_to else public.lesson_logs.hw_surah_to end,
    hw_ayah_to = case when v_set then excluded.hw_ayah_to else public.lesson_logs.hw_ayah_to end;
end $$;

-- The QC's daily report. The body of 20261223000200_class_and_report_writes.sql,
-- copied; the change: with p_set_ayahs the QC sets (or corrects, or clears)
-- the lesson and homework ranges on the class's lesson log, creating the log
-- when the Teacher wrote none. The Teacher's text is kept.
drop function if exists public.send_class_report(uuid, text, int, int, int, int, text);
create or replace function public.send_class_report(
  p_session_id uuid, p_qc_notes text, p_minutes_taught int,
  p_recitation int default null, p_tajweed int default null, p_focus int default null,
  p_homework_status text default null,
  p_set_ayahs boolean default false,
  p_surah_from int default null, p_ayah_from int default null, p_surah_to int default null, p_ayah_to int default null,
  p_hw_surah_from int default null, p_hw_ayah_from int default null, p_hw_surah_to int default null, p_hw_ayah_to int default null
) returns void language plpgsql security definer set search_path = '' as $$
declare v text;
begin
  -- A bad range stops the report before anything is sent.
  if coalesce(p_set_ayahs, false) then
    v := private.ayah_range_problem(p_surah_from, p_ayah_from, p_surah_to, p_ayah_to);
    if v is not null then
      raise exception 'Lesson ayahs: %.', v using errcode = '22023';
    end if;
    v := private.ayah_range_problem(p_hw_surah_from, p_hw_ayah_from, p_hw_surah_to, p_hw_ayah_to);
    if v is not null then
      raise exception 'Homework ayahs: %.', v using errcode = '22023';
    end if;
  end if;

  -- Checks the caller is this class's QC (or the office).
  perform public.send_daily_report(p_session_id, p_qc_notes, p_minutes_taught);
  update public.daily_reports
     set recitation = p_recitation, tajweed = p_tajweed, focus = p_focus, homework_status = p_homework_status
   where session_id = p_session_id;

  if coalesce(p_set_ayahs, false) then
    insert into public.lesson_logs (session_id, course, created_by,
                                    surah_from, ayah_from, surah_to, ayah_to,
                                    hw_surah_from, hw_ayah_from, hw_surah_to, hw_ayah_to)
    select cs.id, s.course, auth.uid(),
           p_surah_from, p_ayah_from, p_surah_to, p_ayah_to,
           p_hw_surah_from, p_hw_ayah_from, p_hw_surah_to, p_hw_ayah_to
    from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    where cs.id = p_session_id
    on conflict (session_id) do update set
      surah_from = excluded.surah_from, ayah_from = excluded.ayah_from,
      surah_to = excluded.surah_to, ayah_to = excluded.ayah_to,
      hw_surah_from = excluded.hw_surah_from, hw_ayah_from = excluded.hw_ayah_from,
      hw_surah_to = excluded.hw_surah_to, hw_ayah_to = excluded.hw_ayah_to,
      updated_at = now();
  end if;
end $$;

-- ---------------------------------------------------------------- reads
-- As 20261253000200_class_people.sql, with the two ranges at the end.
create or replace view public.class_reports with (security_invoker = true) as
select cs.id as session_id, cs.starts_at, cs.ends_at, cs.status, cs.is_assessment,
       s.id as student_id, s.full_name as student_name, s.course,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_mark,
       (select a.mark from public.attendance a where a.session_id = cs.id and a.attendee = 'teacher') as teacher_mark,
       ll.lesson, ll.from_ref, ll.to_ref, ll.mistakes, ll.homework, ll.teacher_notes,
       dr.qc_notes, dr.minutes_taught, dr.sent_at, dr.read_at,
       (select a.joined_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_joined_at,
       (select a.left_at from public.attendance a where a.session_id = cs.id and a.attendee = 'student') as student_left_at,
       dr.recitation, dr.tajweed, dr.focus, dr.homework_status,
       cs.team_id,
       (select p.full_name from public.profiles p
         where p.id = coalesce(cs.teacher_id, (select t.teacher_id from public.teams t where t.id = cs.team_id))) as teacher_name,
       (select p.full_name from public.profiles p
         where p.id = coalesce(cs.qc_id, (select t.qc_id from public.teams t where t.id = cs.team_id))) as qc_name,
       ll.surah_from, ll.ayah_from, ll.surah_to, ll.ayah_to,
       ll.hw_surah_from, ll.hw_ayah_from, ll.hw_surah_to, ll.hw_ayah_to
from public.class_sessions cs
join public.enrollments e on e.id = cs.enrollment_id
join public.students s on s.id = e.student_id
left join public.lesson_logs ll on ll.session_id = cs.id
left join public.daily_reports dr on dr.session_id = cs.id
where dr.sent_at is not null or private.works_session(cs.id);

-- As 20261220000200_class_day.sql, with the latest lesson's two ranges.
create or replace view public.student_progress with (security_invoker = true) as
select s.id as student_id, s.full_name, s.course, s.level, s.category, e.team_id,
       last.lesson, last.to_ref, last.homework, last.starts_at as last_class_at,
       last.surah_from, last.ayah_from, last.surah_to, last.ayah_to,
       last.hw_surah_from, last.hw_ayah_from, last.hw_surah_to, last.hw_ayah_to
from public.students s
join public.enrollments e on e.student_id = s.id and e.status in ('active', 'paused')
left join lateral (
  select ll.lesson, ll.to_ref, ll.homework, cs.starts_at,
         ll.surah_from, ll.ayah_from, ll.surah_to, ll.ayah_to,
         ll.hw_surah_from, ll.hw_ayah_from, ll.hw_surah_to, ll.hw_ayah_to
  from public.class_sessions cs
  join public.lesson_logs ll on ll.session_id = cs.id
  where cs.enrollment_id = e.id
  order by cs.starts_at desc limit 1
) last on true;

-- "Copy my data". The body of 20261254000100_qa_r3_fixes.sql, copied; the
-- change: each lesson log has its lesson and homework ayahs.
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
                                  'lesson', l.lesson, 'from', l.from_ref, 'to', l.to_ref, 'mistakes', l.mistakes, 'homework', l.homework,
                                  'lesson_ayahs', private.ayah_range_label(l.surah_from, l.ayah_from, l.surah_to, l.ayah_to),
                                  'homework_ayahs', private.ayah_range_label(l.hw_surah_from, l.hw_ayah_from, l.hw_surah_to, l.hw_ayah_to)))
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


-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'private.surah_ayah_count(int)',
    'private.surah_name(int)',
    'private.ayah_range_label(int, int, int, int)',
    'private.ayah_range_problem(int, int, int, int)',
    'private.lesson_logs_ayah_ranges()',
    'public.save_lesson_log(uuid, text, text, text, text, text, text, boolean, int, int, int, int, int, int, int, int)',
    'public.send_class_report(uuid, text, int, int, int, int, text, boolean, int, int, int, int, int, int, int, int)',
    'public.export_my_data()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ===== supabase/seed.sql =====
-- Starter data for a local or new Supabase project. Prices are placeholders
-- (in cents) until the real prices are decided.

insert into public.app_settings (key, value) values
  ('grace_days', '5'),
  ('time_changes_per_month', '2'),
  ('makeup_credits_per_month', '2'),
  ('cancel_notice_hours', '12'),
  ('late_after_minutes', '10'),
  ('absent_after_minutes', '20'),
  ('report_due_hours', '2'),
  ('recording_retention_days', '30'),
  ('reminder_minutes_before', '15'),
  ('payroll_classes_per_month', '220'),
  ('max_learners_per_team_shift', '10'),
  ('sibling_discount_pct', '10'),
  ('recording_addon_prices', '{"GBP": 3000, "EUR": 3500, "USD": 3800, "CAD": 5200}')
on conflict (key) do nothing;

-- Shifts follow families' after-school hours. Slot times are local to the
-- shift's time zone; classes keep the same local time through daylight saving.
with s as (
  insert into public.shifts (name, region, timezone, starts_at, ends_at)
  values ('UK/Ireland evening', 'uk_ie', 'Europe/London', '16:00', '20:00')
  returning id
)
insert into public.slots (shift_id, start_time)
select s.id, t::time from s, unnest(array['16:00', '17:00', '18:00', '19:00']) as t;

with s as (
  insert into public.shifts (name, region, timezone, starts_at, ends_at)
  values ('North America evening', 'north_america', 'America/New_York', '16:00', '20:00')
  returning id
)
insert into public.slots (shift_id, start_time)
select s.id, t::time from s, unnest(array['16:00', '17:00', '18:00', '19:00']) as t;

insert into public.plans (name, category, class_minutes, prices, female_premium) values
  ('Child · 30 min · 5 days', 'child', 30,
   '{"GBP": 8000, "EUR": 9000, "USD": 10000, "CAD": 13500}', '{"GBP": 1000, "EUR": 1200, "USD": 1500, "CAD": 2000}'),
  ('Child · 45 min · 5 days', 'child', 45,
   '{"GBP": 10000, "EUR": 11500, "USD": 12500, "CAD": 17000}', '{"GBP": 1000, "EUR": 1200, "USD": 1500, "CAD": 2000}'),
  ('Adult · 30 min · 5 days', 'adult', 30,
   '{"GBP": 8000, "EUR": 9000, "USD": 10000, "CAD": 13500}', '{"GBP": 1000, "EUR": 1200, "USD": 1500, "CAD": 2000}'),
  ('Adult · 45 min · 5 days', 'adult', 45,
   '{"GBP": 10000, "EUR": 11500, "USD": 12500, "CAD": 17000}', '{"GBP": 1000, "EUR": 1200, "USD": 1500, "CAD": 2000}');

-- The owner's default donation funds, only while there are none (donations
-- v2; the migration does the same, so this is a no-op on a migrated project).
do $$ begin perform private.seed_default_funds(); end $$;
