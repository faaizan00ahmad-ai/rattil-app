-- Teacher and QC fixes from the UX reviews.
--
-- * B-137 / B-052: the daily report is due 2 hours after the class (docs/03:
--   "QC ... sends it within 2 hours of the class"; backlog D4 and B-052).
--   The setting report_due_hours was seeded at 12. It moves to 2 only where
--   nobody has saved it since: the row still has the timestamp of the insert
--   that also wrote late_start_minutes (20261222000100_qc_oversight). The
--   Admin's Save sets updated_at on the one row, so an Admin's value (even
--   12) is kept.
-- * B-144: a late cancellation is stored as a 'missed' class plus a resolved
--   cancel_class request. Teachers and QCs cannot read the family's requests
--   under RLS, so their Timetable said "Missed" instead of "Cancelled · counts
--   as taken". class_cancel_outcomes(ids) returns only the outcome of each
--   cancellation, for classes the caller may see.

-- ---------------------------------------------------------------- B-137 report due after 2 hours
insert into public.app_settings (key, value) values ('report_due_hours', '2')
on conflict (key) do nothing;

update public.app_settings s set value = '2'
 where s.key = 'report_due_hours' and s.value = '12'::jsonb
   and exists (select 1 from public.app_settings o
                where o.key = 'late_start_minutes' and o.updated_at = s.updated_at);

-- ---------------------------------------------------------------- B-144 cancellation outcome for staff
create or replace function public.class_cancel_outcomes(p_session_ids uuid[])
returns table (session_id uuid, outcome text)
language sql stable security definer set search_path = '' as $$
  select distinct on (r.session_id) r.session_id, r.resolution
    from public.requests r
   where r.session_id = any(p_session_ids)
     and r.type = 'cancel_class'
     and r.resolution in ('makeup_credit', 'counts_as_taken')
     and private.can_see_session(r.session_id)
   order by r.session_id, r.created_at desc
$$;
revoke execute on function public.class_cancel_outcomes(uuid[]) from public, anon;
grant execute on function public.class_cancel_outcomes(uuid[]) to authenticated, service_role;
