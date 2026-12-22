-- Round 1 items B-008 to B-012, on top of supabase/demo_people.sql, in a
-- transaction that rolls back.
--   B-008 the recording add-on is off and not charged until it is switched on;
--   B-009 a Meet room belongs to one family (60 days);
--   B-010 consents are stored, required, readable by the family and the
--         office only, withdrawable, and in "Copy my data";
--   B-011 a learner's gender and the Teacher and QC gender are required;
--   B-012 payroll flags classes marked present with no join record.
begin;

create temp table r1_ids (k text primary key, v uuid);
grant all on r1_ids to public;

-- Fixtures (as the owner).
-- Aisha asked for recordings; Ibrahim (Rahman family) has one class on
-- Sana's team, two days from now at 04:00 UTC (free for Team Amina).
update public.enrollments set recording_addon = true where id = 'd0000000-0000-4000-8000-000000000ea1';
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at)
values ('d0000000-0000-4000-8000-00000000c0b1', 'd0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f1',
        date_trunc('day', now()) + interval '2 days 4 hours', date_trunc('day', now()) + interval '2 days 4 hours 30 minutes');
-- An old Rahman class whose room was last used 61 days ago, and one 59 days ago.
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status, meet_url, meet_url_set_at)
values ('d0000000-0000-4000-8000-00000000c0b2', 'd0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f2',
        date_trunc('day', now()) - interval '61 days' + interval '3 hours', date_trunc('day', now()) - interval '61 days' + interval '3 hours 30 minutes',
        'done', 'https://meet.google.com/old-room-sixtyone', date_trunc('day', now()) - interval '61 days' + interval '3 hours'),
       ('d0000000-0000-4000-8000-00000000c0b3', 'd0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f2',
        date_trunc('day', now()) - interval '59 days' + interval '3 hours', date_trunc('day', now()) - interval '59 days' + interval '3 hours 30 minutes',
        'done', 'https://meet.google.com/old-room-fiftynine', date_trunc('day', now()) - interval '59 days' + interval '3 hours');
insert into r1_ids values
  ('aisha_next', (select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000ea1'
                    and starts_at > now() + interval '1 hour' and status = 'scheduled' order by starts_at limit 1)),
  ('aisha_next2', (select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000ea1'
                    and starts_at > now() + interval '1 hour' and status = 'scheduled' order by starts_at offset 1 limit 1)),
  ('yusuf_next', (select id from public.class_sessions where enrollment_id = 'd0000000-0000-4000-8000-000000000ea2'
                    and starts_at > now() + interval '1 hour' and status = 'scheduled' order by starts_at limit 1));
do $$ begin
  assert (select count(*) from r1_ids where v is null) = 0, 'fixture: upcoming Khan classes exist';
end $$;

-- ================================================================ B-008
do $$ begin
  assert (select value from public.app_settings where key = 'recordings_enabled') = 'false'::jsonb, 'recordings off by default';
  assert (select gate from public.modules where key = 'class_recordings') = 'recordings_enabled', 'module gate';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  assert (select sum(recording_cents) from public.quote_family('d0000000-0000-4000-8000-0000000000fa')) = 0,
    'B-008: recording not charged while off';
  assert not (public.my_modules() ->> 'class_recordings')::boolean, 'module off for the parent';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  perform public.admin_set_module('class_recordings', 'global', null, null, true);
  assert (select value from public.app_settings where key = 'recordings_enabled') = 'true'::jsonb, 'Admin switch is the setting';
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
  assert (select recording_cents from public.quote_family('d0000000-0000-4000-8000-0000000000fa') where student_name = 'Aisha') = 3000,
    'B-008: charged once switched on';
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
  perform public.admin_set_module('class_recordings', 'person', null, 'd0000000-0000-4000-8000-0000000000a0', false);
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
  assert (select sum(recording_cents) from public.quote_family('d0000000-0000-4000-8000-0000000000fa')) = 0,
    'B-008: off for this family, not charged';
  perform set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
  perform public.admin_clear_module_override('class_recordings', 'person', null, 'd0000000-0000-4000-8000-0000000000a0');
  perform public.admin_set_module('class_recordings', 'global', null, null, false);
end $$;
reset role;
do $$ begin
  -- The server (Stripe checkout, no user) sees the same price.
  assert (select sum(recording_cents) from public.quote_family('d0000000-0000-4000-8000-0000000000fa')) = 0, 'server price too';
end $$;

