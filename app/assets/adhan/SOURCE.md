# Prayer alert sounds

## Bundled (in the app, works offline)

| File | What | Source | Licence | SHA-256 |
|---|---|---|---|---|
| `prayer_chime.mp3` (also `android/app/src/main/res/raw/prayer_chime.mp3`) | A neutral three-note chime, 4.2 s, mono MP3 48 kbps, 25,775 bytes | Generated for Rattil with ffmpeg (sine tones, no recording) | Rattil's own; no third-party rights | `40c27b8f12bf756913490333d62fe6690e2f67d3b462695e318004ddd8d39f3c` |

It is the closed-app sound for "Full adhan" and "Short adhan" on Android, and the
fallback whenever a downloaded recording is missing.

## Adhan recordings (one-time download)

No adhan recording is bundled or uploaded yet. We looked for recordings with a
clear free or redistributable licence and found none we could use:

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
