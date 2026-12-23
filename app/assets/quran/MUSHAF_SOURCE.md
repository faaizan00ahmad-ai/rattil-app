# Printed mushaf (Page view) and translations: sources, terms and checks

Nothing here is bundled in the app except `../quran_mushaf/manifest.json`
(126 KB): the list of files with each one's size and SHA-256, and the first
ayah on each page. Every file is downloaded once, on first use, checked
against the manifest and kept on the phone. A file whose bytes differ is
refused. Nothing was typed, edited, converted, subsetted or generated: the
files are the upstream bytes, unchanged.

Manifest SHA-256 (as committed): `c2f9a38e77e04f0f8bc8e80d3f1465f86e0052c32a742b0e6f63bdff1f8f524d`.
It is rebuilt with `scripts/build_quran_mushaf_manifest.py` from local copies
of the pinned commits below.

## Where the app downloads from

1. The Admin's address (Admin, Settings, Read side, "Printed pages and
   translations from"; app_settings `quran_mushaf_base_url`), if set.
2. Otherwise this project's own public bucket `quran-mushaf`
   (`<project>/storage/v1/object/public/quran-mushaf/...`), filled once by
   `scripts/upload_quran_mushaf.sh` with the service key from the
   environment. Only the service role can write to the bucket.
3. Demo mode (no server): the pinned upstream copies below, directly.

Layout of the bucket: `v2/fonts/QCF2001.ttf ... QCF2604.ttf`,
`v2/fonts/QCF2BSML.ttf`, `v2/pages/page-001.json ... page-604.json`,
`translations/<file>.json`.

Sizes: 604 page fonts 208 MB, layouts 11.8 MB, Basmala font 0.3 MB, so
about 220 MB for all pages (one page is about 0.35 MB). Translations 1.4 to
3.0 MB each. The APK grows by the manifest only.

## The mushaf: KFGQPC QCF version 2 (Madani, 15 lines, 604 pages)

