-- UX batch 1, office part: late after 10 minutes; pay lines count the same
-- classes as the attendance sheet (B-162); one team per Teacher (B-176);
-- makeups from the team's free slots (B-173); staff lifecycle (B-120).
-- Runs on top of supabase/demo_people.sql, in a transaction, and rolls back.
begin;

-- ---------------------------------------------------------------- late after 10 minutes
do $$ begin
  assert (select value from public.app_settings where key = 'late_after_minutes') = '10'::jsonb,
    'FAIL: late_after_minutes is 10 in a fresh database';
end $$;

-- A learner joining 11 minutes after the start counts as late; 9 minutes, present.
create temp table lt as
select (select cs.id from public.class_sessions cs where cs.enrollment_id = 'd0000000-0000-4000-8000-000000000ea1'
         and cs.starts_at > now() + interval '2 days' order by cs.starts_at limit 1) as late_class,
       (select cs.id from public.class_sessions cs where cs.enrollment_id = 'd0000000-0000-4000-8000-000000000ea2'
         and cs.starts_at > now() + interval '2 days' order by cs.starts_at limit 1) as on_time_class;
select public.record_video_presence(late_class, 'd0000000-0000-4000-8000-0000000000a0', 'participant_joined',
                                    (select starts_at from public.class_sessions where id = late_class) + interval '11 minutes')
from lt;
select public.record_video_presence(on_time_class, 'd0000000-0000-4000-8000-0000000000a0', 'participant_joined',
                                    (select starts_at from public.class_sessions where id = on_time_class) + interval '9 minutes')
from lt;
do $$ begin
  assert (select mark from public.attendance where session_id = (select late_class from lt) and attendee = 'student') = 'late',
    'FAIL: joined 11 minutes after the start is late';
  assert (select mark from public.attendance where session_id = (select on_time_class from lt) and attendee = 'student') = 'present',
    'FAIL: joined 9 minutes after the start is present';
end $$;

-- ---------------------------------------------------------------- B-162: pay = attendance sheet
-- June 2026 (no demo classes): Team Amina has four classes. One is cancelled,
-- Aisha did not come to one (a no-show), and Ustadha Amina was absent for one.
insert into public.class_sessions (id, enrollment_id, team_id, starts_at, ends_at, status) values
  ('d0000000-0000-4000-8000-00000000b162', 'd0000000-0000-4000-8000-000000000ea1', 'd0000000-0000-4000-8000-0000000000f1',
   '2026-06-01 15:00Z', '2026-06-01 15:30Z', 'done'),
  ('d0000000-0000-4000-8000-00000000b163', 'd0000000-0000-4000-8000-000000000ea1', 'd0000000-0000-4000-8000-0000000000f1',
   '2026-06-02 15:00Z', '2026-06-02 15:30Z', 'cancelled'),
  ('d0000000-0000-4000-8000-00000000b164', 'd0000000-0000-4000-8000-000000000ea1', 'd0000000-0000-4000-8000-0000000000f1',
   '2026-06-03 15:00Z', '2026-06-03 15:30Z', 'missed'),
  ('d0000000-0000-4000-8000-00000000b165', 'd0000000-0000-4000-8000-000000000ea1', 'd0000000-0000-4000-8000-0000000000f1',
   '2026-06-04 15:00Z', '2026-06-04 15:30Z', 'done');
