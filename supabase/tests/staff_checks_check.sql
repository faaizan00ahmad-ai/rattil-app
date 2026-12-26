-- R4-12 (B-028): staff vetting checks on record.
-- 1. Grants: no direct writes for anyone signed in; the RPC is not for anon.
-- 2. The Admin saves through admin_save_staff_checks; "who and when" changes
--    only for the checks that changed; future check dates are refused.
-- 3. A Coordinator, Teacher and QC calling the RPC get 42501.
-- 4. Direct insert, update and delete are refused for every signed-in role.
-- 5. A Teacher reads only their own row; a Coordinator reads all; a parent,
--    a learner and a reader read none.
-- 6. The old vetting_checked_at and vetting_notes are moved in.
-- Run on top of supabase/demo_people.sql (db_checks.sh does). In a transaction
-- that rolls back. Prints each open hole and then raises; prints
-- "STAFF CHECKS CHECK PASSED" when all rules hold.
--   Admin …ad, Coordinator Nadia …c1, Teacher Amina …11, QC Sana …12,
--   Teacher Bilal …21, parent Ahmed …a0, learner Aisha …a1, reader Hamza …e1
begin;

create temp table zz_holes (n text, what text);
grant all on zz_holes to public;
create temp table zz_total as select count(*) as n from public.staff_checks;
grant select on zz_total to public;

-- ---------------------------------------------------------------- 1. grants
do $$ begin
  if has_table_privilege('authenticated', 'public.staff_checks', 'insert')
     or has_table_privilege('authenticated', 'public.staff_checks', 'update')
     or has_table_privilege('authenticated', 'public.staff_checks', 'delete') then
    insert into zz_holes values ('1', 'signed-in people may write staff_checks directly');
  end if;
  if has_table_privilege('anon', 'public.staff_checks', 'select') then
    insert into zz_holes values ('1', 'anon may read staff_checks');
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.staff_checks'::regclass) then
    insert into zz_holes values ('1', 'RLS is off on staff_checks');
  end if;
  if has_function_privilege('anon', 'public.admin_save_staff_checks(uuid, jsonb)', 'execute') then
    insert into zz_holes values ('1', 'anon may run admin_save_staff_checks');
  end if;
  if not has_function_privilege('authenticated', 'public.admin_save_staff_checks(uuid, jsonb)', 'execute') then
    insert into zz_holes values ('1', 'authenticated may not run admin_save_staff_checks');
  end if;
  if has_function_privilege('authenticated', 'private.add_staff_checks_rows()', 'execute') then
    insert into zz_holes values ('1', 'a client may run add_staff_checks_rows');
  end if;
  if (select count(*) from public.staff_checks) <> (select count(*) from public.staff_profiles) then
    insert into zz_holes values ('1', 'not one staff_checks row per staff member');
  end if;
end $$;

-- ---------------------------------------------------------------- 2. the Admin saves
set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000ad', true); -- Admin
do $$
declare v public.staff_checks;
        v_before jsonb;