| What | Source (pinned) |
|---|---|
| Page fonts `QCF2001.ttf` to `QCF2604.ttf`, Basmala font `QCF2BSML.ttf` | github.com/nuqayah/qpc-fonts, commit `8a4f39d563ea69c994416a1692827e38156c548d`, folder `mushaf-v2/` (the original TTFs) |
| Line layout `page-NNN.json` (per page: lines, surah headers, Basmala lines, each word's location and its QCF v2 glyph codes) | github.com/zonetecde/mushaf-layout, commit `d826d1b6640483ae02707a050774e6b0665ffce2`, folder `mushaf/QPC2/` (taken from the Quran.com API `line_v2` data). Repository licence ISC (code). |

Not used: the woff2 copies in mushaf-layout (they are subsetted conversions,
37 glyphs instead of 376 for page 1; the KFGQPC licence does not allow
modified fonts).

### Checks made on all 604 pages (2026-12-23)

- 604 pages; 602 have 15 lines, pages 1 and 2 have 8 (as printed).
- 114 surah headers and 112 Basmala lines (none before Al-Faatiha's own
  first ayah or At-Tawba); every Basmala glyph is in `QCF2BSML.ttf`.
- Every word glyph of every page is in that page's font (0 missing).
- 6,236 ayahs. Page 1 is Al-Faatiha from 1:1; page 2 starts Al-Baqara 2:1;
  page 604 ends at 114:6 (An-Nas).
- The page each ayah starts on matches the independent page data of
  github.com/MohamadHajjRabee/quran-qcf4 (KFGQPC QCF v4 set, commit
  `5130511027e769f0a8f4eeb7f00f46bde3788d60`): 0 differences. (Tanzil's
  page numbers differ for 56 ayahs: Tanzil follows another print.)
- Words per ayah against the Tanzil Uthmani text bundled in the app: equal
  for all but 4 ayahs (2:181, 8:6, 13:37, 37:130), each a joined word such
  as "بَعْدَمَا" written as one in the print.
- Each ayah's glyph sequence against nuqayah's `mushaf-v2.txt`: identical
  except 21 ayahs, all in how the first ayah-end mark is placed.
- Line widths from the fonts' own metrics: 8,787 of 8,820 text lines are
  within 3% of the median full line (38,913 font units, 2,500 to the em);
  the 33 others are the centred lines of pages 1 and 2, short lines at the
  end of a surah, page 254 lines 6 and 7, and page 575 line 12.

### KFGQPC licence (quoted verbatim)

From the name table (licence, nameID 13) of the KFGQPC Uthmanic Script Hafs
fonts (v2.2 and Ver09) published by the Complex:

> ELECTRONIC END-USER LICENSE AGREEMENT ... Permission is hereby granted,
> Free of Cost, to any person obtaining a copy of this Font accompanying
> this license, the rights to Use, Copy, Distribute, subject to the
> following conditions: 1. The Font Software cannot be Sold, Modified,
> Altered, Translated, Reverse Engineered, Decompiled, Disassembled,
> Reproduced or Attempted to discover the Source Code of this Font in no
> means. 2. The Font Software is provided "AS IS" ...

Their copyright line (nameID 0) says the font "may not be reproduced,
modified without the express written approval of King Fahd Glorious Quran
Printing Complex."

The QCF v2 page fonts themselves carry no licence text: their name table
reads "Test Font, KFGQPC"; `QCF2BSML.ttf` reads "King Fahad Complex, All
rights reserved." and "Harf Information Technology". The Complex's
copyright page (dm.qurancomplex.gov.sa) could not be reached.

**Reading:** the licence allows using, copying and distributing the fonts
free of cost and forbids selling or modifying them. The app downloads and
shows the original files unchanged and never sells them. **Open point for
the owner:** "Reproduced" in condition 1 and the missing licence text in the
page fonts leave room for doubt; Quran.com and other apps distribute the
same fonts, but written approval from the Complex is recommended before a
paid release. Until the files are uploaded to the bucket, production has no
Page view (the app says to connect and retry).

## IndoPak 16-line

Not available. Looked for on GitHub and npm (the hosts this build can
reach): KFGQPC's IndoPak (HafsNastaleeq Ver10) font and a per-ayah text
exist, but no 16-line page and line layout with a clear licence was found.
The Page view is the Madani 15-line mushaf only. Adding IndoPak later needs
an authentic layout (page, line, word) from a source whose terms allow it.

## Translations

From github.com/fawazahmed0/quran-api, commit
`93e6f64925ae76273520d636fcaaf061129f2316`, folder `editions/` (repository
under the Unlicense; the texts come from tanzil.net). Each file has all
6,236 ayahs, 1:1 to 114:6.

| id | Translator | File | Bytes | SHA-256 |
|---|---|---|---|---|
| en.pickthall | Mohammed Marmaduke Pickthall (1930) | `eng-mohammedmarmadu.json` | 1,413,592 | `aaff752d4349005282d977eebb86398279330c8df8736d4528a7afe80dd9ce66` |
| ur.jalandhry | Fateh Muhammad Jalandhry | `urd-fatehmuhammadja.json` | 2,005,088 | `48ba38d004f990c27cb15743b87ebdaa775ebd2f1bf5d70ada89d825b4b739e9` |
| ur.maududi | Abul A'la Maududi | `urd-abulaalamaududi.json` | 2,110,917 | `393d1e09944d7d0bb56958ff6e268a92d2e6e1888dc6a4b148bd5c68df886796` |
| hi.farooq | Suhel Farooq Khan and Saifur Rahman Nadwi | `hin-suhelfarooqkhan.json` | 2,967,684 | `f50a8e6c698ac2a7e36e4e008ad6d32f787ad7e09c6dd9b882de4ba927473e51` |

**Terms flag (see owner question Q-01):** Tanzil's translation pages say
its translations are for non-commercial use, and tanzil.net could not be
reached to quote them verbatim. Rattil is a paid academy, although the Read
side is free. The owner must confirm permission (or pick translations with
a clear licence) before uploading these to the production bucket. Pickthall
(1930) is public domain in many countries, but this digital copy is
Tanzil's.

Default by country (`lib/core/content_language.dart`): Pakistan Urdu
(Jalandhry), India Hindi, everywhere else English; the country is the
profile's, else the prayer place's, else the phone's. A person's own choice
(None, English, Urdu, Hindi) is kept and never overridden.

## Credit shown in the app

"About the text" names the King Fahd Glorious Quran Printing Complex as the
source of the page fonts, the line layout source, and the translators.
