# Plan: read and listen on one Quran page (owner request, 27 Dec 2026)

**Status: plan only, waiting for the owner's OK. Nothing is built yet.**

## What the owner asked

"On the Quran page itself the person should be able to listen: listen to this surah or listen to this ayah. One page, with 2 separate sections." (Translated from Urdu.)

## Today

- The Quran space has four tabs: **Read**, **Listen**, **Saved**, **Search**.
- **Listen** is a separate screen: pick a reciter and a surah, press Play. The player bar shows under the Quran screens, and the phone's notification has the controls and Stop (B-396).
- In **Read**, the surah page already has a small headphones button in the top bar, and "Listen from here" is hidden in each ayah's long-press menu. Most people won't find either.
- The printed-page (mushaf) view has no way to start listening from a chosen ayah.

So listening exists, but it lives in a different place from the text.

## Proposal: one page, two sections

Remove the separate **Listen** tab. Everything happens on the Quran page, in two clear sections.

### Section 1: "Listen to this surah" (top of every surah page)

A glass card at the top of the surah, under its name:

```
┌─────────────────────────────────────────┐
│  Al-Baqarah · 286 ayahs                 │
│  [ ▶ Listen to the surah ]  Reciter ▾   │
│  Repeat · Sleep timer                   │
└─────────────────────────────────────────┘
```

- **Listen to the surah**: a big black pill that plays from ayah 1 (or "Continue from ayah 45" if the person stopped there).
- **Reciter**: a small chip that opens the reciter list. The choice is remembered, as today.
- **Repeat / Sleep timer**: the existing range-repeat and sleep options, moved here from the bar's menu.
- When the reader scrolls down, the card shrinks into the player bar at the bottom, so it never takes space while reading.

### Section 2: "Listen to this ayah" (on every ayah)

- Each ayah row gets a small **▶** button beside its number badge. One tap plays **that ayah only**.
- A long press (or the ayah's menu) offers:
  - **Play this ayah** (once)
  - **Play from here to the end**
  - **Repeat this ayah** 3 / 5 / 10 times (for memorising: hifz)
- While playing, the current ayah is **highlighted** (soft grey glass, no colour) and the page **follows** it, scrolling or turning the printed page.
- In the **printed-page view**, tapping an ayah shows the same small menu (Play this ayah / from here / repeat). The playing ayah is outlined on the page.

### The player bar (unchanged, both sections share it)

- One bar at the bottom: ⏮ ⏯ ⏭, which ayah is playing, the reciter credit, and **Stop**.
- The phone's notification keeps the controls when the app is left (already built).
- Tapping the bar while on another screen opens the surah at the playing ayah.

### The surah list (Read tab)

Each surah row gets a small **▶** at its end: "Listen to the surah" without opening it. The bar appears and the person can open the text from it. This replaces what the Listen tab did.

## What changes for people who used the Listen tab

- The Listen tab goes away. Its content moves: reciter choice to the surah card, surah play to the ▶ on the surah list.
- If the Admin has listening **off** (Settings, Read side), no ▶ buttons and no surah card appear, exactly as the Listen tab is hidden today.
- Old links to the Listen screen open the Read tab.

## Not changing

- Quran text, fonts, translations and their sources: unchanged. No new religious text is written.
- Reciters and their audio source: unchanged (`everyayah.com` pattern, owner question Q-03 still open for offline listening).
- The notification controls, phone-call pause and Stop (B-396, B-408).

## Work and size

| Part | Size | Who |
|---|---|---|
| Surah card (Section 1) with reciter chip, repeat, sleep; shrinks into the bar | M | Developer B |
| Ayah ▶ button and menu (Section 2): play once, from here, repeat N | M | Developer B |
| Highlight and follow the playing ayah (list view and printed pages) | M | Developer B |
| ▶ on each surah in the list; remove the Listen tab; old links redirect | S | Developer B |
| `QuranAudioController`: "play one ayah only" and "repeat this ayah N times" modes (today `start` plays on to the end) | S | Developer A |
| Tests: both screen sizes, listening off, playing one ayah stops after it, repeat counts, highlight follows | M | both, then QA |

About one batch (two developers in parallel), then QA and an APK.

## Questions for the owner

1. **Remove the Listen tab completely?** (Recommended: yes, everything is on the Quran page.) Or keep it as a shortcut?
2. **Ayah ▶ button always visible**, or only after tapping the ayah? (Recommended: always visible, small and grey, so it is easy to find; it can be hidden in Settings for a clean page.)
3. **Repeat counts for memorising:** 3, 5, 10 and "until I stop"? (Recommended.)
