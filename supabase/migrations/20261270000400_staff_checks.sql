-- R4-12 (B-028): staff vetting checks on record.
--
-- Teachers and QCs are alone on video with children. For each of them the
-- academy keeps, in one place, the date each check was done and who recorded
-- it: ID seen, two references, a teaching test, a police certificate (issued
-- and expiry dates) and safeguarding training (date and expiry dates).
-- 1. public.staff_checks: one row per staff member. Staff read their own row,
--    the office (Coordinator, Admin) reads all. Nobody writes directly.
-- 2. admin_save_staff_checks: the only way to write. Admin only (42501).
--    Check dates cannot be in the future (expiry dates can). "Who recorded
--    it and when" is kept per check in `recorded`, changed only for the
--    checks whose dates changed.
-- 3. Every staff_profiles row gets a staff_checks row (now, and when a staff
--    member is added later). The old vetting_checked_at and vetting_notes are
--    moved in; the old columns stay for now (a later clean-up drops them).
-- Nothing is blocked yet: the placement gate that uses these checks is B-029.

-- ---------------------------------------------------------------- table
create table if not exists public.staff_checks (
  staff_id uuid primary key references public.staff_profiles (user_id) on delete cascade,
  started_on date not null,
  id_seen_on date,
  reference_1_on date,
  reference_2_on date,
  teaching_test_on date,
  police_issued_on date,
  police_expires_on date,
  safeguarding_trained_on date,
  safeguarding_expires_on date,
  notes text,
  -- {"id_seen": {"by": uuid, "at": timestamptz}, ...}; written only by
  -- admin_save_staff_checks. Keys: id_seen, reference_1, reference_2,
  -- teaching_test, police, safeguarding.
  recorded jsonb not null default '{}',
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now()
);

comment on table public.staff_checks is
  'Safer-hiring checks per Teacher and QC (R4-12). Written only through admin_save_staff_checks.';
comment on column public.staff_checks.started_on is 'Start date; probation ends three months later.';
comment on column public.staff_profiles.vetting_checked_at is 'Moved to staff_checks (R4-12); do not use.';
comment on column public.staff_profiles.vetting_notes is 'Moved to staff_checks (R4-12); do not use.';

alter table public.staff_checks enable row level security;
drop policy if exists "staff sees own checks, office sees all" on public.staff_checks;
create policy "staff sees own checks, office sees all" on public.staff_checks for select to authenticated
  using (staff_id = auth.uid() or private.is_office());
revoke insert, update, delete, truncate on public.staff_checks from authenticated, anon;
revoke all on public.staff_checks from anon;
grant select on public.staff_checks to authenticated;
grant all on public.staff_checks to service_role;

-- ---------------------------------------------------------------- one row per staff member
-- Adds the missing rows, moving the old one-date-and-a-note values in. Does
-- not touch rows already there. The start date defaults to the sign-up date.
create or replace function private.add_staff_checks_rows()
returns integer language plpgsql security definer set search_path = '' as $$
declare v_n integer;
begin
  insert into public.staff_checks (staff_id, started_on, id_seen_on, notes)
  select sp.user_id, p.created_at::date, sp.vetting_checked_at, sp.vetting_notes
    from public.staff_profiles sp
    join public.profiles p on p.id = sp.user_id
  on conflict (staff_id) do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke execute on function private.add_staff_checks_rows() from public, anon, authenticated;
grant execute on function private.add_staff_checks_rows() to service_role;

do $$ begin perform private.add_staff_checks_rows(); end $$;

-- A staff member added later gets a blank row (no checks recorded).
create or replace function private.staff_profiles_add_checks()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.staff_checks (staff_id, started_on, id_seen_on, notes)
  select new.user_id, coalesce(p.created_at::date, current_date), new.vetting_checked_at, new.vetting_notes
    from (select 1) one
    left join public.profiles p on p.id = new.user_id
  on conflict (staff_id) do nothing;
  return new;
end $$;
revoke execute on function private.staff_profiles_add_checks() from public, anon, authenticated;

drop trigger if exists staff_profiles_add_checks on public.staff_profiles;
create trigger staff_profiles_add_checks after insert on public.staff_profiles
  for each row execute function private.staff_profiles_add_checks();

-- ---------------------------------------------------------------- the Admin records checks
-- p_checks: any of id_seen_on, reference_1_on, reference_2_on,
-- teaching_test_on, police_issued_on, police_expires_on,
-- safeguarding_trained_on, safeguarding_expires_on (ISO dates or null) and
-- notes. A key left out keeps its value; null clears it.
create or replace function public.admin_save_staff_checks(p_staff_id uuid, p_checks jsonb)
returns public.staff_checks language plpgsql security definer set search_path = '' as $$
declare
  v_old public.staff_checks;
  v_new public.staff_checks;
  v_key text;
  v_check text;
  v_today date := ((now() at time zone 'UTC') + interval '14 hours')::date; -- today anywhere in the world
  v_stamp jsonb := jsonb_build_object('by', auth.uid(), 'at', now());
  v_cols constant text[] := array['id_seen_on', 'reference_1_on', 'reference_2_on', 'teaching_test_on',
                                  'police_issued_on', 'police_expires_on',
                                  'safeguarding_trained_on', 'safeguarding_expires_on'];
