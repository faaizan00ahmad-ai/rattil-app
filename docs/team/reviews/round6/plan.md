# Round 6, part 1: listen to memorise (owner requests, 27 Dec 2026)

## What the owner asked (translated from Urdu)

1. **"The Quran search screen is not fixed properly; it gets cut off."**
2. **"When the QC writes what the learner read today (Nazra or whatever), they can write from which ayah to which ayah of the surah, e.g. 3:12 to 3:21. Then the learner can listen to those ayahs on repeat, listen to one ayah on repeat, and listen slowed down on repeat. It should also come in the Quran section, so memorising (hifz) or learning by listening becomes easy. Build this everywhere."**
3. Earlier the same day: **listen to a surah or an ayah from the Quran page itself**, in two sections (`quran_listen_plan.md`). The owner did not answer the three questions in that plan; the recommended answers are used (blanket approval for recommended defaults): the Listen tab is removed, the ayah ▶ is always visible, and repeats are 3 / 5 / 10 / until I stop.

## The feature in one picture

```
QC / Teacher                     Learner, Parent                  Quran page (anyone)
Lesson: Surah Al-Imran           Home: "Today's lesson 3:12–3:21"  Surah card: ▶ Listen to the surah
From ayah 3:12  To ayah 3:21     [ ▶ Listen and memorise ]         Each ayah: ▶ (this ayah)
Homework: 3:12–3:21 (optional)            │                        Long press: from here / repeat
                                          ▼                                  │
                        ┌──────── Memorise player ────────┐  ◄───────────────┘
                        │ 3:12–3:21 · Reciter ▾           │
                        │ Repeat the range: 1 3 5 10 ∞    │
                        │ Repeat each ayah: 1 2 3 5       │
                        │ Speed: 0.5× 0.75× 1×            │
                        │ Pause between: 0 2 5 s          │
                        │ ⏮  ⏯  ⏭  Stop                   │
                        └─────────────────────────────────┘
```

- The QC (and the Teacher, in the lesson log) records the lesson and, optionally, the homework as **ayah ranges**: a surah picker plus "from ayah" and "to ayah" (or across two surahs). The free-text "From / To (page or ayah)" stays for Qaida lessons and pages.
- Wherever the lesson or homework is shown to the learner or parent (learner Home, Homework, Progress, the parent's report detail, the class report), a range gets a **▶ Listen and memorise** button.
- The **Memorise player** is one sheet used everywhere: the range, the reciter, repeat the whole range (1, 3, 5, 10, until I stop), repeat each ayah before moving on (1, 2, 3, 5), speed (0.5×, 0.75×, 1×; pitch kept), pause between repeats (0, 2, 5 s). The current ayah is shown and highlighted when the text is open. It uses the one Quran player, so the notification controls, phone-call pause and Stop keep working.
- On the Quran page: the plan in `quran_listen_plan.md`, plus the ayah menu's "Memorise from here…" opens the Memorise player with that ayah as the start.
- If the Admin has listening off (Settings, Read side, or the module for that role or person), no Listen buttons appear; the ranges still show as text.
- No Quran text is typed or generated: ranges are numbers, the text and audio come from the existing licensed sources.

## Tasks

| Task | Who | What |
|---|---|---|
| **R6-1** | Developer A | Ayah ranges in the data: migration `20261270001100_lesson_ayah_ranges.sql`, repository fields, the range picker in the Teacher's lesson log and the QC's class report, demo data with ranges, DB check |
| **R6-2** | Developer B | The Memorise player (speed, repeat range, repeat each ayah, pause), listening on the Quran page (`quran_listen_plan.md`), Listen tab removed, and the **Search screen cut-off fix** |
| **R6-3** | Developer B, after R6-1 and R6-2 | "▶ Listen and memorise" wherever a lesson or homework range is shown (learner Home, Homework, Progress, parent report detail, QC/Teacher views) |

Batch 1: R6-1 and R6-2 in parallel. Batch 2: R6-3. Then QA and an APK.

The shared type is `app/lib/data/ayah_range.dart` (`AyahRange`), written by the lead before the batch so both lanes agree.
