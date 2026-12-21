-- B-002: staff and parents can't change who a learner is or which family
-- they belong to.
--
-- The update policy on students lets the parent, the team and the office
-- edit a learner row, with no column limit. This trigger limits the columns
-- for direct writes from the app:
-- * Teacher or QC: only level and course.
-- * Parent: not family_id, gender, category or status (name and age are fine).
-- * Coordinator and Admin: everything.
-- Server functions (security definer, for example save_assessment), the
-- service role and SQL run as the database owner are not limited: the check
-- runs only when the current role is "authenticated".

create or replace function private.guard_learner_fields()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if current_user <> 'authenticated' or private.is_office() then
    return new;
  end if;
  if old.family_id = private.my_family_id() then
    if (new.family_id, new.gender, new.category, new.status)
       is distinct from (old.family_id, old.gender, old.category, old.status) then
      raise exception 'Only the office can change a learner''s family, gender, category or status'
        using errcode = '42501';
    end if;
    return new;
  end if;
  if (to_jsonb(new) - 'level' - 'course') is distinct from (to_jsonb(old) - 'level' - 'course') then
    raise exception 'Teachers and QCs can change only a learner''s level and course' using errcode = '42501';
  end if;
  return new;
end $$;

create trigger students_guard_fields before update on public.students
  for each row execute function private.guard_learner_fields();
