-- B-158: when a parent cancels a class, the Teacher and the QC each get one
-- notice that names the learner and the class time (in their own zone), and
-- opens the class (data.session_id). Same rules as before (docs/03): 12
-- hours' notice and a monthly limit give a makeup credit; otherwise the class
-- counts as taken.
create or replace function public.cancel_class(p_session_id uuid, p_reason text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_s public.class_sessions;
  v_family uuid;
  v_student uuid;
  v_name text;
  v_credits int;
  v_result text;
  v_staff uuid;
begin
  select * into v_s from public.class_sessions where id = p_session_id for update;
  if v_s.id is null or not (private.is_office() or private.owns_enrollment(v_s.enrollment_id)) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  if v_s.status <> 'scheduled' or v_s.starts_at <= now() then
    raise exception 'only an upcoming class can be cancelled' using errcode = '22023';
  end if;

  select s.family_id, s.id, s.full_name into v_family, v_student, v_name
  from public.enrollments e join public.students s on s.id = e.student_id where e.id = v_s.enrollment_id;
  select count(*) into v_credits from public.makeup_credits
   where enrollment_id = v_s.enrollment_id and reason = 'parent_cancelled'
     and created_at >= date_trunc('month', now());

  if v_s.starts_at - now() >= make_interval(hours => private.setting_int('cancel_notice_hours', 12))
     and v_credits < private.setting_int('makeup_credits_per_month', 2) then
    update public.class_sessions set status = 'cancelled' where id = p_session_id;
    insert into public.makeup_credits (enrollment_id, source_session_id, reason, expires_at)
    values (v_s.enrollment_id, p_session_id, 'parent_cancelled', date_trunc('month', now()) + interval '1 month');
    v_result := 'makeup_credit';
  else
    -- Late notice, or no credits left: the class counts as taken and staff are paid.
    update public.class_sessions set status = 'missed' where id = p_session_id;
    insert into public.attendance (session_id, attendee, mark, marked_by)
    values (p_session_id, 'student', 'absent', auth.uid())
    on conflict (session_id, attendee) do update set mark = 'absent';
    v_result := 'counts_as_taken';
  end if;

  insert into public.requests (family_id, student_id, session_id, type, status, details, resolution, resolved_at)
  values (v_family, v_student, p_session_id, 'cancel_class', 'resolved', nullif(trim(p_reason), ''), v_result, now());

  -- One notice each for the Teacher and the QC, with the time as they read it.
  for v_staff in
    select distinct u from public.teams t, unnest(array[t.teacher_id, t.qc_id]) u
     where t.id = v_s.team_id and u is not null
  loop
    perform private.notify(v_staff, 'class_cancelled', 'Class cancelled by the family',
      v_name || '''s class on ' || private.time_for(v_staff, v_s.starts_at) || ' was cancelled. '
      || case v_result when 'makeup_credit' then 'A makeup class will be booked.'
                       else 'Late cancellation: the class counts as taken.' end,
      jsonb_build_object('session_id', p_session_id));
  end loop;
  return v_result;
end $$;

revoke execute on function public.cancel_class(uuid, text) from public, anon;
grant execute on function public.cancel_class(uuid, text) to authenticated, service_role;
