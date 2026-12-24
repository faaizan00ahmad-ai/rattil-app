#!/usr/bin/env bash
# Builds dist/rattil_database.sql: every migration in order, then the starter
# data, as one file to paste into a new Supabase project's SQL editor.
#
# The SQL editor runs the whole file as ONE transaction, and Postgres refuses
# to use an enum value added by `alter type ... add value` in the transaction
# that added it ("unsafe use of new value"). Migrations add such values in a
# file of their own (each migration is its own transaction there), so for
# this one file the added values are folded into the original
# `create type ... as enum (...)` line instead. The `alter type` lines stay,
# and do nothing (`if not exists`). The migrations themselves are unchanged.
#
# Usage: scripts/build_database_file.sh [output file]   (default: dist/rattil_database.sql)
set -euo pipefail
out="$(realpath -m "${1:-$(dirname "$0")/../dist/rattil_database.sql}")"
cd "$(dirname "$0")/.."
mkdir -p "$(dirname "$out")"

# Every enum value a migration adds, in order: "type value" per line. Only
# the plain form is understood; anything else stops the build.
pairs=""
while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  re="^alter type (public\.[a-z_]+) add value if not exists '([A-Za-z_]+)';$"
  if [[ "$line" =~ $re ]]; then
    pairs+="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"$'\n'
  else
    echo "build_database_file.sh: can't fold this enum change into one transaction:" >&2
    echo "  $line" >&2
    echo "Write it as: alter type public.<type> add value if not exists '<value>';" >&2
    exit 1
  fi
done < <(grep -hiE "^[[:space:]]*alter type .* add value" supabase/migrations/*.sql | sed -E 's/[[:space:]]+$//' || true)

# A sed script that appends each value to its type's create line.
fold=""
while read -r type value; do
  [[ -z "$type" ]] && continue
  fold+="s/^(create type ${type//./\\.} as enum \(.*)\);\$/\\1, '${value}');/"$'\n'
done <<< "$pairs"

{
  echo "-- Rattil: the whole database in one file (all migrations, then the starter data)."
  echo "-- For a Supabase project: first turn on pg_cron and pg_net (Database -> Extensions),"
  echo "-- then paste this file into the SQL editor and run it once, on an empty project."
  echo "-- It runs as one transaction: enum values that migrations add later are already"
  echo "-- in each enum's create line (scripts/build_database_file.sh)."
  for f in supabase/migrations/*.sql supabase/seed.sql; do
    echo
    echo "-- ===== $f ====="
    if [[ -n "$fold" ]]; then sed -E "$fold" "$f"; else cat "$f"; fi
  done
} > "$out"

# Each added value must now be in its type's create line.
while read -r type value; do
  [[ -z "$type" ]] && continue
  if ! grep -qE "^create type ${type//./\\.} as enum \(.*'${value}'" "$out"; then
    echo "build_database_file.sh: could not fold '${value}' into ${type}'s create type line" >&2
    exit 1
  fi
done <<< "$pairs"
echo "Wrote ${out#"$PWD/"}"
