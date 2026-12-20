-- Phase 9: push notifications, data export, account deletion, recording expiry.

-- ---------------------------------------------------------------- push
alter table public.notifications add column pushed_at timestamptz;
create index notifications_unpushed on public.notifications (created_at) where pushed_at is null;

-- One reminder per person per class.
create unique index notifications_one_reminder on public.notifications (user_id, (data ->> 'session_id'))
  where kind = 'class_reminder';

-- A phone's FCM token belongs to whoever signed in on it last. The token is
-- the key, so a definer function moves it between accounts on a shared phone.
create or replace function public.register_device(p_token text, p_platform text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if length(coalesce(p_token, '')) not between 20 and 4096 or p_platform not in ('android', 'ios', 'web') then
    raise exception 'invalid device token' using errcode = '22023';
  end if;
  insert into public.device_tokens (token, user_id, platform)
  values (p_token, auth.uid(), p_platform)
  on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, updated_at = now();
end $$;

create or replace function public.unregister_device(p_token text)
returns void language sql security invoker set search_path = '' as $$
  delete from public.device_tokens where token = p_token and user_id = auth.uid()
$$;

-- Queues a reminder for the family, Teacher and QC of every class starting
-- within `reminder_minutes_before` minutes. Runs every minute.
create or replace function public.queue_class_reminders()
returns int language plpgsql security definer set search_path = '' as $$
declare v_count int;
begin
  insert into public.notifications (user_id, kind, title, body, data)
  select who.user_id, 'class_reminder',
         'Class at ' || to_char(cs.starts_at at time zone who.tz, 'HH24:MI'),
         s.full_name || '''s class starts in ' ||
           greatest(1, ceil(extract(epoch from cs.starts_at - now()) / 60))::int || ' minutes.',
         jsonb_build_object('session_id', cs.id, 'route', '/' || who.area)
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  join public.teams t on t.id = cs.team_id
  cross join lateral (values (f.parent_id, 'parent'), (t.teacher_id, 'teacher'), (t.qc_id, 'qc')) as w(user_id, area)
  join lateral (select w.user_id, w.area, coalesce(p.timezone, 'UTC') as tz
                from public.profiles p where p.id = w.user_id) who on true
  where cs.status = 'scheduled'
    and e.status = 'active'
    and cs.starts_at > now()
    and cs.starts_at <= now() + make_interval(mins => private.setting_int('reminder_minutes_before', 15))
  on conflict do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- For the push-dispatch Edge Function: unsent notices from the last hour
-- with their device tokens. Older ones stay in the in-app list only.
create or replace function public.claim_pushes(p_limit int default 200)
returns table (notification_id uuid, token text, title text, body text, data jsonb)
language plpgsql security definer set search_path = '' as $$
begin
  return query
  with picked as (
    update public.notifications n set pushed_at = now()
     where n.id in (select n2.id from public.notifications n2
                     where n2.pushed_at is null and n2.created_at > now() - interval '1 hour'
                     order by n2.created_at limit p_limit
                     for update skip locked)
    returning n.id, n.user_id, n.title, n.body, n.data
  )
  select p.id, d.token, p.title, coalesce(p.body, ''), p.data
  from picked p join public.device_tokens d on d.user_id = p.user_id;
end $$;

-- FCM said the token is dead (app uninstalled).
create or replace function public.drop_device_token(p_token text)
returns void language sql security definer set search_path = '' as $$
  delete from public.device_tokens where token = p_token
$$;

revoke execute on function public.queue_class_reminders() from public, anon, authenticated;
revoke execute on function public.claim_pushes(int) from public, anon, authenticated;
revoke execute on function public.drop_device_token(text) from public, anon, authenticated;
grant execute on function public.queue_class_reminders() to service_role;
grant execute on function public.claim_pushes(int) to service_role;
grant execute on function public.drop_device_token(text) to service_role;

create or replace function public.mark_all_notifications_read()
returns void language sql security invoker set search_path = '' as $$
  update public.notifications set read_at = now() where user_id = auth.uid() and read_at is null
$$;

-- ---------------------------------------------------------------- privacy
-- Everything Rattil holds about the signed-in parent's family, as JSON.
create or replace function public.export_my_data()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := auth.uid(); v_family uuid;
begin
  if v_uid is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select id into v_family from public.families where parent_id = v_uid;
  return jsonb_build_object(
    'exported_at', now(),
    'profile', (select to_jsonb(p) - 'id' from public.profiles p where p.id = v_uid),
    'family', (select to_jsonb(f) from public.families f where f.id = v_family),
    'learners', coalesce((select jsonb_agg(to_jsonb(s)) from public.students s where s.family_id = v_family), '[]'),
    'enrollments', coalesce((select jsonb_agg(to_jsonb(e)) from public.enrollments e
                              join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('starts_at', cs.starts_at, 'ends_at', cs.ends_at, 'status', cs.status,
                                  'learner', s.full_name) order by cs.starts_at)
                          from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
                          join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'daily_reports', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'class_start', cs.starts_at,
                                  'notes', r.qc_notes, 'minutes_taught', r.minutes_taught, 'sent_at', r.sent_at))
                                from public.daily_reports r join public.class_sessions cs on cs.id = r.session_id
                                join public.enrollments e on e.id = cs.enrollment_id
                                join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'lesson_logs', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'class_start', cs.starts_at,
                                  'lesson', l.lesson, 'from', l.from_ref, 'to', l.to_ref, 'mistakes', l.mistakes, 'homework', l.homework))
                                from public.lesson_logs l join public.class_sessions cs on cs.id = l.session_id
                                join public.enrollments e on e.id = cs.enrollment_id
                                join public.students s on s.id = e.student_id where s.family_id = v_family), '[]'),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'at', m.created_at,
                                  'from_me', m.sender_id = v_uid, 'body', m.body) order by m.created_at)
                          from public.chat_messages m join public.chat_threads th on th.id = m.thread_id
                          join public.students s on s.id = th.student_id where s.family_id = v_family), '[]'),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('type', r.type, 'status', r.status, 'details', r.details,
                                  'created_at', r.created_at)) from public.requests r where r.family_id = v_family), '[]'),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('amount_cents', pm.amount_cents, 'currency', pm.currency,
                                  'status', pm.status, 'paid_at', pm.paid_at))
                          from public.payments pm join public.subscriptions sub on sub.id = pm.subscription_id
                          where sub.family_id = v_family), '[]')
  );
end $$;

-- Erases a parent's family before their login is deleted by the
-- delete-account Edge Function (which cancels Stripe first). Classes, reports,
-- chats, requests and payment rows go with the family. Stripe keeps its own
-- invoices for the accounts.
create or replace function public.erase_parent(p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if (select role from public.profiles where id = p_user_id) <> 'parent' then
    raise exception 'only parent accounts can be deleted here; staff are removed by the admin' using errcode = '42501';
  end if;
  delete from public.chat_messages where sender_id = p_user_id;
  delete from public.families where parent_id = p_user_id;
  delete from public.notifications where user_id = p_user_id;
  delete from public.device_tokens where user_id = p_user_id;
end $$;

revoke execute on function public.erase_parent(uuid) from public, anon, authenticated;
grant execute on function public.erase_parent(uuid) to service_role;

-- Recordings older than their expiry date. The R2 bucket also has a 30-day
-- lifecycle rule, so files go even if this job does not run.
create or replace function public.expire_recordings()
returns int language plpgsql security definer set search_path = '' as $$
declare v_count int;
begin
  delete from public.recordings where expires_at < now();
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke execute on function public.expire_recordings() from public, anon, authenticated;
grant execute on function public.expire_recordings() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('queue-class-reminders', '* * * * *', $job$select public.queue_class_reminders()$job$);
    perform cron.schedule('expire-recordings', '30 4 * * *', $job$select public.expire_recordings()$job$);
    -- Sends queued pushes every minute. Needs pg_net and two Vault secrets
    -- (project_url, push_dispatch_secret): see README.
    if exists (select 1 from pg_extension where extname = 'pg_net') then
      perform cron.schedule('push-dispatch', '* * * * *', $job$
        select net.http_post(
          url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/push-dispatch',
          headers := jsonb_build_object('Content-Type', 'application/json',
            'x-dispatch-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'push_dispatch_secret')),
          body := '{}'::jsonb)
      $job$);
    end if;
  end if;
end $$;
