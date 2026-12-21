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
