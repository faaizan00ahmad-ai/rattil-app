-- B-138: the QC starts classes with the team's Meet room.
--
-- meeting_rooms.team_room: one of the QC's saved rooms is the team room.
-- use_room_for_classes: puts that room on every class of the QC's in a
-- time range (tonight's shift) in one step. Each class goes through
-- set_class_link, so the B-009 rule still holds: a room another family
-- used in the last 60 days is refused for that class, and the result says
-- which classes were skipped and why.

alter table public.meeting_rooms add column team_room boolean not null default false;
create unique index meeting_rooms_one_team_room on public.meeting_rooms (owner_id) where team_room;

create or replace function public.use_room_for_classes(p_url text, p_from timestamptz, p_to timestamptz)
returns table (session_id uuid, student_name text, attached boolean, reason text)
language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  if private.my_role() is distinct from 'qc' then
    raise exception 'only a QC attaches a room to their classes' using errcode = '42501';
  end if;
  if p_to <= p_from or p_to - p_from > interval '26 hours' then
    raise exception 'pick one shift' using errcode = '22023';
  end if;
  for r in
    select cs.id, s.full_name
    from public.class_sessions cs
    join public.teams t on t.id = cs.team_id and t.qc_id = auth.uid()
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    where cs.starts_at >= p_from and cs.starts_at < p_to and cs.ends_at > now()
      and cs.status in ('scheduled', 'live')
    order by cs.starts_at
  loop
    begin
      perform public.set_class_link(r.id, p_url);
      session_id := r.id; student_name := r.full_name; attached := true; reason := null;
    exception when others then
      session_id := r.id; student_name := r.full_name; attached := false; reason := sqlerrm;
    end;
    return next;
  end loop;
end $$;

revoke execute on function public.use_room_for_classes(text, timestamptz, timestamptz) from public, anon;
grant execute on function public.use_room_for_classes(text, timestamptz, timestamptz) to authenticated, service_role;
