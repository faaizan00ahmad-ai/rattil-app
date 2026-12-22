-- B-068: Modules & permissions. The Admin switches every module on or off:
-- for everyone, per role, and per person.
--
--   public.modules          the catalogue: key, name, description, area, the
--                           roles it applies to (text, so roles added later,
--                           such as 'scholar', need no change here),
--                           default_on, locked (always on), gate.
--   public.module_settings  the Admin's choices: scope 'global' | 'role' |
--                           'person'. Resolution: person -> role -> global ->
--                           catalogue default. Locked modules are always on.
--
-- Gated modules: the Read side, donations and video already had global
-- switches in app_settings with their own server rules (reading needs the
-- content review; video keeps at least one way on). Those switches stay the
-- global gate: a gated module's "global" switch IS its app_settings key
-- (admin_set_module writes it, so the old rules still apply), and role and
-- person settings narrow it further. module_on = gate on AND resolution.
--
-- Video per person: one family or team can use a different provider. For a
-- class, private.class_video_on(session, provider) looks for a person
-- setting on the class's parent, then learner, then QC, then Teacher (the
-- first one found decides); without one, every participant's role setting
-- must allow it. If that leaves no way that is on, the global switches decide. private.class_provider uses it, so class_join_info,
-- mark_no_shows and the livekit-token check all follow.
--
-- Server enforcement: triggers on the tables behind each module refuse with
-- 42501 "This feature is turned off for your account" when the person doing
-- it (auth.uid(), whose role the module applies to) has it off. The office
-- acting for a family is not blocked by a family module. Push tokens and
-- class reminders are skipped quietly instead.
-- Direct writes to both tables are refused (no write policies); changes go
-- through admin_set_module / admin_clear_module_override (Admin only; the
-- Coordinator reads) and are written to audit_log.

-- ---------------------------------------------------------------- catalogue
create table public.modules (
  key text primary key check (key ~ '^[a-z][a-z0-9_]*$'),
  area text not null,
  name text not null,
  description text not null default '',
  roles text[] not null,
  default_on boolean not null default true,
  locked boolean not null default false,
  gate text,          -- app_settings key that is this module's global switch
  sort int not null default 0
);
alter table public.modules enable row level security;
revoke all on public.modules from anon, authenticated;
grant select on public.modules to authenticated;
create policy "signed in read the module catalogue" on public.modules for select to authenticated using (true);

