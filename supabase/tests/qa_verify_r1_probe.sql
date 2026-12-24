-- QA verify round 1: extra probes for B-002 to B-007, B-069 (Read side) and
-- B-070 (Donations), run with every migration applied (security, reader,
-- donations). Runs on top of supabase/demo_people.sql and
-- supabase/demo_donations.sql, in a transaction that rolls back.
-- Every probe raises "HOLE ..." when the database allows something it must not.
--   psql -v ON_ERROR_STOP=1 -d ci -f supabase/tests/qa_verify_r1_probe.sql
begin;

create temp table qv as
select (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a1' and cs.starts_at > now() + interval '1 hour'
         order by cs.starts_at limit 1) as aisha_next,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a2' and cs.starts_at > now() + interval '1 hour'
         order by cs.starts_at limit 1) as yusuf_next,
       (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
         where e.student_id = 'd0000000-0000-4000-8000-0000000005a1'
           and cs.starts_at between now() - interval '5 minutes' and now() + interval '9 minutes'
         order by cs.starts_at limit 1) as aisha_now;
-- A class for Aisha inside the 10-minute window, with a link, so the paused-family rule can be checked.
-- Clear the team's own classes from that half hour first (one team, one class at a time),
-- whatever the time of day the check runs.
delete from public.class_sessions o
 using public.class_sessions cs
 where cs.id = (select aisha_next from qv) and o.team_id = cs.team_id
   and o.id not in ((select aisha_next from qv), (select yusuf_next from qv))
   and tstzrange(o.starts_at, o.ends_at) && tstzrange(now(), now() + interval '35 minutes');
insert into public.class_sessions (enrollment_id, team_id, starts_at, ends_at, meet_url)
select cs.enrollment_id, cs.team_id, now() + interval '2 minutes', now() + interval '32 minutes', 'https://meet.google.com/now-paus-edd'
from public.class_sessions cs where cs.id = (select aisha_next from qv)
returning id \gset win_
update qv set aisha_now = :'win_id';
-- A level-1 complaint in Sana's families (not about her).
insert into public.requests (id, family_id, student_id, type, details, category, level)
values ('d0000000-0000-4000-8000-00000000c0d1', 'd0000000-0000-4000-8000-0000000000fa',
        'd0000000-0000-4000-8000-0000000005a2', 'complaint', 'Homework unclear', 'other', 1);
grant select on qv to authenticated;

set local role authenticated;

-- ================================================================ B-002 QC
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC)
do $$ begin
  begin
    update public.students set family_id = 'd0000000-0000-4000-8000-0000000000fb'
     where id = 'd0000000-0000-4000-8000-0000000005a1';
    if found then raise exception 'HOLE V1: the QC moved a learner to another family'; end if;
  exception when others then if sqlerrm like 'HOLE%' then raise; end if; end;
  begin
    update public.students set gender = 'male' where id = 'd0000000-0000-4000-8000-0000000005a1';
    if found then raise exception 'HOLE V1b: the QC changed a learner''s gender'; end if;
  exception when others then if sqlerrm like 'HOLE%' then raise; end if; end;
  -- B-006: the QC can't update any column of a level-1 complaint directly either.
  begin
    update public.requests set details = 'edited by QC' where id = 'd0000000-0000-4000-8000-00000000c0d1';
    if found then raise exception 'HOLE V6: the QC edited a complaint directly'; end if;
  exception when others then if sqlerrm like 'HOLE%' then raise; end if; end;
end $$;

-- ================================================================ B-003 Teacher writes the learner's mark
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Amina (Teacher)
do $$ begin
  begin
    insert into public.attendance (session_id, attendee, mark) values ((select yusuf_next from qv), 'student', 'present');
    raise exception 'HOLE V3: the Teacher wrote the learner''s attendance directly';
  exception when others then if sqlerrm like 'HOLE%' then raise; end if; end;
  -- B-007: the Teacher gets no link more than 10 minutes early.
  if (select meet_url from public.class_join_info((select aisha_next from qv))) is not null then
    raise exception 'HOLE V7: the Teacher got the Meet link more than 10 minutes before';
  end if;
end $$;

-- ================================================================ B-007 paused family
reset role;
update public.enrollments set status = 'paused'
 where id = (select enrollment_id from public.class_sessions where id = (select aisha_now from qv));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  if (select meet_url from public.class_join_info((select aisha_now from qv))) is not null then
    raise exception 'HOLE V7b: a paused family got the Meet link inside the 10-minute window';
  end if;
end $$;
reset role;
update public.enrollments set status = 'active'
 where id = (select enrollment_id from public.class_sessions where id = (select aisha_now from qv));
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$ begin
  assert (select meet_url from public.class_join_info((select aisha_now from qv))) is not null,
    'an active family gets the link inside the 10-minute window';
end $$;

-- ================================================================ Reader with donations on and data present
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- Hamza (reader)
do $$
declare v uuid;
begin
  v := public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false);
  perform set_config('qv.hamza_gift', v::text, false);
  begin
    perform public.class_join_info((select aisha_next from qv));
    raise exception 'HOLE V69: a reader opened a class''s join info';
  exception when insufficient_privilege then null; end;
  begin
    perform public.raise_complaint('d0000000-0000-4000-8000-0000000005a1', 'x', null, 'other');
    raise exception 'HOLE V69b: a reader raised a complaint about someone else''s learner';
  exception when others then if sqlerrm like 'HOLE%' then raise; end if; end;
  begin
    perform public.open_chat('d0000000-0000-4000-8000-0000000005a1');
    raise exception 'HOLE V69c: a reader opened a chat about a learner';
  exception when others then if sqlerrm like 'HOLE%' then raise; end if; end;
  begin
    perform public.available_slots((select enrollment_id from public.class_sessions where id = (select aisha_next from qv)));
    raise exception 'HOLE V69d: a reader listed slots for someone else''s learner';
  exception when others then if sqlerrm like 'HOLE%' then raise; end if; end;
  if (select count(*) from public.attendance_month_status(current_date)) > 0 then
    raise exception 'HOLE V69e: a reader sees team attendance status';
  end if;
