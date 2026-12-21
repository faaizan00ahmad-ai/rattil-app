# Quran text: source, version and checksums

The app shows the Quran from `quran_uthmani_v1.json`, bundled so it works
offline. **Nobody typed, edited or generated any of this text.** The file is
shipped exactly as downloaded; the app test `test/quran_asset_test.dart`
checks its SHA-256 against the value below, the counts (114 surahs, 6236
ayahs) and three known ayahs.

## Arabic text (Tanzil Uthmani 1.1)

| | |
|---|---|
| Text | Tanzil Quran Text, Uthmani, version 1.1, with pause marks, sajdah and rub-el-hizb signs |
| Publisher | Tanzil Project, https://tanzil.net (updates: https://tanzil.net/updates/) |
| Licence | Creative Commons Attribution 3.0, with Tanzil's terms: verbatim copies only, CHANGING IT IS NOT ALLOWED, credit Tanzil and link to tanzil.net, keep the copyright notice |
| Mirror used | GitHub `ahmed3bead/muslim-companion-data`, file `quran_uthmani_v1.json` (tag `v1`, published as immutable) |
| Downloaded from | `https://raw.githubusercontent.com/ahmed3bead/muslim-companion-data/HEAD/quran_uthmani_v1.json` on 2026-12-21 |
| Size | 1,467,669 bytes |
| SHA-256 | `7efa51993bd5e4c21555043aadb5916ede876564a2d1bec3008b8b97e66b8d06` (matches the checksum the mirror publishes in its README) |

The JSON holds the Tanzil notice verbatim in `textNotice` (shown in the app on
"About the text"), the surah list `surahs: [arabic name, transliteration,
ayah count, "M"/"D"]` and `ayahs: [surah, ayah, page, juz, text]`. Page and
juz numbers come from Tanzil Quran Metadata 1.0 (Copyright 2008-2009
Tanzil.info, CC BY 3.0), credited in `metadataNotice`.

### Independent cross-check

The text was compared with a second, independent mirror of the raw Tanzil
download, GitHub `iptvchecker/content-tanzil`, file `tanzil-uthmani-1.1.txt`
(1,334,737 bytes, SHA-256
`ac0724796cbbda0f4801470fbbd11d0f3c5802067bae0493466d0128b0c667af`, the
checksum that mirror records for the file from
`tanzil.net/pub/download/index.php?quranType=uthmani&outType=txt`). That file
is Tanzil's download *without* the optional pause marks, sajdah and
rub-el-hizb signs and the optional tatweel before superscript alif. After
removing exactly those optional characters (U+06D6 to U+06DC, U+06DE, U+06E9,
U+0640) and collapsing spaces from both, **all 6236 ayahs are identical**. So
both files are the same Tanzil 1.1 text with different Tanzil download
options.

### Tanzil copyright notice (verbatim, as required)

```
# PLEASE DO NOT REMOVE OR CHANGE THIS COPYRIGHT BLOCK
#====================================================================
#
#  Tanzil Quran Text (Uthmani, Version 1.1)
#  Copyright (C) 2007-2026 Tanzil Project
#  License: Creative Commons Attribution 3.0
#
#  This copy of the Quran text is carefully produced, highly 
#  verified and continuously monitored by a group of specialists 
#  at Tanzil Project.
#
#  TERMS OF USE:
#
#  - Permission is granted to copy and distribute verbatim copies 
#    of this text, but CHANGING IT IS NOT ALLOWED.
#
#  - This Quran text can be used in any website or application, 
#    provided that its source (Tanzil Project) is clearly indicated, 
#    and a link is made to tanzil.net to enable users to keep
#    track of changes.
#
#  - This copyright notice shall be included in all verbatim copies 
#    of the text, and shall be reproduced appropriately in all files 
#    derived from or containing substantial portion of this text.
#
#  Please check updates at: http://tanzil.net/updates/
#
#====================================================================
```

## English surah names

`surah_names_en.json` holds the 114 transliterated names and their English
meanings ("Al-Faatiha", "The Opening"), taken from the npm package
`quran-meta` 7.1.0 (MIT, Copyright (c) 2020 Quran-Center; licence in
`LICENSE-quran-meta.txt`), file `dist/surah.en-B9DVnimZ.js`, array
`surahNamesEn`. Tarball SHA-256
`5acf6340e653cd2ef2cd7aaa27b0545cf5d44e9fc3f9a7443d03ff6b2eddd661`. The
transliterations match Tanzil's in all 114 surahs.

## No English translation of the ayahs

No translation is shipped. A public-domain translation (Pickthall, 1930) was
looked for, but every digital copy found on the allowed hosts came from
Tanzil or Al Quran Cloud, whose translation files carry their own terms of
use, so its status for a commercial app is not clear. The reader has the
data format for a translation (`translationProvider` in
`lib/features/reader/quran_data.dart`); the toggle appears once a
translation with a clear licence is added here and recorded in this file.

## Recitations (listening)

No audio is bundled. Each ayah's recitation is streamed at runtime from an
address built from the reciter's `url_pattern` (Admin, Settings, Read side;
app_settings key `quran_audio_sources`). The database starts with three
reciters on **everyayah.com**:

| Reciter | url_pattern |
|---|---|
| Mishary Rashid Alafasy | `https://everyayah.com/data/Alafasy_128kbps/{sss}{aaa}.mp3` |
| Mahmoud Khalil Al-Husary | `https://everyayah.com/data/Husary_128kbps/{sss}{aaa}.mp3` |
| Abdul Basit Abdus Samad (Murattal) | `https://everyayah.com/data/Abdul_Basit_Murattal_192kbps/{sss}{aaa}.mp3` |

**Terms not confirmed.** everyayah.com could not be reached from the build
environment (only npm and GitHub are allowed), so its terms of use for
streaming its files from a commercial app could not be checked. The owner
must confirm them (or choose another source, e.g. a CDN whose terms allow
it, or the academy's own storage) before listening is turned on in
production. Listening is off by default and, like reading, cannot be turned
on until the content review is recorded.

## Font

`../fonts/AmiriQuran-Regular.ttf`: Amiri Quran 1.003 by Khaled Hosny and
Sebastian Kosch, SIL Open Font License 1.1 (`../fonts/AmiriQuran-OFL.txt`).
From the Google Fonts repository, `google/fonts`, `ofl/amiriquran/` (upstream
release `aliftype/amiri` 1.003), downloaded 2026-12-21. SHA-256
`e2a47644762d16bdfb6d33e0d8db8c6ff30beae84150ef5a705316bbd829455c`.
