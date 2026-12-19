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
