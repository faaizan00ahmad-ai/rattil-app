-- Donations switched on for the demo (B-070), with a target on the
-- "Sponsor a student" default fund so its progress bar shows. Run after
-- supabase/demo_people.sql, on a demo or test project only. A real academy
-- starts with donations off; the default funds come from the migrations
-- (private.seed_default_funds) and the Admin edits them.
begin;
insert into public.app_settings (key, value) values ('donations_enabled', 'true')
on conflict (key) do update set value = excluded.value, updated_at = now();

select private.seed_default_funds();
update public.donation_causes set target_cents = 100000, currency = 'GBP'
 where id = 'fd000000-0000-4000-8000-000000000007' and target_cents is null;
commit;
