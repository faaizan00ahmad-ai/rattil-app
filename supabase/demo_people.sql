-- Rattil demo academy on the real server: every person with a login.
--
-- Run once in the Supabase SQL editor, AFTER the database itself
-- (dist/rattil_database.sql or `supabase db push` and seed.sql).
-- Remove these people before real families join (see the end of this file).
--
--   Who                              Signs in with             Password / PIN
--   Admin                            admin@rattil.demo         Rattil@123
--   Nadia (Coordinator)              nadia@rattil.demo         Rattil@123
--   Ustadha Amina (Teacher, female)  amina@rattil.demo         Rattil@123
--   Sana (QC, female)                sana@rattil.demo          Rattil@123
--   Ustadh Bilal (Teacher, male)     bilal@rattil.demo         Rattil@123
--   Usman (QC, male)                 usman@rattil.demo         Rattil@123
--   Ahmed Khan (parent)              ahmed@rattil.demo         Rattil@123
--   Fatima Rahman (parent)           fatima@rattil.demo        Rattil@123
--   Aisha, Yusuf, Maryam (Khan)      username aisha / yusuf / maryam   PIN 123456
--   Ibrahim, Zaid (Rahman)           username ibrahim / zaid           PIN 123456
--   Hamza (free reading account)     reader@rattil.demo        Rattil@123
--   Shaykh Hamza (scholar, lead)     scholar@rattil.demo       Rattil@123
--
-- Team Amina (Ustadha Amina + Sana) teaches the Khan children, who asked for a
-- female teacher. Team Bilal (Ustadh Bilal + Usman) teaches Ibrahim. Zaid has
-- just joined and waits in Nadia's allotment queue. Classes are created for
-- this month (and next, after the 25th) by the same allotment the
-- Coordinator uses in the app.

begin;

do $$ begin
  if exists (select 1 from auth.users where email = 'admin@rattil.demo') then
    raise exception 'The demo people are already on this server.';
  end if;
  if not exists (select 1 from public.plans) or not exists (select 1 from public.slots) then
    raise exception 'Load the database and its starter data (seed.sql) first.';
  end if;
end $$;

-- A login with a password, as Supabase Auth stores it (email already confirmed).
create function pg_temp.demo_login(p_id uuid, p_email text, p_password text, p_name text)
returns void language plpgsql as $$
begin
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, email_change, email_change_token_new, recovery_token)
  values ('00000000-0000-0000-0000-000000000000', p_id, 'authenticated', 'authenticated', p_email,
          extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
          '{"provider": "email", "providers": ["email"]}', jsonb_build_object('full_name', p_name), now(), now(),
          '', '', '', '');
  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), p_id, p_id::text,
          jsonb_build_object('sub', p_id::text, 'email', p_email, 'email_verified', true), 'email', now(), now(), now());
end $$;

-- Ids are fixed so this file and the app's demo agree.
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000ad', 'admin@rattil.demo', 'Rattil@123', 'Admin');
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000c1', 'nadia@rattil.demo', 'Rattil@123', 'Nadia');
select pg_temp.demo_login('d0000000-0000-4000-8000-000000000011', 'amina@rattil.demo', 'Rattil@123', 'Ustadha Amina');
select pg_temp.demo_login('d0000000-0000-4000-8000-000000000012', 'sana@rattil.demo', 'Rattil@123', 'Sana');
select pg_temp.demo_login('d0000000-0000-4000-8000-000000000021', 'bilal@rattil.demo', 'Rattil@123', 'Ustadh Bilal');
select pg_temp.demo_login('d0000000-0000-4000-8000-000000000022', 'usman@rattil.demo', 'Rattil@123', 'Usman');
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000a0', 'ahmed@rattil.demo', 'Rattil@123', 'Ahmed Khan');
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000b0', 'fatima@rattil.demo', 'Rattil@123', 'Fatima Rahman');
-- Learners: <username>@learners.rattil.app, the address the app builds from a username.
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000a1', 'aisha@learners.rattil.app', '123456', 'Aisha');
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000a2', 'yusuf@learners.rattil.app', '123456', 'Yusuf');
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000a3', 'maryam@learners.rattil.app', '123456', 'Maryam');
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000b1', 'ibrahim@learners.rattil.app', '123456', 'Ibrahim');
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000b2', 'zaid@learners.rattil.app', '123456', 'Zaid');
-- A free reading account (Quran and Adhkar only, no family or classes).
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000e1', 'reader@rattil.demo', 'Rattil@123', 'Hamza');
-- A scholar: answers questions and takes calls (B-071).
select pg_temp.demo_login('d0000000-0000-4000-8000-0000000000d1', 'scholar@rattil.demo', 'Rattil@123', 'Shaykh Hamza');

