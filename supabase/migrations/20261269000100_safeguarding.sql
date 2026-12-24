-- B-026 (R1-26): report a safeguarding concern, to a named lead.
--
-- * public.safeguarding_concerns: one row per concern. Anyone signed in
--   (QC, Teacher, Coordinator, Admin, scholar, parent, learner, reader) can
--   report through report_concern(). The row keeps the reporter, the time,
--   what was seen and when, and the learner's name as written at the time.
--   Deleting a family, a learner or the reporter never deletes a concern
--   (the links are set to null; the words stay).
-- * The Designated Safeguarding Lead (DSL) and the deputy are named by the
--   Admin (app_settings safeguarding_lead_id / safeguarding_deputy_id,
--   through admin_set_safeguarding_leads). Only they read concerns: not the
--   family, the team, other staff, the Admin (unless named) or the reporter
--   after sending. There are no direct writes for anyone signed in.
-- * The lead and deputy are told at once, with a title that names no
--   learner ("New safeguarding concern"), because it shows on a lock screen.
--   With no lead named, the concern is still stored and every Admin is told
--   "A concern was reported. Name a safeguarding lead in Settings."
-- * The scholar call's "Report a concern" now goes here too: the old
--   scholar_call_concerns rows are copied in, the old table and its Admin
--   list are gone.
-- * The `safeguarding` module stays locked on (B-068): reporting can never be
--   switched off.

insert into public.app_settings (key, value) values
  ('safeguarding_lead_id', 'null'),
  ('safeguarding_deputy_id', 'null')
on conflict (key) do nothing;

create table public.safeguarding_concerns (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid references public.profiles (id) on delete set null,
  reporter_name text not null default '',
  reporter_role text not null default '',
  student_id uuid references public.students (id) on delete set null,
  family_id uuid references public.families (id) on delete set null,
  learner_name text,
  what text not null check (length(trim(what)) between 1 and 4000),
  happened text not null default '' check (length(happened) <= 200),
  source text not null default 'app' check (source ~ '^[a-z_]{1,40}$'),
  context jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index safeguarding_concerns_created on public.safeguarding_concerns (created_at desc);
alter table public.safeguarding_concerns enable row level security;
revoke all on public.safeguarding_concerns from anon, authenticated;
grant select on public.safeguarding_concerns to authenticated;

-- The named lead or deputy (never null for anyone else).
create or replace function private.safeguarding_lead_ids()
returns uuid[] language sql stable security definer set search_path = '' as $$
  select array_remove(array[
    nullif(private.setting_text('safeguarding_lead_id'), '')::uuid,
    nullif(private.setting_text('safeguarding_deputy_id'), '')::uuid], null)
$$;

create or replace function private.is_safeguarding_lead()
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and auth.uid() = any (private.safeguarding_lead_ids())
$$;

create policy "only the safeguarding lead and deputy read concerns" on public.safeguarding_concerns
  for select to authenticated using ((select private.is_safeguarding_lead()));

-- Who the lead and deputy are, and whether the caller is one of them.
create or replace function public.safeguarding_status()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'lead_named', nullif(private.setting_text('safeguarding_lead_id'), '') is not null,
    'is_lead', private.is_safeguarding_lead(),
    'lead_id', case when private.is_admin() then nullif(private.setting_text('safeguarding_lead_id'), '') end,
    'deputy_id', case when private.is_admin() then nullif(private.setting_text('safeguarding_deputy_id'), '') end,
    'lead_name', (select full_name from public.profiles
                   where id = nullif(private.setting_text('safeguarding_lead_id'), '')::uuid),
    'deputy_name', (select full_name from public.profiles
                     where id = nullif(private.setting_text('safeguarding_deputy_id'), '')::uuid))
$$;

-- The Admin names the lead and the deputy (staff only; null clears).
create or replace function public.admin_set_safeguarding_leads(p_lead_id uuid, p_deputy_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'only the Admin names the safeguarding lead' using errcode = '42501';
  end if;
  if p_lead_id is null and p_deputy_id is not null then
    raise exception 'Name the lead first' using errcode = '22023';
  end if;
  if p_lead_id is not null and p_lead_id = p_deputy_id then
    raise exception 'The lead and the deputy must be two different people' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(array[p_lead_id, p_deputy_id]) x(id)
             where x.id is not null
               and not exists (select 1 from public.profiles p
                               where p.id = x.id and p.role in ('admin', 'coordinator', 'qc', 'teacher'))) then
    raise exception 'The lead and deputy must be staff (Admin, Coordinator, QC or Teacher)' using errcode = '22023';
  end if;
  perform set_config('rattil.safeguarding_rpc', 'on', true);
  update public.app_settings set value = coalesce(to_jsonb(p_lead_id::text), 'null'::jsonb), updated_at = now()
   where key = 'safeguarding_lead_id';
  update public.app_settings set value = coalesce(to_jsonb(p_deputy_id::text), 'null'::jsonb), updated_at = now()
   where key = 'safeguarding_deputy_id';
  perform set_config('rattil.safeguarding_rpc', 'off', true);
  insert into public.audit_log (actor_id, table_name, row_id, action, new_data)
  values (auth.uid(), 'app_settings', 'safeguarding_leads', 'UPDATE',
          jsonb_build_object('lead_id', p_lead_id, 'deputy_id', p_deputy_id));
end $$;

