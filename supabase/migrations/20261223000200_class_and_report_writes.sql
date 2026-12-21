-- B-004: no direct writes to classes and daily reports by the team.
--
-- The Teacher and QC could update any column of their classes (cancel, move,
-- re-link them) and write daily reports straight into the table, skipping
-- the rules in the RPCs (attendance before the report, notifications). Now
-- only the office writes these tables directly. The team uses the RPCs:
-- accept_class, check_in, set_class_link, clear_class_link (already security
-- definer) and send_daily_report / send_class_report (security definer from
-- here, with the same checks as before).

drop policy "team or office updates session" on public.class_sessions;
create policy "office updates session" on public.class_sessions for update to authenticated
  using (private.is_office()) with check (private.is_office());

drop policy "team writes report" on public.daily_reports;
drop policy "team edits report" on public.daily_reports;
create policy "office writes report" on public.daily_reports for insert to authenticated
  with check (private.is_office());
create policy "office edits report" on public.daily_reports for update to authenticated
  using (private.is_office()) with check (private.is_office());

-- QC sends the daily report. Needs the learner's attendance; closes the class
-- (done, or missed when the learner was absent) and tells the parent.
create or replace function public.send_daily_report(p_session_id uuid, p_qc_notes text, p_minutes_taught int)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_mark public.attendance_mark;
  v_parent uuid;
  v_student text;
begin
  if not (private.is_office() or (private.my_role() = 'qc' and private.works_session(p_session_id))) then
    raise exception 'only this class''s QC can send the report' using errcode = '42501';
  end if;
  select mark into v_mark from public.attendance where session_id = p_session_id and attendee = 'student';
  if v_mark is null then
    raise exception 'mark the learner''s attendance first' using errcode = '22023';
  end if;

  insert into public.daily_reports (session_id, qc_notes, minutes_taught, sent_at)
  values (p_session_id, nullif(trim(p_qc_notes), ''), p_minutes_taught, now())
  on conflict (session_id) do update set
    qc_notes = excluded.qc_notes, minutes_taught = excluded.minutes_taught, sent_at = now();

  update public.class_sessions
     set status = case when v_mark = 'absent' then 'missed'::public.session_status else 'done'::public.session_status end
   where id = p_session_id;

  select f.parent_id, s.full_name into v_parent, v_student
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  where cs.id = p_session_id;
  perform private.notify(v_parent, 'daily_report', 'Daily report for ' || v_student,
                         'Today''s class report is ready.', jsonb_build_object('session_id', p_session_id));
end $$;

create or replace function public.send_class_report(
  p_session_id uuid, p_qc_notes text, p_minutes_taught int,
  p_recitation int default null, p_tajweed int default null, p_focus int default null,
  p_homework_status text default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.send_daily_report(p_session_id, p_qc_notes, p_minutes_taught);
  update public.daily_reports
     set recitation = p_recitation, tajweed = p_tajweed, focus = p_focus, homework_status = p_homework_status
   where session_id = p_session_id;
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.send_daily_report(uuid, text, int)',
    'public.send_class_report(uuid, text, int, int, int, int, text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
