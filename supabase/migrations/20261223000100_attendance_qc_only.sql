-- B-003: only the class's QC or the office writes attendance.
--
-- Payroll reads attendance, so the Teacher must not write their own mark.
-- The team policies allowed any team member to insert or update attendance
-- directly; now the QC marks it through record_attendance / mark_attendance
-- (security definer, checked below) and only the office writes the table.

drop policy "team marks attendance" on public.attendance;
drop policy "team edits attendance" on public.attendance;
create policy "office marks attendance" on public.attendance for insert to authenticated
  with check (private.is_office());
create policy "office edits attendance" on public.attendance for update to authenticated
  using (private.is_office()) with check (private.is_office());

-- The QC of this class, or the office.
create or replace function private.is_class_qc(p_session_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or exists (select 1 from public.class_sessions cs join public.teams t on t.id = cs.team_id
                 where cs.id = p_session_id and t.qc_id = auth.uid())
$$;

create or replace function public.mark_attendance(p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_class_qc(p_session_id) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  insert into public.attendance (session_id, attendee, mark, marked_by)
  values (p_session_id, p_attendee, p_mark, auth.uid())
  on conflict (session_id, attendee) do update set mark = excluded.mark, marked_by = excluded.marked_by;
end $$;

create or replace function public.record_attendance(
  p_session_id uuid, p_attendee public.attendee_type, p_mark public.attendance_mark,
  p_joined_at timestamptz default null, p_left_at timestamptz default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_class_qc(p_session_id) then
    raise exception 'only this class''s QC marks attendance' using errcode = '42501';
  end if;
  if p_mark in ('absent', 'excused') then
    p_joined_at := null;
    p_left_at := null;
  end if;
  if p_joined_at is not null and p_left_at is not null and p_left_at < p_joined_at then
    raise exception 'left before joining' using errcode = '22023';
  end if;
  insert into public.attendance (session_id, attendee, mark, joined_at, left_at, marked_by)
  values (p_session_id, p_attendee, p_mark, p_joined_at, p_left_at, auth.uid())
  on conflict (session_id, attendee) do update set
    mark = excluded.mark, joined_at = excluded.joined_at, left_at = excluded.left_at, marked_by = excluded.marked_by;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.mark_attendance(uuid, public.attendee_type, public.attendance_mark)',
    'public.record_attendance(uuid, public.attendee_type, public.attendance_mark, timestamptz, timestamptz)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
