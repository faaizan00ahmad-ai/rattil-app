-- B-026: safeguarding concerns go to a named lead and deputy only.
-- On top of supabase/demo_people.sql, in a transaction that rolls back.
--   * every role can report; the row keeps the reporter and the time;
--   * only the named DSL and deputy read; no direct writes for anyone;
--   * deleting the family or learner keeps the concern and the name written;
--   * with no lead named, every Admin is told to name one;
--   * the lead's notification names no learner; scholar calls report here.
begin;

create temp table sg_ids (k text primary key, v uuid);
grant all on sg_ids to public;

do $$ begin
  assert (select relrowsecurity from pg_class where oid = 'public.safeguarding_concerns'::regclass), 'RLS on';
  assert not has_table_privilege('authenticated', 'public.safeguarding_concerns', 'insert'), 'no direct insert';
  assert not has_table_privilege('authenticated', 'public.safeguarding_concerns', 'update'), 'no direct update';
  assert not has_table_privilege('authenticated', 'public.safeguarding_concerns', 'delete'), 'no direct delete';
  assert not has_table_privilege('anon', 'public.safeguarding_concerns', 'select'), 'nothing for anon';
  assert not has_function_privilege('anon', 'public.report_concern(text, text, uuid, text, text, jsonb)', 'execute'), 'not anon';
  assert (select locked from public.modules where key = 'safeguarding'), 'the safeguarding module stays locked';
  assert to_regclass('public.scholar_call_concerns') is null, 'the old scholar concern list is gone';
end $$;

-- ---------------------------------------------------------------- no lead named yet
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC)
do $$ begin
  insert into sg_ids values ('first', public.report_concern('Aisha said someone at home shouts at her a lot.', 'Today 16:20',
    'd0000000-0000-4000-8000-0000000005a1', null, 'qc_today'));
  assert (select count(*) from public.safeguarding_concerns) = 0, 'the reporter cannot read it after sending';
  assert (select (public.safeguarding_status() ->> 'lead_named')::boolean) = false, 'no lead yet';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  assert (select count(*) from public.safeguarding_concerns) = 0, 'the Admin does not read concerns unless named';
  assert exists (select 1 from public.notifications where kind = 'safeguarding'
                   and title = 'A concern was reported. Name a safeguarding lead in Settings.'), 'the Admin is told to name a lead';
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.safeguarding_concerns) = 1, 'stored with no lead named';
  assert (select reporter_id from public.safeguarding_concerns) = 'd0000000-0000-4000-8000-000000000012', 'reporter kept';
  assert (select learner_name from public.safeguarding_concerns) = 'Aisha', 'learner name as written';
  assert (select created_at from public.safeguarding_concerns) is not null, 'time kept';
end $$;

-- ---------------------------------------------------------------- the Admin names the lead and deputy
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia
do $$ begin
  begin
    perform public.admin_set_safeguarding_leads('d0000000-0000-4000-8000-0000000000c1', null);
    raise exception 'FAIL: a Coordinator named the lead';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  begin
    perform public.admin_set_safeguarding_leads('d0000000-0000-4000-8000-0000000000a0', null);
    raise exception 'FAIL: a parent named as lead';
  exception when invalid_parameter_value then null; end;
  begin
    update public.app_settings set value = '"d0000000-0000-4000-8000-0000000000ad"' where key = 'safeguarding_lead_id';
    raise exception 'FAIL: lead set by a direct write';
  exception when insufficient_privilege then null; end;
  -- Nadia is the lead, Sana the deputy.
  perform public.admin_set_safeguarding_leads('d0000000-0000-4000-8000-0000000000c1', 'd0000000-0000-4000-8000-000000000012');
  assert (select count(*) from public.safeguarding_concerns) = 0, 'the Admin still reads none';
end $$;

