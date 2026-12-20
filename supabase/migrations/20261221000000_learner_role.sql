-- Learners (children, or adults learning themselves) get their own login.
-- A new enum value cannot be used in the transaction that adds it, so it
-- has its own migration.
alter type public.app_role add value if not exists 'learner';
