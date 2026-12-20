#!/usr/bin/env bash
# Builds dist/rattil_database.sql: every migration in order, then the starter
# data, as one file to paste into a new Supabase project's SQL editor.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
{
  echo "-- Rattil: the whole database in one file (all migrations, then the starter data)."
  echo "-- For a Supabase project: first turn on pg_cron and pg_net (Database -> Extensions),"
  echo "-- then paste this file into the SQL editor and run it once, on an empty project."
  for f in supabase/migrations/*.sql supabase/seed.sql; do
    echo
    echo "-- ===== $f ====="
    cat "$f"
  done
} > dist/rattil_database.sql
echo "Wrote dist/rattil_database.sql"