begin
  if not private.is_admin() then
    raise exception 'Only the Admin can record staff checks.' using errcode = '42501';
  end if;
  if p_checks is null or jsonb_typeof(p_checks) <> 'object' then
    raise exception 'Send the checks as an object.' using errcode = '22023';
  end if;
  for v_key in select jsonb_object_keys(p_checks) loop
    if not (v_key = any (v_cols) or v_key = 'notes') then
      raise exception 'Unknown check: %.', v_key using errcode = '22023';
    end if;
  end loop;
  if not exists (select 1 from public.staff_profiles where user_id = p_staff_id) then
    raise exception 'No such staff member.' using errcode = 'P0002';
  end if;

  insert into public.staff_checks (staff_id, started_on, id_seen_on, notes)
  select sp.user_id, p.created_at::date, sp.vetting_checked_at, sp.vetting_notes
    from public.staff_profiles sp join public.profiles p on p.id = sp.user_id
   where sp.user_id = p_staff_id
  on conflict (staff_id) do nothing;
  select * into v_old from public.staff_checks where staff_id = p_staff_id for update;
  v_new := v_old;

  begin
    if p_checks ? 'id_seen_on' then v_new.id_seen_on := (p_checks ->> 'id_seen_on')::date; end if;
    if p_checks ? 'reference_1_on' then v_new.reference_1_on := (p_checks ->> 'reference_1_on')::date; end if;
    if p_checks ? 'reference_2_on' then v_new.reference_2_on := (p_checks ->> 'reference_2_on')::date; end if;
    if p_checks ? 'teaching_test_on' then v_new.teaching_test_on := (p_checks ->> 'teaching_test_on')::date; end if;
    if p_checks ? 'police_issued_on' then v_new.police_issued_on := (p_checks ->> 'police_issued_on')::date; end if;
    if p_checks ? 'police_expires_on' then v_new.police_expires_on := (p_checks ->> 'police_expires_on')::date; end if;
    if p_checks ? 'safeguarding_trained_on' then
      v_new.safeguarding_trained_on := (p_checks ->> 'safeguarding_trained_on')::date;
    end if;
    if p_checks ? 'safeguarding_expires_on' then
      v_new.safeguarding_expires_on := (p_checks ->> 'safeguarding_expires_on')::date;
    end if;
  exception when invalid_datetime_format or datetime_field_overflow then
    raise exception 'A check date is not a date.' using errcode = '22023';
  end;
  if p_checks ? 'notes' then v_new.notes := nullif(btrim(p_checks ->> 'notes'), ''); end if;

  if v_new.id_seen_on > v_today or v_new.reference_1_on > v_today or v_new.reference_2_on > v_today
     or v_new.teaching_test_on > v_today or v_new.police_issued_on > v_today or v_new.safeguarding_trained_on > v_today then
    raise exception 'A check date cannot be in the future.' using errcode = '22023';
  end if;
  if v_new.police_expires_on < v_new.police_issued_on or v_new.safeguarding_expires_on < v_new.safeguarding_trained_on then
    raise exception 'An expiry date cannot be before the date it starts from.' using errcode = '22023';
  end if;

  -- Who recorded each check and when: only for the checks that changed.
  for v_check in select unnest(array['id_seen', 'reference_1', 'reference_2', 'teaching_test', 'police', 'safeguarding']) loop
    if (v_check = 'id_seen' and v_new.id_seen_on is distinct from v_old.id_seen_on)
       or (v_check = 'reference_1' and v_new.reference_1_on is distinct from v_old.reference_1_on)
       or (v_check = 'reference_2' and v_new.reference_2_on is distinct from v_old.reference_2_on)
       or (v_check = 'teaching_test' and v_new.teaching_test_on is distinct from v_old.teaching_test_on)
       or (v_check = 'police' and (v_new.police_issued_on is distinct from v_old.police_issued_on
                                   or v_new.police_expires_on is distinct from v_old.police_expires_on))
       or (v_check = 'safeguarding' and (v_new.safeguarding_trained_on is distinct from v_old.safeguarding_trained_on
                                         or v_new.safeguarding_expires_on is distinct from v_old.safeguarding_expires_on)) then
      v_new.recorded := v_new.recorded || jsonb_build_object(v_check, v_stamp);
    end if;
  end loop;

  update public.staff_checks
     set id_seen_on = v_new.id_seen_on,
         reference_1_on = v_new.reference_1_on,
         reference_2_on = v_new.reference_2_on,
         teaching_test_on = v_new.teaching_test_on,
         police_issued_on = v_new.police_issued_on,
         police_expires_on = v_new.police_expires_on,
         safeguarding_trained_on = v_new.safeguarding_trained_on,
         safeguarding_expires_on = v_new.safeguarding_expires_on,
         notes = v_new.notes,
         recorded = v_new.recorded,
         updated_by = auth.uid(),
         updated_at = now()
   where staff_id = p_staff_id
  returning * into v_new;
  return v_new;
end $$;

revoke execute on function public.admin_save_staff_checks(uuid, jsonb) from public, anon;
grant execute on function public.admin_save_staff_checks(uuid, jsonb) to authenticated, service_role;
