-- B-010 (R1-10): consent is stored, required and visible.
-- B-011 (R1-11): a learner's gender is required; girls 10+ and women must
-- choose their Teacher and QC gender (Decision D1: nothing preselected,
-- female recommended, the premium shown).
--
-- * public.consents: one row per learner and kind (data_processing,
--   recording, express_start), who gave it, the policy version (from the
--   app_settings key `policy_version`, the one place it is kept), the app
--   version, when, and when it was withdrawn. The family's parent and the
--   office read; nobody writes directly (only submit_onboarding and
--   withdraw_consent, through private.give_consent).
-- * submit_onboarding takes the consents the parent ticked and refuses
--   without data_processing (and without recording when a learner has the
--   recording add-on). Its old 4-argument version is dropped, so there is
--   no way round it.
-- * withdraw_consent: the parent (or the office for them) withdraws one;
--   withdrawing recording turns the learner's recording add-on off;
--   withdrawing data processing tells the Admins, who contact the family.
-- * export_my_data ("Copy my data") includes the consents.
-- * express_start is a kind already; B-020 asks for it.

insert into public.app_settings (key, value) values ('policy_version', '"2026-12-01"')
on conflict (key) do nothing;

create table public.consents (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id) on delete cascade,
  family_id uuid not null references public.families (id) on delete cascade,
  given_by uuid references public.profiles (id) on delete set null,
  kind text not null check (kind in ('data_processing', 'recording', 'express_start')),
  policy_version text not null,
  app_version text,
  given_at timestamptz not null default now(),
  withdrawn_at timestamptz,
  withdrawn_by uuid references public.profiles (id) on delete set null
);
create index consents_student on public.consents (student_id);
create index consents_family on public.consents (family_id);
-- One live consent of a kind per learner.
create unique index consents_one_live on public.consents (student_id, kind) where withdrawn_at is null;

alter table public.consents enable row level security;
revoke all on public.consents from anon, authenticated;
grant select on public.consents to authenticated;
create policy "family parent or office reads consents" on public.consents for select to authenticated
  using (private.is_office()
         or exists (select 1 from public.families f where f.id = family_id and f.parent_id = auth.uid()));

create trigger audit_consents after insert or update or delete on public.consents
  for each row execute function private.audit();

-- Records one consent for a learner of the caller's family (or the office).
-- Already given and not withdrawn: kept as it is.
create or replace function private.give_consent(p_student_id uuid, p_kind text, p_app_version text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_family uuid;
begin
  select s.family_id into v_family
  from public.students s join public.families f on f.id = s.family_id
  where s.id = p_student_id and (f.parent_id = auth.uid() or private.is_office());
  if v_family is null then
    raise exception 'not your learner' using errcode = '42501';
  end if;
  if p_kind not in ('data_processing', 'recording', 'express_start') then
    raise exception 'unknown consent: %', p_kind using errcode = '22023';
  end if;
  insert into public.consents (student_id, family_id, given_by, kind, policy_version, app_version)
  values (p_student_id, v_family, auth.uid(), p_kind,
          coalesce(nullif(private.setting_text('policy_version'), ''), 'unversioned'),
          nullif(left(trim(coalesce(p_app_version, '')), 40), ''))
  on conflict (student_id, kind) where withdrawn_at is null do nothing;
end $$;
revoke execute on function private.give_consent(uuid, text, text) from public, anon;
grant execute on function private.give_consent(uuid, text, text) to authenticated, service_role;

-- ---------------------------------------------------------------- onboarding
-- As 20261220000000_onboarding, plus: consents (required), the learner's
-- gender (required), the Teacher and QC gender (required), the recording
-- add-on only while it is on (B-008).
--
-- p_consents: the boxes the parent ticked, e.g. ["data_processing", "recording"].
-- p_app_version: the app's version, stored with each consent.
drop function public.submit_onboarding(text, text, text, jsonb);
create function public.submit_onboarding(
  p_country text,
  p_timezone text,
  p_phone text,
  p_learners jsonb,
  p_consents jsonb default null,
  p_app_version text default null
) returns uuid
language plpgsql security invoker set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_currency public.currency := public.currency_for_country(p_country);
  v_family uuid;
  v_learner jsonb;
  v_student uuid;
  v_plan uuid;
  v_age int;
  v_recording boolean;
  v_consents text[];
begin
  if v_uid is null or private.my_role() is distinct from 'parent' then
    raise exception 'only a parent account can do onboarding' using errcode = '42501';
  end if;
  if v_currency is null then
    raise exception 'country must be GB, IE, US or CA' using errcode = '22023';
  end if;
  if jsonb_typeof(p_learners) <> 'array' or jsonb_array_length(p_learners) not between 1 and 10 then
    raise exception 'add between 1 and 10 learners' using errcode = '22023';
  end if;
  v_consents := case when jsonb_typeof(p_consents) = 'array'
                     then array(select jsonb_array_elements_text(p_consents)) else '{}' end;
  if not ('data_processing' = any (v_consents)) then
    raise exception 'Tick the consent box to agree to the terms and privacy policy' using errcode = '22023';
  end if;

  -- Check every learner before anything is saved.
  for v_learner in select * from jsonb_array_elements(p_learners) loop
    if coalesce(trim(v_learner ->> 'full_name'), '') = '' then
      raise exception 'every learner needs a name' using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'gender', '') not in ('male', 'female') then
      raise exception 'Choose %''s gender', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
    if coalesce(v_learner ->> 'teacher_gender', '') not in ('male', 'female')
       or coalesce(v_learner ->> 'qc_gender', '') not in ('male', 'female') then
      raise exception 'Choose a female or male Teacher and QC for %', trim(v_learner ->> 'full_name') using errcode = '22023';
    end if;
  end loop;

  update public.profiles
     set country = upper(p_country),
         timezone = coalesce(nullif(p_timezone, ''), timezone)
   where id = v_uid;

  if nullif(trim(p_phone), '') is not null then
    insert into public.private_contacts (user_id, phone) values (v_uid, trim(p_phone))
    on conflict (user_id) do update set phone = excluded.phone, updated_at = now();
  end if;

  select id into v_family from public.families where parent_id = v_uid;
  if v_family is null then
    insert into public.families (parent_id, country, currency)
    values (v_uid, upper(p_country), v_currency)
    returning id into v_family;
  end if;

  for v_learner in select * from jsonb_array_elements(p_learners) loop
    v_age := (v_learner ->> 'age')::int;
    if v_age is not null and v_age not between 3 and 100 then
      raise exception 'age must be between 3 and 100' using errcode = '22023';
    end if;
    -- B-008: the add-on is taken only while recordings are on.
    v_recording := coalesce((v_learner ->> 'recording_addon')::boolean, false) and private.recording_charged(v_family);
    if v_recording and not ('recording' = any (v_consents)) then
      raise exception 'Tick the recording consent box, or turn Record classes off' using errcode = '22023';
    end if;

    select id into v_plan from public.plans
     where active and not is_family_package
       and category = (v_learner ->> 'category')::public.learner_category
       and class_minutes = (v_learner ->> 'class_minutes')::smallint
     limit 1;
    if v_plan is null then
      raise exception 'no plan for % / % min', v_learner ->> 'category', v_learner ->> 'class_minutes'
        using errcode = '22023';
    end if;

    insert into public.students (family_id, full_name, category, birth_year, gender, course, level)
    values (v_family,
            trim(v_learner ->> 'full_name'),
            (v_learner ->> 'category')::public.learner_category,
            case when v_age is not null then extract(year from now())::int - v_age end,
            (v_learner ->> 'gender')::public.gender,
            (v_learner ->> 'course')::public.course,
            nullif(v_learner ->> 'level', ''))
    returning id into v_student;

    insert into public.enrollments (student_id, plan_id, preferred_slot_id, teacher_gender, qc_gender,
                                    recording_addon, start_date, status)
    values (v_student, v_plan,
            nullif(v_learner ->> 'preferred_slot_id', '')::uuid,
            (v_learner ->> 'teacher_gender')::public.gender,
            (v_learner ->> 'qc_gender')::public.gender,
            v_recording,
            current_date, 'awaiting_team');

    perform private.give_consent(v_student, 'data_processing', p_app_version);
    if v_recording then
      perform private.give_consent(v_student, 'recording', p_app_version);
    end if;
  end loop;

  return v_family;
