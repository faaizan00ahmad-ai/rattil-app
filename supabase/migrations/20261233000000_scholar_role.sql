-- B-071: scholars answer questions and take calls. A new enum value cannot
-- be used in the transaction that adds it, so it has its own migration
-- (dist/rattil_database.sql folds it into the create type line: B-073).
alter type public.app_role add value if not exists 'scholar';
