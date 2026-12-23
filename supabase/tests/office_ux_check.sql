-- Office UX pass: payroll build time, setting limits, reminders on the
-- monitor, complaint resolutions, dashboard money, confirmation facts and
-- ending a staff member's employment (B-030).
-- Runs on top of supabase/demo_people.sql, in a transaction, and rolls back.
begin;

-- ---------------------------------------------------------------- RPCs are for signed-in people only
do $$
declare f text;
begin
  foreach f in array array['pay_absences(date,uuid)', 'nudge_qc(uuid,text,uuid)', 'class_nudges(timestamptz,timestamptz)',
                           'admin_money_summary()', 'team_change_impact(uuid)', 'plan_families(uuid)',
                           'admin_set_staff_active(uuid,boolean)', 'message_overdue_family(uuid,text)'] loop
    assert not has_function_privilege('anon', 'public.' || f, 'execute'), 'FAIL: anon can run ' || f;
    assert has_function_privilege('authenticated', 'public.' || f, 'execute'), 'FAIL: signed-in people can run ' || f;
  end loop;
  assert (select relrowsecurity from pg_class where oid = 'public.office_nudges'::regclass), 'FAIL: office_nudges has RLS';
end $$;

-- ---------------------------------------------------------------- B-111 setting limits
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  begin
    update public.app_settings set value = '500' where key = 'sibling_discount_pct';
    raise exception 'FAIL: a 500%% sibling discount was saved';
  exception when invalid_parameter_value then
    if sqlerrm <> 'Enter a whole number from 0 to 100.' then raise; end if;
  end;
  begin
    update public.app_settings set value = '-5' where key = 'late_after_minutes';
    raise exception 'FAIL: negative minutes were saved';
  exception when invalid_parameter_value then null;
  end;
  update public.app_settings set value = '15' where key = 'sibling_discount_pct';
  assert (select value from public.app_settings where key = 'sibling_discount_pct') = '15'::jsonb, 'FAIL: 15%% is saved';
end $$;
reset role;

-- ---------------------------------------------------------------- B-166 payroll built time
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.build_payroll(date_trunc('month', now())::date);
do $$ begin
  assert (select bool_and(built_at is not null) from public.payroll_sheet where month = date_trunc('month', now())::date),
    'FAIL: the payroll sheet says when the draft was built';
end $$;
reset role;

-- ---------------------------------------------------------------- B-159 reminders show for every office person
create temp table nc as
select cs.id as session_id, cs.team_id from public.class_sessions cs
 where cs.team_id = 'd0000000-0000-4000-8000-0000000000f1' and cs.starts_at > now() order by cs.starts_at limit 1;
grant select on nc to authenticated;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia
select public.nudge_qc(team_id, 'Please start the class now.', session_id) from nc;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- the Admin sees it too
do $$ begin
  assert (select sent_by_name from public.class_nudges(now() - interval '1 day', now() + interval '30 days')
          where session_id = (select session_id from nc)) = 'Nadia', 'FAIL: the Admin sees Nadia''s reminder';
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana, a QC
do $$ begin
  assert (select count(*) from public.office_nudges) = 0, 'FAIL: a QC does not read the office''s reminder log';
  begin
    perform public.class_nudges(now() - interval '1 day', now());
    raise exception 'FAIL: a QC listed the reminders';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- ---------------------------------------------------------------- B-180 resolve says what was done
insert into public.requests (id, family_id, student_id, type, status, details, category)
select 'd0000000-0000-4000-8000-00000000cfe1', s.family_id, s.id, 'complaint', 'open', 'Class started late twice.', 'timing'
  from public.students s where s.full_name like 'Aisha%' limit 1;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
do $$ begin
  begin
    perform public.request_action('d0000000-0000-4000-8000-00000000cfe1', 'resolve', '   ');
    raise exception 'FAIL: resolved with nothing written';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  perform public.request_action('d0000000-0000-4000-8000-00000000cfe1', 'resolve', 'We moved the class 15 minutes later.');
  assert (select status from public.requests where id = 'd0000000-0000-4000-8000-00000000cfe1') = 'resolved',
    'FAIL: resolved with a note';
