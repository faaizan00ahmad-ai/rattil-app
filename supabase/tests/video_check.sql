-- Checks B-067: Google Meet and in-app video, each switchable by the Admin.
-- Runs on top of supabase/demo_people.sql (docs/team/db_checks.sh and CI), in
-- a transaction that rolls back.
--   * the Admin (and Coordinator) can set each combination; both off, a
--     switched-off default and a non-office caller are refused, also by
--     direct writes to app_settings;
--   * with both on, the QC starts one class on Meet and another in the app;
--     class_join_info gives each its own provider (and the livekit-token
--     rule, provider must be livekit, holds per class);
--   * a class falls back to the default when its own way is switched off;
--   * mark_no_shows touches in-app classes only.
--   psql -v ON_ERROR_STOP=1 -d ci -f supabase/tests/video_check.sql
begin;

-- Fixtures (database owner): Aisha's (Team Amina, QC Sana) and Ibrahim's
-- (Team Bilal, QC Usman) next classes start in 5 minutes; Maryam's next
-- class stays hours away. Other classes of the two teams near now are
-- removed so the moved ones don't overlap them (rolled back at the end).
create temp table vc as
select (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' and cs.starts_at > now() + interval '1 hour'
         order by cs.starts_at limit 1) as aisha,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005b1' and cs.starts_at > now() + interval '1 hour'
         order by cs.starts_at limit 1) as ibrahim,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a3' and cs.starts_at > now() + interval '3 hours'
         order by cs.starts_at limit 1) as maryam;
do $$ begin
  assert (select aisha from vc) is not null and (select ibrahim from vc) is not null and (select maryam from vc) is not null,
         'demo classes exist';
end $$;
delete from public.class_sessions
 where team_id in ('d0000000-0000-4000-8000-0000000000f1', 'd0000000-0000-4000-8000-0000000000f2')
   and id not in ((select aisha from vc), (select ibrahim from vc), (select maryam from vc))
   and starts_at < now() + interval '2 hours' and ends_at > now() - interval '2 hours';
update public.class_sessions set starts_at = now() + interval '5 minutes', ends_at = now() + interval '35 minutes'
 where id in ((select aisha from vc), (select ibrahim from vc));
grant select on vc to authenticated;

-- Defaults after the migration: Google Meet only.
do $$ begin
  assert public.video_options() = '{"meet_enabled": true, "livekit_enabled": false, "default": "google_meet"}'::jsonb,
         'Google Meet only by default';
  assert private.video_provider() = 'google_meet', 'old callers get the default';
  assert not exists (select 1 from public.app_settings where key = 'video_provider'), 'old setting migrated away';
  assert not has_function_privilege('anon', 'public.admin_set_video_options(boolean, boolean, text)', 'execute'), 'anon can''t set';
  assert not has_function_privilege('anon', 'public.video_options()', 'execute'), 'anon can''t read';
  assert not has_function_privilege('anon', 'public.start_in_app_class(uuid)', 'execute'), 'anon can''t start';
  assert has_function_privilege('authenticated', 'public.start_in_app_class(uuid)', 'execute'), 'signed in can call';
  assert has_column_privilege('authenticated', 'public.class_sessions', 'video_provider', 'select'), 'column granted';
  assert not has_column_privilege('authenticated', 'public.class_sessions', 'meet_url', 'select'), 'meet_url still hidden';
end $$;

set local role authenticated;

-- ================================================================ settings
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert public.admin_set_video_options(false, true, 'livekit') ->> 'default' = 'livekit', 'in-app only';
  assert not (public.video_options() ->> 'meet_enabled')::boolean, 'Meet off';
  assert public.admin_set_video_options(true, true, 'livekit') ->> 'default' = 'livekit', 'both, in-app default';
  assert public.admin_set_video_options(true, false, null) ->> 'default' = 'google_meet', 'Meet only, default filled in';
  assert public.admin_set_video_options(true, true, 'google_meet') = '{"meet_enabled": true, "livekit_enabled": true, "default": "google_meet"}'::jsonb,
         'both, Meet default';
  begin
    perform public.admin_set_video_options(false, false, 'google_meet');
    raise exception 'FAIL: switched both off';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_set_video_options(true, false, 'livekit');
    raise exception 'FAIL: default is switched off (in-app)';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_set_video_options(false, true, 'google_meet');
    raise exception 'FAIL: default is switched off (Meet)';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_set_video_options(true, true, 'zoom');
    raise exception 'FAIL: unknown default';
  exception when invalid_parameter_value then null; end;
  assert public.video_options() ->> 'default' = 'google_meet' and (public.video_options() ->> 'livekit_enabled')::boolean,
         'refused calls changed nothing';
end $$;

-- Direct writes (the Admin may write app_settings) are checked too.
set constraints app_settings_video_check immediate;
do $$ begin
  begin
    update public.app_settings set value = 'false' where key in ('video_meet_enabled', 'video_livekit_enabled');
    raise exception 'FAIL: both switched off by a direct write';
  exception when invalid_parameter_value then null; end;
  begin
    update public.app_settings set value = 'false' where key = 'video_meet_enabled';
    raise exception 'FAIL: the default switched off by a direct write';
  exception when invalid_parameter_value then null; end;
  begin
    delete from public.app_settings where key = 'video_default';
    raise exception 'FAIL: deleted a video setting';
  exception when invalid_parameter_value then null; end;