insert into public.attendance (session_id, attendee, mark) values
  ('d0000000-0000-4000-8000-00000000b162', 'student', 'present'),
  ('d0000000-0000-4000-8000-00000000b162', 'teacher', 'present'),
  ('d0000000-0000-4000-8000-00000000b164', 'student', 'absent'),
  ('d0000000-0000-4000-8000-00000000b165', 'student', 'present'),
  ('d0000000-0000-4000-8000-00000000b165', 'teacher', 'absent');

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
select public.build_payroll('2026-06-01');
do $$
declare v_sheet int := (select classes from public.attendance_month_status('2026-06-01') where team_name = 'Team Amina');
begin
  assert v_sheet = 3, format('FAIL: Team Amina''s June sheet has 3 classes (cancelled left out), got %s', v_sheet);
  assert (select classes from public.payroll_sheet where full_name = 'Ustadha Amina' and month = '2026-06-01') = v_sheet,
    'FAIL: Ustadha Amina''s pay line counts the sheet''s classes';
  assert (select classes from public.payroll_sheet where full_name = 'Sana' and month = '2026-06-01') = v_sheet,
    'FAIL: Sana''s pay line counts the sheet''s classes';
  assert (select classes_taken = 2 and absences = 1 from public.payroll_sheet where full_name = 'Ustadha Amina' and month = '2026-06-01'),
    'FAIL: the no-show is taken (paid), the Teacher''s absence is not';
  assert (select classes_taken from public.payroll_sheet where full_name = 'Sana' and month = '2026-06-01') = 3,
    'FAIL: the QC was there for all three';
  assert (select classes from public.staff_month_activity
           where staff_id = 'd0000000-0000-4000-8000-000000000011' and month = '2026-06-01') = v_sheet,
    'FAIL: the month activity agrees with the sheet';
  -- Monthly salary less one missed class (25000 / 220 = 114).
  assert (select amount_cents from public.payroll_sheet where full_name = 'Ustadha Amina' and month = '2026-06-01') = 25000 - 114,
    'FAIL: the absence is deducted once';
end $$;
reset role;

-- ---------------------------------------------------------------- B-176: one team per Teacher
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  begin
    -- Team Bilal's learner did not ask for a female Teacher: only the one-team rule stops this.
    perform public.admin_update_team('d0000000-0000-4000-8000-0000000000f2', null,
      'd0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000022');
    raise exception 'FAIL: one Teacher was put in two teams';
  exception when invalid_parameter_value then
    if sqlerrm not like 'Ustadha Amina already teaches Team Amina%' then raise; end if;
  end;
  begin
    insert into public.teams (name, teacher_id, qc_id)
    values ('Team Three', 'd0000000-0000-4000-8000-000000000021', 'd0000000-0000-4000-8000-000000000012');
    raise exception 'FAIL: a new team took a Teacher from another team';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- ---------------------------------------------------------------- B-173: makeups from free slots
insert into public.makeup_credits (id, enrollment_id, reason, expires_at)
values ('d0000000-0000-4000-8000-00000000c173', 'd0000000-0000-4000-8000-000000000ea1', 'parent_cancelled', now() + interval '10 days');

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- a Teacher
do $$ begin
  begin
    perform public.makeup_slots('d0000000-0000-4000-8000-00000000c173');
    raise exception 'FAIL: a Teacher listed makeup slots';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia (Coordinator)
create temp table ms as select * from public.makeup_slots('d0000000-0000-4000-8000-00000000c173');
do $$ begin
  assert (select count(*) from ms) > 0, 'FAIL: free slots are offered';
  assert not exists (select 1 from ms where starts_at <= now()), 'FAIL: a past time was offered';
  assert not exists (select 1 from ms where ends_at > now() + interval '10 days'), 'FAIL: a slot after the use-by date was offered';
  assert not exists (select 1 from ms where extract(isodow from starts_at at time zone timezone) > 5), 'FAIL: a weekend was offered';
  assert (select bool_and(timezone = 'Europe/London') from ms), 'FAIL: slots are in the family''s time zone';
  assert not exists (select 1 from ms join public.class_sessions cs on cs.team_id = 'd0000000-0000-4000-8000-0000000000f1'
                      and cs.status not in ('cancelled', 'rescheduled')
                      and tstzrange(cs.starts_at, cs.ends_at) && tstzrange(ms.starts_at, ms.ends_at)),
    'FAIL: a slot clashes with the team''s classes';