end $$;

-- ---------------------------------------------------------------- withdraw
create or replace function public.withdraw_consent(p_consent_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_c public.consents;
  v_name text;
begin
  select c.* into v_c from public.consents c
  join public.families f on f.id = c.family_id
  where c.id = p_consent_id and (f.parent_id = auth.uid() or private.is_office());
  if v_c.id is null then
    raise exception 'not your consent' using errcode = '42501';
  end if;
  if v_c.withdrawn_at is not null then
    return;
  end if;
  update public.consents set withdrawn_at = now(), withdrawn_by = auth.uid() where id = p_consent_id;
  select full_name into v_name from public.students where id = v_c.student_id;

  if v_c.kind = 'recording' then
    update public.enrollments set recording_addon = false where student_id = v_c.student_id and recording_addon;
  elsif v_c.kind = 'data_processing' then
    perform private.notify(p.id, 'consent_withdrawn', 'Consent withdrawn',
                           'The family withdrew consent to use ' || v_name || '''s details. Contact them about stopping classes.',
                           jsonb_build_object('student_id', v_c.student_id, 'route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
end $$;

-- ---------------------------------------------------------------- Copy my data
-- As 20261220000800_notifications_privacy, with the consents.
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
    'consents', coalesce((select jsonb_agg(jsonb_build_object('learner', s.full_name, 'kind', c.kind,
                                  'policy_version', c.policy_version, 'app_version', c.app_version,
                                  'given_at', c.given_at, 'withdrawn_at', c.withdrawn_at) order by c.given_at)
                          from public.consents c join public.students s on s.id = c.student_id
                          where c.family_id = v_family), '[]'),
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

-- ---------------------------------------------------------------- the office's view
-- Every learner's consents, for the Admin and Coordinator.
create or replace function public.consent_records()
returns table (id uuid, student_id uuid, learner text, family text, kind text, policy_version text, app_version text,
               given_at timestamptz, withdrawn_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office sees every consent' using errcode = '42501';
  end if;
  return query
  select c.id, c.student_id, s.full_name, p.full_name, c.kind, c.policy_version, c.app_version, c.given_at, c.withdrawn_at
  from public.consents c
  join public.students s on s.id = c.student_id
  join public.families f on f.id = c.family_id
  left join public.profiles p on p.id = f.parent_id
  order by s.full_name, c.given_at;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.submit_onboarding(text, text, text, jsonb, jsonb, text)',
    'public.withdraw_consent(uuid)', 'public.export_my_data()', 'public.consent_records()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
