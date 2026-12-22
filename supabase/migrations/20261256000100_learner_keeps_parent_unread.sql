-- Screen audit: a learner opening a daily report must not clear the
-- parent's "unread" mark. Only the parent of the family marks it read.
create or replace function public.mark_report_read(p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role() is distinct from 'parent' then
    return; -- learners and staff read reports without marking them read
  end if;
  update public.daily_reports r set read_at = coalesce(r.read_at, now())
  where r.session_id = p_session_id
    and r.sent_at is not null
    and exists (select 1 from public.class_sessions cs
                join public.enrollments e on e.id = cs.enrollment_id
                join public.students s on s.id = e.student_id
                where cs.id = p_session_id and s.family_id = private.my_family_id());
end $$;

revoke execute on function public.mark_report_read(uuid) from public, anon;
grant execute on function public.mark_report_read(uuid) to authenticated, service_role;