end $$;
do $$
declare v_clash timestamptz := (select cs.starts_at from public.class_sessions cs
                                 where cs.team_id = 'd0000000-0000-4000-8000-0000000000f1' and cs.starts_at > now() + interval '1 day'
                                   and cs.status = 'scheduled' order by cs.starts_at limit 1);
begin
  begin
    perform public.book_makeup('d0000000-0000-4000-8000-00000000c173', v_clash);
    raise exception 'FAIL: booked a makeup on top of another class of the team';
  exception when exclusion_violation then
    if sqlerrm not like 'The team has another class at that time%' then raise; end if;
  end;
  begin
    perform public.book_makeup('d0000000-0000-4000-8000-00000000c173', now() - interval '1 hour');
    raise exception 'FAIL: booked a makeup in the past';
  exception when invalid_parameter_value then null; end;
  perform public.book_makeup('d0000000-0000-4000-8000-00000000c173', (select min(starts_at) from ms));
end $$;
reset role;
do $$ begin
  assert (select used_session_id from public.makeup_credits where id = 'd0000000-0000-4000-8000-00000000c173') is not null,
    'FAIL: the credit is used';
  assert exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-0000000000a0' and kind = 'makeup_booked'
                   and body like 'Aisha''s makeup class is on %'), 'FAIL: the family is told';
  assert exists (select 1 from public.notifications where user_id = 'd0000000-0000-4000-8000-000000000011' and kind = 'makeup_booked'),
    'FAIL: the team is told';
end $$;

-- ---------------------------------------------------------------- B-120: staff lifecycle
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia (Coordinator)
do $$ begin
  begin
    perform public.staff_accounts();
    raise exception 'FAIL: a Coordinator read the staff accounts';
  exception when insufficient_privilege then null; end;
  begin
    perform public.admin_set_staff_role('d0000000-0000-4000-8000-000000000011', 'qc');
    raise exception 'FAIL: a Coordinator changed a role';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert (select state from public.staff_accounts() where user_id = 'd0000000-0000-4000-8000-000000000011') = 'active',
    'FAIL: a Teacher who confirmed the email is Active';
  assert (select email from public.staff_accounts() where user_id = 'd0000000-0000-4000-8000-0000000000c1') = 'nadia@rattil.demo',
    'FAIL: the Admin sees the sign-in email (for Resend invite)';
  begin
    perform public.admin_set_staff_role('d0000000-0000-4000-8000-000000000011', 'qc');
    raise exception 'FAIL: changed the role of someone on a team';
  exception when invalid_parameter_value then
    if sqlerrm <> 'Move them off Team Amina first.' then raise; end if;
  end;
  perform public.admin_set_staff_role('d0000000-0000-4000-8000-0000000000c1', 'admin');
  assert (select role from public.profiles where id = 'd0000000-0000-4000-8000-0000000000c1') = 'admin', 'FAIL: the role changed';
end $$;
reset role;
do $$ begin
  assert exists (select 1 from public.audit_log where table_name = 'profiles' and action = 'change_role'
                   and row_id = 'd0000000-0000-4000-8000-0000000000c1'), 'FAIL: the change is audited';
end $$;
-- An invite not yet accepted reads as Invited.
update auth.users set email_confirmed_at = null where id = 'd0000000-0000-4000-8000-000000000022';
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ begin
  assert (select state from public.staff_accounts() where user_id = 'd0000000-0000-4000-8000-000000000022') = 'invited',
    'FAIL: an invite not yet accepted is Invited';
end $$;
reset role;

-- B-174, B-125: the allotment queue names the family (to spot one on the
-- Overdue list) and the family's time zone (to show their time).
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia
do $$ begin
  assert exists (select 1 from public.allotment_queue q
                 join public.families f on f.id = q.family_id
                 join public.profiles p on p.id = f.parent_id
                 where q.full_name like 'Zaid%' and q.family_timezone is not distinct from p.timezone),
    'FAIL: the queue gives the family and its time zone';
end $$;
reset role;

select ' OFFICE CHECKS PASSED';
rollback;