begin
  select recorded into v_before from public.staff_checks where staff_id = 'd0000000-0000-4000-8000-000000000021';
  v := public.admin_save_staff_checks('d0000000-0000-4000-8000-000000000021', jsonb_build_object(
         'safeguarding_trained_on', current_date - 1,
         'safeguarding_expires_on', current_date + 1000,
         'id_seen_on', (select id_seen_on from public.staff_checks where staff_id = 'd0000000-0000-4000-8000-000000000021'),
         'notes', '  Training done online.  '));
  if v.safeguarding_trained_on is distinct from current_date - 1 or v.safeguarding_expires_on is distinct from current_date + 1000 then
    insert into zz_holes values ('2', 'the training dates were not saved');
  end if;
  if v.notes is distinct from 'Training done online.' then
    insert into zz_holes values ('2', 'the notes were not saved (trimmed): ' || coalesce(v.notes, '(none)'));
  end if;
  if v.updated_by is distinct from 'd0000000-0000-4000-8000-0000000000ad'::uuid or v.updated_at < now() - interval '1 minute' then
    insert into zz_holes values ('2', 'updated_by / updated_at not set');
  end if;
  if (v.recorded -> 'safeguarding' ->> 'by') is distinct from 'd0000000-0000-4000-8000-0000000000ad'
     or (v.recorded -> 'safeguarding' ->> 'at')::timestamptz < now() - interval '1 minute' then
    insert into zz_holes values ('2', 'who recorded the training (and when) was not kept');
  end if;
  if (v.recorded -> 'id_seen') is distinct from (v_before -> 'id_seen') then
    insert into zz_holes values ('2', 'an unchanged check got a new "recorded by"');
  end if;
  if v.reference_1_on is null then
    insert into zz_holes values ('2', 'a check left out of p_checks was cleared');
  end if;

  begin
    perform public.admin_save_staff_checks('d0000000-0000-4000-8000-000000000021',
      jsonb_build_object('teaching_test_on', current_date + 30));
    insert into zz_holes values ('2', 'a check date in the future was accepted');
  exception when others then
    if sqlstate <> '22023' or sqlerrm <> 'A check date cannot be in the future.' then
      insert into zz_holes values ('2', 'future date: wrong error ' || sqlstate || ' ' || sqlerrm);
    end if;
  end;
  begin
    perform public.admin_save_staff_checks('d0000000-0000-4000-8000-000000000021',
      jsonb_build_object('police_expires_on', current_date + 3000));
  exception when others then
    insert into zz_holes values ('2', 'an expiry date in the future was refused: ' || sqlerrm);
  end;
  begin
    perform public.admin_save_staff_checks('d0000000-0000-4000-8000-000000000021', '{"pay_rate_cents": 1}');
    insert into zz_holes values ('2', 'an unknown key was accepted');
  exception when others then
    if sqlstate <> '22023' then insert into zz_holes values ('2', 'unknown key: wrong error ' || sqlstate); end if;
  end;
  begin
    perform public.admin_save_staff_checks('d0000000-0000-4000-8000-0000000000a0', '{"id_seen_on": null}');
    insert into zz_holes values ('2', 'checks were saved for someone who is not staff');
  exception when others then
    if sqlstate <> 'P0002' then insert into zz_holes values ('2', 'not staff: wrong error ' || sqlstate); end if;
  end;
end $$;

-- ---------------------------------------------------------------- 3. others calling the RPC
do $$
declare v_who text[] := array['d0000000-0000-4000-8000-0000000000c1', 'd0000000-0000-4000-8000-000000000011',
                              'd0000000-0000-4000-8000-000000000012'];
        v uuid;
begin
  foreach v in array v_who loop
    perform set_config('request.jwt.claim.sub', v::text, true);
    begin
      perform public.admin_save_staff_checks('d0000000-0000-4000-8000-000000000011', '{"notes": "changed"}');
      insert into zz_holes values ('3', v || ' (not Admin) recorded staff checks');
    exception when others then
      if sqlstate <> '42501' or sqlerrm <> 'Only the Admin can record staff checks.' then
        insert into zz_holes values ('3', v || ': wrong error ' || sqlstate || ' ' || sqlerrm);
      end if;
    end;
  end loop;
end $$;

-- ---------------------------------------------------------------- 4. no direct writes
do $$
declare v_who text[] := array['d0000000-0000-4000-8000-0000000000ad', 'd0000000-0000-4000-8000-0000000000c1',
                              'd0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000012',
                              'd0000000-0000-4000-8000-0000000000a0', 'd0000000-0000-4000-8000-0000000000a1',
                              'd0000000-0000-4000-8000-0000000000e1'];
        v uuid;
begin
  foreach v in array v_who loop
    perform set_config('request.jwt.claim.sub', v::text, true);
    begin
      update public.staff_checks set notes = 'direct' where staff_id = 'd0000000-0000-4000-8000-000000000011';
      insert into zz_holes values ('4', v || ' updated staff_checks directly');
    exception when insufficient_privilege then null;
    end;
    begin
      delete from public.staff_checks where staff_id = 'd0000000-0000-4000-8000-000000000011';
      insert into zz_holes values ('4', v || ' deleted staff_checks directly');
    exception when insufficient_privilege then null;
    end;
    begin
      insert into public.staff_checks (staff_id, started_on) values ('d0000000-0000-4000-8000-0000000000c1', current_date);
      insert into zz_holes values ('4', v || ' inserted staff_checks directly');
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

