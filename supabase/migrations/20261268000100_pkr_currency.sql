-- Pakistani rupees for gifts through the Pakistani gateway (donations v2).
-- In a file of its own: Postgres can't use an enum value in the transaction
-- that added it (scripts/build_database_file.sh folds it into the create
-- line for the one-file install).
alter type public.currency add value if not exists 'PKR';
