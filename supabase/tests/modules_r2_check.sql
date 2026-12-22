-- Checks the QA verify round 2 fixes (docs/team/qa_verify_r2.md) beyond
-- what qa_verify_r2_probe.sql already probes. Runs on top of
-- supabase/demo_people.sql, in a transaction that rolls back.
--   * one switch per scholar feature: Settings, Scholars and Modules agree;
--   * companion sections are modules whose switch for everyone is their
--     companion_*_enabled setting; person settings narrow them;
--   * module_on_for() is for Edge Functions (service_role) only;
--   * a scholar with Calls off has no free slots; with Answer questions off
--     is not given questions;
--   * QA-R2-06: switching a scholar off hands questions back to the queue,
--     cancels their calls and tells the caller and the Admin;
--   * QA-R2-07: scholar calls follow per-person video settings;
--   * QA-R2-13: a caller deleting their account tells the scholar and frees
--     the slot; QA-R2-14: cancel notices use each person's time zone.
begin;

create temp table r2_ids (k text primary key, v uuid);
create temp table r2_slots (n int, starts_at timestamptz);
grant all on r2_ids, r2_slots to public;

-- Ahmed reads times in New York.
update public.profiles set timezone = 'America/New_York' where id = 'd0000000-0000-4000-8000-0000000000a0';

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
insert into r2_slots
select row_number() over (order by starts_at), starts_at
from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now() + interval '1 day', now() + interval '3 days');

-- ---------------------------------------------------------------- scholars: one switch per feature
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.admin_set_scholar_settings(false, true, true, 72, 12, '{"GBP": 0}');
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true);
  assert not (public.my_modules() ->> 'ask_scholar')::boolean, 'Settings, Scholars off: the module is off';
  assert (public.my_modules() ->> 'book_scholar')::boolean, 'book still on';
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
  perform public.admin_set_module('ask_scholar', 'global', null, null, true);
  assert (public.scholar_settings() ->> 'ask_enabled')::boolean, 'Modules, everyone on: Settings, Scholars says on';
  perform public.admin_set_module('ask_scholar', 'role', 'parent', null, false);
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
  begin
    perform public.ask_scholar('salah', 'r2: parents off', false, false, false, false);
    raise exception 'FAIL: a parent asked with Ask a scholar off for parents';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true);
  perform public.ask_scholar('salah', 'r2: readers still on', false, false, false, true);
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
  perform public.admin_clear_module_override('ask_scholar', 'role', 'parent', null);
end $$;

-- ---------------------------------------------------------------- companion sections are modules
do $$ begin
  assert (select gate from public.modules where key = 'companion_zakat') = 'companion_zakat_enabled', 'zakat gate';
  assert (select count(*) from public.modules where key like 'companion\_%') = 7, 'seven companion modules';
  perform public.admin_set_module('companion_zakat', 'global', null, null, true);
  assert (select value from public.app_settings where key = 'companion_zakat_enabled') = 'true'::jsonb, 'everyone switch is the setting';
  assert (public.companion_settings() ->> 'companion_zakat_enabled')::boolean, 'guests see it on';
  perform public.admin_set_module('companion_prayer', 'person', null, 'd0000000-0000-4000-8000-0000000000e1', false);
  begin
    perform public.admin_set_module('companion_guest', 'role', 'reader', null, false);
    raise exception 'FAIL: the guest module has no roles';
  exception when invalid_parameter_value then null; end;
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true);
  assert not (public.my_modules() ->> 'companion_prayer')::boolean, 'prayer off for this reader';
  assert (public.my_modules() ->> 'companion_zakat')::boolean, 'zakat on for this reader';
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
  assert (public.my_modules() ->> 'companion_prayer')::boolean, 'prayer still on for a parent';
end $$;

-- ---------------------------------------------------------------- module_on_for: service_role only
do $$ begin
  begin
    perform public.module_on_for('d0000000-0000-4000-8000-0000000000a0', 'parent_learner_logins');
    raise exception 'FAIL: a signed-in person called module_on_for';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role service_role;
do $$ begin
  assert public.module_on_for('d0000000-0000-4000-8000-0000000000a0', 'parent_learner_logins'), 'on by default';
end $$;
reset role;
set local role authenticated;

-- ---------------------------------------------------------------- QA-R2-14: cancel notice in each zone
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
insert into r2_ids values ('c1', public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1',
  (select starts_at from r2_slots where n = 2), 'r2 zone', null, false, false));
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true);
select public.cancel_scholar_call((select v from r2_ids where k = 'c1'), 'r2');
reset role;
do $$
declare v_body text := (select body from public.notifications
                         where user_id = 'd0000000-0000-4000-8000-0000000000a0' and title = 'Call cancelled'
                         order by created_at desc limit 1);
begin
  assert v_body like '%America/New York time%', 'the caller reads New York time: ' || coalesce(v_body, 'none');
  assert v_body like '%' || to_char((select starts_at from r2_slots where n = 2) at time zone 'America/New_York', 'HH24:MI') || '%',
    'with the New York clock time';
  assert v_body not like '%UTC%', 'not UTC';