-- ---------------------------------------------------------------- 5. who reads
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-000000000011', true); -- Teacher Amina
do $$ begin
  if (select count(*) from public.staff_checks) <> 1
     or (select staff_id from public.staff_checks) is distinct from 'd0000000-0000-4000-8000-000000000011'::uuid then
    insert into zz_holes values ('5', 'the Teacher does not see only her own checks');
  end if;
end $$;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true); -- Coordinator Nadia
do $$ begin
  if (select count(*) from public.staff_checks) <> (select n from zz_total) or (select n from zz_total) < 4 then
    insert into zz_holes values ('5', 'the Coordinator does not see every staff member''s checks');
  end if;
end $$;
do $$
declare v uuid;
begin
  foreach v in array array['d0000000-0000-4000-8000-0000000000a0', 'd0000000-0000-4000-8000-0000000000a1',
                           'd0000000-0000-4000-8000-0000000000e1']::uuid[] loop
    perform set_config('request.jwt.claim.sub', v::text, true);
    if (select count(*) from public.staff_checks) <> 0 then
      insert into zz_holes values ('5', v || ' (parent, learner or reader) can read staff checks');
    end if;
  end loop;
end $$;
reset role;

-- ---------------------------------------------------------------- 6. old values moved in
-- A staff member with the old one date and note: added now (the trigger) and
-- added by the migration's move (add_staff_checks_rows) give the same row.
insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-4000-8000-000000000031', 'old.vetting@test', '{"full_name":"Old Vetting"}');
update public.profiles set role = 'teacher', created_at = '2026-03-02 10:00+00' where id = 'd0000000-0000-4000-8000-000000000031';
insert into public.staff_profiles (user_id, gender, vetting_checked_at, vetting_notes)
values ('d0000000-0000-4000-8000-000000000031', 'male', '2026-02-20', 'Seen passport.');
do $$
declare v public.staff_checks;
begin
  select * into v from public.staff_checks where staff_id = 'd0000000-0000-4000-8000-000000000031';
  if v.staff_id is null or v.id_seen_on is distinct from '2026-02-20'::date or v.notes is distinct from 'Seen passport.'
     or v.started_on is distinct from '2026-03-02'::date then
    insert into zz_holes values ('6', 'a new staff member''s old vetting values are not in staff_checks');
  end if;
  delete from public.staff_checks where staff_id = 'd0000000-0000-4000-8000-000000000031';
  if private.add_staff_checks_rows() <> 1 then
    insert into zz_holes values ('6', 'the move did not add exactly the one missing row');
  end if;
  select * into v from public.staff_checks where staff_id = 'd0000000-0000-4000-8000-000000000031';
  if v.id_seen_on is distinct from '2026-02-20'::date or v.notes is distinct from 'Seen passport.'
     or v.started_on is distinct from '2026-03-02'::date or v.recorded <> '{}'::jsonb then
    insert into zz_holes values ('6', 'the move did not carry vetting_checked_at, vetting_notes and the start date');
  end if;
  if private.add_staff_checks_rows() <> 0 then
    insert into zz_holes values ('6', 'running the move again added rows');
  end if;
  if col_description('public.staff_profiles'::regclass,
       (select attnum from pg_attribute where attrelid = 'public.staff_profiles'::regclass and attname = 'vetting_notes'))
     is distinct from 'Moved to staff_checks (R4-12); do not use.' then
    insert into zz_holes values ('6', 'the old column is not marked as moved');
  end if;
end $$;

-- ---------------------------------------------------------------- report
select n, what from zz_holes order by n;
do $$ begin
  if exists (select 1 from zz_holes) then
    raise exception 'STAFF CHECKS CHECK: % hole(s) open', (select count(*) from zz_holes);
  end if;
end $$;
select 'STAFF CHECKS CHECK PASSED';
rollback;