end $$;
reset role;
-- A direct update is held to the same rule.
do $$ begin
  update public.requests set status = 'open', resolution = null where id = 'd0000000-0000-4000-8000-00000000cfe1';
  begin
    update public.requests set status = 'resolved' where id = 'd0000000-0000-4000-8000-00000000cfe1';
    raise exception 'FAIL: a direct update resolved with nothing written';
  exception when invalid_parameter_value then
    if sqlerrm <> 'Write what was done before resolving.' then raise; end if;
  end;
end $$;

-- ---------------------------------------------------------------- B-181 money and B-171 confirmation facts
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$
declare v_impact record;
begin
  assert jsonb_typeof(public.admin_money_summary()) = 'object', 'FAIL: money summary is one object per currency';
  select * into v_impact from public.team_change_impact('d0000000-0000-4000-8000-0000000000f1');
  assert v_impact.learners > 0, 'FAIL: Team Amina has learners';
  assert v_impact.families_female_teacher >= 1, 'FAIL: the Khan family asked for a female Teacher';
  assert public.plan_families((select e.plan_id from public.enrollments e where e.status = 'active' limit 1)) >= 1,
    'FAIL: a plan in use has families';
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia is not the Admin
do $$ begin
  begin
    perform public.team_change_impact('d0000000-0000-4000-8000-0000000000f1');
    raise exception 'FAIL: a Coordinator read the team change facts';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- ---------------------------------------------------------------- B-168 payslip absences
update public.attendance a set mark = 'absent'
  from public.class_sessions cs
 where a.session_id = cs.id and a.attendee = 'teacher' and cs.teacher_id = 'd0000000-0000-4000-8000-000000000011'
   and cs.id = (select cs2.id from public.class_sessions cs2 join public.attendance a2 on a2.session_id = cs2.id
                 where cs2.teacher_id = 'd0000000-0000-4000-8000-000000000011' and a2.attendee = 'teacher'
                 order by cs2.starts_at limit 1);
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$
declare v_month date := (select date_trunc('month', cs.starts_at at time zone 'UTC')::date
                          from public.class_sessions cs join public.attendance a on a.session_id = cs.id
                          where a.attendee = 'teacher' and a.mark = 'absent'
                            and cs.teacher_id = 'd0000000-0000-4000-8000-000000000011' limit 1);
begin
  if v_month is not null then
    assert (select count(*) from public.pay_absences(v_month)) >= 1, 'FAIL: the payslip lists the absence';
  end if;
  begin
    perform public.pay_absences(date_trunc('month', now())::date, 'd0000000-0000-4000-8000-000000000021');
    raise exception 'FAIL: a Teacher read another Teacher''s absences';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- ---------------------------------------------------------------- B-030 end employment
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ begin
  begin
    perform public.admin_set_staff_active('d0000000-0000-4000-8000-000000000021', false);
    raise exception 'FAIL: ended someone still on a team';
  exception when invalid_parameter_value then
    if sqlerrm <> 'Move them off Team Bilal first.' then raise; end if;
  end;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
do $$ begin
  begin
    perform public.admin_set_staff_active('d0000000-0000-4000-8000-000000000021', false);
    raise exception 'FAIL: a Coordinator ended someone''s employment';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
-- Team Bilal closes; Ustadh Bilal is then on no team.
update public.teams set active = false where id = 'd0000000-0000-4000-8000-0000000000f2';
insert into public.device_tokens (token, user_id, platform) values ('demo-bilal-token', 'd0000000-0000-4000-8000-000000000021', 'android');
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true); -- Bilal, before
do $$ begin
  assert (select count(*) from public.class_sessions) > 0, 'FAIL: Bilal saw his classes while employed';
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.admin_set_staff_active('d0000000-0000-4000-8000-000000000021', false);
do $$ begin
  assert (select state from public.staff_accounts() where user_id = 'd0000000-0000-4000-8000-000000000021') = 'ended',
    'FAIL: Bilal reads as Ended';
