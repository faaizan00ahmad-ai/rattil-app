#!/usr/bin/env bash
# Copies the hadith book files the app downloads to a public Supabase Storage
# bucket, so the academy can host them itself. Not run by CI or the app.
#
#   SUPABASE_URL=https://xyz.supabase.co SUPABASE_SERVICE_ROLE_KEY=... \
#     scripts/hadith_upload_storage.sh /path/to/cache [bucket]
#
# /path/to/cache is the folder scripts/hadith_index.py downloaded into. The
# files land at <bucket>/editions/<file>.min.json. Then, in the app, Admin,
# Settings, "Hadith books address":
#   $SUPABASE_URL/storage/v1/object/public/<bucket>
# The app checks every file's SHA-256 against its bundled index, so a copy
# that differs is refused.
set -euo pipefail
CACHE="${1:?cache folder}"
BUCKET="${2:-hadith}"
: "${SUPABASE_URL:?}" "${SUPABASE_SERVICE_ROLE_KEY:?}"
INDEX="$(dirname "$0")/../app/assets/hadith/index.json"
AUTH=(-H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY" -H "apikey: $SUPABASE_SERVICE_ROLE_KEY")

# A public bucket (ignore "already exists").
curl -sS "${AUTH[@]}" -H "Content-Type: application/json" \
  -d "{\"id\":\"$BUCKET\",\"name\":\"$BUCKET\",\"public\":true}" "$SUPABASE_URL/storage/v1/bucket" >/dev/null || true

for name in $(python3 -I -c "import json,sys; [print(e['file']) for b in json.load(open(sys.argv[1]))['books'] for e in b['editions'].values()]" "$INDEX"); do
  f="$CACHE/editions__$name.min.json"
  [ -f "$f" ] || { echo "missing $f: run scripts/hadith_index.py first" >&2; exit 1; }
  want=$(python3 -I -c "import json,sys; print(next(e['sha256'] for b in json.load(open(sys.argv[1]))['books'] for e in b['editions'].values() if e['file']==sys.argv[2]))" "$INDEX" "$name")
  have=$(sha256sum "$f" | cut -d' ' -f1)
  [ "$want" = "$have" ] || { echo "$name does not match the index" >&2; exit 1; }
  curl -sS -f "${AUTH[@]}" -H "Content-Type: application/json" -H "x-upsert: true" \
    --data-binary "@$f" "$SUPABASE_URL/storage/v1/object/$BUCKET/editions/$name.min.json" >/dev/null
  echo "uploaded $name"
done