end $$;

create function pg_temp.sees(p_name text) returns bigint language plpgsql as $$
declare n bigint;
begin
  execute format('select count(*) from public.%I', p_name) into n;
  return n;
exception when insufficient_privilege then return 0;
end $$;

-- Every table and view, now that donations and their causes exist.
do $$
declare r record; n bigint;
begin
  for r in select c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace
           where s.nspname = 'public' and c.relkind in ('r', 'v', 'm') order by 1 loop
    n := pg_temp.sees(r.relname);
    if r.relname in ('plans', 'shifts', 'slots', 'slot_options', 'academy_holidays', 'app_settings', 'donation_causes',
                     'modules', 'module_settings') then
      continue;
    elsif r.relname = 'profiles' then
      if n <> 1 then raise exception 'HOLE V69f: a reader sees % profiles', n; end if;
    elsif r.relname = 'donations' then
      if n <> 1 then raise exception 'HOLE V69g: a reader sees % donations (only her own one)', n; end if;
    elsif n <> 0 then
      raise exception 'HOLE V69h: a reader sees % row(s) of %', n, r.relname;
    end if;
  end loop;
  if (select count(*) from public.donation_causes where is_zakat) > 0 then
    raise exception 'HOLE V70: Zakat cause shown while Zakat is off';
  end if;
end $$;

-- ================================================================ Donor can't change status
do $$ begin
  update public.donations set status = 'paid' where id = current_setting('qv.hamza_gift')::uuid;
  raise exception 'HOLE V70b: the donor marked her gift paid';
exception when insufficient_privilege then null;
end $$;
do $$ begin
  update public.donations set gift_aid = true, amount_cents = 1 where id = current_setting('qv.hamza_gift')::uuid;
  raise exception 'HOLE V70c: the donor changed her gift';
exception when insufficient_privilege then null;
end $$;
do $$ begin
  delete from public.donations where id = current_setting('qv.hamza_gift')::uuid;
  raise exception 'HOLE V70d: the donor deleted her gift';
exception when insufficient_privilege then null;
end $$;
do $$ begin
  perform public.stripe_donation_completed(current_setting('qv.hamza_gift')::uuid, 'cs_x', null, 'pi_x', 1000, 'gbp');
  raise exception 'HOLE V70e: the donor called the webhook handler';
exception when insufficient_privilege then null;
end $$;
do $$ begin
  perform public.stripe_donation_refunded('pi_x');
  raise exception 'HOLE V70f: the donor called the refund handler';
exception when insufficient_privilege then null;
end $$;
do $$
declare v uuid;
begin
  -- Gift Aid stays off without a charity number, even if asked for.
  v := public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false, false, null, true);
  if (select gift_aid from public.donations where id = v) then
    raise exception 'HOLE V70g: Gift Aid recorded without a charity number';
  end if;
  -- Zakat cause refused while Zakat is off.
  begin
    perform public.start_donation('fd000000-0000-4000-8000-000000000010', 1000, 'GBP', false);
    raise exception 'HOLE V70h: gave to Zakat while Zakat is off';
  exception when invalid_parameter_value then null; end;
end $$;

-- ================================================================ Zakat: switch without a policy
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
-- The Admin can write app_settings directly; Zakat must still need a policy.
update public.app_settings set value = 'true' where key = 'donations_zakat_enabled';
update public.app_settings set value = '"   "' where key = 'donations_zakat_policy';
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  if (select count(*) from public.donation_causes where is_zakat) > 0 then
    raise exception 'HOLE V70i: Zakat shown with the switch on but no policy';
  end if;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true);
do $$ begin
  perform public.admin_set_donation_settings(true, false, '', 'CH-123');
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true);
do $$
declare v uuid;
begin
  v := public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'USD', false, false, null, true);
  if (select gift_aid from public.donations where id = v) then
    raise exception 'HOLE V70j: Gift Aid recorded on a gift in dollars';
  end if;
  v := public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false, false, null, true);
  assert (select gift_aid from public.donations where id = v), 'Gift Aid with a charity number in pounds';
end $$;

-- ================================================================ Coordinator can't change donation or Read settings
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia
do $$ begin
  update public.app_settings set value = 'false' where key = 'donations_enabled';
  if found then raise exception 'HOLE V70k: the Coordinator turned donations off directly'; end if;
  update public.app_settings set value = '"x"' where key = 'content_reviewed_by';
  if found then raise exception 'HOLE V69i: the Coordinator recorded the content review directly'; end if;
end $$;

-- ================================================================ become_parent can't be used by staff or learners
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a1', true); -- Aisha (learner)
do $$ begin
  perform public.become_parent();
  raise exception 'HOLE V69j: a learner became a parent';
exception when insufficient_privilege then null;
end $$;
-- A learner can't give.
do $$ begin
  perform public.start_donation('fd000000-0000-4000-8000-000000000009', 1000, 'GBP', false);
  raise exception 'HOLE V70l: a learner gave';
exception when insufficient_privilege then null;
end $$;

rollback;
select 'QA VERIFY R1 PROBES PASSED';
