-- B-012 (R1-12): payroll flags classes marked present with no evidence.
--
-- Pay comes from attendance, which the QC marks. A class is flagged for the
-- Admin when someone (Teacher, QC or learner) is marked present or late but
-- there is no join record for them and no Google Meet link was set:
--   * join record: their Join class tap (class_checkins: the Teacher, the
--     QC, or the learner or parent for the learner), or the in-app room's
--     own join record (attendance.joined_at written by the LiveKit webhook,
--     which leaves marked_by empty);
--   * a Meet class can't be checked beyond its link, so a link counts.
-- This only flags: approval is not blocked (the reason on override is B-031).

create or replace function public.attendance_evidence_flags(p_month date)
returns table (session_id uuid, starts_at timestamptz, team_name text, learner text, attendee text, person_name text, mark text)
language plpgsql stable security definer set search_path = '' as $$
declare v_from timestamptz := date_trunc('month', p_month)::date;
begin
  if not private.is_office() then
    raise exception 'only the office sees payroll checks' using errcode = '42501';
  end if;
  return query
  select cs.id, cs.starts_at, t.name, s.full_name, a.attendee::text,
         case a.attendee when 'teacher' then tp.full_name when 'qc' then qp.full_name else s.full_name end,
         a.mark::text
  from public.attendance a
  join public.class_sessions cs on cs.id = a.session_id
  join public.teams t on t.id = cs.team_id
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  left join public.profiles tp on tp.id = t.teacher_id
  left join public.profiles qp on qp.id = t.qc_id
  where cs.starts_at >= v_from and cs.starts_at < (v_from::date + interval '1 month')
    and a.mark in ('present', 'late')
    and cs.meet_url is null
    and not (a.joined_at is not null and a.marked_by is null)
    and not exists (
      select 1 from public.class_checkins ci
      where ci.session_id = cs.id
        and case a.attendee
              when 'teacher' then ci.user_id = t.teacher_id
              when 'qc' then ci.user_id = t.qc_id
              else ci.user_id = s.user_id or ci.user_id = f.parent_id end)
  order by cs.starts_at, t.name, a.attendee;
end $$;

revoke execute on function public.attendance_evidence_flags(date) from public, anon;
grant execute on function public.attendance_evidence_flags(date) to authenticated, service_role;
