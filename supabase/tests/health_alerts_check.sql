-- R5-3 (B-301): the Admin is told when payments, pushes or scheduled jobs fail.
-- 1. With the demo people on the server (and no pg_cron, pg_net or Auth audit
--    log), the first run opens demo_accounts and tells each active Admin once.
--    A second run sends nothing.
-- 2. An old unpushed notice for a user with a device: notifications_stuck
--    once. Pushed: the problem is cleared. Stuck again: it alerts again.
-- 3. Stand-ins for cron.job / cron.job_run_details and net._http_response:
--    a failed job and three 500 responses give cron_failed:<name> and
--    push_http_errors. A stand-in Auth audit log with 21 failed sign-ins
--    gives failed_sign_ins.
-- 4. A parent, a Teacher and a Coordinator read no health_alerts; the Admin
--    reads them. Only the service role runs run_health_check (42501 for
--    authenticated and anon).
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a transaction
-- that rolls back. Prints each open hole and then raises; prints
-- "HEALTH ALERTS CHECK PASSED" when all rules hold.
begin;

create temp table zz_holes (n text, what text);
grant all on zz_holes to public;
create temp table zz_runs (step text primary key, new_alerts int);
grant all on zz_runs to public;

-- Start clean: no notice from earlier data waits to be pushed.
update public.notifications set pushed_at = now() where pushed_at is null;

-- The guards must work when these do not exist (they are made in step 3).
do $$ begin
  if to_regclass('cron.job_run_details') is not null or to_regclass('net._http_response') is not null
     or to_regclass('auth.audit_log_entries') is not null then
    raise exception 'HEALTH ALERTS CHECK: expected no cron, net or Auth audit tables on this server';
  end if;
  if not exists (select 1 from auth.users where email like '%@rattil.demo') then
    raise exception 'HEALTH ALERTS CHECK: the demo people are not loaded';
  end if;
  if not exists (select 1 from public.profiles where role = 'admin' and status = 'active') then
    raise exception 'HEALTH ALERTS CHECK: no active Admin';
  end if;
end $$;

-- Notices of kind 'health' for one problem, per active Admin.
create function pg_temp.alerts_per_admin(p_problem text) returns setof bigint language sql as $$
  select (select count(*) from public.notifications n
           where n.user_id = p.id and n.kind = 'health' and n.data ->> 'problem' = p_problem)
    from public.profiles p where p.role = 'admin' and p.status = 'active'
$$;

-- ---------------------------------------------------------------- grants
do $$ begin
  if has_function_privilege('anon', 'public.run_health_check()', 'execute')
     or has_function_privilege('authenticated', 'public.run_health_check()', 'execute') then
    insert into zz_holes values ('0', 'anon or authenticated may run run_health_check');
  end if;
  if not has_function_privilege('service_role', 'public.run_health_check()', 'execute') then
    insert into zz_holes values ('0', 'service_role may not run run_health_check');
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.health_alerts'::regclass) then
    insert into zz_holes values ('0', 'health_alerts has no row level security');
  end if;
  if exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'health_alerts' and cmd <> 'SELECT') then
    insert into zz_holes values ('0', 'health_alerts has a write policy');
  end if;
end $$;

-- ---------------------------------------------------------------- 1. demo accounts, once
set local role service_role;
insert into zz_runs select 'first', public.run_health_check();
insert into zz_runs select 'second', public.run_health_check();
reset role;
do $$
declare v_demo int := (select count(*) from auth.users where email like '%@rattil.demo');
begin
  if (select new_alerts from zz_runs where step = 'first') <> 1 then
    insert into zz_holes values ('1', 'first run gave ' || (select new_alerts from zz_runs where step = 'first') || ' new alerts, not 1');
  end if;
  if (select new_alerts from zz_runs where step = 'second') <> 0 then
    insert into zz_holes values ('1', 'second run alerted again');
  end if;
  if (select array_agg(problem order by problem) from public.health_alerts where cleared_at is null) is distinct from array['demo_accounts'] then
    insert into zz_holes values ('1', 'open problems are not just demo_accounts');
  end if;
  if exists (select 1 from pg_temp.alerts_per_admin('demo_accounts') c where c <> 1) then
    insert into zz_holes values ('1', 'an Admin did not get exactly one demo_accounts notice');
  end if;
  if not exists (select 1 from public.notifications where kind = 'health'
                  and title = 'Demo accounts are on this server'
                  and body = v_demo || ' demo accounts exist. Remove them before families use the app.') then
    insert into zz_holes values ('1', 'the demo_accounts notice has the wrong words');
  end if;
  if exists (select 1 from public.notifications n join public.profiles p on p.id = n.user_id
              where n.kind = 'health' and (p.role <> 'admin' or p.status <> 'active')) then
    insert into zz_holes values ('1', 'someone who is not an active Admin got a health notice');
  end if;
