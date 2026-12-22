-- B-009 (R1-9): a Google Meet room belongs to one family.
--
-- A QC keeps their Meet rooms and may reuse one, but a room another family
-- used in the last 60 days must not be given to this family: people from
-- the other family may still have the link, or be let in from the lobby.
--
-- * Any write of a class's meet_url (set_class_link, its Meet links screen,
--   the office) is refused with "This room belongs to another family. Make a
--   new meeting." when that link was on another family's class that was set
--   up or held in the last 60 days. A trigger, so every way in is covered.
-- * last_class_link offers only a link this family used (with this team).

create index if not exists class_sessions_meet_url on public.class_sessions (meet_url) where meet_url is not null;

-- The family a class belongs to.
create or replace function private.session_family(p_session_id uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select s.family_id from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  where cs.id = p_session_id
$$;

-- Was this link on another family's class in the last 60 days?
create or replace function private.meet_link_used_by_other_family(p_session_id uuid, p_url text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.class_sessions cs
    join public.enrollments e on e.id = cs.enrollment_id
    join public.students s on s.id = e.student_id
    where cs.meet_url = p_url
      and cs.id <> p_session_id
      and s.family_id is distinct from private.session_family(p_session_id)
      and greatest(coalesce(cs.meet_url_set_at, cs.starts_at), cs.starts_at) > now() - interval '60 days')
$$;

create or replace function private.guard_meet_room_family()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.meet_url is not null and new.meet_url is distinct from old.meet_url
     and private.meet_link_used_by_other_family(new.id, new.meet_url) then
    raise exception 'This room belongs to another family. Make a new meeting.' using errcode = '22023';
  end if;
  return new;
end $$;
create trigger meet_room_one_family before update of meet_url on public.class_sessions
  for each row execute function private.guard_meet_room_family();

-- As 20261223000500_report_and_link_reads: the link this team used last,
-- now only from this family's classes.
create or replace function public.last_class_link(p_session_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_class_qc(p_session_id) then
    return null;
  end if;
  return (select cs.meet_url from public.class_sessions cs
          join public.enrollments e on e.id = cs.enrollment_id
          join public.students s on s.id = e.student_id
          where cs.team_id = (select team_id from public.class_sessions where id = p_session_id)
            and s.family_id = private.session_family(p_session_id)
            and cs.meet_url is not null and cs.id <> p_session_id
            and not private.meet_link_used_by_other_family(p_session_id, cs.meet_url)
          order by cs.meet_url_set_at desc nulls last
          limit 1);
end $$;

revoke execute on function public.last_class_link(uuid) from public, anon;
grant execute on function public.last_class_link(uuid) to authenticated, service_role;
revoke execute on function private.session_family(uuid), private.meet_link_used_by_other_family(uuid, text),
  private.guard_meet_room_family() from public, anon;
