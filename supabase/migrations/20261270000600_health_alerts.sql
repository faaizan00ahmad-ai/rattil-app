-- R5-3 (B-301): the Admin is told when payments, pushes or scheduled jobs fail.
--
-- public.run_health_check() runs every 15 minutes (pg_cron, when it exists).
-- It looks for each problem below and keeps one row per problem in
-- public.health_alerts:
--   - a problem not open yet: a row is opened and every active Admin gets one
--     notice (kind 'health', data {"problem": key});
--   - an open problem seen again: last_seen moves on, nothing is sent;
--   - an open problem no longer found: cleared_at is set;
--   - a cleared problem that comes back: it opens again and alerts again.
-- It returns the number of new alerts. Only the service role (the cron job)
-- runs it.
--
-- cron.*, net.* and auth.audit_log_entries are read with dynamic SQL behind
-- to_regclass(...) checks, so this works on a server without pg_cron, pg_net
-- or the Auth audit log (such as the Postgres the checks run on).

-- ---------------------------------------------------------------- table
create table public.health_alerts (
  problem text primary key,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  cleared_at timestamptz,
  detail text
);
alter table public.health_alerts enable row level security;
create policy "admins read health alerts" on public.health_alerts for select to authenticated
  using (private.is_admin());
-- No write policy: only run_health_check (security definer) writes.
revoke all on public.health_alerts from anon;
revoke insert, update, delete, truncate on public.health_alerts from authenticated;

-- ---------------------------------------------------------------- problems
-- Failed password sign-ins in the last 15 minutes, from the Auth audit log.
-- Kept in this one function so it is easy to fix.
--
-- The real shape: auth.audit_log_entries (instance_id uuid, id uuid,
-- payload json, created_at timestamptz, ip_address varchar). A sign-in is
-- payload->>'action' = 'login' (with actor_id, actor_username, log_type
-- 'account', traits {"provider": ...}). A failed one is counted when the
-- payload carries an error, at the top level or in traits. Some Auth
-- versions do not write failed sign-ins to this table at all; then this
-- count stays 0 and the Auth logs in the dashboard are the place to look.
create or replace function private.health_failed_sign_ins()
returns int language plpgsql stable security definer set search_path = '' as $$
declare v_n int := 0;
begin
  if to_regclass('auth.audit_log_entries') is null then
    return 0;
  end if;
  execute $q$
    select count(*)::int from auth.audit_log_entries a
     where a.created_at > now() - interval '15 minutes'
       and a.payload::jsonb ->> 'action' = 'login'
       and (a.payload::jsonb ? 'error' or coalesce(a.payload::jsonb -> 'traits', '{}'::jsonb) ? 'error')
  $q$ into v_n;
  return coalesce(v_n, 0);
end $$;

-- Every problem found now: its key, a short detail, and the notice's words.
create or replace function private.health_problems()
returns table (problem text, detail text, title text, body text)
language plpgsql stable security definer set search_path = '' as $$
declare
  r record;
  v_n int;
begin
  -- Scheduled jobs that failed in the last hour (pg_cron). The job's name is
  -- in cron.job; job_run_details has its jobid.
  if to_regclass('cron.job_run_details') is not null and to_regclass('cron.job') is not null then
    for r in execute $q$
      select coalesce(j.jobname, 'job ' || d.jobid::text) as jobname, max(d.start_time) as at
        from cron.job_run_details d
        left join cron.job j on j.jobid = d.jobid
       where d.status = 'failed' and d.start_time > now() - interval '1 hour'
       group by 1
    $q$ loop
      problem := 'cron_failed:' || r.jobname;
      detail := 'failed at ' || r.at::text;
      title := 'A scheduled job failed';
      body := 'The job ' || r.jobname || ' failed at '
              || to_char(r.at at time zone 'Asia/Karachi', 'Dy FMDD Mon, FMHH12:MI AM') || ' PKT. '
              || 'Reminders or payments may be late.';
      return next;
    end loop;
  end if;

  -- Calls from pg_net (the push sender) that failed in the last hour.
  if to_regclass('net._http_response') is not null then
    execute $q$
      select count(*)::int from net._http_response
       where created > now() - interval '1 hour' and status_code >= 400
    $q$ into v_n;
    if v_n > 0 then
      problem := 'push_http_errors';
      detail := v_n || ' calls';
      title := 'Push messages are failing';
      body := v_n || ' push calls failed in the last hour. Families may not get reminders.';
      return next;
    end if;
  end if;

  -- Notices that should have been pushed by now (the user has a device).
  select count(*)::int into v_n
    from public.notifications n
   where n.pushed_at is null
     and n.created_at < now() - interval '10 minutes'
     and n.created_at > now() - interval '1 day'
     and exists (select 1 from public.device_tokens d where d.user_id = n.user_id);
  if v_n > 0 then
    problem := 'notifications_stuck';
    detail := v_n || ' notices';
    title := 'Notices are not being sent';
    body := v_n || ' notices have waited more than 10 minutes. Check the push sender.';
    return next;
  end if;

  -- Someone may be guessing passwords.
  v_n := private.health_failed_sign_ins();
  if v_n > 20 then
    problem := 'failed_sign_ins';
    detail := v_n || ' in 15 minutes';
    title := 'Many failed sign-ins';
    body := v_n || ' failed sign-ins in 15 minutes. Someone may be guessing passwords.';
    return next;
  end if;

  -- The demo accounts must never be on the live server.
  select count(*)::int into v_n from auth.users u where u.email like '%@rattil.demo';
  if v_n > 0 then
    problem := 'demo_accounts';
    detail := v_n || ' accounts';
    title := 'Demo accounts are on this server';
    body := v_n || ' demo accounts exist. Remove them before families use the app.';
    return next;
  end if;
end $$;

-- ---------------------------------------------------------------- the check
create or replace function public.run_health_check()
returns int language plpgsql security definer set search_path = '' as $$
declare
  r record;
  v_found text[] := '{}';
  v_new int := 0;
begin
  -- One run at a time.
  perform pg_advisory_xact_lock(hashtext('rattil.run_health_check'));

  for r in select * from private.health_problems() loop
    v_found := v_found || r.problem;
    if exists (select 1 from public.health_alerts a where a.problem = r.problem and a.cleared_at is null) then
      update public.health_alerts set last_seen = now(), detail = r.detail where problem = r.problem;
    else
      insert into public.health_alerts (problem, first_seen, last_seen, cleared_at, detail)
      values (r.problem, now(), now(), null, r.detail)
      on conflict (problem) do update
        set first_seen = now(), last_seen = now(), cleared_at = null, detail = excluded.detail;
      perform private.notify(p.id, 'health', r.title, r.body, jsonb_build_object('problem', r.problem))
         from public.profiles p where p.role = 'admin' and p.status = 'active';
      v_new := v_new + 1;
    end if;
  end loop;

  update public.health_alerts set cleared_at = now()
   where cleared_at is null and not (problem = any (v_found));
  return v_new;
end $$;

revoke execute on function private.health_failed_sign_ins() from public, anon, authenticated;
revoke execute on function private.health_problems() from public, anon, authenticated;
revoke execute on function public.run_health_check() from public, anon, authenticated;
grant execute on function public.run_health_check() to service_role;

-- ---------------------------------------------------------------- schedule
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('health-check', '*/15 * * * *', $job$select public.run_health_check()$job$);
  end if;
end $$;
