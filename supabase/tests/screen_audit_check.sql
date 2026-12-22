-- Screen audit: a learner reading a report leaves the parent's unread mark.
-- Runs on top of supabase/demo_people.sql, in a transaction, and rolls back.
begin;
create temp table ids as
select (select cs.id from public.class_sessions cs join public.enrollments e on e.id = cs.enrollment_id
          join public.students s on s.id = e.student_id
         where s.full_name = 'Yusuf' order by cs.starts_at limit 1) as yusuf_class;
grant select on ids to authenticated;
insert into public.daily_reports (session_id, qc_notes, sent_at) values ((select yusuf_class from ids), 'Read well', now())
on conflict (session_id) do update set sent_at = now(), read_at = null;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a2', true); -- Yusuf
select public.mark_report_read((select yusuf_class from ids));
reset role;
do $$ begin
  assert (select read_at from public.daily_reports where session_id = (select yusuf_class from ids)) is null,
    'FAIL: the learner cleared the parent''s unread mark';
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000a0', true); -- Ahmed (parent)
select public.mark_report_read((select yusuf_class from ids));
reset role;
do $$ begin
  assert (select read_at from public.daily_reports where session_id = (select yusuf_class from ids)) is not null,
    'FAIL: the parent could not mark the report read';
end $$;

select 'SCREEN AUDIT CHECK PASSED';
rollback;
