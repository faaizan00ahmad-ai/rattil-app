-- Scholars, UX batch 1.
--
-- B-233: an answer can carry optional references (Quran, hadith, books),
--   shown to the asker under the answer. answer_scholar_question takes
--   p_references (default '', so older apps still work) and
--   scholar_questions_list returns answer_references.
-- B-235: a booked Google Meet call that still has no link is flagged to its
--   scholar 24 hours and 1 hour before (queue_scholar_missing_link_notices,
--   every 5 minutes with pg_cron). Moving a call sends them again.
-- B-236: a question that asks for a female scholar while no female scholar
--   is active and taking questions tells the Admins.

-- ---------------------------------------------------------------- B-233 references
alter table public.scholar_answers
  add column answer_references text not null default '' check (length(answer_references) <= 1000);

drop function public.answer_scholar_question(uuid, text);
create function public.answer_scholar_question(p_question_id uuid, p_body text, p_references text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare q public.scholar_questions;
begin
  if not private.is_scholar() then
    raise exception 'only a scholar answers questions' using errcode = '42501';
  end if;
  perform private.require_module('scholar_questions');
  select * into q from public.scholar_questions where id = p_question_id for update;
  if q.id is null then
    raise exception 'no such question' using errcode = 'P0002';
  end if;
  if q.status = 'answered' then
    raise exception 'This question is already answered' using errcode = '22023';
  end if;
  if q.status = 'open' then
    perform private.check_scholar_for(q, auth.uid());
  elsif q.scholar_id is distinct from auth.uid() then
    raise exception 'This question is given to another scholar' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_body, ''))) = 0 or length(p_body) > 4000 then
    raise exception 'Write the answer (up to 4000 characters)' using errcode = '22023';
  end if;
  if length(coalesce(p_references, '')) > 1000 then
    raise exception 'Keep the references under 1000 characters' using errcode = '22023';
  end if;
  insert into public.scholar_answers (question_id, scholar_id, body, answer_references)
  values (q.id, auth.uid(), trim(p_body), trim(coalesce(p_references, '')));
  update public.scholar_questions
     set status = 'answered', answered_at = now(), scholar_id = auth.uid(), assigned_at = coalesce(assigned_at, now())
   where id = q.id;
  perform private.notify(q.asker_id, 'scholar_answer', 'Your question has an answer',
                         'A scholar answered your question. Open Scholars to read it.',
                         jsonb_build_object('question_id', q.id, 'route', '/' || (select role::text from public.profiles where id = q.asker_id)));
end $$;

drop function public.scholar_questions_list();
create function public.scholar_questions_list()
returns table (id uuid, parent_id uuid, category text, body text, status text, asked_by_me boolean, asker_name text,
               scholar_id uuid, scholar_name text, keep_private boolean, prefer_female boolean, allow_publish boolean,
               publish_status text, answer text, answered_at timestamptz, created_at timestamptz, due_at timestamptz,
               overdue boolean, has_follow_up boolean, answer_references text)
language sql stable security definer set search_path = '' as $$
  select q.id, q.parent_id, q.category, q.body, q.status, q.asker_id = auth.uid(),
         case when q.asker_id = auth.uid() or private.is_office() or not q.keep_private then private.person_name(q.asker_id) end,
         q.scholar_id, case when q.scholar_id is not null then private.person_name(q.scholar_id) end,
         q.keep_private, q.prefer_female, q.allow_publish, q.publish_status,
         a.body, q.answered_at, q.created_at, q.due_at,
         q.status <> 'answered' and now() > q.due_at,
         exists (select 1 from public.scholar_questions f where f.parent_id = q.id),
         a.answer_references
  from public.scholar_questions q
  left join public.scholar_answers a on a.question_id = q.id
  where auth.uid() is not null and private.can_see_question(q)
  order by q.created_at desc
  limit 500
$$;

-- ---------------------------------------------------------------- B-235 no Meet link yet
alter table public.scholar_bookings
  add column no_link_24h_sent_at timestamptz,
  add column no_link_1h_sent_at timestamptz;

-- A moved call is a new time: the reminders go again.
create or replace function private.reset_no_link_notices()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.starts_at is distinct from old.starts_at then
    new.no_link_24h_sent_at := null;
    new.no_link_1h_sent_at := null;
  end if;
  return new;
end $$;
create trigger scholar_bookings_reset_no_link_notices
  before update of starts_at on public.scholar_bookings
  for each row execute function private.reset_no_link_notices();

create or replace function public.queue_scholar_missing_link_notices()
returns int language plpgsql security definer set search_path = '' as $$
declare n int := 0; b public.scholar_bookings; v_hour boolean;
begin
  if auth.uid() is not null and not private.is_office() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  for b in select * from public.scholar_bookings
           where status = 'booked' and meet_url is null and starts_at > now()
             and ((starts_at <= now() + interval '1 hour' and no_link_1h_sent_at is null)
               or (starts_at <= now() + interval '24 hours' and no_link_24h_sent_at is null))
           for update skip locked loop
    if private.call_provider(b) <> 'google_meet' then
      continue;
    end if;
    v_hour := b.starts_at <= now() + interval '1 hour';
    perform private.notify(b.scholar_id, 'scholar_call', 'No Meet link yet',
                           'Your call with ' || private.person_name(b.booker_id) || ' on ' || private.time_for(b.scholar_id, b.starts_at)
                           || ' has no Google Meet link. Open Calls and tap Add link.',
                           jsonb_build_object('booking_id', b.id, 'route', '/scholar'));
    update public.scholar_bookings
       set no_link_24h_sent_at = coalesce(no_link_24h_sent_at, now()),
           no_link_1h_sent_at = case when v_hour then now() else no_link_1h_sent_at end
     where id = b.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------- B-236 no female scholar
create or replace function private.tell_admin_no_female_scholar()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.prefer_female and new.parent_id is null and not exists (
       select 1 from public.scholar_profiles sp
        where sp.active and sp.gender = 'female' and private.module_on(sp.user_id, 'scholar_questions')) then
    perform private.notify(p.id, 'scholar_question', 'No female scholar for a question',
                           'A question asks for a female scholar, and none is active. Add or turn on a female scholar in Scholars.',
                           jsonb_build_object('question_id', new.id, 'route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
  return new;
end $$;
create trigger scholar_questions_no_female_scholar
  after insert on public.scholar_questions
  for each row execute function private.tell_admin_no_female_scholar();

-- ---------------------------------------------------------------- grants
revoke execute on function public.answer_scholar_question(uuid, text, text) from public, anon;
grant execute on function public.answer_scholar_question(uuid, text, text) to authenticated, service_role;
revoke execute on function public.scholar_questions_list() from public, anon;
grant execute on function public.scholar_questions_list() to authenticated, service_role;
revoke execute on function public.queue_scholar_missing_link_notices() from public, anon;
grant execute on function public.queue_scholar_missing_link_notices() to authenticated, service_role;
revoke execute on function private.reset_no_link_notices(), private.tell_admin_no_female_scholar() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('scholar-missing-link-notices', '*/5 * * * *', $job$select public.queue_scholar_missing_link_notices()$job$);
  end if;
end $$;
