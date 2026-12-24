-- Starter data for a local or new Supabase project. Prices are placeholders
-- (in cents) until the real prices are decided.

insert into public.app_settings (key, value) values
  ('grace_days', '5'),
  ('time_changes_per_month', '2'),
  ('makeup_credits_per_month', '2'),
  ('cancel_notice_hours', '12'),
  ('late_after_minutes', '10'),
  ('absent_after_minutes', '20'),
  ('report_due_hours', '2'),
  ('recording_retention_days', '30'),
  ('reminder_minutes_before', '15'),
  ('payroll_classes_per_month', '220'),
  ('max_learners_per_team_shift', '10'),
  ('sibling_discount_pct', '10'),
  ('recording_addon_prices', '{"GBP": 3000, "EUR": 3500, "USD": 3800, "CAD": 5200}')
on conflict (key) do nothing;

-- Shifts follow families' after-school hours. Slot times are local to the
-- shift's time zone; classes keep the same local time through daylight saving.
with s as (
  insert into public.shifts (name, region, timezone, starts_at, ends_at)
  values ('UK/Ireland evening', 'uk_ie', 'Europe/London', '16:00', '20:00')
  returning id
)
insert into public.slots (shift_id, start_time)
select s.id, t::time from s, unnest(array['16:00', '17:00', '18:00', '19:00']) as t;

with s as (
  insert into public.shifts (name, region, timezone, starts_at, ends_at)
  values ('North America evening', 'north_america', 'America/New_York', '16:00', '20:00')
  returning id
)
insert into public.slots (shift_id, start_time)
select s.id, t::time from s, unnest(array['16:00', '17:00', '18:00', '19:00']) as t;

insert into public.plans (name, category, class_minutes, prices, female_premium) values
  ('Child · 30 min · 5 days', 'child', 30,
   '{"GBP": 8000, "EUR": 9000, "USD": 10000, "CAD": 13500}', '{"GBP": 1000, "EUR": 1200, "USD": 1500, "CAD": 2000}'),
  ('Child · 45 min · 5 days', 'child', 45,
   '{"GBP": 10000, "EUR": 11500, "USD": 12500, "CAD": 17000}', '{"GBP": 1000, "EUR": 1200, "USD": 1500, "CAD": 2000}'),
  ('Adult · 30 min · 5 days', 'adult', 30,
   '{"GBP": 8000, "EUR": 9000, "USD": 10000, "CAD": 13500}', '{"GBP": 1000, "EUR": 1200, "USD": 1500, "CAD": 2000}'),
  ('Adult · 45 min · 5 days', 'adult', 45,
   '{"GBP": 10000, "EUR": 11500, "USD": 12500, "CAD": 17000}', '{"GBP": 1000, "EUR": 1200, "USD": 1500, "CAD": 2000}');

-- The owner's default donation funds, only while there are none (donations
-- v2; the migration does the same, so this is a no-op on a migrated project).
do $$ begin perform private.seed_default_funds(); end $$;
