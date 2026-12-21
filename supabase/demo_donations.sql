-- Demo causes for donations (B-070), and donations switched on so the flow
-- can be tried. Run after supabase/demo_people.sql, on a demo or test
-- project only. A real academy starts with donations off and no causes.
begin;
insert into public.app_settings (key, value) values ('donations_enabled', 'true')
on conflict (key) do update set value = excluded.value, updated_at = now();

insert into public.donation_causes (id, name, description, target_cents, currency, is_zakat, active, sort) values
  ('d0000000-0000-4000-8000-00000000dc01', 'Sponsor a learner',
   'Pays a month of classes for a learner whose family cannot afford them.', 100000, 'GBP', false, true, 1),
  ('d0000000-0000-4000-8000-00000000dc02', 'General Sadaqah',
   'Used where the academy needs it most.', null, null, false, true, 2),
  ('d0000000-0000-4000-8000-00000000dc03', 'Zakat',
   'Given only to eligible learners, kept apart from other gifts.', null, null, true, true, 3)
on conflict (id) do nothing;
commit;

-- To remove them later:
--   delete from public.donation_causes where id::text like 'd0000000-0000-4000-8000-%'
--     and not exists (select 1 from public.donations d where d.cause_id = donation_causes.id);
