#!/usr/bin/env bash
# Uploads adhan recordings to Supabase Storage, where the app downloads them
# once (Prayer > Alerts and adhan > Adhan voice).
#
#   SUPABASE_URL=https://xyz.supabase.co SUPABASE_SERVICE_ROLE_KEY=... \
#     scripts/upload_adhan_audio.sh path/to/folder
#
# The folder holds the files named in app/assets/adhan/SOURCE.md (makkah.mp3,
# makkah_short.mp3, makkah_fajr.mp3, ...). Only upload recordings whose licence
# is recorded in SOURCE.md. The key is read from the environment, never saved.
# The bucket "companion-audio" is created public (read only) if it is missing.
set -euo pipefail
DIR="${1:?usage: $0 folder-with-mp3s}"
: "${SUPABASE_URL:?set SUPABASE_URL}"
: "${SUPABASE_SERVICE_ROLE_KEY:?set SUPABASE_SERVICE_ROLE_KEY}"
BUCKET=companion-audio
AUTH=(-H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY" -H "apikey: $SUPABASE_SERVICE_ROLE_KEY")

# Create the bucket once (public read; only the service role can write).
curl -sS -o /dev/null -w "bucket: %{http_code}\n" "${AUTH[@]}" -H "Content-Type: application/json" \
  -d "{\"id\":\"$BUCKET\",\"name\":\"$BUCKET\",\"public\":true,\"allowed_mime_types\":[\"audio/mpeg\"]}" \
  "$SUPABASE_URL/storage/v1/bucket" || true

known="makkah makkah_short makkah_fajr madinah madinah_short madinah_fajr alafasy alafasy_short alafasy_fajr abdulbasit abdulbasit_short"
for name in $known; do
  f="$DIR/$name.mp3"
  [ -f "$f" ] || { echo "skip $name.mp3 (not in $DIR)"; continue; }
  echo "$name.mp3 sha256 $(sha256sum "$f" | cut -d' ' -f1)"
  curl -sS -o /dev/null -w "  upload: %{http_code}\n" "${AUTH[@]}" -H "Content-Type: audio/mpeg" -H "x-upsert: true" \
    --data-binary "@$f" "$SUPABASE_URL/storage/v1/object/$BUCKET/adhan/$name.mp3"
done
echo "Record each file's source, licence and SHA-256 in app/assets/adhan/SOURCE.md."