end $$;
reset role;
do $$ begin
  assert not exists (select 1 from public.device_tokens where user_id = 'd0000000-0000-4000-8000-000000000021'),
    'FAIL: his device tokens are deleted';
  assert exists (select 1 from public.audit_log where action = 'end_employment'
                   and row_id = 'd0000000-0000-4000-8000-000000000021'), 'FAIL: ending is audited';
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true); -- Bilal, after
do $$ begin
  assert (select count(*) from public.class_sessions) = 0, 'FAIL: an ended Teacher sees no classes';
  assert (select count(*) from public.attendance) = 0, 'FAIL: an ended Teacher sees no attendance';
  assert (select count(*) from public.students) = 0, 'FAIL: an ended Teacher sees no learners';
  assert (select count(*) from public.daily_reports) = 0, 'FAIL: an ended Teacher sees no reports';
  assert (select count(*) from public.requests) = 0, 'FAIL: an ended Teacher sees no complaints';
  assert (select count(*) from public.chat_messages) = 0, 'FAIL: an ended Teacher sees no chats';
  assert private.my_role() is null, 'FAIL: an ended Teacher has no role';
end $$;
reset role;
-- Payroll: no line in a month after the end (no classes then).
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
select public.build_payroll((date_trunc('month', now()) + interval '1 month')::date);
do $$ begin
  assert not exists (select 1 from public.payroll_sheet where month = (date_trunc('month', now()) + interval '1 month')::date
                       and staff_id = 'd0000000-0000-4000-8000-000000000021'), 'FAIL: no pay after the end';
  assert exists (select 1 from public.payroll_sheet where month = (date_trunc('month', now()) + interval '1 month')::date
                   and staff_id = 'd0000000-0000-4000-8000-000000000011'), 'FAIL: Amina is still paid';
  -- Reactivating gives the access back.
  perform public.admin_set_staff_active('d0000000-0000-4000-8000-000000000021', true);
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true);
do $$ begin
  assert private.my_role() = 'teacher', 'FAIL: reactivated, Bilal is a Teacher again';
end $$;
reset role;

-- ---------------------------------------------------------------- B-178 overdue amount and message
update public.subscriptions set status = 'past_due', grace_until = now() + interval '3 days'
 where id = 'd0000000-0000-4000-8000-0000000005fb';
insert into public.payments (subscription_id, stripe_invoice_id, amount_cents, currency, status, created_at)
values ('d0000000-0000-4000-8000-0000000005fb', 'in_check_old', 14400, 'GBP', 'failed', now() - interval '9 days'),
       ('d0000000-0000-4000-8000-0000000005fb', 'in_check_new', 14400, 'GBP', 'failed', now() - interval '2 days');
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator
do $$
declare r record;
begin
  select * into strict r from public.overdue_families where family_id = 'd0000000-0000-4000-8000-0000000000fb';
  assert r.amount_cents = 14400 and r.currency = 'GBP', 'FAIL: overdue shows the failed amount';
  assert r.failed_at > now() - interval '3 days', 'FAIL: overdue shows the latest failure';
  perform public.message_overdue_family('d0000000-0000-4000-8000-0000000000fb', 'Please update your card in Account.');
  assert exists (select 1 from public.notices where family_id = 'd0000000-0000-4000-8000-0000000000fb'
                   and kind = 'office_message' and body = 'Please update your card in Account.'), 'FAIL: the message is a notice';
  begin
    perform public.message_overdue_family('d0000000-0000-4000-8000-0000000000fa', 'Hello');
    raise exception 'FAIL: a family that is not overdue was messaged';
  exception when no_data_found then null;
  end;
  begin
    perform public.message_overdue_family('d0000000-0000-4000-8000-0000000000fb', ' ');
    raise exception 'FAIL: an empty message was sent';
  exception when invalid_parameter_value then null;
  end;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- a parent
do $$ begin
  begin
    perform public.message_overdue_family('d0000000-0000-4000-8000-0000000000fb', 'Hello there');
    raise exception 'FAIL: a parent sent an office message';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

select ' OFFICE UX CHECKS PASSED';
rollback;
