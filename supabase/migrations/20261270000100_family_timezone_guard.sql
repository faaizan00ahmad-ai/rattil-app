-- R4-2 (B-275): a family's time zone is always one Postgres knows.
-- Any text could be saved as a profile's time zone; checkout_plan, the
-- Stripe webhooks, allotment and makeups then failed for the family with
-- 'time zone "..." not recognized'. Now an unknown zone is refused on the
-- profile, onboarding falls back to the country's zone, and
-- family_timezone falls back too for any value stored before this guard.

-- True only for a zone name Postgres knows (false for null and '').
create or replace function private.valid_tz(p text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(p <> '' and exists (select 1 from pg_catalog.pg_timezone_names where name = p), false)
$$;

-- The zone used when a family's own zone is unknown.
create or replace function private.country_timezone(p_country text)
returns text language sql immutable security definer set search_path = '' as $$
  select case upper(coalesce(p_country, ''))
           when 'GB' then 'Europe/London'
           when 'IE' then 'Europe/Dublin'
           when 'US' then 'America/New_York'
           when 'CA' then 'America/Toronto'
           else 'Europe/London' end
$$;

-- One data fix: unknown zones already stored get the family's country zone
-- (the parent's own family, else the learner's family), else Europe/London.
update public.profiles p
   set timezone = private.country_timezone(coalesce(
         (select f.country from public.families f where f.parent_id = p.id limit 1),
         (select f.country from public.students s join public.families f on f.id = s.family_id
           where s.user_id = p.id limit 1),
         p.country))
 where not private.valid_tz(p.timezone);

-- The profile refuses a zone Postgres does not know.
create or replace function private.profiles_guard_timezone()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not private.valid_tz(new.timezone) then
    raise exception 'Unknown time zone.' using errcode = '22023';
  end if;
  return new;
end $$;
drop trigger if exists profiles_guard_timezone on public.profiles;
create trigger profiles_guard_timezone
  before insert or update of timezone on public.profiles
  for each row execute function private.profiles_guard_timezone();

-- The family's time zone: the stored one when known, else the country's.
create or replace function private.family_timezone(p_family_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case when private.valid_tz(p.timezone) then p.timezone
              else private.country_timezone(f.country) end
  from public.families f join public.profiles p on p.id = f.parent_id where f.id = p_family_id
$$;

-- Onboarding: the latest body (20261252000300_consents.sql, moved to private
-- by 20261257000100_enrol_keeps_reader.sql), copied exactly; only the zone
-- changes: p_timezone when known, else the country's zone.
create or replace function private.submit_onboarding_checked(p_country text, p_timezone text, p_phone text, p_learners jsonb, p_consents jsonb DEFAULT NULL::jsonb, p_app_version text DEFAULT NULL::text)
returns uuid language plpgsql set search_path = '' as $$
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
         timezone = case when private.valid_tz(p_timezone) then p_timezone
                         else private.country_timezone(p_country) end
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

do $$
declare f text;
begin
  foreach f in array array[
    'private.valid_tz(text)', 'private.country_timezone(text)', 'private.profiles_guard_timezone()',
    'private.family_timezone(uuid)',
    'private.submit_onboarding_checked(text, text, text, jsonb, jsonb, text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
