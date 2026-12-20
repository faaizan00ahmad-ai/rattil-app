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
