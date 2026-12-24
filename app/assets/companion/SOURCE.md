# Islamic companion (B-078): sources, licences and what is not shipped

Nobody typed, edited or generated any religious text for the companion. It
ships **no new text datasets**: prayer times, the Qibla and the Hijri date are
calculated on the phone by the libraries below, and the Quran text, surah
names and Adhkar are the B-069 files (see `assets/quran/SOURCE.md` and
`assets/adhkar/SOURCE.md`). This folder is not bundled in the app; files for
the formats below are added here (and to `pubspec.yaml`) only once licensed.

## Libraries (pub.dev; SHA-256 is the archive hash in `pubspec.lock`)

| Package | Version | Licence | Used for | SHA-256 |
|---|---|---|---|---|
| adhan | 2.0.0+1 | MIT, Copyright (c) 2020 Riajul Islam | Prayer times, high-latitude rules | `e1d3363c8127dc614947ecf312e458fbf4783af3db8e3b465c4a286eb37374ac` |
| hijri | 3.0.1 | BSD 2-clause, Copyright 2018 Ahmed Aljoaid | Umm al-Qura Hijri dates, English month names | `b3f754c35bfa87fb53a5b5066e6390faf85200198a7d1b25f8dae1f14b96c47a` |
| geomag | 0.3.0 | MIT, Copyright 2019 Jacob Phillips; bundles World Magnetic Model 2025 coefficients (NOAA NCEI / British Geological Survey) | Magnetic declination (compass to true north) | `016ee0cda540fdca6ad26ee8ab598f24959b59f1cc0e1f9ab1bae0bac3594d45` |
| sensors_plus | 7.1.1 | BSD 3-clause (Flutter Community) | Magnetometer and accelerometer for the Qibla compass | `50a01f66846bff68de947bd5df225c3627c923c467f758867f3916350be059ac` |
| geolocator | 14.2.0 | MIT (Baseflow) | "Use my location" (coarse, stays on the phone) | `21a6edcc4f265686b0a2662c0bd0e111b3351a8c83c8bcc7f9f86978ec4c7223` |

The Qibla bearing is our own great-circle formula (`lib/data/companion/qibla.dart`).
City coordinates in `lib/data/companion/places.dart` are city-centre
positions (facts), not a dataset.

### How the calculations were checked

`test/companion_logic_test.dart` compares against values computed outside
the app: prayer times and Qibla with the npm package `adhan` 4.4.6 (MIT, the
original JavaScript library, run with node), cross-checked against npm
`praytimes` 0.0.5 (a separate algorithm; agrees within a minute for the
angle-based methods); Hijri dates with node's ICU `islamic-umalqura`
calendar. Neither npm package is shipped.

## Not shipped, and why

| Content | Status | Format ready |
|---|---|---|
| Quran translations (English, Urdu) | Tanzil's translation files are for non-commercial use unless the translator or publisher agrees, so they are not clearly allowed in Rattil (a paid academy). Other mirrors we found re-host Tanzil's files. Pickthall's English (1930) is public domain in the UK, Ireland, US, Canada and Pakistan, but we found no copy whose source is not a Tanzil file; owner to confirm a source. | `assets/quran/translations/<id>.json`, panel in Reading options |
| Hadith (Bukhari, Muslim, Abu Dawud, Tirmidhi, Nasai, Ibn Majah) | npm packages with an MIT code licence bundle English translations whose copyright belongs to their publishers; none grants redistribution of the translations. Shows "coming soon". | `assets/companion/hadith/<collection>.json` |

Each of these, once added, needs its own SOURCE.md entry, a checksum and
spot-check test, and the Admin content review (B-069) before it is shown.

## 99 Names of Allah (`names/`)

| | |
|---|---|
| File | `names/99NamesOfAllah.json`, shipped exactly as downloaded: 99 entries of `name` (Arabic), `transliteration`, `number`, `en.meaning` and an audio timestamp `start` (not used) |
| Dataset | "99 Names of Allah - JSON with Timestamps" by Muhammad Ahsan, GitHub `MuhammadAhsan-Shafiq/99-Names-of-Allah-JSON` |
| Version | commit `b9cb125a5dd25ebbd110c3bc8a7f1e5ff8568130` (15 Feb 2026), cloned from github.com on 2026-12-23 |
| Licence | MIT, Copyright (c) 2026 Muhammad Ahsan (`names/LICENSE-99-names.txt`) |
| SHA-256 | `b84979653b714051a853de94cc8dc09038ce44c5f7651311b55a575c0655fb38` (checked by `test/names_test.dart`) |

The list and order are those of the hadith in Jami' at-Tirmidhi (3507),
from Ar-Rahman (1) to As-Sabur (99). The names and English meanings match
the AlAdhan "Asma al-Husna" list.

**Cross-check.** The Arabic of all 99 names, without harakat, was compared
with a second copy, `uthumany/asma-al-husna-api` `asma_al_husna.json`
(extracted from the AlAdhan API; not shipped): 97 are the same letter for
letter; 67 (Al-Ahad) and 85 (Dhul-Jalali wal-Ikram) differ only in a hamza
or a space. Each English meaning appears in that copy's description,
in a shorter or longer form.

**Before production.** The file keeps its publisher's spelling mistakes in a
few meanings (33 "Maginificent", 80 "Repentence", 84 "Soverign", 97
"Inhertior"); we do not edit the text. A qualified Teacher should review the
meanings, and the owner may prefer another source. No sourced Urdu or Hindi
meanings with a licence were found, so meanings are in English for everyone.
