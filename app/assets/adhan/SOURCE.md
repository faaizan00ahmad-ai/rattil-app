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
| `adhan_azeez_short.mp3` | Aaqib Azeez, opening takbir (first 27.6 s) | same | same | same | `dc994e58f05a6fbb937cfc8747be4a58c57336a23c188f33e0fa79f6a6ea50f9` |

The owner should listen to each file once on a phone before the live launch.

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
| `madinah.mp3`, `madinah_short.mp3`, `madinah_fajr.mp3` | Madinah | to be supplied | | |
| `alafasy.mp3`, `alafasy_short.mp3`, `alafasy_fajr.mp3` | Mishary Alafasy | to be supplied | | |
| `abdulbasit.mp3`, `abdulbasit_short.mp3` | Abdul Basit | to be supplied | | |

`*_short.mp3` is the takbir or the first lines only; `*_fajr.mp3` has
"As-salatu khayrun min an-nawm". Keep each file under about 1.5 MB (mono MP3,
64 kbps is enough).
