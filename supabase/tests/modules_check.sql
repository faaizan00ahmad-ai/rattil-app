-- Checks B-068: Modules & permissions. Runs on top of supabase/demo_people.sql
-- and supabase/demo_donations.sql (docs/team/db_checks.sh and CI), in a
-- transaction that rolls back.
--   * catalogue seeded, scholar entries present (roles as text);
--   * resolution: person beats role beats global beats the default;
--   * locked modules can't be changed; only the Admin changes settings (the
--     Coordinator reads); direct writes to both tables are refused; audited;
--   * representative RPCs refuse with 42501 when their module is off for the
--     caller and work when it is back on: cancel_class, raise_complaint,
--     chat, set_homework_done, accept_class, save_lesson_log, reader
--     bookmarks, start_donation;
--   * gated modules: the global switch is the old app_settings switch, with
--     its old rules (content review; one video way on);
--   * video per family: Ahmed's family on in-app video only while everyone
--     else uses Google Meet; class_video_options, start_in_app_class,
--     set_class_link and class_join_info follow;
--   * class reminders and push tokens skipped quietly when off.
--   psql -v ON_ERROR_STOP=1 -d ci -f supabase/tests/modules_check.sql
begin;

-- Fixtures (database owner). Aisha (Khan family, Team Amina) and Ibrahim
-- (Rahman family, Team Bilal): next classes moved to start in 5 minutes.
create temp table mc as
select (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' and cs.status = 'scheduled' and cs.starts_at > now() + interval '1 hour'
         order by cs.starts_at limit 1) as aisha,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005b1' and cs.status = 'scheduled' and cs.starts_at > now() + interval '1 hour'
         order by cs.starts_at limit 1) as ibrahim,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a2' and cs.status = 'scheduled' and cs.starts_at > now() + interval '1 day'
         order by cs.starts_at limit 1) as yusuf_later,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a2' and cs.status = 'scheduled' and cs.starts_at > now() + interval '2 days'
           -- Never the same class as yusuf_later (a weekend gap can make the two picks meet).
           and cs.starts_at > (select c2.starts_at from public.class_sessions c2 join public.enrollments e2 on e2.id = c2.enrollment_id
                                where e2.student_id = 'd0000000-0000-4000-8000-0000000005a2' and c2.status = 'scheduled'
                                  and c2.starts_at > now() + interval '1 day' order by c2.starts_at limit 1)
         order by cs.starts_at limit 1) as yusuf_later2;
do $$ begin
  assert (select aisha from mc) is not null and (select ibrahim from mc) is not null
     and (select yusuf_later from mc) is not null and (select yusuf_later2 from mc) is not null, 'demo classes exist';
end $$;
delete from public.class_sessions
 where team_id in ('d0000000-0000-4000-8000-0000000000f1', 'd0000000-0000-4000-8000-0000000000f2')
   and id not in ((select aisha from mc), (select ibrahim from mc), (select yusuf_later from mc), (select yusuf_later2 from mc))
   and starts_at < now() + interval '2 hours' and ends_at > now() - interval '2 hours';
update public.class_sessions set starts_at = now() + interval '5 minutes', ends_at = now() + interval '35 minutes'
 where id in ((select aisha from mc), (select ibrahim from mc));
-- Homework on Aisha's class (for "I've done it").
insert into public.lesson_logs (session_id, course, lesson, homework)
values ((select aisha from mc), 'noorani_qaida', 'Lesson 1', 'Read page 3 twice');
grant select on mc to authenticated;

