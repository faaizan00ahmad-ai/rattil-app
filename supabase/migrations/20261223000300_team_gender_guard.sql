-- B-005: a learner who asked for a female Teacher or QC never gets a male
-- one, whoever changes the team and however.
--
-- admin_update_team checked the Teacher only, and a Coordinator could update
-- teams directly with no check at all. This trigger checks every change of a
-- team's Teacher or QC against each learner on the team (active, paused or
-- held for the team), so the RPC and direct updates are both covered.

create or replace function private.guard_team_genders()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.teacher_id is distinct from old.teacher_id
     and (select gender from public.staff_profiles where user_id = new.teacher_id) is distinct from 'female'
     and exists (select 1 from public.enrollments e
                 where e.team_id = new.id and e.status in ('awaiting_team', 'active', 'paused')
                   and e.teacher_gender = 'female') then
    raise exception 'A learner on this team asked for a female Teacher.' using errcode = '22023';
  end if;
  if new.qc_id is distinct from old.qc_id
     and (select gender from public.staff_profiles where user_id = new.qc_id) is distinct from 'female'
     and exists (select 1 from public.enrollments e
                 where e.team_id = new.id and e.status in ('awaiting_team', 'active', 'paused')
                   and e.qc_gender = 'female') then
    raise exception 'A learner on this team asked for a female QC.' using errcode = '22023';
  end if;
  return new;
end $$;

create trigger teams_guard_genders before update of teacher_id, qc_id on public.teams
  for each row execute function private.guard_team_genders();

-- Change who teaches a team. Classes follow the team, so every learner on it
-- gets the new Teacher or QC from the next class. The female-staff check is
-- the trigger above (same message for the app).
create or replace function public.admin_update_team(p_team_id uuid, p_name text, p_teacher_id uuid, p_qc_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'admin only' using errcode = '42501';
  end if;
  if p_teacher_id = p_qc_id then
    raise exception 'the Teacher and the QC must be two different people' using errcode = '22023';
  end if;
  if (select role from public.profiles where id = p_teacher_id) is distinct from 'teacher' then
    raise exception 'pick a Quran Teacher as the teacher' using errcode = '22023';
  end if;
  if (select role from public.profiles where id = p_qc_id) is distinct from 'qc' then
    raise exception 'pick a QC as the QC' using errcode = '22023';
  end if;
  update public.teams set name = coalesce(nullif(trim(p_name), ''), name), teacher_id = p_teacher_id, qc_id = p_qc_id
   where id = p_team_id;
  if not found then
    raise exception 'no such team' using errcode = 'P0002';
  end if;
end $$;

revoke execute on function public.admin_update_team(uuid, text, uuid, uuid) from public, anon;
grant execute on function public.admin_update_team(uuid, text, uuid, uuid) to authenticated, service_role;
