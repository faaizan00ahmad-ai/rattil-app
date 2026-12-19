-- Rattil: initial schema.
-- Chain that matters: family -> student -> enrollment -> schedule pattern
--   -> class session -> attendance + lesson log -> daily report.
-- Every time is stored in UTC (timestamptz, or `time` columns named *_utc).
-- Apps show each user their own local time.

create extension if not exists btree_gist;

-- ---------------------------------------------------------------- enums
create type public.app_role as enum ('parent', 'teacher', 'qc', 'coordinator', 'admin');
create type public.gender as enum ('male', 'female');
create type public.learner_category as enum ('child', 'adult');
create type public.course as enum ('noorani_qaida', 'nazra', 'tajweed', 'hifz', 'islamic_studies');
create type public.currency as enum ('GBP', 'EUR', 'USD', 'CAD');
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
