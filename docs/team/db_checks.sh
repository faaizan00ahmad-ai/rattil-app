#!/usr/bin/env bash
# Runs every database check on the local Postgres used in this container.
set -euo pipefail
cd "$(dirname "$0")/../.."
P="psql -h /var/tmp/rattilpg -p 54329 -U postgres -v ON_ERROR_STOP=1 -q"
if ! $P -c "select 1" >/dev/null 2>&1; then
  su postgres -c "/usr/lib/postgresql/16/bin/pg_ctl -D /var/tmp/rattilpg/data -o '-p 54329 -k /var/tmp/rattilpg' -l /var/tmp/rattilpg/log start" >/dev/null || true
  sleep 2
fi
$P -c "drop database if exists ci" -c "create database ci"
$P -d ci -f supabase/tests/supabase_stub.sql
for f in supabase/migrations/*.sql supabase/seed.sql; do $P -d ci -f "$f" >/dev/null; done
$P -d ci -f supabase/tests/rls_check.sql | grep -E "PASSED"
$P -d ci -f supabase/tests/auth_full_stub.sql
$P -d ci -f supabase/demo_people.sql >/dev/null
$P -d ci -f supabase/tests/demo_people_check.sql | grep -E "PASSED"
$P -d ci -f supabase/tests/learner_app_check.sql | grep -E "PASSED"
$P -d ci -f supabase/demo_donations.sql >/dev/null
$P -d ci -f supabase/tests/donations_check.sql | grep -E "PASSED"
echo "DB CHECKS OK"
