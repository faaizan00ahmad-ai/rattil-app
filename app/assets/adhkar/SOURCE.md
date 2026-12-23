# Adhkar: source and licence

**Nobody typed, edited or generated any Arabic (or English) adhkar text in
this folder.** Each dataset file is shipped exactly as downloaded, and its
SHA-256 is checked by `test/adhkar_asset_test.dart`.

## Morning and evening adhkar

| | |
|---|---|
| File | `morning_evening_en.json` (the dataset's `en.json`: Arabic `content`, English `translation`, `transliteration`, `count`, `count_description`, `fadl`, hadith `source`, and `type` 0 = morning and evening, 1 = morning only, 2 = evening only) |
| Dataset | "Morning and Evening Adhkar DB" by Seen Arabic, GitHub `Seen-Arabic/Morning-And-Evening-Adhkar-DB` |
| Licence | MIT, Copyright (c) 2024 Seen Arabic (`LICENSE-morning-evening-adhkar-db.txt`) |
| Downloaded from | `https://raw.githubusercontent.com/Seen-Arabic/Morning-And-Evening-Adhkar-DB/HEAD/en.json` on 2026-12-21 |
| Size | 93,738 bytes, 34 adhkar |
| SHA-256 | `eec053c4138bed6f3ec7dc3c0e06e926a935dca24663788e5b97a0bfb5f71896` |

The dataset's own sources (from its README): the book *Hisn al-Muslim min
adhkar al-Kitab wa al-Sunnah* and its explanation by Sheikh Sa'id bin Ali bin
Wahf al-Qahtani; *Rawa' al-Zama' bi-sharh adhkar al-sabah wa al-masa'* and
*Adhkar wa adab al-sabah wa al-masa'* by Sheikh Muhammad Ismail al-Muqaddam.
The English translation and transliteration were taken by the dataset's
authors from hisnmuslim.com and sunnah.com.

**Before production:** the dataset is MIT-licensed by its publisher, but its
English translation and transliteration were copied from those two websites.
The academy should confirm that this use is acceptable, and a qualified
Teacher must review the content (Admin, Settings, "Read side", "Reviewed
by") before the Read side can be turned on outside demo mode.

## Other categories: content pending review

After prayer, before sleep, on waking, entering and leaving home and travel
are listed in `categories.json` with no dataset. No properly licensed source
with Arabic, transliteration, English meaning, repeat counts and hadith
references was found on the allowed hosts (npm and GitHub): the candidates
were unlicensed, NonCommercial/NoDerivatives, machine-transliterated, or
re-licensed copies of other websites' translations without sources. The app
shows these categories as "Content pending review".

To add one: put the dataset file here unchanged, record it in this file
(source, version, licence, SHA-256), and set the category's `dataset` and
`types` in `categories.json`. Files must use the same fields as
`morning_evening_en.json`.

## Adhkar library: after prayer, daily duas and selected duas (`library/`)

| | |
|---|---|
| Files | `library/morning-dhikr.en.json`, `evening-dhikr.en.json`, `dhikr-after-salah.en.json`, `daily-dua.en.json`, `selected-dua.en.json` (the repository's `data/dua-dhikr/<slug>/en.json`: `title`, Arabic `arabic`, `latin` transliteration, English `translation`, `notes` (repeat count), `benefits`/`fawaid`, and the hadith or ayah `source`) |
| Dataset | "Dua & Dhikr" by Fitrahive, GitHub `fitrahive/dua-dhikr` |
| Version | commit `326251f2cf995587304bc55facd8322028d209e4` (5 Dec 2026), cloned from github.com on 2026-12-23 |
| Licence | MIT, Copyright (c) 2023 Fitrahive (`library/LICENSE-dua-dhikr.txt`) |
| Size | 97 items, 95,343 bytes |

| File | SHA-256 |
|---|---|
| `daily-dua.en.json` | `ecd0daf95b903df345347855c053a7eea94f70ad5882ac09e2af93d3a32b142c` |
| `dhikr-after-salah.en.json` | `2a1b54c699a9b12771301abea169ec34e06c62773bc687b611f1c376f3ae95e5` |
| `evening-dhikr.en.json` | `5ed94dce020fcc67fb0f5549b5781b9a0a89cd19a57c944809e88295f72a52a3` |
| `morning-dhikr.en.json` | `f7a7ff6feec4bcc40c1702489588f203c975eed5a650021e955a54cd47ef69e4` |
| `selected-dua.en.json` | `23a3ca5cc31102dfb42a1641863d290b200eb3076b000f2ef8f10d7819b0659c` |

Every item names its hadith (al-Bukhari, Muslim, Abu Dawud, at-Tirmidhi,
an-Nasa'i, Ibn Majah, Ahmad and others) or ayah. Three after-prayer items
(the 33 tasbih, tahmid and takbir) have no reference in the file and are left
out of the library; they are the Tasbeeh counter's phrases. Items whose
reference is an ayah ("QS. Al-Baqarah: 201") are shown from the app's
verified Tanzil text (`assets/quran/`), never from this file.

**Cross-check.** The Arabic of each item, without harakat, was looked up in
a second, independent copy: the hisnmuslim.com Arabic export republished as
`YousefAsalya/Islamic-Pro-azkar-API` `data/ar.json` (MIT; not shipped) and the
Seen Arabic morning and evening file above. 73 of 97 items match exactly.
Of the 24 others, 9 are Quran text in a different spelling (Ayat al-Kursi,
ayah duas), and the rest are duas Hisn al-Muslim words differently or does
not include (for example the selected duas from at-Tirmidhi 3522 and Muslim
2654). A qualified Teacher should review these with the rest.

**What is missing.** A complete Hisn al-Muslim (all 132 chapters) with a
hadith reference on every item and a clear licence: the complete JSON copies
we found either have no references (`YousefAsalya/Islamic-Pro-azkar-API`,
copied from hisnmuslim.com, whose own terms we could not read) or have no
licence (`khalid-hussain/hisnulMuslimDB`, which has references). No sourced
Urdu or Hindi translation came with a licence, so the library is in English.

**Tasbeeh phrases.** The Arabic of the seven Tasbeeh phrases is copied from
these files and from `morning_evening_en.json` (see
`lib/features/reader/tasbeeh_phrases.dart`; `test/tasbeeh_test.dart` checks
each one is found in them).
