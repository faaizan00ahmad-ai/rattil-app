#!/usr/bin/env bash
# Runs every database check on the local Postgres used in this container.
set -euo pipefail
cd "$(dirname "$0")/../.."
P="psql -h /var/tmp/rattilpg -p 54329 -U postgres -v ON_ERROR_STOP=1 -q"
if ! $P -c "select 1" >/dev/null 2>&1; then
  su postgres -c "/usr/lib/postgresql/16/bin/pg_ctl -D /var/tmp/rattilpg/data -o '-p 54329 -k /var/tmp/rattilpg' -l /var/tmp/rattilpg/log start" >/dev/null || true
  sleep 2
fi
# RATTIL_CI_DB lets two people run the checks at once on the same server.
DB="${RATTIL_CI_DB:-ci}"
$P -c "drop database if exists $DB" -c "create database $DB"
$P -d "$DB" -f supabase/tests/supabase_stub.sql
for f in supabase/migrations/*.sql supabase/seed.sql; do $P -d "$DB" -f "$f" >/dev/null; done
$P -d "$DB" -f supabase/tests/rls_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/auth_full_stub.sql
$P -d "$DB" -f supabase/demo_people.sql >/dev/null
$P -d "$DB" -f supabase/tests/demo_people_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/learner_app_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/reader_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/qa_round1_probe.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/video_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/companion_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/demo_donations.sql >/dev/null
$P -d "$DB" -f supabase/tests/donations_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/qa_verify_r1_probe.sql | grep -E "PASSED"
echo "DB CHECKS OK"
