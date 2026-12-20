-- Phase 1: parent onboarding.

-- Age is asked as years; we keep only the birth year (data minimisation for
-- children), not a full date of birth.
alter table public.students add column birth_year smallint
  check (birth_year between 1900 and 2100);

create or replace function public.currency_for_country(p_country text)
returns public.currency language sql immutable as $$
  select case upper(p_country)
    when 'GB' then 'GBP' when 'IE' then 'EUR'
    when 'US' then 'USD' when 'CA' then 'CAD'
  end::public.currency
$$;

-- Saves the whole onboarding in one transaction: family details, learners
-- and one enrollment request per learner (status awaiting_team, for the
-- Coordinator to allot). Runs as the caller, so row level security applies.
-- Can be called again later to add more learners to the same family.
--
-- p_learners: [{ "full_name", "category": "child"|"adult", "age", "gender",
--   "course", "level", "class_minutes": 30|45, "teacher_gender", "qc_gender",
--   "preferred_slot_id", "recording_addon": bool }]
create or replace function public.submit_onboarding(
  p_country text,
  p_timezone text,
  p_phone text,
  p_learners jsonb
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
    if coalesce(trim(v_learner ->> 'full_name'), '') = '' then
      raise exception 'every learner needs a name' using errcode = '22023';
    end if;
    v_age := (v_learner ->> 'age')::int;
    if v_age is not null and v_age not between 3 and 100 then
      raise exception 'age must be between 3 and 100' using errcode = '22023';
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
            coalesce((v_learner ->> 'recording_addon')::boolean, false),
            current_date, 'awaiting_team');
  end loop;

  return v_family;
end $$;

revoke execute on function public.submit_onboarding(text, text, text, jsonb) from anon;

-- Row-based read rules for the owner. The helper functions look rows up in
-- the table, which cannot see a row inserted by the same statement, so
-- `insert ... returning` needs a policy that checks the row's own columns.
create policy "parent sees own family row" on public.families for select to authenticated
  using (parent_id = auth.uid());
create policy "parent sees own learner rows" on public.students for select to authenticated
  using (family_id = private.my_family_id());