end $$;
set local role authenticated;

-- ---------------------------------------------------------------- QA-R2-07: calls follow per-person video
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_set_video_options(true, true, 'google_meet');
select public.admin_set_module('video_meet', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
insert into r2_ids values ('c2', public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1',
  (select starts_at from r2_slots where n = 3), 'r2 video', null, false, false));
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true);
do $$
declare r record;
begin
  select * into r from public.scholar_calls_list(now(), now() + interval '5 days') where id = (select v from r2_ids where k = 'c2');
  assert r.provider = 'livekit', 'Meet off for the caller: the call runs in the app';
  assert not r.meet_on and r.in_app_on, 'only in-app offered to the scholar';
  begin
    perform public.set_scholar_call_link((select v from r2_ids where k = 'c2'), 'https://meet.google.com/abc-defg-hij');
    raise exception 'FAIL: a Meet link for a caller with Meet off';
  exception when invalid_parameter_value then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_clear_module_override('video_meet', 'person', null, 'd0000000-0000-4000-8000-0000000000a0');
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true);
do $$ begin
  assert (select meet_on from public.scholar_calls_list(now(), now() + interval '5 days') where id = (select v from r2_ids where k = 'c2')),
    'Meet back for the caller';
end $$;

-- ---------------------------------------------------------------- scholar modules for the scholar
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_set_module('scholar_calls', 'person', null, 'd0000000-0000-4000-8000-0000000000d1', false);
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ begin
  assert not exists (select 1 from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now(), now() + interval '3 days')),
    'Calls off: no free slots';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_clear_module_override('scholar_calls', 'person', null, 'd0000000-0000-4000-8000-0000000000d1');
select public.admin_set_module('scholar_questions', 'person', null, 'd0000000-0000-4000-8000-0000000000d1', false);
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
insert into r2_ids values ('q1', public.ask_scholar('family', 'r2: to be assigned', false, false, false, false));
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ begin
  begin
    perform public.assign_scholar_question((select v from r2_ids where k = 'q1'), 'd0000000-0000-4000-8000-0000000000d1');
    raise exception 'FAIL: a question given to a scholar with Answer questions off';
  exception when invalid_parameter_value then null; end;
  perform public.admin_clear_module_override('scholar_questions', 'person', null, 'd0000000-0000-4000-8000-0000000000d1');
  perform public.assign_scholar_question((select v from r2_ids where k = 'q1'), 'd0000000-0000-4000-8000-0000000000d1');
end $$;

-- ---------------------------------------------------------------- QA-R2-06: switching a scholar off
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
insert into r2_ids values ('c3', public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1',
  (select starts_at from r2_slots where n = 5), 'r2 handover', null, false, false));
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_save_scholar('d0000000-0000-4000-8000-0000000000d1', false, null, null);
reset role;
do $$ begin
  assert (select status = 'open' and scholar_id is null from public.scholar_questions where id = (select v from r2_ids where k = 'q1')),
    'the question is back in the queue';
  assert (select status from public.scholar_bookings where id = (select v from r2_ids where k = 'c3')) = 'cancelled', 'the call is cancelled';
  assert exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000a0'
                   and body like '%America/New York time%' and body like '%no longer available%'), 'the caller is told, in their time';
  assert exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000ad'
                   and title = 'A scholar was switched off'), 'the Admin is told';
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true);
do $$ begin
  assert not exists (select 1 from public.scholar_calls_list(now() - interval '1 day', now() + interval '30 days')), 'no calls for a switched-off scholar';
  begin
    perform public.cancel_scholar_call((select v from r2_ids where k = 'c2'), 'r2');
    raise exception 'FAIL: a switched-off scholar cancelled a call';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_save_scholar('d0000000-0000-4000-8000-0000000000d1', true, null, null);

-- ---------------------------------------------------------------- QA-R2-13: the caller deletes their account
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- reader Hamza
insert into r2_ids values ('c4', public.book_scholar_call('d0000000-0000-4000-8000-0000000000d1',
  (select starts_at from r2_slots where n = 7), 'r2 deleted', null, false, true));
reset role;
delete from auth.users where id = 'd0000000-0000-4000-8000-0000000000e1';
do $$ begin
  assert not exists (select 1 from public.scholar_bookings where id = (select v from r2_ids where k = 'c4')), 'the booking went';
  assert exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000d1'
                   and body like '%deleted their account%Europe/London time%free again%'), 'the scholar is told, in their time';
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ begin
  assert exists (select 1 from public.scholar_open_slots('d0000000-0000-4000-8000-0000000000d1', now(), now() + interval '5 days')
                 where starts_at = (select starts_at from r2_slots where n = 7)), 'the slot is free again';
end $$;

reset role;
select 'MODULES R2 CHECKS PASSED' as result;
rollback;
