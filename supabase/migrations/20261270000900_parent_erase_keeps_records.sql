-- R5-9 (B-033, design #782 part 1): deleting a parent account erases the
-- people and keeps the records the academy must keep.
--
-- Before this, erase_parent deleted the families row and the database
-- cascaded to the learners, classes, attendance, payments, refunds, notices,
-- consents and contract records. The academy must keep:
-- * payments, refunds and notices (accounts and disputes);
-- * consents and contract records (to prove what was agreed);
-- * attendance (staff pay came from it);
-- * safeguarding concerns (the children's safety; only the DSL sees them).
--
-- Now erase_parent removes what names or identifies the family and keeps
-- those records under the family id, with no personal data:
-- * learners: 'Deleted learner', no date of birth, gender, level, login or
--   login name, status inactive; their enrollments end and future classes
--   are cancelled (so the Teacher's time is free again);
-- * the parent's and the learners' profiles: name blank, time zone UTC, no
--   country; the phone row goes. The rows go when the logins are deleted;
-- * chat: every message in the family's threads reads '(deleted)' (the row
--   and its time stay for the staff side of the record);
-- * free text: request details and replies, request event notes, lesson-log
--   teacher notes, daily-report (and kept versions) QC notes and homework
--   notes are blanked; other free text about the learners (lesson and
--   homework lines, weekly and monthly reports, assessments, staff
--   notifications about them, office nudges) has the names replaced;
-- * kept: payments (the learner names in the charged lines are replaced),
--   refunds, subscriptions (marked cancelled), notices (names in the text
--   replaced with "the family"), consents, attendance, makeup credits and
--   safeguarding concerns (unchanged);
-- * the audit log keeps its rows; names in the old copies of the family's
--   rows (profiles, learners, refunds, consents, ...) are removed;
-- * the family row stays with parent_id null and erased_at set. The Stripe
--   customer id is kept for refunds and disputes.
-- How long the kept records are kept is the owner's question (Q5-4): no
-- purge job here.

-- ---------------------------------------------------------------- the family outlives its parent
alter table public.families alter column parent_id drop not null;
alter table public.families add column if not exists erased_at timestamptz;

do $$
declare v_name text;
begin
  select c.conname into v_name
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
  where c.conrelid = 'public.families'::regclass and c.contype = 'f'
    and c.confrelid = 'public.profiles'::regclass and a.attname = 'parent_id';
  execute format('alter table public.families drop constraint %I', v_name);
  execute format('alter table public.families add constraint %I foreign key (parent_id) '
                 'references public.profiles (id) on delete set null', v_name);
end $$;

-- A kept chat message outlives the login that sent it.
alter table public.chat_messages alter column sender_id drop not null;
do $$
declare v_name text;
begin
  select c.conname into v_name
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
  where c.conrelid = 'public.chat_messages'::regclass and c.contype = 'f'
    and c.confrelid = 'public.profiles'::regclass and a.attname = 'sender_id';
  execute format('alter table public.chat_messages drop constraint %I', v_name);
  execute format('alter table public.chat_messages add constraint %I foreign key (sender_id) '
                 'references public.profiles (id) on delete set null', v_name);
end $$;

-- ---------------------------------------------------------------- names out of kept text
-- Replaces each name (and each word of it, 2 letters or more) as a whole
-- word, any case, with p_with.
create or replace function private.strip_names(p_text text, p_names text[], p_with text)
returns text language plpgsql immutable set search_path = '' as $$
declare
  v text := p_text;
  n text;
  w text;
  v_words text[] := '{}';
begin
  if v is null or p_names is null then
    return v;
  end if;
  foreach n in array p_names loop
    if coalesce(trim(n), '') = '' then continue; end if;
    v_words := v_words || trim(n);
    foreach w in array regexp_split_to_array(trim(n), '\s+') loop
      if length(w) >= 2 then v_words := v_words || w; end if;
    end loop;
  end loop;
  -- Longest first, so a full name goes before its parts.
  for w in select x from unnest(v_words) x order by length(x) desc loop
    v := regexp_replace(v, '\m' || regexp_replace(w, '([.^$*+?()\[\]{}|\\-])', '\\\1', 'g') || '\M', p_with, 'gi');
  end loop;
  return v;
end $$;
revoke execute on function private.strip_names(text, text[], text) from public, anon, authenticated;

-- ---------------------------------------------------------------- learner logins
-- As in 20261221000100_learners, but erase_parent may take a learner's login
-- off (it sets rattil.erasing for its own transaction), even when the
-- service role's call carries a user id.
create or replace function private.guard_learner_login()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and coalesce(current_setting('rattil.erasing', true), '') <> 'on'
     and (tg_op = 'INSERT' and (new.user_id is not null or new.login_username is not null)
          or tg_op = 'UPDATE' and (new.user_id, new.login_username) is distinct from (old.user_id, old.login_username)) then
    raise exception 'learner logins are set up from the parent''s Account screen' using errcode = '42501';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- erase_parent
create or replace function public.erase_parent(p_user_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_family uuid;
  v_parent_names text[];
  v_learner_names text[];
  v_students uuid[];
  v_logins uuid[];
  v_people uuid[];
  v_threads uuid[];
  v_requests uuid[];
  v_enrollments uuid[];
  v_sessions uuid[];
  v_ids text[];
  v_keys text[] := array['full_name', 'learner_name', 'student_name', 'date_of_birth', 'gender', 'level',
                         'login_username', 'phone', 'email', 'timezone', 'country', 'donor_name'];
begin
  -- 1. Only parents. Staff are removed by the admin; readers by erase_reader.
  if (select role from public.profiles where id = p_user_id) is distinct from 'parent' then
    raise exception 'only parent accounts can be deleted here; staff are removed by the admin' using errcode = '42501';
  end if;

  select id into v_family from public.families where parent_id = p_user_id;
  select array_agg(full_name) into v_parent_names from public.profiles where id = p_user_id;

  if v_family is not null then
    select coalesce(array_agg(s.id), '{}'), coalesce(array_agg(s.full_name), '{}'),
           coalesce(array_agg(s.user_id) filter (where s.user_id is not null), '{}')
      into v_students, v_learner_names, v_logins
    from public.students s where s.family_id = v_family;
    -- Learner logins' profile names too (they may differ from the learner's name).
    v_learner_names := v_learner_names
      || coalesce((select array_agg(p.full_name) from public.profiles p where p.id = any (v_logins)), '{}');
    select coalesce(array_agg(id), '{}') into v_threads from public.chat_threads where family_id = v_family;
    select coalesce(array_agg(id), '{}') into v_requests from public.requests where family_id = v_family;
    select coalesce(array_agg(id), '{}') into v_enrollments from public.enrollments where student_id = any (v_students);
    select coalesce(array_agg(id), '{}') into v_sessions from public.class_sessions where enrollment_id = any (v_enrollments);
  else
    v_students := '{}'; v_learner_names := '{}'; v_logins := '{}';
    v_threads := '{}'; v_requests := '{}'; v_enrollments := '{}'; v_sessions := '{}';
  end if;
  v_people := array[p_user_id] || v_logins;
  v_ids := array[v_family::text] || v_students::text[] || v_threads::text[] || v_requests::text[]
           || v_enrollments::text[] || v_sessions::text[]
           || coalesce((select array_agg(id::text) from public.subscriptions where family_id = v_family), '{}')
           || coalesce((select array_agg(p.id::text) from public.payments p
                         join public.subscriptions s on s.id = p.subscription_id where s.family_id = v_family), '{}')
           || coalesce((select array_agg(id::text) from public.refunds where family_id = v_family), '{}')
           || coalesce((select array_agg(id::text) from public.consents where family_id = v_family), '{}')
           || coalesce((select array_agg(id::text) from public.notices where family_id = v_family), '{}');

  -- 2. Learners: no name, birth date, gender, level or login.
  perform set_config('rattil.erasing', 'on', true);
  update public.students
     set full_name = 'Deleted learner', date_of_birth = null, gender = null, level = null,
         user_id = null, login_username = null, status = 'inactive'
   where family_id = v_family;
  perform set_config('rattil.erasing', 'off', true);
  -- Their places end and future classes are cancelled (the records stay).
  update public.enrollments set status = 'ended', end_date = coalesce(end_date, current_date)
   where id = any (v_enrollments) and status <> 'ended';
  update public.class_sessions set status = 'cancelled'
   where id = any (v_sessions) and status = 'scheduled' and starts_at > now();
  update public.subscriptions set status = 'cancelled'
   where family_id = v_family and status <> 'cancelled';

  -- 3. The people's profiles: no name, time zone or country; no phone.
  update public.profiles set full_name = '', timezone = 'UTC', country = null where id = any (v_people);
  delete from public.private_contacts where user_id = any (v_people);
  -- Staff-only references that would keep a deleted login alive.
  update public.attendance set marked_by = null where marked_by = any (v_people);

  -- 4. Chat: the text goes, the row and its time stay.
  update public.chat_messages set body = '(deleted)' where thread_id = any (v_threads);

  -- 5. Free text that may name the family.
  update public.requests
     set details = case when details is null then null else '(deleted)' end,
         resolution = case when resolution is null then null else '(deleted)' end
   where id = any (v_requests);
  update public.request_events set note = null where request_id = any (v_requests);
  update public.lesson_logs
     set teacher_notes = null,
         lesson = private.strip_names(lesson, v_learner_names || v_parent_names, 'Deleted learner'),
         mistakes = private.strip_names(mistakes, v_learner_names || v_parent_names, 'Deleted learner'),
         homework = private.strip_names(homework, v_learner_names || v_parent_names, 'Deleted learner')
   where session_id = any (v_sessions);
  update public.daily_reports set qc_notes = null where session_id = any (v_sessions);
  update public.daily_report_versions set qc_notes = null where session_id = any (v_sessions);
  update public.homework_checks set note = null where session_id = any (v_sessions);
  update public.weekly_reports
     set summary = private.strip_names(summary, v_learner_names || v_parent_names, 'Deleted learner'),
         next_target = private.strip_names(next_target, v_learner_names || v_parent_names, 'Deleted learner'),
         covered = (select coalesce(array_agg(private.strip_names(c, v_learner_names || v_parent_names, 'Deleted learner')), '{}')
                    from unnest(covered) c)
   where student_id = any (v_students);
  update public.monthly_reports
     set summary = private.strip_names(summary::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
   where student_id = any (v_students);
  update public.assessments
     set notes = private.strip_names(notes, v_learner_names || v_parent_names, 'Deleted learner'),
         strengths = private.strip_names(strengths, v_learner_names || v_parent_names, 'Deleted learner'),
         focus_areas = private.strip_names(focus_areas, v_learner_names || v_parent_names, 'Deleted learner'),
         start_point = private.strip_names(start_point, v_learner_names || v_parent_names, 'Deleted learner')
   where student_id = any (v_students);
  update public.office_nudges
     set message = private.strip_names(message, v_learner_names || v_parent_names, 'Deleted learner')
   where session_id = any (v_sessions);
  -- Staff notifications about the family (they point at its rows).
  update public.notifications n
     set title = private.strip_names(title, v_learner_names || v_parent_names, 'Deleted learner'),
         body = private.strip_names(body, v_learner_names || v_parent_names, 'Deleted learner')
   where not (n.user_id = any (v_people))
     and exists (select 1 from jsonb_each_text(n.data) e where e.value = any (v_ids));

  -- 6. Kept as they are, without names: payments, refunds, notices.
  update public.payments
     set lines = private.strip_names(lines::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
   where lines is not null
     and subscription_id in (select id from public.subscriptions where family_id = v_family);
  update public.refunds
     set details = private.strip_names(details::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb,
         payments = private.strip_names(payments::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
   where family_id = v_family;
  update public.notices
     set title = private.strip_names(title, v_learner_names || v_parent_names, 'the family'),
         body = private.strip_names(body, v_learner_names || v_parent_names, 'the family')
   where family_id = v_family;
  -- Consents, attendance, makeup credits and safeguarding concerns: unchanged.

  -- 7. Notices and push tokens of the parent and the learners' logins.
  delete from public.notifications where user_id = any (v_people);
  delete from public.device_tokens where user_id = any (v_people);

  -- 8. Gifts: kept for the accounts, without the donor.
  perform private.anonymise_gifts(p_user_id);

  -- Older audit copies of the family's rows lose the names (the people's
  -- and learners' rows lose their personal fields too).
  update public.audit_log
     set old_data = case when old_data is null then null
                         else private.strip_names(old_data::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
                              - case when table_name in ('profiles', 'students') then v_keys else '{}'::text[] end end,
         new_data = case when new_data is null then null
                         else private.strip_names(new_data::text, v_learner_names || v_parent_names, 'Deleted learner')::jsonb
                              - case when table_name in ('profiles', 'students') then v_keys else '{}'::text[] end end
   where row_id = any (v_ids || v_people::text[]);

  -- 9. The family row stays, without its parent.
  update public.families set parent_id = null, erased_at = now() where id = v_family;

  -- 10. One line in the audit log: which family, who asked, when. No names.
  insert into public.audit_log (actor_id, table_name, row_id, action, new_data)
  values (auth.uid(), 'families', v_family::text, 'erase_parent',
          jsonb_build_object('who', coalesce((select role::text from public.profiles where id = auth.uid()), 'self'),
                             'learners', coalesce(array_length(v_students, 1), 0)));
end $$;
revoke execute on function public.erase_parent(uuid) from public, anon, authenticated;
grant execute on function public.erase_parent(uuid) to service_role;

-- ---------------------------------------------------------------- office screens: "Deleted family"
create or replace function public.consent_records()
returns table (id uuid, student_id uuid, learner text, family text, kind text, policy_version text,
               app_version text, given_at timestamptz, withdrawn_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office sees every consent' using errcode = '42501';
  end if;
  return query
  select c.id, c.student_id, s.full_name, coalesce(p.full_name, 'Deleted family'), c.kind, c.policy_version,
         c.app_version, c.given_at, c.withdrawn_at
  from public.consents c
  join public.students s on s.id = c.student_id
  join public.families f on f.id = c.family_id
  left join public.profiles p on p.id = f.parent_id
  order by s.full_name, c.given_at;
end $$;

create or replace function public.refund_list()
returns table (id uuid, family text, status text, paid_cents integer, charge_cents integer, amount_cents integer,
               currency text, classes_taken integer, requested_at timestamptz, issued_at timestamptz,
               settled_at timestamptz, details jsonb, refund_sent_at timestamptz, subscription_ended_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only an Admin sees refunds' using errcode = '42501';
  end if;
  return query
  select r.id, coalesce(p.full_name, 'Deleted family'), r.status, r.paid_cents, r.charge_cents, r.amount_cents,
         r.currency::text, r.classes_taken, r.requested_at, r.issued_at, r.settled_at, r.details, r.refund_sent_at,
         r.subscription_ended_at
  from public.refunds r
  join public.families f on f.id = r.family_id
  left join public.profiles p on p.id = f.parent_id
  order by (r.status in ('requested', 'pending')) desc, r.requested_at desc;
end $$;

create or replace view public.overdue_families with (security_invoker = true) as
select f.id as family_id,
       coalesce(p.full_name, 'Deleted family') as parent_name,
       f.country,
       sub.status,
       sub.grace_until,
       (select string_agg(s.full_name, ', ' order by s.full_name) from public.students s where s.family_id = f.id) as learners,
       lp.amount_cents,
       lp.currency,
       lp.created_at as failed_at
from public.subscriptions sub
join public.families f on f.id = sub.family_id
left join public.profiles p on p.id = f.parent_id
left join lateral (
  select pay.amount_cents, pay.currency, pay.created_at
  from public.payments pay
  where pay.subscription_id = sub.id and pay.status = 'failed'
  order by pay.created_at desc
  limit 1) lp on true
where sub.status = 'past_due' and private.is_office();
