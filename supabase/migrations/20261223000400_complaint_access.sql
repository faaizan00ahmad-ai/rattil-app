-- B-006: complaints go only through the RPCs; a QC can't see or close
-- complaints about herself.
--
-- * Parents and staff no longer insert requests directly (raise_complaint,
--   cancel_class and the other RPCs do it, with the level, deadline and
--   notifications). Only the office inserts or updates requests directly.
-- * A QC never sees a complaint about the QC (category 'qc'), nor its
--   timeline. On complaints she can see, staff-only notes are shown to her
--   only while the complaint is at level 1 (hers); from level 2 they are for
--   the office. The Teacher and the family see public events only.
-- * request_action and handle_request refuse a QC on a complaint about the QC
--   or above level 1.

drop policy "parent or staff raises request" on public.requests;
create policy "office raises request" on public.requests for insert to authenticated
  with check (private.is_office());

drop policy "staff handles request" on public.requests;
create policy "office handles request" on public.requests for update to authenticated
  using (private.is_office()) with check (private.is_office());

drop policy "see requests" on public.requests;
create policy "see requests" on public.requests for select to authenticated
  using (private.can_see_family(family_id)
         and not (category = 'qc' and private.my_role() = 'qc'));

drop policy "see request timeline" on public.request_events;
create policy "see request timeline" on public.request_events for select to authenticated
  using (exists (select 1 from public.requests r
                 where r.id = request_id and private.can_see_family(r.family_id)
                   and not (r.category = 'qc' and private.my_role() = 'qc')
                   and (public or private.is_office()
                        or (private.my_role() = 'qc' and r.level = 1))));

-- Whether the caller (QC or office) may work this request.
create or replace function private.can_handle_request(r public.requests)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_office()
      or (private.my_role() = 'qc' and private.can_see_family(r.family_id)
          and r.category <> 'qc' and r.level = 1)
$$;

-- One action on a complaint by QC, Coordinator or Admin:
--   acknowledge, reply (family sees it), note (staff only), priority,
--   escalate (reason needed), resolve or reject (answer needed).
-- A QC acts only on level-1 complaints that are not about the QC.
create or replace function public.request_action(p_request_id uuid, p_action text, p_note text default null,
                                                 p_priority text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r public.requests;
  v_rank int := case private.my_role() when 'qc' then 1 when 'coordinator' then 2 when 'admin' then 3 else 0 end;
  v_note text := nullif(trim(p_note), '');
begin
  select * into r from public.requests where id = p_request_id for update;
  if not found or v_rank = 0 or not private.can_see_family(r.family_id) then
    raise exception 'only QC or office staff handle complaints' using errcode = '42501';
  end if;
  if not private.can_handle_request(r) then
    raise exception 'this complaint is with the % now', case when r.level = 3 then 'Admin' else 'Coordinator' end
      using errcode = '42501';
  end if;
  if r.status in ('resolved', 'rejected') then
    raise exception 'this complaint is closed' using errcode = '22023';
  end if;
  if p_action in ('resolve', 'reject', 'escalate', 'priority', 'acknowledge') and v_rank < r.level then
    raise exception 'this complaint is with the % now', case r.level when 2 then 'Coordinator' else 'Admin' end
      using errcode = '42501';
  end if;

  case p_action
  when 'acknowledge' then
    update public.requests set status = 'in_progress', acknowledged_at = coalesce(acknowledged_at, now()), handled_by = auth.uid()
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), 'acknowledged', coalesce(v_note, 'We have received your complaint and are looking into it.'), true);
    perform private.notify_family(r.id, 'We are looking into it', coalesce(v_note, 'We have received your complaint.'));
  when 'reply' then
    if v_note is null then raise exception 'write a reply' using errcode = '22023'; end if;
    update public.requests set status = case when status = 'open' then 'in_progress' else status end,
                               acknowledged_at = coalesce(acknowledged_at, now())
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public) values (r.id, auth.uid(), 'replied', v_note, true);
    perform private.notify_family(r.id, 'Reply about your complaint', v_note);
  when 'note' then
    if v_note is null then raise exception 'write a note' using errcode = '22023'; end if;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'note', v_note);
  when 'priority' then
    if p_priority not in ('low', 'normal', 'high', 'urgent') then
      raise exception 'priority is low, normal, high or urgent' using errcode = '22023';
    end if;
    update public.requests set priority = p_priority, due_at = private.complaint_due(p_priority) where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'priority', p_priority);
  when 'escalate' then
    if v_note is null then raise exception 'say why it needs escalating' using errcode = '22023'; end if;
    if r.level >= 3 then raise exception 'already with the Admin' using errcode = '22023'; end if;
    update public.requests set level = r.level + 1, status = 'escalated', due_at = private.complaint_due(r.priority)
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note) values (r.id, auth.uid(), 'escalated', v_note);
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), 'escalated', 'Passed to our senior team.', true);
    perform private.notify_level(r.id, r.level + 1, 'Complaint escalated to you', v_note);
  when 'resolve', 'reject' then
    if v_note is null then raise exception 'write the answer for the family' using errcode = '22023'; end if;
    update public.requests
       set status = case when p_action = 'resolve' then 'resolved'::public.request_status else 'rejected'::public.request_status end,
           resolution = v_note, resolved_at = now(), handled_by = auth.uid(),
           acknowledged_at = coalesce(acknowledged_at, now())
     where id = r.id;
    insert into public.request_events (request_id, actor_id, action, note, public)
    values (r.id, auth.uid(), case when p_action = 'resolve' then 'resolved' else 'rejected' end, v_note, true);
    perform private.notify_family(r.id, case when p_action = 'resolve' then 'Complaint resolved' else 'About your complaint' end, v_note);
  else
    raise exception 'unknown action %', p_action using errcode = '22023';
  end case;
end $$;

-- QC, Coordinator or Admin resolves, rejects or escalates a request. Now
-- security definer (the QC no longer updates requests directly), with the
-- same rule as request_action.
create or replace function public.handle_request(p_request_id uuid, p_status public.request_status, p_resolution text)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.requests; v_parent uuid;
begin
  if private.my_role() is null or private.my_role() not in ('qc', 'coordinator', 'admin') then
    raise exception 'only QC or office staff handle requests' using errcode = '42501';
  end if;
  select * into r from public.requests where id = p_request_id for update;
  if not found then
    raise exception 'request not found' using errcode = 'P0002';
  end if;
  if not private.can_handle_request(r) then
    raise exception 'only the office handles this request' using errcode = '42501';
  end if;
  update public.requests
     set status = p_status, resolution = nullif(trim(p_resolution), ''), handled_by = auth.uid(),
         resolved_at = case when p_status in ('resolved', 'rejected') then now() end
   where id = p_request_id;
  select f.parent_id into v_parent from public.families f where f.id = r.family_id;
  perform private.notify(v_parent, 'request_update', 'Update on your request', coalesce(p_resolution, p_status::text),
                         jsonb_build_object('request_id', p_request_id));
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.request_action(uuid, text, text, text)',
    'public.handle_request(uuid, public.request_status, text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function private.can_handle_request(public.requests) from public, anon;
grant execute on function private.can_handle_request(public.requests) to authenticated, service_role;
