# Hadith: source and licence

**Nobody typed, edited or generated any hadith text, translation or grade.**
Every file is the dataset's own file, byte for byte. The two bundled files
and `index.json` are checked by `test/hadith_library_test.dart`; every book a
phone downloads is checked against the SHA-256 below (stored in `index.json`)
before it is kept or shown.

| | |
|---|---|
| Dataset | "Hadith API" by Fawaz Ahmed, GitHub `fawazahmed0/hadith-api` |
| Licence | The Unlicense: public domain dedication (`LICENSE-hadith-api.txt`) |
| Version | commit `df57907be35291c91ad6a6691180e22ca9920784` (branch `1`), downloaded 2026-12-23 |
| Built by | `scripts/hadith_index.py` (downloads, hashes and copies; edits nothing) |

## What is in this folder

| File | What | SHA-256 |
|---|---|---|
| `index.json` | Built by the script: each book's chapters (number, name, first and last hadith number, count) and each edition's file, size, SHA-256 and translator. No hadith text. | `15f0cf6c0607b48b5a6b24b0d731b45128ea1815b8fb1c6d1dc2f2463a88fd54` |
| `ara-nawawi.min.json` | 40 Hadith of an-Nawawi, Arabic (dataset file `editions/ara-nawawi.min.json`) | `862c35fbc6af4bc8c1e50e776d37b67a7f6720ee540b30d2747987ec22047b6b` |
| `eng-nawawi.min.json` | 40 Hadith of an-Nawawi, English (dataset file `editions/eng-nawawi.min.json`) | `87049af0928f58acb14bf7a3187adaee93422c97b9fad306834ade2c0f5c40ce` |

## Editions downloaded on demand