-- ================================================================ catalogue and grants
do $$ begin
  assert (select count(*) from public.modules) >= 50, 'catalogue seeded';
  assert (select locked from public.modules where key = 'sign_in'), 'sign in is locked';
  assert (select 'scholar' = any (roles) from public.modules where key = 'ask_scholar'), 'scholar modules use text roles';
  assert exists (select 1 from public.modules where key = 'qa_library') and exists (select 1 from public.modules where key = 'book_scholar'),
         'scholar catalogue entries';
  assert (select gate from public.modules where key = 'video_livekit') = 'video_livekit_enabled', 'video gate';
  assert (select relrowsecurity from pg_class where oid = 'public.modules'::regclass), 'RLS on modules';
  assert (select relrowsecurity from pg_class where oid = 'public.module_settings'::regclass), 'RLS on module_settings';
  assert not has_function_privilege('anon', 'public.my_modules()', 'execute'), 'anon: my_modules';
  assert not has_function_privilege('anon', 'public.admin_set_module(text, text, text, uuid, boolean)', 'execute'), 'anon: set';
  assert not has_function_privilege('anon', 'public.admin_clear_module_override(text, text, text, uuid)', 'execute'), 'anon: clear';
  assert not has_function_privilege('anon', 'public.person_modules(uuid)', 'execute'), 'anon: person';
  assert not has_function_privilege('anon', 'public.class_video_options(uuid)', 'execute'), 'anon: class video';
  assert has_function_privilege('authenticated', 'public.admin_set_module(text, text, text, uuid, boolean)', 'execute'), 'signed in calls';
  assert not has_function_privilege('authenticated', 'private.module_on(uuid, text)', 'execute'), 'private helper not callable';
end $$;

set local role authenticated;

