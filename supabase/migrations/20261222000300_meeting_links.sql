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