insert into public.modules (key, area, name, description, roles, default_on, locked, gate, sort) values
  -- Always on (safety, legal, money records).
  ('sign_in', 'Account', 'Sign in', 'Signing in to Rattil.',
   '{parent,learner,teacher,qc,coordinator,admin,reader,scholar}', true, true, null, 10),
  ('account_privacy', 'Account', 'Delete account and copy my data', 'Required by data protection law.',
   '{parent,learner,teacher,qc,coordinator,admin,reader,scholar}', true, true, null, 11),
  ('safeguarding', 'Account', 'Safeguarding and consent', 'Consent records and reporting a safeguarding concern.',
   '{parent,learner,teacher,qc,coordinator,admin,reader,scholar}', true, true, null, 12),
  ('billing_records', 'Account', 'Billing and payment records', 'The parent''s bill, payments and receipts.',
   '{parent}', true, true, null, 13),
  -- Parent
  ('parent_today', 'Parent', 'Today', 'Today''s classes and Join class.', '{parent}', true, false, null, 100),
  ('parent_timetable', 'Parent', 'Timetable', 'Every class by day.', '{parent}', true, false, null, 101),
  ('parent_reports', 'Parent', 'Reports', 'Daily, weekly and assessment reports.', '{parent}', true, false, null, 102),
  ('parent_messages', 'Parent', 'Messages', 'Chat with the Teacher and QC.', '{parent}', true, false, null, 103),
  ('parent_change_time', 'Parent', 'Change class time', 'Move a learner to another time (twice a month).', '{parent}', true, false, null, 104),
  ('parent_cancel_class', 'Parent', 'Cancel a class', 'Cancel one class (make-up credit if early enough).', '{parent}', true, false, null, 105),
  ('parent_complaints', 'Parent', 'Complaints', 'Raise and follow complaints.', '{parent}', true, false, null, 106),
  ('parent_add_learner', 'Parent', 'Add a learner', 'Enrol another child or adult.', '{parent}', true, false, null, 107),
  ('parent_learner_logins', 'Parent', 'Learner app logins', 'Set up a username and PIN for a learner.', '{parent}', true, false, null, 108),
  ('parent_learner_view', 'Parent', 'Learner view', 'Open one child''s own app on the parent''s phone.', '{parent}', true, false, null, 109),
  -- Learner
  ('learner_home', 'Learner', 'Home', 'Next class, homework and the last remarks.', '{learner}', true, false, null, 200),
  ('learner_homework', 'Learner', 'Homework', 'Homework list and "I''ve done it".', '{learner}', true, false, null, 201),
  ('learner_progress', 'Learner', 'Progress', 'Quran journey, stars and reports.', '{learner}', true, false, null, 202),
  ('learner_timetable', 'Learner', 'Timetable', 'Every class by day.', '{learner}', true, false, null, 203),
  ('learner_messages', 'Learner', 'Messages', 'Chat with the Teacher and QC.', '{learner}', true, false, null, 204),
  -- Teacher
  ('teacher_today', 'Teacher', 'Today', 'Today''s classes.', '{teacher}', true, false, null, 300),
  ('teacher_accept', 'Teacher', 'Accept classes', 'Accept each class before it starts.', '{teacher}', true, false, null, 301),
  ('teacher_remarks', 'Teacher', 'Remarks', 'Write the lesson remarks after class.', '{teacher}', true, false, null, 302),
  ('teacher_timetable', 'Teacher', 'Timetable', 'Every class by day.', '{teacher}', true, false, null, 303),
  ('teacher_students', 'Teacher', 'Students', 'The Teacher''s learners.', '{teacher}', true, false, null, 304),
  ('teacher_pay', 'Teacher', 'Pay', 'Own pay from the payroll.', '{teacher}', true, false, null, 305),
  -- One thread per learner, shared by the family and the learner (no
  -- separate parent and learner threads), so one Messages module.
  ('teacher_messages', 'Teacher', 'Messages', 'Chat with families and learners.', '{teacher}', true, false, null, 306),
  -- QC
  ('qc_today', 'QC', 'Today', 'Today''s classes and starting them.', '{qc}', true, false, null, 400),
  ('qc_timetable', 'QC', 'Timetable', 'Every class by day.', '{qc}', true, false, null, 401),
  ('qc_meet_links', 'QC', 'Meet links', 'Prepare Google Meet rooms ahead.', '{qc}', true, false, null, 402),
  ('qc_assessments', 'QC', 'Assessments', 'Placement assessments.', '{qc}', true, false, null, 403),
  ('qc_daily_reports', 'QC', 'Daily reports', 'Send each class''s daily report.', '{qc}', true, false, null, 404),
  ('qc_weekly_reports', 'QC', 'Weekly reports', 'Send the weekly reports.', '{qc}', true, false, null, 405),
  ('qc_complaints', 'QC', 'Complaints', 'Handle complaints first.', '{qc}', true, false, null, 406),
  ('qc_team', 'QC', 'Team attendance', 'The team''s attendance sheet.', '{qc}', true, false, null, 407),
  ('qc_messages', 'QC', 'Messages', 'Chat with families and learners.', '{qc}', true, false, null, 408),
  -- Coordinator
  ('coord_classes', 'Coordinator', 'Classes monitor', 'Watch every class.', '{coordinator}', true, false, null, 500),
  ('coord_qcs', 'Coordinator', 'QC scorecards', 'How each QC is doing.', '{coordinator}', true, false, null, 501),
  ('coord_allotment', 'Coordinator', 'Allotment', 'Place new learners in a team.', '{coordinator}', true, false, null, 502),
  ('coord_requests', 'Coordinator', 'Requests', 'Time changes and other requests.', '{coordinator}', true, false, null, 503),
  ('coord_complaints', 'Coordinator', 'Complaints', 'Complaints the QC could not settle.', '{coordinator}', true, false, null, 504),
  -- Read side (gates: the Read side switches; reading needs the content review)
  ('read_quran', 'Quran and Adhkar', 'Read Quran', 'The Quran reader, bookmarks and place.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'read_quran_enabled', 600),
  ('quran_audio', 'Quran and Adhkar', 'Listen to the Quran', 'Recitation per ayah.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'quran_audio_enabled', 601),
  ('read_adhkar', 'Quran and Adhkar', 'Adhkar', 'Morning and evening adhkar with a counter.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'read_adhkar_enabled', 602),
  ('tasbeeh', 'Quran and Adhkar', 'Tasbeeh counter', 'A tap counter for dhikr.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, 'tasbeeh_enabled', 603),
  ('reader_enroll', 'Quran and Adhkar', 'Learn with a teacher', 'Enrol from a free reading account.', '{reader}', true, false, null, 604),
  -- Donations (gate: donations_enabled)
  ('donations', 'Donations', 'Donate', 'Give to the academy''s causes.',
   '{reader,parent,teacher,qc,coordinator,admin,scholar}', true, false, 'donations_enabled', 700),
  -- Video (gates: how classes run)
  ('video_meet', 'Video', 'Google Meet', 'Classes on Google Meet.', '{parent,learner,teacher,qc}', true, false, 'video_meet_enabled', 800),
  ('video_livekit', 'Video', 'In-app video', 'Classes in the Rattil class room.', '{parent,learner,teacher,qc}', true, false, 'video_livekit_enabled', 801),
  -- Notifications
  ('notifications_push', 'Notifications', 'Push notifications', 'Notices on the phone''s lock screen.',
   '{parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, null, 900),
  ('class_reminders', 'Notifications', 'Class reminders', 'A reminder before each class.', '{parent,learner,teacher,qc}', true, false, null, 901),
  -- Scholars (B-071; the role may arrive after this migration)
  ('ask_scholar', 'Scholars', 'Ask a scholar', 'Send a question to a scholar.', '{reader,parent,scholar}', true, false, null, 1000),
  ('book_scholar', 'Scholars', 'Book a call with a scholar', 'Book a video call in a scholar''s free time.', '{reader,parent,scholar}', true, false, null, 1001),
  ('qa_library', 'Scholars', 'Q&A library', 'Answered questions, published without names.',
   '{reader,parent,learner,teacher,qc,coordinator,admin,scholar}', true, false, null, 1002),
  ('scholar_questions', 'Scholars', 'Answer questions', 'The scholar''s question queue.', '{scholar}', true, false, null, 1003),
  ('scholar_calls', 'Scholars', 'Calls and availability', 'The scholar''s free times and booked calls.', '{scholar}', true, false, null, 1004)
on conflict (key) do nothing;

-- ---------------------------------------------------------------- settings
create table public.module_settings (
  id uuid primary key default gen_random_uuid(),
  module_key text not null references public.modules (key) on delete cascade,
  scope text not null check (scope in ('global', 'role', 'person')),
  role text,
  person_id uuid references public.profiles (id) on delete cascade,
  enabled boolean not null,
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now(),
  check ((scope = 'global' and role is null and person_id is null)
      or (scope = 'role' and role is not null and person_id is null)
      or (scope = 'person' and role is null and person_id is not null))
);
create unique index module_settings_global on public.module_settings (module_key) where scope = 'global';
create unique index module_settings_role on public.module_settings (module_key, role) where scope = 'role';
create unique index module_settings_person on public.module_settings (module_key, person_id) where scope = 'person';
create index module_settings_person_id on public.module_settings (person_id) where person_id is not null;

alter table public.module_settings enable row level security;
revoke all on public.module_settings from anon, authenticated;
grant select on public.module_settings to authenticated;
-- The office reads every setting; everyone reads the global and role ones
-- and their own person ones. No write policies: changes go through the RPCs.
create policy "read module settings" on public.module_settings for select to authenticated
  using (scope in ('global', 'role') or person_id = auth.uid() or private.is_office());

create trigger audit_module_settings after insert or update or delete on public.module_settings
  for each row execute function private.audit();

-- ---------------------------------------------------------------- resolution
-- A gate (app_settings switch) is on. Reading and listening also need the
-- content review, as before (B-069); video and donations their own switch.
create or replace function private.module_gate_on(p_gate text)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_gate is null
      or (coalesce((select (value #>> '{}') = 'true' from public.app_settings where key = p_gate), false)
          and (not private.is_reviewed_switch(p_gate) or private.read_content_reviewed()))
$$;

-- The Admin's choice for this person (person -> role -> global -> default),
-- without the gate. Locked modules and unknown keys are on.
create or replace function private.module_choice(p_user uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select case
    when m.key is null then true
    when m.locked then true
    else coalesce(
      (select s.enabled from public.module_settings s where s.module_key = m.key and s.scope = 'person' and s.person_id = p_user),
      (select s.enabled from public.module_settings s
        where s.module_key = m.key and s.scope = 'role'
          and s.role = (select p.role::text from public.profiles p where p.id = p_user)),
      (select s.enabled from public.module_settings s where s.module_key = m.key and s.scope = 'global'),
      m.default_on)
    end
  from (select 1) one
  left join public.modules m on m.key = p_key
$$;

-- Is this module on for this person? Gate and choice.
create or replace function private.module_on(p_user uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.module_choice(p_user, p_key)
     and coalesce((select m.locked or private.module_gate_on(m.gate) from public.modules m where m.key = p_key), true)
$$;

-- Refuse when the caller has this module off. Only for people the module
-- applies to (the office acting for a family is not blocked by a family module).
create or replace function private.require_module(p_key text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_role text := (select role::text from public.profiles where id = auth.uid());
begin
  if auth.uid() is null or v_role is null then
    return;
  end if;
  if not exists (select 1 from public.modules where key = p_key and v_role = any (roles)) then
    return;
  end if;
  if not private.module_on(auth.uid(), p_key) then
    raise exception 'This feature is turned off for your account' using errcode = '42501', hint = p_key;
  end if;
end $$;

-- The caller's modules: { key: on } for every module in the catalogue.
create or replace function public.my_modules()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(m.key, private.module_on(auth.uid(), m.key)), '{}'::jsonb)
  from public.modules m
  where auth.uid() is not null
$$;

-- One person's modules, with where each value comes from (Admin and
-- Coordinator; anyone for themselves).
create or replace function public.person_modules(p_person uuid)
returns table (module_key text, enabled boolean, source text, person_setting boolean)
language plpgsql stable security definer set search_path = '' as $$
declare v_role text := (select role::text from public.profiles where id = p_person);
begin
  if not (private.is_office() or p_person = auth.uid()) then
    raise exception 'only the office sees another person''s modules' using errcode = '42501';
  end if;
  return query
  select m.key,
         private.module_on(p_person, m.key),
         case
           when m.locked then 'locked'
           when ps.enabled is not null then 'person'
           when rs.enabled is not null then 'role'
           when gs.enabled is not null or m.gate is not null then 'global'
           else 'default' end,
         ps.enabled
  from public.modules m
  left join public.module_settings ps on ps.module_key = m.key and ps.scope = 'person' and ps.person_id = p_person
  left join public.module_settings rs on rs.module_key = m.key and rs.scope = 'role' and rs.role = v_role
  left join public.module_settings gs on gs.module_key = m.key and gs.scope = 'global'
  where v_role = any (m.roles)
  order by m.sort;
end $$;

-- Everyone the Admin can set modules for.
create or replace function public.module_people()
returns table (id uuid, full_name text, role text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_office() then
    raise exception 'only the office lists people' using errcode = '42501';
  end if;
  return query select p.id, p.full_name, p.role::text from public.profiles p order by p.role::text, p.full_name;
end $$;

-- ---------------------------------------------------------------- Admin changes
create or replace function private.check_module_target(p_key text, p_scope text, p_role text, p_person uuid)
returns public.modules language plpgsql stable security definer set search_path = '' as $$
declare v_m public.modules;
begin
  if not private.is_admin() then
    raise exception 'Only the Admin changes modules' using errcode = '42501';
  end if;
  select * into v_m from public.modules where key = p_key;
  if v_m.key is null then
    raise exception 'no such module: %', p_key using errcode = '22023';
  end if;
  if v_m.locked then
    raise exception '% is always on and can''t be changed', v_m.name using errcode = '22023';
  end if;
  if p_scope not in ('global', 'role', 'person') then
    raise exception 'scope must be global, role or person' using errcode = '22023';
  end if;
  if p_scope = 'role' and (p_role is null or not (p_role = any (v_m.roles))) then
    raise exception '% does not apply to %', v_m.name, coalesce(p_role, 'no role') using errcode = '22023';
  end if;
  if p_scope = 'person' and not exists (
       select 1 from public.profiles p where p.id = p_person and p.role::text = any (v_m.roles)) then
    raise exception '% does not apply to this person', v_m.name using errcode = '22023';
  end if;
  return v_m;
end $$;

create or replace function public.admin_set_module(p_key text, p_scope text, p_role text, p_person_id uuid, p_enabled boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_m public.modules := private.check_module_target(p_key, p_scope, p_role, p_person_id);
  v_other text;
begin
  if p_enabled is null then
    raise exception 'say on or off' using errcode = '22023';
  end if;
  if p_scope = 'global' and v_m.gate is not null then
    -- The module's global switch is its old setting, with its old rules.
    if v_m.gate in ('video_meet_enabled', 'video_livekit_enabled') then
      v_other := case v_m.gate when 'video_meet_enabled' then 'livekit' else 'google_meet' end;
      if not p_enabled and not private.video_on(v_other) then
        raise exception 'Keep Google Meet or in-app video switched on' using errcode = '22023';
      end if;
      perform public.admin_set_video_options(
        case when v_m.gate = 'video_meet_enabled' then p_enabled else private.video_on('google_meet') end,
        case when v_m.gate = 'video_livekit_enabled' then p_enabled else private.video_on('livekit') end,
        case when not p_enabled and private.video_default() <> v_other then v_other else private.video_default() end);
    else
      insert into public.app_settings (key, value, updated_at) values (v_m.gate, to_jsonb(p_enabled), now())
      on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
    end if;
    insert into public.audit_log (actor_id, table_name, row_id, action, new_data)
    values (auth.uid(), 'app_settings', v_m.gate, 'UPDATE', jsonb_build_object('module', p_key, 'enabled', p_enabled));
    return public.my_modules();
  end if;

  if p_scope = 'global' then
    insert into public.module_settings (module_key, scope, enabled, updated_by)
    values (p_key, 'global', p_enabled, auth.uid())
    on conflict (module_key) where scope = 'global'
    do update set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
  elsif p_scope = 'role' then
    insert into public.module_settings (module_key, scope, role, enabled, updated_by)
    values (p_key, 'role', p_role, p_enabled, auth.uid())
    on conflict (module_key, role) where scope = 'role'
    do update set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
  else
    insert into public.module_settings (module_key, scope, person_id, enabled, updated_by)
    values (p_key, 'person', p_person_id, p_enabled, auth.uid())
    on conflict (module_key, person_id) where scope = 'person'
    do update set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
  end if;
  return public.my_modules();
end $$;

-- Back to "inherit": the role follows everyone, the person follows the role.
create or replace function public.admin_clear_module_override(p_key text, p_scope text, p_role text, p_person_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_m public.modules := private.check_module_target(p_key, p_scope, p_role, p_person_id);
begin
  if p_scope = 'global' and v_m.gate is not null then
    raise exception 'switch % on or off instead', v_m.name using errcode = '22023';
  end if;
  delete from public.module_settings s
   where s.module_key = p_key and s.scope = p_scope
     and (p_scope <> 'role' or s.role = p_role)
     and (p_scope <> 'person' or s.person_id = p_person_id);
  return public.my_modules();
end $$;

-- ---------------------------------------------------------------- video per class
-- The people's side of a class's video: the first person setting among the
-- parent, learner, QC and Teacher; without one, every participant's role
-- choice must allow it.
create or replace function private.class_video_people(p_session_id uuid, p_provider text)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare
  v_key text := case p_provider when 'google_meet' then 'video_meet' when 'livekit' then 'video_livekit' end;
  v_people uuid[];
  v_person boolean;
begin
  if v_key is null then
    return false;
  end if;
  select array[f.parent_id, s.user_id, t.qc_id, t.teacher_id] into v_people
  from public.class_sessions cs
  join public.enrollments e on e.id = cs.enrollment_id
  join public.students s on s.id = e.student_id
  join public.families f on f.id = s.family_id
  left join public.teams t on t.id = cs.team_id
  where cs.id = p_session_id;
  if v_people is null then
    return true;
  end if;
  select ms.enabled into v_person
  from unnest(v_people) with ordinality as p(id, n)
  join public.module_settings ms on ms.module_key = v_key and ms.scope = 'person' and ms.person_id = p.id
  where p.id is not null
  order by p.n limit 1;
  if v_person is not null then
    return v_person;
  end if;
  return not exists (select 1 from unnest(v_people) p(id) where p.id is not null and not private.module_choice(p.id, v_key));
end $$;

-- Is this way of running classes allowed for this class? Its global switch
-- and the people's side. If the people's side leaves no way that is on, the
-- global switches decide (a class always has a way to run).
create or replace function private.class_video_on(p_session_id uuid, p_provider text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.video_on(p_provider)
     and (private.class_video_people(p_session_id, p_provider)
          or not (private.video_on(o) and private.class_video_people(p_session_id, o)))
  from (select case p_provider when 'google_meet' then 'livekit' else 'google_meet' end as o) s
$$;

-- What this class uses when its QC has not chosen: the default if allowed,
-- else the other way if allowed, else the default (never nothing).
create or replace function private.class_default(p_session_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when private.class_video_on(p_session_id, d) then d
    when private.class_video_on(p_session_id, o) then o
    else d end
  from (select private.video_default() as d,
               case private.video_default() when 'google_meet' then 'livekit' else 'google_meet' end as o) s
$$;

-- Same contract as 20261232000100_video_options: the class's own choice
-- while it is still allowed, else the default; now per family or team.
create or replace function private.class_provider(p_session_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case when cs.video_provider is not null and private.class_video_on(cs.id, cs.video_provider)
              then cs.video_provider else private.class_default(cs.id) end
  from public.class_sessions cs where cs.id = p_session_id
$$;

-- What the QC's Start sheet offers for this class.
create or replace function public.class_video_options(p_session_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.can_see_session(p_session_id) then
    raise exception 'not your class' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'meet_enabled', private.class_video_on(p_session_id, 'google_meet'),
    'livekit_enabled', private.class_video_on(p_session_id, 'livekit'),
    'default', private.class_default(p_session_id));
end $$;

-- ---------------------------------------------------------------- enforcement
-- Generic: the trigger's argument is the module key.
create or replace function private.enforce_module()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_module(tg_argv[0]);
  return coalesce(new, old);
end $$;

create trigger module_time_changes before insert on public.time_changes
  for each row execute function private.enforce_module('parent_change_time');
create trigger module_homework_checks before insert or update on public.homework_checks
  for each row execute function private.enforce_module('learner_homework');
create trigger module_lesson_logs before insert or update on public.lesson_logs
  for each row execute function private.enforce_module('teacher_remarks');
create trigger module_daily_reports before insert or update on public.daily_reports
  for each row execute function private.enforce_module('qc_daily_reports');
create trigger module_weekly_reports before insert or update on public.weekly_reports
  for each row execute function private.enforce_module('qc_weekly_reports');
create trigger module_assessments before insert or update on public.assessments
  for each row execute function private.enforce_module('qc_assessments');
create trigger module_meeting_rooms before insert on public.meeting_rooms
  for each row execute function private.enforce_module('qc_meet_links');
create trigger module_reader_bookmarks before insert on public.reader_bookmarks
  for each row execute function private.enforce_module('read_quran');
create trigger module_reader_progress before insert or update on public.reader_progress
  for each row execute function private.enforce_module('read_quran');
create trigger module_donations before insert on public.donations
  for each row execute function private.enforce_module('donations');
create trigger module_teacher_accept before update of teacher_accepted_at on public.class_sessions
  for each row when (old.teacher_accepted_at is null and new.teacher_accepted_at is not null)
  execute function private.enforce_module('teacher_accept');
create trigger module_learner_logins before update of user_id on public.students
  for each row when (new.user_id is distinct from old.user_id and new.user_id is not null)
  execute function private.enforce_module('parent_learner_logins');

-- Requests: cancelling a class and complaints are separate modules.
create or replace function private.enforce_request_module()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.type = 'complaint' then
    perform private.require_module('parent_complaints');
  elsif new.type = 'cancel_class' then
    perform private.require_module('parent_cancel_class');
  elsif new.type = 'reschedule' then
    perform private.require_module('parent_change_time');
  end if;
  return new;
end $$;
create trigger module_requests before insert on public.requests
  for each row execute function private.enforce_request_module();

-- Cancelling a class marks it before the request row is written: check first.
create or replace function private.enforce_cancel_module()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status in ('cancelled', 'missed') and old.status is distinct from new.status then
    perform private.require_module('parent_cancel_class');
  end if;
  return new;
end $$;
create trigger module_cancel_class before update of status on public.class_sessions
  for each row when (new.status in ('cancelled', 'missed') and old.status is distinct from new.status)
  execute function private.enforce_cancel_module();

-- Messages: per role.
create or replace function private.enforce_chat_module()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_role text := (select role::text from public.profiles where id = auth.uid());
begin
  perform private.require_module(case v_role
    when 'parent' then 'parent_messages'
    when 'learner' then 'learner_messages'
    when 'qc' then 'qc_messages'
    when 'teacher' then 'teacher_messages'
    else 'none' end);
  return new;
end $$;
create trigger module_chat_messages before insert on public.chat_messages
  for each row execute function private.enforce_chat_module();

-- Video per class: Google Meet or the in-app room must be allowed for this
-- family / team when the QC starts the class that way.
create or replace function private.enforce_class_video()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.video_provider = 'google_meet' and new.meet_url is distinct from old.meet_url and new.meet_url is not null
     and not private.class_video_on(new.id, 'google_meet') then
    raise exception 'Google Meet is switched off for this class. Start it in the app instead.' using errcode = '22023';
  end if;
  if new.video_provider = 'livekit' and new.status = 'live'
     and (old.video_provider is distinct from 'livekit' or old.status <> 'live')
     and not private.class_video_on(new.id, 'livekit') then
    raise exception 'In-app video is switched off for this class. Start it on Google Meet instead.' using errcode = '22023';
  end if;
  return new;
end $$;
create trigger module_class_video before update of meet_url, video_provider, status on public.class_sessions
  for each row execute function private.enforce_class_video();

-- Push and reminders: skipped quietly (no error for the phone or the cron job).
create or replace function private.skip_push_token()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not private.module_on(new.user_id, 'notifications_push') then
    return null;
  end if;
  return new;
end $$;
create trigger module_device_tokens before insert or update on public.device_tokens
  for each row execute function private.skip_push_token();

create or replace function private.skip_class_reminder()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.kind = 'class_reminder' and exists (
       select 1 from public.profiles p, public.modules m
        where p.id = new.user_id and m.key = 'class_reminders' and p.role::text = any (m.roles))
     and not private.module_on(new.user_id, 'class_reminders') then
    return null;
  end if;
  return new;
end $$;
create trigger module_class_reminders before insert on public.notifications
  for each row execute function private.skip_class_reminder();

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'public.my_modules()', 'public.person_modules(uuid)', 'public.module_people()',
    'public.admin_set_module(text, text, text, uuid, boolean)',
    'public.admin_clear_module_override(text, text, text, uuid)',
    'public.class_video_options(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
revoke execute on function private.module_gate_on(text), private.module_choice(uuid, text), private.module_on(uuid, text),
  private.require_module(text), private.check_module_target(text, text, text, uuid),
  private.class_video_people(uuid, text), private.class_video_on(uuid, text), private.class_default(uuid),
  private.enforce_module(), private.enforce_request_module(), private.enforce_cancel_module(),
  private.enforce_chat_module(), private.enforce_class_video(), private.skip_push_token(),
  private.skip_class_reminder() from public, anon;
