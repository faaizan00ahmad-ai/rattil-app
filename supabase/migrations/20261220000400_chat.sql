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