-- ================================================================ who may change
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed (parent)
do $$ begin
  assert (public.my_modules() ->> 'parent_messages')::boolean, 'everything on by default';
  begin
    perform public.admin_set_module('parent_messages', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', true);
    raise exception 'FAIL: a parent changed a module';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.module_settings (module_key, scope, enabled) values ('parent_messages', 'global', false);
    raise exception 'FAIL: direct insert into module_settings';
  exception when insufficient_privilege then null; end;
  begin
    update public.modules set locked = false where key = 'sign_in';
    raise exception 'FAIL: direct update of the catalogue';
  exception when insufficient_privilege then null; end;
  begin
    perform public.module_people();
    raise exception 'FAIL: a parent listed people';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia (Coordinator)
do $$ begin
  begin
    perform public.admin_set_module('parent_messages', 'role', 'parent', null, false);
    raise exception 'FAIL: the Coordinator changed a module';
  exception when insufficient_privilege then null; end;
  assert (select count(*) from public.module_people()) >= 14, 'the Coordinator lists people';
  assert (select count(*) from public.person_modules('d0000000-0000-4000-8000-0000000000a0')) > 5, 'the Coordinator reads a person';
end $$;

-- ================================================================ resolution order
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  begin
    perform public.admin_set_module('sign_in', 'global', null, null, false);
    raise exception 'FAIL: a locked module was turned off';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_set_module('account_privacy', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
    raise exception 'FAIL: a locked module was turned off for a person';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_set_module('parent_messages', 'role', 'teacher', null, false);
    raise exception 'FAIL: set for a role the module does not apply to';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_set_module('parent_messages', 'person', null, 'd0000000-0000-4000-8000-000000000011', false);
    raise exception 'FAIL: set a parent module for a Teacher';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.admin_set_module('no_such_module', 'global', null, null, false);
    raise exception 'FAIL: unknown module';
  exception when invalid_parameter_value then null; end;

  -- global off -> role on -> person off; each layer beats the one under it.
  perform public.admin_set_module('learner_messages', 'global', null, null, false);
  assert not (select enabled from public.person_modules('d0000000-0000-4000-8000-0000000000a1') where module_key = 'learner_messages'), 'global off';
  perform public.admin_set_module('learner_messages', 'role', 'learner', null, true);
  assert (select enabled from public.person_modules('d0000000-0000-4000-8000-0000000000a1') where module_key = 'learner_messages'), 'role beats global';
  perform public.admin_set_module('learner_messages', 'person', null, 'd0000000-0000-4000-8000-0000000000a1', false);
  assert not (select enabled from public.person_modules('d0000000-0000-4000-8000-0000000000a1') where module_key = 'learner_messages'), 'person beats role';
  assert (select enabled from public.person_modules('d0000000-0000-4000-8000-0000000000a2') where module_key = 'learner_messages'), 'other learners follow the role';
  assert (select source from public.person_modules('d0000000-0000-4000-8000-0000000000a1') where module_key = 'learner_messages') = 'person',
         'source: person';
  assert (select source from public.person_modules('d0000000-0000-4000-8000-0000000000a2') where module_key = 'learner_messages') = 'role',
         'source: role';
  perform public.admin_clear_module_override('learner_messages', 'person', null, 'd0000000-0000-4000-8000-0000000000a1');
  perform public.admin_clear_module_override('learner_messages', 'role', 'learner', null);
  assert not (select enabled from public.person_modules('d0000000-0000-4000-8000-0000000000a1') where module_key = 'learner_messages'), 'back to global off';
  perform public.admin_clear_module_override('learner_messages', 'global', null, null);
  assert (select enabled from public.person_modules('d0000000-0000-4000-8000-0000000000a1') where module_key = 'learner_messages'), 'back to the default';
  assert (select source from public.person_modules('d0000000-0000-4000-8000-0000000000a1') where module_key = 'learner_messages') = 'default',
         'source: default';
  assert (select count(*) from public.audit_log where table_name = 'module_settings') >= 6, 'changes are audited';
  assert (select source from public.person_modules('d0000000-0000-4000-8000-0000000000a1') where module_key = 'sign_in') = 'locked',
         'source: locked';
end $$;

-- ================================================================ RPCs refuse when off, work when on
-- Turn off, for Ahmed only: cancel, complaints, messages. For Aisha: homework.
-- For Ustadha Amina: accept and remarks.
do $$ begin
  perform public.admin_set_module('parent_cancel_class', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
  perform public.admin_set_module('parent_complaints', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
  perform public.admin_set_module('parent_messages', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
  perform public.admin_set_module('learner_homework', 'person', null, 'd0000000-0000-4000-8000-0000000000a1', false);
  perform public.admin_set_module('teacher_accept', 'person', null, 'd0000000-0000-4000-8000-000000000011', false);
  perform public.admin_set_module('teacher_remarks', 'role', 'teacher', null, false);
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$
declare v_thread uuid;
begin
  assert not (public.my_modules() ->> 'parent_cancel_class')::boolean, 'my_modules shows it off';
  begin
    perform public.cancel_class((select yusuf_later from mc), 'travel');
    raise exception 'FAIL: cancelled a class with the module off';
  exception when insufficient_privilege then null; end;
  begin
    perform public.raise_complaint('d0000000-0000-4000-8000-0000000005a1', 'The class started late', null, 'timing');
    raise exception 'FAIL: complained with the module off';
  exception when insufficient_privilege then null; end;
  v_thread := public.open_chat('d0000000-0000-4000-8000-0000000005a1');
  begin
    insert into public.chat_messages (thread_id, sender_id, body) values (v_thread, auth.uid(), 'Salam');
    raise exception 'FAIL: sent a message with the module off';
  exception when insufficient_privilege then null; end;
  -- Ahmed may still mark his child's homework (a learner module).
  assert public.set_homework_done((select aisha from mc), true) is not null, 'the parent marks homework';
  perform public.set_homework_done((select aisha from mc), false);
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a1', true); -- Aisha
do $$ begin
  begin
    perform public.set_homework_done((select aisha from mc), true);
    raise exception 'FAIL: homework done with the module off';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$ begin
  begin
    perform public.accept_class((select aisha from mc));
    raise exception 'FAIL: accepted a class with the module off';
  exception when insufficient_privilege then null; end;
  begin
    perform public.save_lesson_log((select aisha from mc), 'Lesson 2', '1', '7', 'None', 'Revise', 'Draft');
    raise exception 'FAIL: wrote remarks with the module off for Teachers';
  exception when insufficient_privilege then null; end;
end $$;

-- The office acting for the family is not blocked by a family module.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia
do $$ begin
  assert public.cancel_class((select yusuf_later from mc), 'Cancelled by the office') is not null,
         'the office cancels a class for the family';
end $$;

-- Back on: everything works again.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.admin_set_module('parent_cancel_class', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', true);
  perform public.admin_clear_module_override('parent_complaints', 'person', null, 'd0000000-0000-4000-8000-0000000000a0');
  perform public.admin_clear_module_override('parent_messages', 'person', null, 'd0000000-0000-4000-8000-0000000000a0');
  perform public.admin_clear_module_override('learner_homework', 'person', null, 'd0000000-0000-4000-8000-0000000000a1');
  perform public.admin_clear_module_override('teacher_accept', 'person', null, 'd0000000-0000-4000-8000-000000000011');
  -- Remarks: off for Teachers, on for Ustadha Amina (person beats role).
  perform public.admin_set_module('teacher_remarks', 'person', null, 'd0000000-0000-4000-8000-000000000011', true);
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$
declare v_thread uuid := public.open_chat('d0000000-0000-4000-8000-0000000005a1');
begin
  assert public.cancel_class((select yusuf_later2 from mc), 'travel') is not null, 'cancel works again';
  assert public.raise_complaint('d0000000-0000-4000-8000-0000000005a1', 'The class started late', null, 'timing') is not null,
         'complaint works again';
  insert into public.chat_messages (thread_id, sender_id, body) values (v_thread, auth.uid(), 'Salam');
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a1', true); -- Aisha
do $$ begin
  assert public.set_homework_done((select aisha from mc), true) is not null, 'homework works again';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$ begin
  assert public.accept_class((select aisha from mc)) is not null, 'accept works again';
  perform public.save_lesson_log((select aisha from mc), 'Lesson 2', '1', '7', 'None', 'Revise', 'Draft');
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true); -- Ustadh Bilal
do $$ begin
  begin
    perform public.save_lesson_log((select ibrahim from mc), 'Lesson 2', '1', '7', 'None', 'Revise', 'Draft');
    raise exception 'FAIL: another Teacher wrote remarks while Teachers have them off';
  exception when insufficient_privilege then null; end;
end $$;

-- ================================================================ gated modules: Read side, donations
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  -- The global switch is the Read side switch and keeps its rule.
  begin
    perform public.admin_set_module('read_quran', 'global', null, null, true);
    raise exception 'FAIL: Quran reading on without the content review';
  exception when raise_exception then null; end;
  perform public.set_content_review('Ustadha Amina');
  perform public.admin_set_module('read_quran', 'global', null, null, true);
  assert (select value #>> '{}' from public.app_settings where key = 'read_quran_enabled') = 'true', 'gate switched';
  assert not exists (select 1 from public.module_settings where module_key = 'read_quran' and scope = 'global'),
         'no separate global row for a gated module';
  perform public.admin_set_module('read_quran', 'person', null, 'd0000000-0000-4000-8000-0000000000e1', false);
  perform public.admin_set_module('donations', 'global', null, null, true);
  perform public.admin_set_module('donations', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
  begin
    perform public.admin_clear_module_override('donations', 'global', null, null);
    raise exception 'FAIL: cleared a gated global switch';
  exception when invalid_parameter_value then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza (reader)
do $$ begin
  assert not (public.my_modules() ->> 'read_quran')::boolean, 'Quran off for Hamza';
  assert (public.my_modules() ->> 'tasbeeh') = 'false', 'tasbeeh gate still off';
  begin
    insert into public.reader_bookmarks (user_id, surah, ayah) values (auth.uid(), 1, 1);
    raise exception 'FAIL: bookmark with Quran off for this reader';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  assert (public.my_modules() ->> 'read_quran')::boolean, 'Quran on for others';
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000007', 1000, 'GBP', false);
    raise exception 'FAIL: donated with donations off for this person';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.admin_clear_module_override('read_quran', 'person', null, 'd0000000-0000-4000-8000-0000000000e1');
  perform public.admin_clear_module_override('donations', 'person', null, 'd0000000-0000-4000-8000-0000000000a0');
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza
insert into public.reader_bookmarks (user_id, surah, ayah) values ('d0000000-0000-4000-8000-0000000000e1', 1, 1);
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  assert public.start_donation('fd000000-0000-4000-8000-000000000007', 1000, 'GBP', false) is not null, 'donation works again';
end $$;

-- ================================================================ video: one family on a different provider
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  -- Both ways on, Google Meet the default; the Khan family uses in-app video only.
  perform public.admin_set_module('video_livekit', 'global', null, null, true);
  assert (public.video_options() ->> 'livekit_enabled')::boolean, 'gate: in-app video on';
  perform public.admin_set_module('video_meet', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
  assert public.class_video_options((select aisha from mc))
         = '{"meet_enabled": false, "livekit_enabled": true, "default": "livekit"}'::jsonb, 'Khan class: in-app only';
  assert public.class_video_options((select ibrahim from mc))
         = '{"meet_enabled": true, "livekit_enabled": true, "default": "google_meet"}'::jsonb, 'Rahman class: both, Meet default';
  assert (select provider from public.class_join_info((select aisha from mc))) = 'livekit', 'Khan class runs in the app';
  assert (select provider from public.class_join_info((select ibrahim from mc))) = 'google_meet', 'Rahman class runs on Meet';
  -- Turning one way off keeps the other one on and moves the default.
  perform public.admin_set_module('video_meet', 'global', null, null, false);
  assert public.video_options() = '{"meet_enabled": false, "livekit_enabled": true, "default": "livekit"}'::jsonb, 'default moved';
  begin
    perform public.admin_set_module('video_livekit', 'global', null, null, false);
    raise exception 'FAIL: both video ways off';
  exception when invalid_parameter_value then null; end;
  perform public.admin_set_module('video_meet', 'global', null, null, true);
  perform public.admin_set_video_options(true, true, 'google_meet');
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC, Team Amina)
do $$ begin
  begin
    perform public.set_class_link((select aisha from mc), 'https://meet.google.com/abc-defg-hij');
    raise exception 'FAIL: Meet link set for a family on in-app video only';
  exception when invalid_parameter_value then null; end;
  perform public.start_in_app_class((select aisha from mc));
  assert (select provider from public.class_join_info((select aisha from mc))) = 'livekit', 'join info: in-app';
end $$;

-- A team on a different provider: Team Bilal's QC has in-app video off.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.admin_set_module('video_livekit', 'person', null, 'd0000000-0000-4000-8000-000000000022', false);
  assert public.class_video_options((select ibrahim from mc)) ->> 'livekit_enabled' = 'false', 'Team Bilal: no in-app video';
  -- The family's own setting comes first.
  perform public.admin_set_module('video_livekit', 'person', null, 'd0000000-0000-4000-8000-0000000000b0', true);
  assert public.class_video_options((select ibrahim from mc)) ->> 'livekit_enabled' = 'true', 'the family setting decides';
  perform public.admin_clear_module_override('video_livekit', 'person', null, 'd0000000-0000-4000-8000-0000000000b0');
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000022', true); -- Usman (QC, Team Bilal)
do $$ begin
  begin
    perform public.start_in_app_class((select ibrahim from mc));
    raise exception 'FAIL: in-app class started for a team with it off';
  exception when invalid_parameter_value then null; end;
  assert public.set_class_link((select ibrahim from mc), 'https://meet.google.com/abc-defg-hij') is not null, 'Meet still works';
end $$;

-- ================================================================ quiet skips
reset role;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
set local role authenticated;
do $$ begin
  perform public.admin_set_module('class_reminders', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
  perform public.admin_set_module('notifications_push', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
end $$;
reset role;
do $$ begin
  insert into public.notifications (user_id, kind, title, body)
  values ('d0000000-0000-4000-8000-0000000000a0', 'class_reminder', 'Class soon', 'In 15 minutes'),
         ('d0000000-0000-4000-8000-0000000000b0', 'class_reminder', 'Class soon', 'In 15 minutes');
  assert not exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000a0' and title = 'Class soon'),
         'no reminder for Ahmed';
  assert exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000b0' and title = 'Class soon'),
         'Fatima still gets hers';
  insert into public.device_tokens (token, user_id, platform) values ('tok-ahmed', 'd0000000-0000-4000-8000-0000000000a0', 'android');
  assert not exists (select 1 from public.device_tokens where token = 'tok-ahmed'), 'no push token kept for Ahmed';
end $$;

select ' MODULES CHECKS PASSED';
rollback;