-- Every sign-up starts as a parent; give the others their roles.
update public.profiles set role = 'admin' where id = 'd0000000-0000-4000-8000-0000000000ad';
update public.profiles set role = 'coordinator' where id = 'd0000000-0000-4000-8000-0000000000c1';
update public.profiles set role = 'teacher'
 where id in ('d0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000021');
update public.profiles set role = 'qc'
 where id in ('d0000000-0000-4000-8000-000000000012', 'd0000000-0000-4000-8000-000000000022');
update public.profiles set role = 'learner'
 where id in ('d0000000-0000-4000-8000-0000000000a1', 'd0000000-0000-4000-8000-0000000000a2', 'd0000000-0000-4000-8000-0000000000a3',
              'd0000000-0000-4000-8000-0000000000b1', 'd0000000-0000-4000-8000-0000000000b2');

update public.profiles set role = 'reader' where id = 'd0000000-0000-4000-8000-0000000000e1';
update public.profiles set role = 'scholar' where id = 'd0000000-0000-4000-8000-0000000000d1';

-- Shaykh Hamza: lead scholar, open every day 09:00 to 21:00 London time,
-- 30-minute calls. Scholars on in the demo (a new server starts with them off).
insert into public.scholar_profiles (user_id, gender, languages, specialities, bio, timezone, slot_minutes, is_lead) values
  ('d0000000-0000-4000-8000-0000000000d1', 'male', '{English,Arabic,Urdu}', '{Tajweed,Salah,Family}',
   'Teaches Tajweed and answers everyday questions on prayer and family life.', 'Europe/London', 30, true);
insert into public.scholar_availability (scholar_id, weekday, start_time, end_time)
select 'd0000000-0000-4000-8000-0000000000d1', d, '09:00', '21:00' from generate_series(1, 7) d;
update public.app_settings set value = 'true', updated_at = now()
 where key in ('ask_scholar_enabled', 'book_scholar_enabled', 'qa_library_enabled');

-- Staff: gender (families choose), monthly pay of $250.
insert into public.staff_profiles (user_id, gender, languages, pay_type, pay_rate_cents) values
  ('d0000000-0000-4000-8000-000000000011', 'female', '{English,Urdu,Arabic}', 'monthly', 25000),
  ('d0000000-0000-4000-8000-000000000012', 'female', '{English,Urdu}', 'monthly', 25000),
  ('d0000000-0000-4000-8000-000000000021', 'male', '{English,Urdu,Arabic}', 'monthly', 25000),
  ('d0000000-0000-4000-8000-000000000022', 'male', '{English,Urdu}', 'monthly', 25000);

-- Staff checks (R4-12, B-028): every Teacher and QC has every check on
-- record, with expiry dates more than a year ahead, except Ustadh Bilal, who
-- has not done safeguarding training yet. Nothing is blocked by it (B-029
-- comes later), so Team Bilal keeps teaching in the demo. Recorded by the Admin.
update public.staff_checks c
   set started_on = current_date - 120,
       id_seen_on = current_date - 130,
       reference_1_on = current_date - 128,
       reference_2_on = current_date - 127,
       teaching_test_on = current_date - 126,
       police_issued_on = current_date - 125,
       police_expires_on = current_date - 125 + interval '3 years',
       safeguarding_trained_on = case when c.staff_id = 'd0000000-0000-4000-8000-000000000021' then null else current_date - 124 end,
       safeguarding_expires_on = case when c.staff_id = 'd0000000-0000-4000-8000-000000000021' then null
                                      else current_date - 124 + interval '3 years' end,
       recorded = (select jsonb_object_agg(k, jsonb_build_object('by', 'd0000000-0000-4000-8000-0000000000ad', 'at', now() - interval '123 days'))
                     from unnest(array['id_seen', 'reference_1', 'reference_2', 'teaching_test', 'police', 'safeguarding']) k
                    where not (k = 'safeguarding' and c.staff_id = 'd0000000-0000-4000-8000-000000000021')),
       updated_by = 'd0000000-0000-4000-8000-0000000000ad',
       updated_at = now() - interval '123 days'
 where c.staff_id in ('d0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000012',
                      'd0000000-0000-4000-8000-000000000021', 'd0000000-0000-4000-8000-000000000022');

