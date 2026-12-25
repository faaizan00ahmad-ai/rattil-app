-- R4-2 (B-275): a family's time zone is always one Postgres knows.
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a
-- transaction that rolls back. Ends with "FAMILY TIMEZONE CHECK PASSED";
-- raises an exception on any failure.
begin;

create temp table zz_holes (n int, what text);
grant all on zz_holes to public;

-- ---------------------------------------------------------------- 4. any time zone is saved (code review R4, hole 4)
-- The parent's own profile row took any text as its time zone (RLS lets
-- them update it; submit_onboarding saved p_timezone unchecked). Every
-- money and timetable function that reads it then failed for the family.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Parent Ahmed
do $$ begin
  begin
    update public.profiles set timezone = 'Not/AZone' where id = auth.uid();
    if found then
      begin
        perform public.checkout_plan('d0000000-0000-4000-8000-0000000000fa', null);
      exception when invalid_parameter_value then
        insert into zz_holes values (4, 'a time zone Postgres does not know is saved on the profile, and the family''s '
                                        || 'checkout_plan (also the Stripe webhooks, allotment, makeups) then fail');
      end;
    end if;
  exception when check_violation or invalid_parameter_value or insufficient_privilege then null;
  end;
end $$;
reset role;

select n, what from zz_holes order by n;
do $$ begin
  if exists (select 1 from zz_holes) then
    raise exception 'FAMILY TIMEZONE: % hole(s) open', (select count(*) from zz_holes);
  end if;
end $$;

-- ---------------------------------------------------------------- valid_tz and country_timezone
do $$
declare z text;
begin
  foreach z in array array['Europe/London', 'Europe/Dublin', 'America/New_York', 'America/Toronto', 'Asia/Karachi'] loop
    if not private.valid_tz(z) then raise exception 'valid_tz(%) should be true', z; end if;
  end loop;
  if private.valid_tz('Not/AZone') then raise exception 'valid_tz(Not/AZone) should be false'; end if;
  if private.valid_tz('') then raise exception 'valid_tz('''') should be false'; end if;
  if private.valid_tz(null) is distinct from false then raise exception 'valid_tz(null) should be false'; end if;
  if private.country_timezone('GB') <> 'Europe/London' or private.country_timezone('IE') <> 'Europe/Dublin'
     or private.country_timezone('US') <> 'America/New_York' or private.country_timezone('CA') <> 'America/Toronto'
     or private.country_timezone('PK') <> 'Europe/London' or private.country_timezone(null) <> 'Europe/London' then
    raise exception 'country_timezone gives the wrong zone';
  end if;
end $$;

-- ---------------------------------------------------------------- the profile refuses an unknown zone
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Parent Ahmed
do $$
declare v_state text; v_msg text;
begin
  begin
    update public.profiles set timezone = 'Not/AZone' where id = auth.uid();
    raise exception 'an unknown zone was saved on the profile';
  exception when invalid_parameter_value then
    get stacked diagnostics v_state = returned_sqlstate, v_msg = message_text;
  end;
  if v_state <> '22023' or v_msg <> 'Unknown time zone.' then
    raise exception 'wrong error for an unknown zone: % %', v_state, v_msg;
  end if;
  begin
    update public.profiles set timezone = '' where id = auth.uid();
    raise exception 'an empty zone was saved on the profile';
  exception when invalid_parameter_value then null;
  end;
  update public.profiles set timezone = 'Asia/Karachi' where id = auth.uid();
  if (select timezone from public.profiles where id = auth.uid()) <> 'Asia/Karachi' then
    raise exception 'a known zone was not saved';
  end if;
  update public.profiles set timezone = 'Europe/London' where id = auth.uid();
end $$;
reset role;

do $$ begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'profiles' and column_name = 'timezone'
                    and is_nullable = 'NO' and column_default like '''Europe/London''%') then
    raise exception 'profiles.timezone should stay not null with default Europe/London';
  end if;
  if exists (select 1 from public.profiles where not private.valid_tz(timezone)) then
    raise exception 'an unknown zone is still stored on a profile';
  end if;
end $$;

-- ---------------------------------------------------------------- onboarding falls back to the country's zone
-- Each onboarding runs in its own sub-block that is undone afterwards (the
-- demo family is near its learner limit), after its zone is checked.
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Parent Ahmed
do $$
declare
  v_learner jsonb := jsonb_build_object('full_name', 'Zone Test', 'gender', 'male', 'teacher_gender', 'male',
                                        'qc_gender', 'male', 'category', 'child', 'class_minutes', 30,
                                        'course', 'nazra');
  v_got text;
  r record;
begin
  for r in select * from (values ('GB', 'Not/AZone', 'Europe/London'), ('IE', 'Not/AZone', 'Europe/Dublin'),
                                 ('US', 'Not/AZone', 'America/New_York'), ('CA', 'Not/AZone', 'America/Toronto'),
                                 ('GB', '', 'Europe/London'), ('GB', 'Asia/Karachi', 'Asia/Karachi'))
                         as t(country, sent, zone) loop
    begin
      perform public.submit_onboarding(r.country, r.sent, null, jsonb_build_array(v_learner), '["data_processing"]');
      v_got := (select timezone from public.profiles where id = auth.uid());
      raise exception 'zz_undo';
    exception when raise_exception then
      if sqlerrm <> 'zz_undo' then raise; end if;
    end;
    if v_got is distinct from r.zone then
      raise exception 'onboarding in % with zone "%" saved %, not %', r.country, r.sent, v_got, r.zone;
    end if;
  end loop;
end $$;
reset role;

-- ---------------------------------------------------------------- a bad value stored before the guard
alter table public.profiles disable trigger profiles_guard_timezone;
update public.profiles set timezone = 'Not/AZone' where id = 'd0000000-0000-4000-8000-0000000000a0';
alter table public.profiles enable trigger profiles_guard_timezone;
update public.families set country = 'IE' where id = 'd0000000-0000-4000-8000-0000000000fa';

do $$ begin
  if private.family_timezone('d0000000-0000-4000-8000-0000000000fa') <> 'Europe/Dublin' then
    raise exception 'family_timezone did not fall back to the country zone: %',
      private.family_timezone('d0000000-0000-4000-8000-0000000000fa');
  end if;
  perform private.family_today('d0000000-0000-4000-8000-0000000000fa', now());
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Parent Ahmed
do $$ begin
  perform public.checkout_plan('d0000000-0000-4000-8000-0000000000fa', null);
exception when invalid_parameter_value then
  raise exception 'checkout_plan still fails for a family with a bad stored zone: %', sqlerrm;
end $$;
reset role;

-- The migration's data fix gives that profile its family's country zone.
update public.profiles p
   set timezone = private.country_timezone(coalesce(
         (select f.country from public.families f where f.parent_id = p.id limit 1),
         (select f.country from public.students s join public.families f on f.id = s.family_id
           where s.user_id = p.id limit 1),
         p.country))
 where not private.valid_tz(p.timezone);
do $$ begin
  if (select timezone from public.profiles where id = 'd0000000-0000-4000-8000-0000000000a0') <> 'Europe/Dublin' then
    raise exception 'the data fix did not give the family''s country zone';
  end if;
end $$;

select 'FAMILY TIMEZONE CHECK PASSED';
rollback;