-- ================================================================ B-009
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana
do $$
declare x text := 'https://meet.google.com/khan-room-one';
begin
  perform public.set_class_link((select v from r1_ids where k = 'aisha_next'), x);
  assert public.last_class_link('d0000000-0000-4000-8000-00000000c0b1') is null, 'B-009: Ibrahim is not offered the Khan room';
  assert public.last_class_link((select v from r1_ids where k = 'yusuf_next')) = x, 'B-009: Yusuf (same family) is';
  begin
    perform public.set_class_link('d0000000-0000-4000-8000-00000000c0b1', x);
    raise exception 'FAIL: the Khan room was given to the Rahman family';
  exception when invalid_parameter_value then
    assert sqlerrm = 'This room belongs to another family. Make a new meeting.', 'B-009 message: ' || sqlerrm;
  end;
  -- Another family's room used 61 days ago is accepted; 59 days ago is not.
  perform public.set_class_link((select v from r1_ids where k = 'aisha_next2'), 'https://meet.google.com/old-room-sixtyone');
  begin
    perform public.set_class_link((select v from r1_ids where k = 'yusuf_next'), 'meet.google.com/old-room-fiftynine');
    raise exception 'FAIL: a room used by another family 59 days ago was accepted';
  exception when invalid_parameter_value then null;
  end;
  -- The same family can reuse its room.
  perform public.set_class_link((select v from r1_ids where k = 'yusuf_next'), x);
end $$;

-- ================================================================ B-010 and B-011
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$
declare
  v_learner jsonb := jsonb_build_object('full_name', 'Sara', 'category', 'child', 'age', 12, 'gender', 'female',
    'course', 'nazra', 'class_minutes', 30, 'teacher_gender', 'female', 'qc_gender', 'female');
  v_export jsonb;