-- The lead's settings cannot be changed by a direct write (only the RPC).
create or replace function private.guard_safeguarding_settings()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and coalesce(current_setting('rattil.safeguarding_rpc', true), '') <> 'on'
     and new.value is distinct from old.value then
    raise exception 'Name the safeguarding lead in Settings, Safeguarding' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger app_settings_safeguarding_guard before update on public.app_settings
  for each row when (old.key in ('safeguarding_lead_id', 'safeguarding_deputy_id'))
  execute function private.guard_safeguarding_settings();

-- Report a concern. Every signed-in person may; nothing is returned that
-- lets the reporter read it again.
create or replace function public.report_concern(
  p_what text, p_happened text default '', p_student_id uuid default null, p_learner_name text default null,
  p_source text default 'app', p_context jsonb default '{}'
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_student public.students;
  v_name text := nullif(trim(coalesce(p_learner_name, '')), '');
  v_leads uuid[] := private.safeguarding_lead_ids();
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_what, ''))) = 0 or length(p_what) > 4000 then
    raise exception 'Write what you saw or heard (up to 4000 characters)' using errcode = '22023';
  end if;
  if length(coalesce(p_happened, '')) > 200 then
    raise exception 'Keep "when" short (up to 200 characters)' using errcode = '22023';
  end if;
  if p_student_id is not null then
    select * into v_student from public.students where id = p_student_id;
    -- Only a learner the reporter may see is linked; otherwise the name typed is kept.
    if v_student.id is not null and private.can_see_student(v_student.id) then
      v_name := coalesce(v_name, v_student.full_name);
    else
      v_student := null;
    end if;
  end if;
  insert into public.safeguarding_concerns (reporter_id, reporter_name, reporter_role, student_id, family_id, learner_name,
                                            what, happened, source, context)
  values (auth.uid(), coalesce(private.person_name(auth.uid()), ''), coalesce(private.my_role()::text, ''),
          v_student.id, v_student.family_id, left(v_name, 200), trim(p_what), trim(coalesce(p_happened, '')),
          case when coalesce(p_source, '') ~ '^[a-z_]{1,40}$' then p_source else 'app' end,
          case when jsonb_typeof(p_context) = 'object' then p_context else '{}'::jsonb end)
  returning id into v_id;

  if cardinality(v_leads) > 0 then
    perform private.notify(x.id, 'safeguarding', 'New safeguarding concern', 'Open Safeguarding in Rattil to read it.',
                           jsonb_build_object('concern_id', v_id))
    from unnest(v_leads) x(id);
  else
    perform private.notify(p.id, 'safeguarding', 'A concern was reported. Name a safeguarding lead in Settings.',
                           'Only the named lead and deputy can read concerns.', jsonb_build_object('route', '/admin'))
    from public.profiles p where p.role = 'admin' and p.status = 'active';
  end if;
  return v_id;
end $$;

-- The scholar call's "Report a concern": the caller or the scholar of that call.
create or replace function public.report_scholar_call_concern(p_booking_id uuid, p_details text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare b public.scholar_bookings;
begin
  select * into b from public.scholar_bookings where id = p_booking_id;
  if b.id is null or not (b.booker_id = auth.uid() or b.scholar_id = auth.uid()) then
    raise exception 'not your call' using errcode = '42501';
  end if;
  return public.report_concern(p_details, to_char(b.starts_at at time zone 'UTC', 'DD Mon YYYY HH24:MI') || ' UTC (scholar call)',
                               b.student_id, null, 'scholar_call',
                               jsonb_build_object('booking_id', b.id, 'scholar_name', private.person_name(b.scholar_id)));
end $$;

-- Old scholar call concerns move into the one list.
insert into public.safeguarding_concerns (reporter_id, reporter_name, reporter_role, what, happened, source, context, created_at)
select c.reporter_id, coalesce(private.person_name(c.reporter_id), ''), coalesce((select role::text from public.profiles where id = c.reporter_id), ''),
       c.details, coalesce(to_char(b.starts_at at time zone 'UTC', 'DD Mon YYYY HH24:MI') || ' UTC (scholar call)', ''),
       'scholar_call',
       jsonb_strip_nulls(jsonb_build_object('booking_id', c.booking_id,
                                            'scholar_name', case when b.id is not null then private.person_name(b.scholar_id) end,
                                            'earlier_outcome', c.outcome)),
       c.created_at
from public.scholar_call_concerns c left join public.scholar_bookings b on b.id = c.booking_id;

drop function public.scholar_call_concerns_list();
drop function public.close_scholar_call_concern(uuid, text);
drop table public.scholar_call_concerns;

-- The lead and deputy read the list (the reporter's name, the learner's name
-- as written, the scholar for a call).
create or replace function public.safeguarding_concerns_list()
returns setof public.safeguarding_concerns language sql stable security invoker set search_path = '' as $$
  select * from public.safeguarding_concerns order by created_at desc
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.safeguarding_status()',
    'public.admin_set_safeguarding_leads(uuid, uuid)',
    'public.report_concern(text, text, uuid, text, text, jsonb)',
    'public.report_scholar_call_concern(uuid, text)',
    'public.safeguarding_concerns_list()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
  foreach f in array array['private.safeguarding_lead_ids()', 'private.is_safeguarding_lead()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function private.guard_safeguarding_settings() from public, anon;