end $$;

-- ---------------------------------------------------------------- 2. stuck notices
-- Parent Ahmed (…a0) has a device; one notice has waited 20 minutes.
insert into public.device_tokens (token, user_id, platform)
values ('health-check-test-token', 'd0000000-0000-4000-8000-0000000000a0', 'android');
create temp table zz_notice (id uuid);
grant all on zz_notice to public;
insert into zz_notice select gen_random_uuid();
insert into public.notifications (id, user_id, kind, title, body, created_at)
select id, 'd0000000-0000-4000-8000-0000000000a0', 'test', 'Test', 'Test', now() - interval '20 minutes' from zz_notice;
-- One on a user without a device, and one too new, never count.
insert into public.notifications (user_id, kind, title, body, created_at)
values ('d0000000-0000-4000-8000-0000000000b0', 'test', 'Test', 'Test', now() - interval '20 minutes'),
       ('d0000000-0000-4000-8000-0000000000a0', 'test', 'Test', 'Test', now() - interval '2 minutes');

set local role service_role;
insert into zz_runs select 'stuck', public.run_health_check();
insert into zz_runs select 'stuck_again_run', public.run_health_check();
reset role;
update public.notifications set pushed_at = now() where id = (select id from zz_notice);
set local role service_role;
insert into zz_runs select 'pushed', public.run_health_check();
reset role;
do $$ begin
  if (select new_alerts from zz_runs where step = 'stuck') <> 1 or (select new_alerts from zz_runs where step = 'stuck_again_run') <> 0 then
    insert into zz_holes values ('2', 'a stuck notice did not alert exactly once');
  end if;
  if not exists (select 1 from public.notifications where kind = 'health' and title = 'Notices are not being sent'
                  and body = '1 notices have waited more than 10 minutes. Check the push sender.') then
    insert into zz_holes values ('2', 'the notifications_stuck notice has the wrong words or count');
  end if;
  if (select new_alerts from zz_runs where step = 'pushed') <> 0 then
    insert into zz_holes values ('2', 'clearing a problem sent a notice');
  end if;
  if (select cleared_at from public.health_alerts where problem = 'notifications_stuck') is null then
    insert into zz_holes values ('2', 'notifications_stuck was not cleared once pushed');
  end if;
  if (select cleared_at from public.health_alerts where problem = 'demo_accounts') is not null then
    insert into zz_holes values ('2', 'demo_accounts was cleared while the accounts are still there');
  end if;
end $$;

update public.notifications set pushed_at = null where id = (select id from zz_notice);
set local role service_role;
insert into zz_runs select 'back', public.run_health_check();
reset role;
do $$ begin
  if (select new_alerts from zz_runs where step = 'back') <> 1 then
    insert into zz_holes values ('2', 'a problem that came back did not alert again');
  end if;
  if (select cleared_at from public.health_alerts where problem = 'notifications_stuck') is not null then
    insert into zz_holes values ('2', 'notifications_stuck is still cleared after it came back');
  end if;
  if exists (select 1 from pg_temp.alerts_per_admin('notifications_stuck') c where c <> 2) then
    insert into zz_holes values ('2', 'an Admin did not get two notifications_stuck notices');
  end if;
end $$;
update public.notifications set pushed_at = now() where id = (select id from zz_notice);

-- ---------------------------------------------------------------- 3. cron, pg_net, sign-ins
-- Stand-ins with the real columns the check reads.
create schema if not exists cron;
create table cron.job (jobid bigint primary key, jobname text);
create table cron.job_run_details (jobid bigint, runid bigint, status text, start_time timestamptz);
insert into cron.job values (1, 'queue-class-reminders'), (2, 'expire-recordings');
insert into cron.job_run_details values
  (1, 1, 'failed', now() - interval '5 minutes'),
  (1, 2, 'succeeded', now() - interval '4 minutes'),
  (2, 3, 'failed', now() - interval '2 hours');          -- too old
create schema if not exists net;
create table net._http_response (id bigint, status_code int, created timestamptz);
insert into net._http_response values
  (1, 500, now() - interval '10 minutes'), (2, 500, now() - interval '20 minutes'),
  (3, 500, now() - interval '30 minutes'), (4, 200, now() - interval '5 minutes'),
  (5, 500, now() - interval '3 hours');                   -- too old
create table auth.audit_log_entries (instance_id uuid, id uuid, payload json, created_at timestamptz, ip_address text);
insert into auth.audit_log_entries (id, payload, created_at)
select gen_random_uuid(), '{"action":"login","log_type":"account","traits":{"provider":"email","error":"invalid"}}'::json,
       now() - interval '5 minutes'
  from generate_series(1, 21);
