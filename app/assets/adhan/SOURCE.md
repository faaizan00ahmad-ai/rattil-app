# Prayer alert sounds

## Bundled (in the app, works offline)

| File | What | Source | Licence | SHA-256 |
|---|---|---|---|---|
| `prayer_chime.mp3` (also `android/app/src/main/res/raw/prayer_chime.mp3`) | A neutral three-note chime, 4.2 s, mono MP3 48 kbps, 25,775 bytes | Generated for Rattil with ffmpeg (sine tones, no recording) | Rattil's own; no third-party rights | `40c27b8f12bf756913490333d62fe6690e2f67d3b462695e318004ddd8d39f3c` |

It is the "Gentle chime" voice, and the fallback whenever a downloaded
recording is missing. The adhan voices inside the app are listed next.

## Adhan recordings inside the app

Downloaded from Wikimedia Commons on 2026-12-26 and checked against the SHA-1
Commons lists for the original. Converted to mono MP3, 64 kbps, with ffmpeg;
the recitation itself is not edited. `*_short.mp3` is the start of the same
recording up to its first pause (the opening takbir), with a 0.8 s fade-out.
Each file is also in `android/app/src/main/res/raw/` (the closed-app sound),
kept in release builds by `res/raw/keep.xml`.

| File | Voice | Source (URL) | Licence and author | Original SHA-1 | SHA-256 of the app file |
|---|---|---|---|---|---|
| `adhan_azeez.mp3` | Aaqib Azeez, full adhan (86 s) | https://commons.wikimedia.org/wiki/File:The_Adhan_-_Muslim_Call_to_Prayer_-_Aaqib_Azeez.mp3 | CC0 1.0 (public domain dedication); uploaded by Atcovi, recited by Aaqib Azeez | `971bced4b0bf6067358afc78cac6e9d219226c19` | `b0ea0e259a7dbeec4d9945ee72b63498cce69649689d8539b87be8cd38af299b` |
| `adhan_madinah.mp3` | Madinah, Masjid an-Nabawi, full adhan (186 s) | https://commons.wikimedia.org/wiki/File:33937_ejaz215_call-to-prayer-from-the-prophet-s-mo.ogg (via the trimmed, loudness-normalised copy `adhan-madinah-v1.ogg` in https://github.com/Abdallah278/sunan-packs, release `extras-v1`, SHA-256 `50f97eb20fbefa4bc57e060b35c2093e3f1be9204cf86b5c7647cf2dacfdbfa2`) | CC BY 3.0 (https://creativecommons.org/licenses/by/3.0/), by ejaz215. Changes: trimmed to the first takbir and loudness-normalised (by that copy), then mono MP3 64 kbps | Commons licence and author checked on 2026-12-26; SHA-1 not recorded (see the note below) | `4ac4975a314749d0852231b747a03666a8bdc44d74c4aeab9c46a295f40d75ca` |
| `adhan_madinah_short.mp3` | Madinah, opening takbir (first 34.9 s, both pairs) | same | same; also cut after the takbir with a 0.8 s fade-out | same | `7f8110eb2bcdc82cf27160bf2a6ceab21a5bab2fd4fe28ad8e4866a5418aa805` |
| `adhan_hadi.mp3` | "Calm adhan", full (153 s) | https://commons.wikimedia.org/wiki/File:Beautiful_adhan.ogg (via `adhan-hadi-v1.ogg`, same repository and release, SHA-256 `ecc75989811468052fc837578a0d786bbd7e89f464e1bdcdd94c7d4ba888ad0f`) | CC0 1.0, by Adam-synagda | Commons licence and author checked on 2026-12-26; SHA-1 not recorded (see the note below) | `ccaf1043754eed09abf925b606502942a309422ec702b94dca5355817bfb816d` |
| `adhan_hadi_short.mp3` | "Calm adhan", opening takbir (first 16.5 s) | same | same | same | `b44c18cc87e9997b4e9e75b15b44a975da14b5551b7455e26c5f558f54a1575e` |
| `adhan_azeez_short.mp3` | Aaqib Azeez, opening takbir (first 27.6 s) | same | same | same | `dc994e58f05a6fbb937cfc8747be4a58c57336a23c188f33e0fa79f6a6ea50f9` |

The owner should listen to each file once on a phone before the live launch.

Note (QA-R5-10, 2026-12-27): the Commons originals' SHA-1 for the Madinah and
"Calm adhan" files could not be fetched: the Commons API
(`commons.wikimedia.org/w/api.php`, `prop=imageinfo`, `iiprop=sha1`) answered
429 Too many requests, three times. To fill in: ask that URL with
`titles=File:33937_ejaz215_call-to-prayer-from-the-prophet-s-mo.ogg|File:Beautiful_adhan.ogg`
and put each `sha1` in the "Original SHA-1" column above. Those files reach
the app through the trimmed copies named above, so the SHA-1 records which
Commons file was the source; it will not match the app files.

The Madinah voice is the one above, inside the app. The download list below
has no Madinah row.

## Adhan recordings (one-time download)

Optional extra voices, downloaded once from the academy's storage. None is
uploaded yet (the in-app voices above need no download). Earlier, before the
Wikimedia Commons recordings were found, we looked for recordings with a clear
free or redistributable licence and found none we could use:

- Several open-source prayer apps on GitHub ship adhan MP3s (Makkah, Madinah,
  Abdul Basit and others), but their licences (MIT, AGPL) cover their code. None
  states who owns the recordings or that they may be redistributed, and one says
  its files come from a third-party adhan website.
- Wikimedia Commons, which has some freely licensed adhan recordings, could not
  be reached from the build machine.

The owner supplies the recordings: for each voice, a file with written permission
or a free licence (for example CC0, CC BY or CC BY-SA from Wikimedia Commons, with
the author's name). Add a row below for each file, then upload with
`scripts/upload_adhan_audio.sh`, and set `licensed: true` for that voice in
`app/lib/data/companion/prayer_adhan.dart` (a live build offers only licensed voices).

| File (bucket `companion-audio`, folder `adhan/`) | Voice | Source (URL) | Licence and author | SHA-256 |
|---|---|---|---|---|
| `makkah.mp3`, `makkah_short.mp3`, `makkah_fajr.mp3` | Makkah | to be supplied | | |
| `alafasy.mp3`, `alafasy_short.mp3`, `alafasy_fajr.mp3` | Mishary Alafasy | to be supplied | | |
| `abdulbasit.mp3`, `abdulbasit_short.mp3` | Abdul Basit | to be supplied | | |

`*_short.mp3` is the takbir or the first lines only; `*_fajr.mp3` has
"As-salatu khayrun min an-nawm". Keep each file under about 1.5 MB (mono MP3,
64 kbps is enough).