insert into public.teams (id, name, teacher_id, qc_id) values
  ('d0000000-0000-4000-8000-0000000000f1', 'Team Amina', 'd0000000-0000-4000-8000-000000000011', 'd0000000-0000-4000-8000-000000000012'),
  ('d0000000-0000-4000-8000-0000000000f2', 'Team Bilal', 'd0000000-0000-4000-8000-000000000021', 'd0000000-0000-4000-8000-000000000022');

-- Families, learners and their own logins.
insert into public.families (id, parent_id, country, currency) values
  ('d0000000-0000-4000-8000-0000000000fa', 'd0000000-0000-4000-8000-0000000000a0', 'GB', 'GBP'),
  ('d0000000-0000-4000-8000-0000000000fb', 'd0000000-0000-4000-8000-0000000000b0', 'GB', 'GBP');
update public.profiles set country = 'GB'
 where id in ('d0000000-0000-4000-8000-0000000000a0', 'd0000000-0000-4000-8000-0000000000b0');

insert into public.students (id, family_id, full_name, category, gender, course, level, user_id, login_username) values
  ('d0000000-0000-4000-8000-0000000005a1', 'd0000000-0000-4000-8000-0000000000fa', 'Aisha', 'child', 'female', 'noorani_qaida', 'Knows some letters',
   'd0000000-0000-4000-8000-0000000000a1', 'aisha'),
  ('d0000000-0000-4000-8000-0000000005a2', 'd0000000-0000-4000-8000-0000000000fa', 'Yusuf', 'child', 'male', 'nazra', 'Reads slowly',
   'd0000000-0000-4000-8000-0000000000a2', 'yusuf'),
  ('d0000000-0000-4000-8000-0000000005a3', 'd0000000-0000-4000-8000-0000000000fa', 'Maryam', 'child', 'female', 'tajweed', 'Reads fluently',
   'd0000000-0000-4000-8000-0000000000a3', 'maryam'),
  ('d0000000-0000-4000-8000-0000000005b1', 'd0000000-0000-4000-8000-0000000000fb', 'Ibrahim', 'child', 'male', 'nazra', 'Reads with some help',
   'd0000000-0000-4000-8000-0000000000b1', 'ibrahim'),
  ('d0000000-0000-4000-8000-0000000005b2', 'd0000000-0000-4000-8000-0000000000fb', 'Zaid', 'child', 'male', 'noorani_qaida', 'Complete beginner',
   'd0000000-0000-4000-8000-0000000000b2', 'zaid');

-- Both families have paid this month.
insert into public.subscriptions (id, family_id, status, current_period_start, current_period_end) values
  ('d0000000-0000-4000-8000-0000000005fa', 'd0000000-0000-4000-8000-0000000000fa', 'active', now() - interval '10 days', now() + interval '20 days'),
  ('d0000000-0000-4000-8000-0000000005fb', 'd0000000-0000-4000-8000-0000000000fb', 'active', now() - interval '10 days', now() + interval '20 days');
insert into public.payments (subscription_id, amount_cents, currency, status, paid_at) values
  ('d0000000-0000-4000-8000-0000000005fa', 24400, 'GBP', 'paid', now() - interval '10 days'),
  ('d0000000-0000-4000-8000-0000000005fb', 14400, 'GBP', 'paid', now() - interval '10 days');

