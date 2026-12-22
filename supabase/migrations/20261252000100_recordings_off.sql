-- B-008 (R1-8): the class recording add-on is off, and not charged, until
-- recordings exist.
--
-- * app_settings `recordings_enabled` (false) is the switch for everyone. It
--   is the gate of a new module, `class_recordings` (parents), so the Admin
--   turns it on in Settings ("Class recordings") or in Modules, and can still
--   narrow it per person (B-068).
-- * quote_family adds the recording price only while the module is on for
--   the family's parent; otherwise 0, even for an enrollment that asked for
--   it (recording_addon stays true, so turning it on later charges again).
-- * submit_onboarding (20261252000300) stores recording_addon only while it
--   is on.

insert into public.app_settings (key, value) values ('recordings_enabled', 'false')
on conflict (key) do nothing;

insert into public.modules (key, area, name, description, roles, default_on, locked, gate, sort) values
  ('class_recordings', 'Video', 'Class recordings',
   'The "Record classes" add-on (coming soon). Off: not offered and not charged. The switch for everyone is in Settings.',
   '{parent}', true, false, 'recordings_enabled', 802)
on conflict (key) do nothing;

-- Is the recording add-on charged for this family? quote_family runs as the
-- caller, who can't run private.module_on, so this asks for it.
create or replace function private.recording_charged(p_family_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select private.module_on(f.parent_id, 'class_recordings') from public.families f where f.id = p_family_id), false)
$$;
revoke execute on function private.recording_charged(uuid) from public, anon;
grant execute on function private.recording_charged(uuid) to authenticated, service_role;

-- As 20261220000500_billing, with the recording add-on only while it is on.
create or replace function public.quote_family(p_family_id uuid)
returns table (enrollment_id uuid, student_name text, description text, base_cents int, female_cents int,
               recording_cents int, discount_cents int, total_cents int, currency public.currency)
language sql stable security invoker set search_path = '' as $$
  with fam as (
    select id, currency from public.families
    where id = p_family_id
      -- the family itself, office staff, or the server (webhooks, no user)
      and (auth.uid() is null or private.is_office() or id = private.my_family_id())
  ),
  settings as (
    select coalesce((select (value)::int from public.app_settings where key = 'sibling_discount_pct'), 0) as pct,
           (select value from public.app_settings where key = 'recording_addon_prices') as rec,
           private.recording_charged(p_family_id) as rec_on
  ),
  lines as (
    select e.id, e.created_at, s.full_name, p.class_minutes, s.course,
           coalesce((p.prices ->> fam.currency::text)::int, 0) as base,
           case when e.teacher_gender = 'female' then coalesce((p.female_premium ->> fam.currency::text)::int, 0) else 0 end as female,
           case when e.recording_addon and settings.rec_on then coalesce((settings.rec ->> fam.currency::text)::int, 0) else 0 end as rec,
           fam.currency
    from fam
    cross join settings
    join public.students s on s.family_id = fam.id
    join public.enrollments e on e.student_id = s.id and e.status in ('awaiting_team', 'active', 'paused')
    join public.plans p on p.id = e.plan_id
  ),
  ranked as (
    select l.*, row_number() over (order by l.base + l.female desc, l.created_at) as rnk from lines l
  )
  select r.id, r.full_name,
         r.full_name || ': ' || initcap(replace(r.course::text, '_', ' ')) || ', ' || r.class_minutes || ' min, 5 days a week',
         r.base, r.female, r.rec,
         case when r.rnk = 1 then 0 else round((r.base + r.female) * (select pct from settings) / 100.0)::int end,
         r.base + r.female + r.rec - case when r.rnk = 1 then 0 else round((r.base + r.female) * (select pct from settings) / 100.0)::int end,
         r.currency
  from ranked r
  order by r.created_at
$$;
revoke execute on function public.quote_family(uuid) from public, anon;
grant execute on function public.quote_family(uuid) to authenticated, service_role;