end $$;
set constraints app_settings_video_check deferred;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator (office)
do $$ begin
  assert public.admin_set_video_options(true, true, 'google_meet') ->> 'default' = 'google_meet', 'the office can set it';
end $$;

do $$
declare who uuid;
begin
  foreach who in array array['d0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000012',
                             'd0000000-0000-4000-8000-0000000000a0', 'd0000000-0000-4000-8000-0000000000a1',
                             'd0000000-0000-4000-8000-0000000000e1']::uuid[] loop
    perform set_config('request.jwt.claim.sub', who::text, true);
    begin
      perform public.admin_set_video_options(true, true, 'livekit');
      raise exception 'FAIL: % changed the video options', who;
    exception when insufficient_privilege then null; end;
    update public.app_settings set value = 'false' where key = 'video_meet_enabled';
    if found then raise exception 'FAIL: % wrote a video setting directly', who; end if;
    assert (public.video_options() ->> 'meet_enabled')::boolean, 'everyone signed in reads the options';
  end loop;
end $$;

-- ================================================================ both on: one class on Meet, one in the app
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima (Ibrahim's parent)
do $$ begin
  assert (select provider from public.class_join_info((select ibrahim from vc))) = 'google_meet', 'not started: the default';
  begin
    perform public.start_in_app_class((select ibrahim from vc));
    raise exception 'FAIL: a parent started a class';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true); -- Ustadh Bilal (Ibrahim's Teacher)
do $$ begin
  begin
    perform public.start_in_app_class((select ibrahim from vc));
    raise exception 'FAIL: the Teacher started a class';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (Aisha's QC)
do $$ begin
  begin
    perform public.start_in_app_class((select ibrahim from vc));
    raise exception 'FAIL: another team''s QC started a class';
  exception when insufficient_privilege then null; end;
  assert public.set_class_link((select aisha from vc), 'meet.google.com/abc-defg-hij') = 'https://meet.google.com/abc-defg-hij',
         'Aisha''s class on Google Meet';
  begin
    perform public.start_in_app_class((select maryam from vc));
    raise exception 'FAIL: started an in-app class hours early';
  exception when invalid_parameter_value then null; end;
  assert (select video_provider from public.class_sessions where id = (select aisha from vc)) = 'google_meet', 'stamped Meet';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000022', true); -- Usman (Ibrahim's QC)
do $$ begin
  perform public.start_in_app_class((select ibrahim from vc));
  assert (select video_provider from public.class_sessions where id = (select ibrahim from vc)) = 'livekit', 'stamped in-app';
  assert (select status from public.class_sessions where id = (select ibrahim from vc)) = 'live', 'in-app class is live';
  assert (select started from public.class_join_info((select ibrahim from vc))), 'QC sees it started';
  -- No direct writes to the class's provider.
  update public.class_sessions set video_provider = 'google_meet' where id = (select ibrahim from vc);
  if found then raise exception 'FAIL: the QC changed a class''s provider directly'; end if;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed (Aisha's parent)
do $$
declare a record;
begin
  select * into a from public.class_join_info((select aisha from vc));
  assert a.provider = 'google_meet' and a.can_join and a.started and a.meet_url = 'https://meet.google.com/abc-defg-hij',
         'Aisha''s class: join on Meet';
  -- livekit-token refuses a class whose provider is not livekit.
  assert a.provider <> 'livekit', 'no LiveKit token for Aisha''s Meet class';
  assert (select provider from public.class_join_info((select maryam from vc))) = 'google_meet', 'Maryam''s: the default';
  assert not (select can_join from public.class_join_info((select maryam from vc))), 'Maryam''s class is hours away';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima (Ibrahim's parent)
do $$
declare y record;
begin
  select * into y from public.class_join_info((select ibrahim from vc));
  assert y.provider = 'livekit' and y.can_join and y.started and y.meet_url is null, 'Ibrahim''s class: join in the app';
  assert (select video_provider from public.class_sessions where id = (select ibrahim from vc)) = 'livekit', 'family reads the column';
  assert exists (select 1 from public.notifications where kind = 'class_link' and body like '%class room in the app%'),
         'parent told the in-app class started';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b1', true); -- Ibrahim (learner)
do $$ begin
  assert (select provider from public.class_join_info((select ibrahim from vc))) = 'livekit', 'learner joins in the app';
  assert (select can_join from public.class_join_info((select ibrahim from vc))), 'learner can join';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$ begin
  assert (select provider from public.class_join_info((select aisha from vc))) = 'google_meet', 'Teacher: Aisha on Meet';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true); -- Ustadh Bilal
do $$ begin
  assert (select provider from public.class_join_info((select ibrahim from vc))) = 'livekit', 'Teacher: Ibrahim in the app';
end $$;

-- The office's class monitor: an in-app class counts as started without a
-- Meet link (B-067 follow-up), a Meet class by its link, Maryam's not yet.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia (Coordinator)
do $$
declare m record;
begin
  select * into m from public.class_monitor(now() - interval '1 day', now() + interval '2 days') where session_id = (select ibrahim from vc);
  assert m.provider = 'livekit' and m.started and m.meet_url is null and m.started_at is not null,
         'monitor: Ibrahim''s in-app class has started';
  select * into m from public.class_monitor(now() - interval '1 day', now() + interval '2 days') where session_id = (select aisha from vc);
  assert m.provider = 'google_meet' and m.started and m.started_at = m.meet_url_set_at, 'monitor: Aisha''s Meet class has started';
  -- A week ahead: on a Friday evening Maryam's next class is on Monday.
  select * into m from public.class_monitor(now() - interval '1 day', now() + interval '8 days') where session_id = (select maryam from vc);
  assert m.session_id is not null and not m.started and m.started_at is null, 'monitor: Maryam''s class not started';
end $$;
-- Nobody but the office reads the in-app start time directly.
do $$ begin
  assert not has_column_privilege('authenticated', 'public.class_sessions', 'in_app_started_at', 'select'),
         'in_app_started_at is not granted';
end $$;

-- In-app class started early: Join opens as soon as the QC starts it.
reset role;
update public.class_sessions set starts_at = now() + interval '25 minutes', ends_at = now() + interval '55 minutes'
 where id = (select ibrahim from vc);
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima
do $$ begin
  assert (select can_join from public.class_join_info((select ibrahim from vc))), 'started in the app: can join early';
end $$;

-- ================================================================ default changes and switching off
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.admin_set_video_options(true, true, 'livekit');
  assert (select provider from public.class_join_info((select maryam from vc))) = 'livekit', 'unstarted class follows the default';
  assert (select provider from public.class_join_info((select aisha from vc))) = 'google_meet', 'started class keeps its way';

  -- Meet off: Aisha's class falls back to in-app; no Meet link given out.
  perform public.admin_set_video_options(false, true, 'livekit');
  assert (select provider from public.class_join_info((select aisha from vc))) = 'livekit', 'Meet off: falls back';
  assert (select meet_url from public.class_join_info((select aisha from vc))) is null, 'no Meet link while Meet is off';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana
do $$ begin
  begin
    perform public.set_class_link((select aisha from vc), 'https://meet.google.com/abc-defg-hij');
    raise exception 'FAIL: set a Meet link while Meet is off';
  exception when invalid_parameter_value then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  -- In-app off: Ibrahim's class falls back to Meet (and the token is refused).
  perform public.admin_set_video_options(true, false, 'google_meet');
  assert (select provider from public.class_join_info((select ibrahim from vc))) = 'google_meet', 'in-app off: falls back';
  assert (select provider from public.class_join_info((select aisha from vc))) = 'google_meet', 'Aisha back on Meet';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana
do $$ begin
  begin
    perform public.start_in_app_class((select aisha from vc));
    raise exception 'FAIL: started in the app while in-app video is off';
  exception when invalid_parameter_value then null; end;
end $$;

-- ================================================================ automatic absences: in-app classes only
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.admin_set_video_options(true, true, 'google_meet');
end $$;
reset role;
update public.class_sessions set starts_at = now() - interval '25 minutes', ends_at = now() + interval '5 minutes'
 where id in ((select aisha from vc), (select ibrahim from vc));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.mark_no_shows();
  assert (select count(*) from public.attendance where session_id = (select ibrahim from vc) and mark = 'absent') = 3,
         'in-app class: no-shows marked';
  assert not exists (select 1 from public.attendance where session_id = (select aisha from vc)),
         'Meet class: left to the QC';
end $$;

-- QC scorecard: Ibrahim's in-app class counts as started. Without the
-- in-app start, the class (25 minutes in, still running) is a late start, as
-- the class monitor shows it (B-163); "not started" is for classes that ended.
reset role;
update public.class_sessions set in_app_started_at = starts_at + interval '1 minute' where id = (select ibrahim from vc);
set local role authenticated;
create temp table sc_before as
select started_on_time, started_late, not_started from public.qc_scorecard(current_date - 1, current_date + 1) where team_name = 'Team Bilal';
reset role;
update public.class_sessions set in_app_started_at = null where id = (select ibrahim from vc);
set local role authenticated;
do $$ begin
  assert (select started_on_time from public.qc_scorecard(current_date - 1, current_date + 1) where team_name = 'Team Bilal')
         = (select started_on_time from sc_before) - 1, 'scorecard counts the in-app start';
  assert (select started_late from public.qc_scorecard(current_date - 1, current_date + 1) where team_name = 'Team Bilal')
         = (select started_late from sc_before) + 1, 'a running class not started is a late start';
  assert (select not_started from public.qc_scorecard(current_date - 1, current_date + 1) where team_name = 'Team Bilal')
         = (select not_started from sc_before), 'a running class is not "not started"';
end $$;

reset role;
select ' VIDEO CHECKS PASSED';
rollback;
