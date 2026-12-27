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
$P -d "$DB" -f supabase/tests/hadith_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/demo_donations.sql >/dev/null
$P -d "$DB" -f supabase/tests/donations_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/donations_v2_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/modules_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/qa_verify_r1_probe.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/account_deletion_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/scholars_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/qa_verify_r2_probe.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/modules_r2_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/r1_compliance_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/r2_billing_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/qa_verify_r3_probe.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/r3_fixes_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/ux_batch1_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/screen_audit_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/class_flow_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/office_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/ux_batch2_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/teaching_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/quran_mushaf_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/office_ux_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/guest_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/r3_safeguarding_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/qa_verify_r4_probe.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/family_timezone_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/attendance_month_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/uk_billing_r4_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/academy_missed_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/staff_checks_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/attendance_one_call_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/health_alerts_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/payroll_reason_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/office_mfa_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/parent_erase_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/input_limits_check.sql | grep -E "PASSED"
$P -d "$DB" -f supabase/tests/lesson_ayah_ranges_check.sql | grep -E "PASSED"
# B-073: dist/rattil_database.sql is up to date and loads as ONE transaction
# into a fresh database (as the Supabase SQL editor runs it).
TMP_DIST="$(mktemp)"
trap 'rm -f "$TMP_DIST"' EXIT
bash scripts/build_database_file.sh "$TMP_DIST" >/dev/null
if ! cmp -s "$TMP_DIST" dist/rattil_database.sql; then
  echo "dist/rattil_database.sql is out of date: run scripts/build_database_file.sh" >&2
  exit 1
fi
Q="env PGOPTIONS=-cclient_min_messages=warning $P"
$Q -c "drop database if exists ${DB}_dist" -c "create database ${DB}_dist"
$Q -d "${DB}_dist" -f supabase/tests/supabase_stub.sql
$Q -d "${DB}_dist" --single-transaction -f dist/rattil_database.sql
$Q -d "${DB}_dist" -tAc "select 'ONE-FILE INSTALL PASSED (' || count(*) || ' tables)' from pg_tables where schemaname = 'public'"
$P -c "drop database ${DB}_dist"
echo "DB CHECKS OK"