-- Each parent agreed to the terms and privacy policy at sign-up (B-010).
insert into public.consents (student_id, family_id, given_by, kind, policy_version, app_version, given_at)
select s.id, s.family_id, f.parent_id, 'data_processing',
       coalesce((select value #>> '{}' from public.app_settings where key = 'policy_version'), 'unversioned'), 'demo',
       now() - interval '10 days'
from public.students s join public.families f on f.id = s.family_id
where s.id::text like 'd0000000-0000-4000-8000-%';

-- Enrolments, waiting for a team, each at its preferred UK evening time.
insert into public.enrollments (id, student_id, plan_id, preferred_slot_id, teacher_gender, qc_gender, start_date, status)
select v.id, v.student_id,
       (select id from public.plans where category = 'child' and class_minutes = v.minutes and active order by name limit 1),
       (select sl.id from public.slots sl join public.shifts sh on sh.id = sl.shift_id
         where sh.region = 'uk_ie' and sl.start_time = v.at),
       v.gender::public.gender, v.gender::public.gender, current_date, 'awaiting_team'
from (values
  ('d0000000-0000-4000-8000-000000000ea1'::uuid, 'd0000000-0000-4000-8000-0000000005a1'::uuid, 30, '16:00'::time, 'female'),
  ('d0000000-0000-4000-8000-000000000ea2'::uuid, 'd0000000-0000-4000-8000-0000000005a2'::uuid, 30, '17:00'::time, 'female'),
  ('d0000000-0000-4000-8000-000000000ea3'::uuid, 'd0000000-0000-4000-8000-0000000005a3'::uuid, 45, '18:00'::time, 'female'),
  ('d0000000-0000-4000-8000-000000000eb1'::uuid, 'd0000000-0000-4000-8000-0000000005b1'::uuid, 30, '17:00'::time, 'male'),
  ('d0000000-0000-4000-8000-000000000eb2'::uuid, 'd0000000-0000-4000-8000-0000000005b2'::uuid, 30, '18:00'::time, 'male')
) as v(id, student_id, minutes, at, gender);

-- Nadia allots everyone but Zaid, as in the app: this checks the genders and
-- free times, then creates the Monday to Friday classes (the first one is the
-- placement assessment).
select set_config('request.jwt.claim.sub', 'd0000000-0000-4000-8000-0000000000c1', true);
select public.confirm_allotment(e.id, e.team_id, e.preferred_slot_id)
from (values
  ('d0000000-0000-4000-8000-000000000ea1'::uuid, 'd0000000-0000-4000-8000-0000000000f1'::uuid),
  ('d0000000-0000-4000-8000-000000000ea2'::uuid, 'd0000000-0000-4000-8000-0000000000f1'::uuid),
  ('d0000000-0000-4000-8000-000000000ea3'::uuid, 'd0000000-0000-4000-8000-0000000000f1'::uuid),
  ('d0000000-0000-4000-8000-000000000eb1'::uuid, 'd0000000-0000-4000-8000-0000000000f2'::uuid)
) as a(enrollment_id, team_id)
join lateral (select en.id, a.team_id, en.preferred_slot_id from public.enrollments en where en.id = a.enrollment_id) e on true;
select set_config('request.jwt.claim.sub', '', true);

-- Two questions Ahmed asked and Shaykh Hamza answered, both in the Q&A
-- library (Ahmed allowed it; the wording there has no names).
insert into public.scholar_questions (id, asker_id, category, body, keep_private, allow_publish, scholar_id, status,
                                      publish_status, created_at, assigned_at, due_at, answered_at) values
  ('d0000000-0000-4000-8000-0000000009a1', 'd0000000-0000-4000-8000-0000000000a0', 'quran_tajweed',
   'My daughter is learning Noorani Qaida. How long should she practise each day?', false, true,
   'd0000000-0000-4000-8000-0000000000d1', 'answered', 'approved', now() - interval '6 days', now() - interval '6 days',
   now() - interval '3 days', now() - interval '5 days'),
  ('d0000000-0000-4000-8000-0000000009a2', 'd0000000-0000-4000-8000-0000000000a0', 'salah',
   'Can I pray in the car when travelling on a long journey?', true, true,
   'd0000000-0000-4000-8000-0000000000d1', 'answered', 'approved', now() - interval '4 days', now() - interval '4 days',
   now() - interval '1 day', now() - interval '3 days');
insert into public.scholar_answers (question_id, scholar_id, body, created_at) values
  ('d0000000-0000-4000-8000-0000000009a1', 'd0000000-0000-4000-8000-0000000000d1',
   'A short, steady practice is best: ten to fifteen minutes every day, ideally soon after her class, is better than one long session a week.',
   now() - interval '5 days'),
  ('d0000000-0000-4000-8000-0000000009a2', 'd0000000-0000-4000-8000-0000000000d1',
   'For obligatory prayers, stop and pray on the ground facing the qiblah when you safely can. Your local scholar can advise on your exact situation.',
   now() - interval '3 days');
insert into public.scholar_qa_library (question_id, category, question, answer, approved_by, approved_at)
select q.id, q.category, q.body, a.body, 'd0000000-0000-4000-8000-0000000000ad', now() - interval '2 days'
from public.scholar_questions q join public.scholar_answers a on a.question_id = q.id
where q.id in ('d0000000-0000-4000-8000-0000000009a1', 'd0000000-0000-4000-8000-0000000009a2');

commit;

-- To remove every demo person and everything of theirs later, run (in this order):
--   delete from public.scholar_qa_library where question_id::text like 'd0000000-0000-4000-8000-%';
--   delete from public.families where id::text like 'd0000000-0000-4000-8000-%';
--   delete from public.teams where id::text like 'd0000000-0000-4000-8000-%';
--   delete from auth.users where id::text like 'd0000000-0000-4000-8000-%';
