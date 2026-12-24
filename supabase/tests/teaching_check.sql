-- Teacher and QC fixes (migration 20261263000100_teaching_fixes). Runs on top
-- of supabase/demo_people.sql inside a transaction, and rolls back.
begin;

-- ================================================================ B-137 / B-052 report due after 2 hours
do $$ begin
  assert (select value from public.app_settings where key = 'report_due_hours') = '2'::jsonb,
    'report_due_hours is 2 in a fresh database (docs/03: within 2 hours of the class)';
  assert private.setting_int('report_due_hours', 12) = 2, 'the server reads 2';
end $$;

-- ================================================================ B-144 staff see how a cancellation counts
do $$ begin
  assert not has_function_privilege('anon', 'public.class_cancel_outcomes(uuid[])', 'execute'), 'anon cannot read outcomes';
  assert has_function_privilege('authenticated', 'public.class_cancel_outcomes(uuid[])', 'execute'), 'signed-in people can';
end $$;

-- Two upcoming classes of Ahmed's learners (Team Amina): one moved to 3 hours
-- from now (a late cancellation counts as taken), one 2+ days ahead (makeup).
create temp table b144 as
select cs.id, row_number() over (order by cs.starts_at) as n
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
 where f.parent_id = 'd0000000-0000-4000-8000-0000000000a0' and cs.status = 'scheduled'
   and cs.starts_at > now() + interval '2 days'
 order by cs.starts_at limit 2;
grant select on b144 to authenticated;

do $$ begin
  assert (select count(*) from b144) = 2, 'the demo has two upcoming classes for Ahmed';
end $$;
-- Move it to the first free half hour 1 to 11 hours ahead (inside the
-- 12-hour notice), so it never overlaps another class of the same team.
update public.class_sessions cs set starts_at = slot.t, ends_at = slot.t + interval '30 minutes'
  from b144,
       lateral (select t from generate_series(date_trunc('minute', now()) + interval '1 hour',
                                              date_trunc('minute', now()) + interval '11 hours', interval '5 minutes') t
                 where not exists (select 1 from public.class_sessions o
                                    where o.team_id = (select team_id from public.class_sessions where id = b144.id)
                                      and o.id <> b144.id
                                      and tstzrange(o.starts_at, o.ends_at) && tstzrange(t, t + interval '30 minutes'))
                 order by t limit 1) slot
 where b144.id = cs.id and b144.n = 1;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  assert public.cancel_class((select id from b144 where n = 1), 'ill') = 'counts_as_taken', 'late notice counts as taken';
  assert public.cancel_class((select id from b144 where n = 2), 'travel') = 'makeup_credit', 'early notice earns a makeup';
end $$;

-- The Teacher cannot read the family's request rows, but gets the outcome.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$ begin
  assert (select status from public.class_sessions where id = (select id from b144 where n = 1)) = 'missed',
    'the class row says missed';
  assert (select outcome from public.class_cancel_outcomes(array(select id from b144)) where session_id = (select id from b144 where n = 1))
         = 'counts_as_taken', 'the Teacher sees "counts as taken"';
  assert (select outcome from public.class_cancel_outcomes(array(select id from b144)) where session_id = (select id from b144 where n = 2))
         = 'makeup_credit', 'and "makeup pending" for the other';
end $$;

select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000012', true); -- Sana (QC)
do $$ begin
  assert (select count(*) from public.class_cancel_outcomes(array(select id from b144))) = 2, 'the QC sees both outcomes';
end $$;

-- Another team's Teacher sees nothing, and neither does another family.
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000021', true); -- Ustadh Bilal
do $$ begin
  assert (select count(*) from public.class_cancel_outcomes(array(select id from b144))) = 0, 'another team sees nothing';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000b0', true); -- Fatima, another family
do $$ begin
  assert (select count(*) from public.class_cancel_outcomes(array(select id from b144))) = 0, 'another family sees nothing';
end $$;
reset role;

-- ================================================================ B-154 each person reads only their own notices
-- The cancellations above told Ustadha Amina and Sana; each sees only theirs.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Ustadha Amina
do $$ begin
  assert (select count(*) from public.notifications) > 0, 'the Teacher sees her notices';
  assert not exists (select 1 from public.notifications where user_id <> 'd0000000-0000-4000-8000-000000000011'),
    'the Teacher sees no one else''s notices';
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed
do $$ begin
  assert not exists (select 1 from public.notifications where user_id <> 'd0000000-0000-4000-8000-0000000000a0'),
    'the parent sees no staff notices';
end $$;
reset role;

select 'TEACHING CHECKS PASSED' as result;
rollback;
