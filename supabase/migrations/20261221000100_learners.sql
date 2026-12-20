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
