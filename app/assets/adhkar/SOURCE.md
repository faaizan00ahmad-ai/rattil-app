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