The app downloads the Arabic (with harakat) and the person's translation
(English or Urdu) once, when the book is first opened or from "Download for
offline", from `editions/<file>.min.json` under the Admin's address
(default `https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@<commit>`, the
dataset's own CDN), then GitHub's raw files at the same commit as a fallback.

| Book | File | Translator | Bytes | SHA-256 |
|---|---|---|---|---|
| Sahih al-Bukhari | ara-bukhari | not named in the dataset | 9,409,647 | `f887d8724f75fb6e1d5d29342a173af5346ad9b933173c85e6e3cb570063ea33` |
| Sahih al-Bukhari | eng-bukhari | Muhsin Khan | 4,821,289 | `60f8dfcf2cb8bcd2c8e281be68d912ee153e0fc4d02ad317d33c532d3814a04f` |
| Sahih al-Bukhari | urd-bukhari | not named in the dataset | 9,584,861 | `e9edbb3119ce1fc8a7422132c263ee76ddf4de3d448152de5868e2ce72d2e449` |
| Sahih Muslim | ara-muslim | not named in the dataset | 8,329,204 | `2cb296f3455ff8a3da9f6a0ca3de75da675788b2fb446ad316df297838e48217` |
| Sahih Muslim | eng-muslim | Abdul Hamid Siddiqui | 3,940,216 | `b5a04a66206b2cfaab18e2439ed2efeb824c6e179627e36a883dc060c03d4960` |
| Sahih Muslim | urd-muslim | not named in the dataset | 7,301,659 | `f4df8f12a57e0d14b93829aae8885072f7f04b5ca2703f8fa90b99cd7624bdcf` |
| Sunan Abu Dawud | ara-abudawud | not named in the dataset | 6,623,115 | `30dd3792ea65abe7fd0be8d568809d4eac04e38cbbd588b9c6055218fe43675f` |
| Sunan Abu Dawud | eng-abudawud | not named in the dataset | 3,589,001 | `81f711c6240f517b3fce6f97ecb019c1831775297e25f1797e5785c11f61c6d8` |
| Sunan Abu Dawud | urd-abudawud | not named in the dataset | 5,346,674 | `da1923ddaf1a2b81f81cc500abf536ff3b061a754fed528400344221d859da47` |
| Jami' at-Tirmidhi | ara-tirmidhi | not named in the dataset | 6,583,667 | `22b7ffbbca9beb5d4f108cc0389a3cd16917876b3ceb32993c46e1554afd871b` |
| Jami' at-Tirmidhi | eng-tirmidhi | not named in the dataset | 2,587,658 | `cf16ae15f7f6f23faab1c348d3962b49ac96e0e25cac7930b3725773bb6887f3` |
| Jami' at-Tirmidhi | urd-tirmidhi | not named in the dataset | 5,214,642 | `ddd6e3a8c53193252391a36ea1a7870eb3ce5356362cf39dc915cfd2508f4f24` |
| Sunan an-Nasa'i | ara-nasai | not named in the dataset | 6,447,219 | `18294d8da9ec9a735719f26709858ac30657c1122f6a39d179f128bfc59ecb80` |
| Sunan an-Nasa'i | eng-nasai | not named in the dataset | 3,328,851 | `07f020084ecd21e647e4efd5b63e2866ab83143d68b470993eec1556e4fe8502` |
| Sunan an-Nasa'i | urd-nasai | not named in the dataset | 3,967,908 | `29241f9f16f34d174640b21ea84d7180c95011cf129efecd246bb3b73429786f` |
| Sunan Ibn Majah | ara-ibnmajah | not named in the dataset | 4,971,752 | `495fcccdea5f2d157794d2b1bd1eaa0e0a5ff5aeb6be2d7817de8f25e3b3349c` |
| Sunan Ibn Majah | eng-ibnmajah | not named in the dataset | 2,629,738 | `c6966c9a02460817fec348945407b8407fcb9f0b0425022ce625792d0c22078b` |
| Sunan Ibn Majah | urd-ibnmajah | not named in the dataset | 3,731,109 | `b032e5d7a09a92b8eef44493ad4d81e22b5bcb42b45029f3f9c5df4e3aed9623` |
| Muwatta Malik | ara-malik | not named in the dataset | 2,008,602 | `8bcc8001df35cfff1697f792d99d9fa5a865e7d89734ff8a77bd49d12f7465b7` |
| Muwatta Malik | eng-malik | not named in the dataset | 1,473,225 | `7be4f9739169d7569e0972a914f52558641ac846248ba886031a934e45c74974` |
| Muwatta Malik | urd-malik | not named in the dataset | 1,355,273 | `0907da273ddd1c6d45953259e625cd2f87349a34640b6e9402e3b1d6bfb66fbd` |
| 40 Hadith of an-Nawawi | ara-nawawi | Imam Nawawi | 47,261 | `862c35fbc6af4bc8c1e50e776d37b67a7f6720ee540b30d2747987ec22047b6b` |
| 40 Hadith of an-Nawawi | eng-nawawi | Imam Nawawi | 33,930 | `87049af0928f58acb14bf7a3187adaee93422c97b9fad306834ade2c0f5c40ce` |

The dataset names translators only for Sahih al-Bukhari (Muhsin Khan) and
Sahih Muslim (Abdul Hamid Siddiqui) in English; the others say "Unknown".
The dataset has no Hindi edition of these books. Urdu for an-Nawawi is
empty in the dataset, so it is shown in English.

**Grades** are shown exactly as each hadith's `grades` list gives them
(grader name and grade, for example Al-Albani: Sahih). Sahih al-Bukhari and
Sahih Muslim have no grades in the dataset, so none are shown.

**Numbering** is the dataset's `hadithnumber` (the usual numbering: Sahih
al-Bukhari 6018 is "Whoever believes in Allah and the Last Day should not
harm his neighbour"; the last is 7563). Some entries have a part number
(402.2), shown as given.

## Cross-check against a second copy

A second, independent copy (GitHub `AhmedBaset/hadith-json`, commit
`70b83d6d21995bb32f8d7271cd75501be5a922a7`, scraped from sunnah.com; used only
for this check, not shipped) was compared on 2026-12-23, Arabic normalised
(harakat and punctuation removed):

- 40 Hadith of an-Nawawi: all 42 matched in order (41 at 0.95 or more
  similarity; no. 14 at 0.84, a different ending note).
- Sunan Abu Dawud 1, 2, 3, 100 and 22 random hadith: all identical
  (similarity 1.0); the second copy's own counter runs 1-2 ahead after
  no. 1236 because it splits some entries.
- Sahih al-Bukhari and Abu Dawud, 80 random hadith found by a 50-letter slice
  of the text: all 80 found; 74 at 0.9 or more, the rest where one copy
  splits or merges a narration.
- Numbering of Bukhari 1, 6018, 6136 and 7563 checked by content.

## Not added

**Riyad as-Salihin** is not in this dataset. The copies found
(`AhmedBaset/hadith-json`, `CheeseWithSauce/HadithsJSONFormat`, a Hugging
Face set) are scraped from sunnah.com, with no licence or with a licence the
scraper cannot give (or NonCommercial). The library lists it as "Not added
yet". Owner question Q-12 (ask sunnah.com for access) would unblock it.

**Before production:** the dataset is public domain by its publisher, but
the English and Urdu translations are by named or unnamed translators whose
own rights the dataset does not state. The academy should confirm this use
(Q-12) and a qualified Teacher should review the library.

## Hosting on the academy's storage (optional)

`scripts/hadith_upload_storage.sh` copies the same files to a public
Supabase Storage bucket; the Admin then sets Settings, Islamic companion,
"Hadith books address" to the bucket's public URL. The app still checks each
file's SHA-256, so only identical files are accepted.