-- ---------------------------------------------------------------- everyone can report
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Teacher Amina
do $$ begin perform public.report_concern('Bruise on arm during class', 'Monday', 'd0000000-0000-4000-8000-0000000005a3', null, 'teacher_class'); end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- parent Ahmed
do $$ begin perform public.report_concern('A message in chat worried me', 'Yesterday', null, null, 'chat'); end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a1', true); -- learner Aisha
do $$ begin perform public.report_concern('I feel unsafe', '', null, null, 'learner'); end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000e1', true); -- reader Hamza
do $$ begin
  -- A learner the reader cannot see is not linked; only the typed name is kept.
  perform public.report_concern('Something in a public stream', 'Last week', 'd0000000-0000-4000-8000-0000000005b1', 'A boy', 'reader');
  begin
    perform public.report_concern('   ', '');
    raise exception 'FAIL: empty concern';
  exception when invalid_parameter_value then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000d1', true); -- scholar
do $$ begin perform public.report_concern('A caller mentioned harm', 'Call today', null, null, 'scholar_call'); end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin perform public.report_concern('Report from the office', 'Today'); end $$;

-- ---------------------------------------------------------------- who reads
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia, the lead
do $$ begin
  assert (select count(*) from public.safeguarding_concerns) = 7, 'the lead reads every concern';
  assert (select count(*) from public.safeguarding_concerns_list()) = 7, 'the list too';
  assert (select (public.safeguarding_status() ->> 'is_lead')::boolean), 'is lead';
  assert (select learner_name from public.safeguarding_concerns where source = 'reader') = 'A boy', 'typed name kept';
  assert (select student_id from public.safeguarding_concerns where source = 'reader') is null, 'unseen learner not linked';
  assert (select count(*) from public.notifications where kind = 'safeguarding' and title = 'New safeguarding concern') = 6,
    'the lead is told of each new one';
  assert not exists (select 1 from public.notifications where kind = 'safeguarding'
                       and (title ~* 'aisha|maryam|ibrahim' or body ~* 'aisha|maryam|ibrahim')), 'no learner named in the notice';
  begin
    update public.safeguarding_concerns set what = 'changed';
    raise exception 'FAIL: the lead edited a concern directly';
  exception when insufficient_privilege then null; end;
  begin
    delete from public.safeguarding_concerns;
    raise exception 'FAIL: the lead deleted a concern directly';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana, the deputy
do $$ begin
  assert (select count(*) from public.safeguarding_concerns) = 7, 'the deputy reads every concern';
  begin
    insert into public.safeguarding_concerns (what) values ('direct');
    raise exception 'FAIL: direct insert';
  exception when insufficient_privilege then null; end;
end $$;
do $$
declare v text;
begin
  -- Nobody else: the Teacher, the other QC and Teacher, the parent, a learner, the reader, the scholar, the Admin.
  foreach v in array array['d0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000021',
                           'd0000000-0000-4000-8000-000000000022', 'd0000000-0000-4000-8000-0000000000a0',
                           'd0000000-0000-4000-8000-0000000000a1', 'd0000000-0000-4000-8000-0000000000e1',
                           'd0000000-0000-4000-8000-0000000000d1', 'd0000000-0000-4000-8000-0000000000ad'] loop
    perform set_config('request.jwt.claim.sub', v, true);
    assert (select count(*) from public.safeguarding_concerns) = 0, 'reads none: ' || v;
    assert (select count(*) from public.safeguarding_concerns_list()) = 0, 'list none: ' || v;
  end loop;
end $$;

-- ---------------------------------------------------------------- deleting the family keeps the concern
reset role;
delete from public.families where id = 'd0000000-0000-4000-8000-0000000000fa';
do $$ begin
  assert not exists (select 1 from public.students where id = 'd0000000-0000-4000-8000-0000000005a1'), 'learner gone';
  assert (select count(*) from public.safeguarding_concerns) = 7, 'every concern kept';
  assert (select learner_name from public.safeguarding_concerns where id = (select v from sg_ids where k = 'first')) = 'Aisha',
    'the name as written stays';
  assert (select student_id from public.safeguarding_concerns where id = (select v from sg_ids where k = 'first')) is null,
    'the link is cleared';
end $$;

select 'SAFEGUARDING CHECKS PASSED';
rollback;
