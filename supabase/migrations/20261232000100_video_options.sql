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
