-- QA verify round 4 probes (not in db_checks.sh; listed in docs/team/qa_verify_r4.md).
-- On top of supabase/demo_people.sql, in a transaction that rolls back.
-- Each hole is collected and printed; the script ends with an error while
-- any hole is open, and prints "QA VERIFY R4 PROBES PASSED" once all are fixed.
begin;

create temp table r4_holes (n int, what text);
grant all on r4_holes to public;

-- ---------------------------------------------------------------- B-026: a lead who left
-- The Admin names Coordinator Nadia as the safeguarding lead; later Nadia's
-- account is ended (Staff, Deactivate: profiles.status = 'inactive').
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
select public.admin_set_safeguarding_leads('d0000000-0000-4000-8000-0000000000c1', null);
reset role;
update public.profiles set status = 'inactive' where id = 'd0000000-0000-4000-8000-0000000000c1';

-- A Teacher reports a concern.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Teacher Amina
select public.report_concern('R4 probe: a worry about a learner', 'Today', null, null, 'teacher_class');

-- 1. The ended lead must not read concerns any more.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Nadia (inactive)
do $$ begin
  if (select count(*) from public.safeguarding_concerns) > 0 then
    insert into r4_holes values (1, 'an ended (inactive) safeguarding lead still reads every concern');
  end if;
end $$;

-- 2. Somebody active must be told: with the only lead ended, the Admin.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$ begin
  if not exists (select 1 from public.notifications where kind = 'safeguarding' and created_at >= now()) then
    insert into r4_holes values (2, 'with the only lead ended, the new concern reaches nobody active (no Admin notice)');
  end if;
end $$;

-- 3. The Admin cannot name an ended account as lead.
do $$ begin
  begin
    perform public.admin_set_safeguarding_leads('d0000000-0000-4000-8000-0000000000c1', null);
    insert into r4_holes values (3, 'an ended (inactive) account can be named safeguarding lead');
  exception when invalid_parameter_value or insufficient_privilege then null;
  end;
end $$;
reset role;

-- ---------------------------------------------------------------- report
select n, what from r4_holes order by n;
do $$ begin
  if exists (select 1 from r4_holes) then
    raise exception 'QA VERIFY R4: % hole(s) open', (select count(*) from r4_holes);
  end if;
end $$;
select ' QA VERIFY R4 PROBES PASSED';
rollback;