begin
  -- The demo family's consents from sign-up (demo_people.sql).
  assert (select count(*) from public.consents) = 3, 'Ahmed reads his three learners'' consents';
  begin
    perform public.submit_onboarding('GB', 'Europe/London', '', jsonb_build_array(v_learner));
    raise exception 'FAIL: onboarding without consent';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.submit_onboarding('GB', 'Europe/London', '', jsonb_build_array(v_learner - 'gender'), '["data_processing"]');
    raise exception 'FAIL: B-011 a learner with no gender';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.submit_onboarding('GB', 'Europe/London', '', jsonb_build_array(v_learner - 'teacher_gender'), '["data_processing"]');
    raise exception 'FAIL: B-011 no Teacher gender chosen';
  exception when invalid_parameter_value then null;
  end;
  assert (select count(*) from public.students where full_name = 'Sara') = 0, 'nothing saved by the refused calls';

  perform public.submit_onboarding('GB', 'Europe/London', '', jsonb_build_array(v_learner, v_learner || '{"full_name": "Adam", "gender": "male"}'),
                                   '["data_processing"]', '1.0.0+1');
  assert (select count(*) from public.consents c join public.students s on s.id = c.student_id
          where s.full_name in ('Sara', 'Adam') and c.kind = 'data_processing'
            and c.given_by = auth.uid() and c.given_at is not null
            and c.policy_version = (select value #>> '{}' from public.app_settings where key = 'policy_version')
            and c.app_version = '1.0.0+1') = 2, 'B-010: one data-processing consent per learner, filled in';
  insert into r1_ids values ('sara', (select id from public.students where full_name = 'Sara'));

  -- Copy my data has them.
  v_export := public.export_my_data();
  assert (select count(*) from jsonb_array_elements(v_export -> 'consents') c
          where c ->> 'learner' in ('Sara', 'Adam') and c ->> 'policy_version' is not null and c ->> 'given_at' is not null) = 2,
    'B-010: Copy my data includes consents, with the version and date';

  -- No direct writes.
  begin
    insert into public.consents (student_id, family_id, kind, policy_version)
    values ((select v from r1_ids where k = 'sara'), 'd0000000-0000-4000-8000-0000000000fa', 'recording', 'x');
    raise exception 'FAIL: a parent inserted a consent directly';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.consents set withdrawn_at = now();
    raise exception 'FAIL: a parent updated a consent directly';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Recording consent: needed for the add-on, and withdrawing it turns the add-on off.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_set_module('class_recordings', 'global', null, null, true);
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima (the Khans are full)
do $$
declare v_learner jsonb := jsonb_build_object('full_name', 'Hana', 'category', 'child', 'age', 7, 'gender', 'female',
    'course', 'noorani_qaida', 'class_minutes', 30, 'teacher_gender', 'male', 'qc_gender', 'male', 'recording_addon', true);
begin
  begin
    perform public.submit_onboarding('GB', 'Europe/London', '', jsonb_build_array(v_learner), '["data_processing"]');
    raise exception 'FAIL: recording add-on without recording consent';
  exception when invalid_parameter_value then null;
  end;
  perform public.submit_onboarding('GB', 'Europe/London', '', jsonb_build_array(v_learner), '["data_processing", "recording"]', '1.0.0+1');
  assert (select e.recording_addon from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Hana'),
    'add-on saved while on';
  perform public.withdraw_consent((select c.id from public.consents c join public.students s on s.id = c.student_id
                                   where s.full_name = 'Hana' and c.kind = 'recording'));
  assert (select c.withdrawn_at is not null from public.consents c join public.students s on s.id = c.student_id
          where s.full_name = 'Hana' and c.kind = 'recording'), 'B-010: withdrawn_at set';
  assert not (select e.recording_addon from public.enrollments e join public.students s on s.id = e.student_id where s.full_name = 'Hana'),
    'B-010: withdrawing recording consent turns the add-on off';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_set_module('class_recordings', 'global', null, null, false);

-- Withdrawing data processing tells the Admin.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
select public.withdraw_consent((select c.id from public.consents c join public.students s on s.id = c.student_id
                                where s.full_name = 'Adam' and c.kind = 'data_processing'));

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima
do $$ begin
  assert (select count(*) from public.consents where family_id = 'd0000000-0000-4000-8000-0000000000fa') = 0,
    'B-010: another parent reads none of the Khan consents';
  assert (select count(*) from public.consents) = 4, 'only her own: Ibrahim, Zaid and Hana''s two';
  begin
    perform public.withdraw_consent((select v from r1_ids where k = 'sara'));
    raise exception 'FAIL: withdrew with a wrong id';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$ begin
  assert (select count(*) from public.consents) = 0, 'B-010: a Teacher reads none';
  begin
    perform public.consent_records();
    raise exception 'FAIL: a Teacher listed consents';
  exception when insufficient_privilege then null;
  end;
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert (select count(*) from public.consents) = 9, 'the office reads all';
  assert (select count(*) from public.consent_records() where learner in ('Sara', 'Adam', 'Hana')) = 4, 'Admin view lists them';
  assert (select count(*) from public.notifications where kind = 'consent_withdrawn') >= 1, 'the Admin is told of a withdrawal';
end $$;

-- ================================================================ B-012
reset role;
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status)
values ('d0000000-0000-4000-8000-00000000c0b4', 'd0000000-0000-4000-8000-000000000eb1', 'd0000000-0000-4000-8000-0000000000f2',
        date_trunc('month', now()) + interval '3 hours', date_trunc('month', now()) + interval '3 hours 30 minutes', 'done');
insert into public.attendance (session_id, attendee, mark, marked_by) values
  ('d0000000-0000-4000-8000-00000000c0b4', 'teacher', 'present', 'd0000000-0000-4000-8000-000000000022'),
  ('d0000000-0000-4000-8000-00000000c0b4', 'student', 'absent', 'd0000000-0000-4000-8000-000000000022');

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert exists (select 1 from public.attendance_evidence_flags(now()::date)
                 where session_id = 'd0000000-0000-4000-8000-00000000c0b4' and attendee = 'teacher' and person_name = 'Ustadh Bilal'),
    'B-012: present with no check-in and no Meet link is flagged';
  assert not exists (select 1 from public.attendance_evidence_flags(now()::date)
                     where session_id = 'd0000000-0000-4000-8000-00000000c0b4' and attendee = 'student'), 'absent is not flagged';
end $$;
reset role;
insert into public.class_checkins (session_id, user_id, role)
values ('d0000000-0000-4000-8000-00000000c0b4', 'd0000000-0000-4000-8000-000000000021', 'teacher');
set local role authenticated;
do $$ begin
  assert not exists (select 1 from public.attendance_evidence_flags(now()::date) where session_id = 'd0000000-0000-4000-8000-00000000c0b4'),
    'B-012: with a check-in it is not flagged';
end $$;
reset role;
delete from public.class_checkins where session_id = 'd0000000-0000-4000-8000-00000000c0b4';
-- The in-app room's own join record (webhook: no marked_by) counts too; a
-- time the QC typed does not.
update public.attendance set joined_at = date_trunc('month', now()) + interval '3 hours'
 where session_id = 'd0000000-0000-4000-8000-00000000c0b4' and attendee = 'teacher';
set local role authenticated;
do $$ begin
  assert exists (select 1 from public.attendance_evidence_flags(now()::date) where session_id = 'd0000000-0000-4000-8000-00000000c0b4'),
    'a joined time the QC typed is not a join record';
end $$;
reset role;
update public.attendance set marked_by = null
 where session_id = 'd0000000-0000-4000-8000-00000000c0b4' and attendee = 'teacher';
set local role authenticated;
do $$ begin
  assert not exists (select 1 from public.attendance_evidence_flags(now()::date) where session_id = 'd0000000-0000-4000-8000-00000000c0b4'),
    'the in-app join record counts';
end $$;
do $$
declare who uuid;
begin
  foreach who in array array['d0000000-0000-4000-8000-000000000011'::uuid, 'd0000000-0000-4000-8000-000000000022'::uuid,
                             'd0000000-0000-4000-8000-0000000000a0'::uuid] loop
    perform set_config('request.jwt.claim.sub', who::text, true);
    begin
      perform public.attendance_evidence_flags(now()::date);
      raise exception 'FAIL: % saw the payroll flags', who;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

reset role;
select 'R1 COMPLIANCE CHECKS PASSED' as result;
rollback;