insert into auth.audit_log_entries (id, payload, created_at)   -- good sign-ins never count
select gen_random_uuid(), '{"action":"login","log_type":"account","traits":{"provider":"email"}}'::json, now()
  from generate_series(1, 30);

set local role service_role;
insert into zz_runs select 'stand_ins', public.run_health_check();
insert into zz_runs select 'stand_ins_again', public.run_health_check();
reset role;
do $$ begin
  if (select new_alerts from zz_runs where step = 'stand_ins') <> 3 then
    insert into zz_holes values ('3', 'cron, net and sign-ins gave ' || (select new_alerts from zz_runs where step = 'stand_ins') || ' new alerts, not 3');
  end if;
  if (select new_alerts from zz_runs where step = 'stand_ins_again') <> 0 then
    insert into zz_holes values ('3', 'a second run alerted again');
  end if;
  if (select array_agg(problem order by problem) from public.health_alerts where cleared_at is null)
       is distinct from array['cron_failed:queue-class-reminders', 'demo_accounts', 'failed_sign_ins', 'push_http_errors'] then
    insert into zz_holes values ('3', 'open problems: ' || (select string_agg(problem, ', ' order by problem) from public.health_alerts where cleared_at is null));
  end if;
  if not exists (select 1 from public.notifications where kind = 'health' and title = 'A scheduled job failed'
                  and body like 'The job queue-class-reminders failed at % PKT. Reminders or payments may be late.') then
    insert into zz_holes values ('3', 'the cron notice has the wrong words');
  end if;
  if not exists (select 1 from public.notifications where kind = 'health' and title = 'Push messages are failing'
                  and body = '3 push calls failed in the last hour. Families may not get reminders.') then
    insert into zz_holes values ('3', 'the push notice has the wrong words or count');
  end if;
  if not exists (select 1 from public.notifications where kind = 'health' and title = 'Many failed sign-ins'
                  and body = '21 failed sign-ins in 15 minutes. Someone may be guessing passwords.') then
    insert into zz_holes values ('3', 'the sign-in notice has the wrong words or count');
  end if;
  if exists (select 1 from pg_temp.alerts_per_admin('push_http_errors') c where c <> 1) then
    insert into zz_holes values ('3', 'an Admin did not get exactly one push_http_errors notice');
  end if;
end $$;

-- ---------------------------------------------------------------- 4. who reads, who runs
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- parent Ahmed
insert into zz_runs select 'parent_reads', count(*) from public.health_alerts;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Teacher Amina
insert into zz_runs select 'teacher_reads', count(*) from public.health_alerts;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator Nadia
insert into zz_runs select 'coordinator_reads', count(*) from public.health_alerts;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
insert into zz_runs select 'admin_reads', count(*) from public.health_alerts;
do $$ begin
  perform public.run_health_check();
  insert into zz_holes values ('4', 'the Admin (authenticated) ran run_health_check');
exception when others then
  if sqlstate <> '42501' then
    insert into zz_holes values ('4', 'wrong error for authenticated: ' || sqlstate || ' ' || sqlerrm);
  end if;
end $$;
do $$ begin
  insert into public.health_alerts (problem) values ('made_up');
  insert into zz_holes values ('4', 'the Admin wrote to health_alerts');
exception when others then
  if sqlstate <> '42501' then
    insert into zz_holes values ('4', 'wrong error for a write: ' || sqlstate || ' ' || sqlerrm);
  end if;
end $$;
reset role;
set local role anon;
do $$ begin
  perform public.run_health_check();
  insert into zz_holes values ('4', 'anon ran run_health_check');
exception when others then
  if sqlstate <> '42501' then
    insert into zz_holes values ('4', 'wrong error for anon: ' || sqlstate || ' ' || sqlerrm);
  end if;
end $$;
reset role;
do $$ begin
  if (select new_alerts from zz_runs where step = 'parent_reads') <> 0
     or (select new_alerts from zz_runs where step = 'teacher_reads') <> 0
     or (select new_alerts from zz_runs where step = 'coordinator_reads') <> 0 then
    insert into zz_holes values ('4', 'a parent, Teacher or Coordinator read health_alerts');
  end if;
  if (select new_alerts from zz_runs where step = 'admin_reads') <> (select count(*) from public.health_alerts) then
    insert into zz_holes values ('4', 'the Admin did not read every health alert');
  end if;
end $$;

-- ---------------------------------------------------------------- report
select n, what from zz_holes order by n;
do $$ begin
  if exists (select 1 from zz_holes) then
    raise exception 'HEALTH ALERTS CHECK: % hole(s) open', (select count(*) from zz_holes);
  end if;
end $$;
select 'HEALTH ALERTS CHECK PASSED';
rollback;
