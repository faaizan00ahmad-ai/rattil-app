#!/usr/bin/env bash
# Fills the quran-mushaf storage bucket with the printed mushaf (KFGQPC QCF
# v2 page fonts and page layouts) and the translations, so the app downloads
# them from the academy's own project instead of the upstream mirrors.
#
# Every file is downloaded from the pinned upstream address in
# app/assets/quran_mushaf/manifest.json, checked against the SHA-256 there,
# and uploaded UNCHANGED. Nothing is converted, subsetted or edited (the
# KFGQPC licence forbids modifying the fonts; see app/assets/quran/MUSHAF_SOURCE.md).
#
# The service role key is read from the environment only. Never put it in a
# file or pass it on the command line.
#
#   export SUPABASE_URL=https://<project>.supabase.co
#   export SUPABASE_SERVICE_ROLE_KEY=...        (Project settings, API)
#   scripts/upload_quran_mushaf.sh              (all files, about 230 MB)
#   scripts/upload_quran_mushaf.sh translations (only the translations)
#
# Files already in the bucket with the right size are skipped, so it can be
# run again after a broken connection.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${SUPABASE_URL:?Set SUPABASE_URL to the project address, e.g. https://abc.supabase.co}"
: "${SUPABASE_SERVICE_ROLE_KEY:?Set SUPABASE_SERVICE_ROLE_KEY in the environment (never in a file)}"
only="${1:-}"
manifest=app/assets/quran_mushaf/manifest.json
bucket=quran-mushaf
base="${SUPABASE_URL%/}/storage/v1/object"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# "path<TAB>bytes<TAB>sha256<TAB>upstream url" for each file.
python3 -I - "$manifest" "$only" > "$work/list" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
only = sys.argv[2]
for path, (size, sha) in sorted(m['files'].items()):
    if only and not path.startswith(only):
        continue
    prefix = next(p for p in m['upstream'] if path.startswith(p))
    print(f"{path}\t{size}\t{sha}\t{m['upstream'][prefix]}{path[len(prefix):]}")
PY

total=$(wc -l < "$work/list")
n=0
auth=(-H "Authorization: Bearer ${SUPABASE_SERVICE_ROLE_KEY}" -H "apikey: ${SUPABASE_SERVICE_ROLE_KEY}")
while IFS=$'\t' read -r path size sha url; do
  n=$((n + 1))
  # Already there with the same size: skip.
  have=$(curl -sS -o /dev/null -w '%{http_code} %header{content-length}' -I "${SUPABASE_URL%/}/storage/v1/object/public/$bucket/$path" || true)
  if [[ "$have" == "200 $size" ]]; then
    echo "[$n/$total] $path already uploaded"
    continue
  fi
  curl -fsSL --retry 3 -o "$work/file" "$url"
  got=$(python3 -I -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$work/file")
  if [[ "$got" != "$sha" ]]; then
    echo "STOP: $path does not match its recorded checksum (got $got). Nothing more uploaded." >&2
    exit 1
  fi
  case "$path" in
    *.ttf) type=font/ttf ;;
    *.json) type=application/json ;;
    *) type=application/octet-stream ;;
  esac
  curl -fsS -X POST "${auth[@]}" -H "Content-Type: $type" -H "x-upsert: true" \
    -H "Cache-Control: max-age=31536000, immutable" \
    --data-binary "@$work/file" "$base/$bucket/$path" > /dev/null
  echo "[$n/$total] $path uploaded ($size bytes)"
done < "$work/list"

echo "Done. In the app: Admin, Settings, Read side, \"Printed pages and translations from\" can stay empty (this project)."
