# Rattil UX review 4: Reader, Explore Islam, Scholar

Reviewed 22 Dec 2026, web preview in demo mode, 390x844 and 360x740, against Style A. Review only.

Counts: P0 0, P1 16, P2 64, P3 27 (total 107).

Limits: audio could not play (everyayah.com blocked in the sandbox); no compass in a desktop browser.

## Top 10

1. **P1** Selected chips unreadable (black on black) on Tasbeeh, Donate, Book a call and Library: one theme fix (secondaryLabelStyle white). (section A)
2. **P1** Explore 'Sign in' is invisible (white on light glass). (section P)
3. **P1** Audio Play/Pause button shows no icon. (section E)
4. **P1** Adhkar counters reset when you scroll; keep counts per day in a provider. (section G)
5. **P1** Basmala shown inside ayah 1 of surahs 2-114; show it as a header (display only), after the checking teacher confirms. (section D)
6. **P1** No 'Forgot password?' for readers (or anyone). (section B)
7. **P1** Enrol turns the reader into a parent before onboarding; they lose their Quran tabs if they stop. (section I)
8. **P1** Donors cannot stop a monthly gift in the app; the delete dialog says it is stopped. (section J / O)
9. **P1** Scholar answer box is a tiny dialog with no draft; 'About me' saves via call-length buttons. (section V / W)
10. **P1** Missing Meet link is not flagged; 'Join call' shows a day early and only says 'Please wait'. (section W / M)

## Questions for the owner

- Basmala display: may we show the Basmala as a separate header above ayah 1 (display only, the Tanzil file unchanged)? Please ask the checking teacher.
- Adhkar beyond Morning and Evening: which licensed source should we request permission from?
- 99 Names meanings and Hadith translations: write our own (teacher-written and reviewed) or license a published set / sunnah.com API?
- English or Urdu Quran translation: which licensed translation (the SOURCE file notes Pickthall is public domain but no clean copy was found)?
- Default prayer-time method per country (UK, Ireland, US, Canada) and whether to offer prayer reminders.
- Which moon-sighting authority sets the Hijri adjustment?
- Tasbeeh after-prayer form (33/33/34 or 33/33/33 + closing words): teacher to confirm.
- Minimum age for a free reading account; can under-18s ask a scholar only through a parent account?
- Should staff (scholars) see Donate?
- Free trial or assessment class, and teacher gender choice: what should the Learn tab promise?
- Who updates gold and silver prices for the Zakat calculator, and how often?
- Should 'Pay Zakat' link to Donate?
- Scholar powers: move/cancel calls, time off, no-show: scholar or Admin?
- Live donations: Stripe Checkout, Apple Pay / Google Pay? Is there a review step?

## A. Across all public screens (Style A, app bar, formats)

Things that repeat on many screens. Fix once in the theme or shared widgets.

Screenshots: `shots/r_tasbeeh_own.png` (Tasbeeh: selected '33' chip), `shots/r_donate_ready.png` (Donate: selected '£10.00'), `shots/r_book_slots.png` (Book a call: selected day), `shots/r_quran.png` (Reader app bar: 5 icons)

**What works**

- The clear glass look, Inter font and Amiri Quran are used everywhere. Black pill buttons, segmented controls and switches match Style A.
- No yellow anywhere. The muted red is used only for errors and delete.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | Selected chips have black text on a black pill, so the label cannot be read. Seen on: Tasbeeh target (33), Donate amount (£10.00), Book a call day (Wed 23 Dec), Q&A library topic (All). | In app/lib/core/theme.dart, ChipThemeData: Flutter uses secondaryLabelStyle for selected chips. Add secondaryLabelStyle: TextStyle(fontFamily: rattilFont, fontWeight: FontWeight.w600, color: Colors.white). Add a widget test that checks a selected ChoiceChip label is white. |
| P2 | The reader app bar has five icons with no labels: bell, compass, mosque (Scholars), hand-heart (Donate) and Sign out. The mosque icon does not say 'Scholars'. Sign out is one tap away on every tab. | Keep only Notifications and Explore Islam in the app bar. Move Scholars to a glass card at the top of Account (it is already there) and on the Quran tab. Move Donate into Account and Explore. Keep Sign out only in Account, with a confirm. |
| P2 | Lists sit as plain rows on the backdrop (surah list, Adhkar list, Account), while some single items are glass cards (Scholars card). The page looks half restyled. | Use inset grouped glass sections (one frosted card per group, thin dividers between rows) for Account, Adhkar categories and settings lists. |
| P2 | Mixed spelling: 'Enroll my children', 'Enroll myself' and 'Enroll your children' next to 'You can enrol for classes' on sign-up. Most families are in the UK and Ireland. | Use UK spelling everywhere: 'Enrol', 'enrolment'. |
| P2 | Money is shown in three styles: '£1000.00', 'GBP 12200.00', 'CA$135.00'. | One formatter: symbol, thousands separator, no pence for whole amounts: '£1,000', '£12,200', 'CA$135'. |
| P2 | Time zone is shown as 'Coordinated Universal Time' (the long system name). | Show a short, friendly name: 'UK time (GMT)', 'Ireland time', 'New York time (EST)'. |
| P3 | Dates are shown as '2026-12-22' in the Tasbeeh history. | Use 'Today', 'Yesterday', then 'Mon 21 Dec'. |

## B. Reader sign-up, sign-in and the welcome screen

/#/ (welcome), /#/login/reader, /#/signup/reader.

Screenshots: `shots/a_rolepicker.png` (Welcome), `shots/a_login_reader.png` (Reader sign-in), `shots/a_login_empty.png` (Empty sign-in), `shots/a_signup_reader.png` (Create free account)

**What works**

- Sign-in shows a clear error ('Wrong email or password.').
- Sign-up explains the free account in one sentence and says classes can come later.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | There is no 'Forgot password?' anywhere in the app (no reset code found). A real reader who forgets their password is locked out. | Add 'Forgot password?' under the password field. It sends a Supabase reset email and shows 'If this email has an account, we have sent a link to reset your password.' |
| P2 | The sign-in page is titled 'Read Quran free', the same as the sign-up page. A returning reader is not sure they are in the right place. | Title: 'Sign in'. Subtitle: 'Your free Quran reading account'. Keep 'New here? Create a free reading account' as the link. |
| P2 | Sign-up (with a server) asks for name, email and password but has no link to the privacy notice or terms, and no age statement. | Add: 'By creating an account you agree to our Terms and Privacy notice' with links. Question for the owner: what is the minimum age for a free reading account (UK GDPR age of consent for online services is 13)? |
| P3 | Password field has no 'show password' eye button. | Add a suffix eye icon that toggles obscureText. |
| P3 | On the welcome screen 'Read Quran free' and 'Explore Islam free' are small text links under the big Parent / Learner buttons. These are the doors for new public users. | Question for the owner: should the free paths be more visible? If yes, show them as one glass card: 'Read the Quran and explore Islam, free' with two pill buttons. |

## C. Quran tab (surahs and juz)

The reader's home tab.

Screenshots: `shots/r_quran.png` (Surahs), `shots/r_quran_continue.png` (With 'Continue reading'), `shots/r_juz.png` (Juz), `shots/r_findsurah.png` (Find a surah)

**What works**

- 'Continue reading' card appears once a place is saved, and opens at the right ayah.
- Surah rows show number, English name and meaning, ayah count, Makki/Madani and the Arabic name.
- 'Find a surah' filters as you type and has an empty state ('No surah matches.').

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | The tool row is a jumble: a Surahs/Juz switch plus five text buttons (Bookmarks, About the text, Search, Pages, Notes) wrapped over two lines. | Row 1: one search field. Row 2: Surahs / Juz switch. Row 3: three small glass shortcuts: Bookmarks, Notes, Pages. Move 'About the text' to Account. |
| P2 | There are two searches: 'Find a surah by name or number' and the 'Search' button (ayahs). People will type an Arabic word in the first one and get 'No surah matches.' | One field. Show surah matches first, then 'Search all ayahs for "..."' as the last row, which opens the ayah search with the same words. |
| P3 | Long names are cut: 'Aal-i-Imraan · The Family ...'. | Put the meaning on the second line with the ayah count: 'The Family of Imraan · 200 ayahs · Madani'. |
| P3 | 'Continue reading' shows only 'Al-Baqara 2:1'. | Add when: 'Al-Baqara 2:1 · yesterday'. Make it the hero card with a black 'Continue' pill. |

## D. Surah reader

Opened from a surah, juz, bookmark or search.

Screenshots: `shots/r_reader.png` (Al-Faatiha), `shots/r_reader_baqara_top.png` (Al-Baqara 2:1), `shots/r_ayah_menu.png` (Ayah menu), `shots/r_reader_options.png` (Reading options)

**What works**

- Clear Amiri Quran text with the ayah-end ornament and Arabic numbers. Text size, Light/Sepia/Dark and a bookmark per ayah.
- Ayah menu: Listen from here, Bookmark, Keep my place here, Add a note. Bookmark gives a 'Bookmarked 1:3.' message.
- The text file is checked by SHA-256, and no text is changed (assets/quran/SOURCE.md).

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | The Basmala is shown as part of ayah 1 in surahs 2 to 114. Example: 2:1 shows 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ الٓمٓ ۝١'. The Tanzil file stores the Basmala as a prefix of ayah 1. Printed mushafs show it as a separate line above ayah 1, and ayah 2:1 is only 'الٓمٓ'. A learner may think the Basmala is ayah 2:1. | Display only (the file stays unchanged): for surahs 2-114 except 9, if ayah 1 starts with the Basmala, show the Basmala as a centred header line and the rest as ayah 1. Do the same in Pages, Search results and Bookmarks. Question for the owner: please have the checking teacher confirm this before release. |
| P2 | In our test the reading place did not move when scrolling: we opened Al-Baqara, scrolled to 2:4 and went back; 'Continue reading' still said 2:1. | Check on a phone. If it is real, also save the top ayah in dispose() and when the app goes to the background. |
| P2 | Each ayah has its own '1:1' label and an outline bookmark icon. On a long surah this is a lot of repeated chrome. | Show the bookmark icon only when the ayah is bookmarked (filled). Keep everything else in the ayah menu. Add a thin divider between ayahs. |
| P2 | Reading options lists 'English translation' and 'Urdu translation' as disabled rows 'Not included yet'. They look broken. | Hide them until a licensed translation exists, or show one line: 'Translations: coming once we have a licensed source.' |
| P2 | The ayah menu has no Copy or Share. | Add 'Copy' and 'Share' that include the reference and source, e.g. '... (Quran 2:255, Tanzil text)'. The Tanzil licence allows verbatim copies with the source; question for the owner to approve. |
| P3 | No sense of where you are inside a long surah. | Show 'Juz 1 · Page 3' under the title while scrolling, and a 'Next surah: Aal-i-Imraan' button at the end. |

## E. Listening (audio bar, repeat and sleep timer)

Tap the headphones in the reader, or Explore > Listen.

Screenshots: `shots/r_reader_audio.png` (Audio bar), `shots/a_audio_360.png` (Audio bar at 360 px), `shots/r_listen_opts.png` (Repeat a range and sleep timer), `shots/e_listen.png` (Explore > Listen)

**What works**

- The playing ayah is highlighted and the page follows it.
- Repeat each ayah, repeat a range N times, sleep timer (15/30/60 min or at the end). Strong features for hifz.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | The Play/Pause button is a solid black circle with no visible icon (seen at 390 and 360 px). People cannot tell if it plays or pauses. | Give the filled IconButton an explicit white foreground (IconButton.styleFrom(foregroundColor: Colors.white)) and check the theme does not force ink on its icon. |
| P2 | When playback fails, the red text 'Could not play. Check your connection and try again.' appears but there is no Retry. (In our sandbox the recitation host everyayah.com is blocked, so we could not hear audio. This must be tested on a phone.) | Add a 'Try again' text button next to the message. Question for the owner: should recitations be cached for offline listening (licence of the recitation host permitting)? |
| P2 | 'From ayah' and 'To ayah' use - / + steppers. Choosing 2:200 to 2:286 needs hundreds of taps. | Use a number field with steppers, or tap the number to type it. |
| P3 | The audio bar exists only inside the reader. Leaving the surah hides the controls. | Add a mini player above the bottom bar while audio plays. |

## F. Search, Pages, Bookmarks, Notes and About the text

Opened from the Quran tab buttons and from Explore.

Screenshots: `shots/r_search.png` (Search, empty), `shots/r_search_ref_enter.png` (Search 2:255 after Enter), `shots/r_pages_goto.png` (Go to page), `shots/r_about.png` (About the text)

**What works**

- Search finds a reference like 2:255 and Arabic words.
- Pages swipe right to left like a mushaf, and each ayah opens in the reader.
- Bookmarks and Notes have clear empty states that say what to do.
- About the text names every source and licence. The Tanzil notice is shown as Tanzil requires.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | Search runs only when you press Enter. Typing '2:255' shows a blank page; nothing says to press search. | Search as you type (wait 300 ms after typing). Empty state: 'Try 2:255, Yaseen, or an Arabic word like رحمة'. |
| P2 | Arabic in search results is squeezed: diacritics touch the line above and the text is cut mid-ayah. | Use line height 1.8 in the result subtitle, two lines, and fade instead of '...'. |
| P2 | 'Go to page' starts with the current page (1) and does not select it. Typing 604 gives 1604, and nothing happens. | Select the text when the dialog opens. If the number is outside 1-604, say 'Pages go from 1 to 604.' |
| P2 | About the text: the raw monospace Tanzil block fills two screens before the friendly sections. | Lead with a short glass card per source. Put the full Tanzil notice in an 'Full licence notice' expandable section (still on the page, as the licence requires). |
| P3 | Pages: the two app-bar icons (123 and TT) have no label; each ayah is its own line, not a page layout. | Add tooltips 'Go to page' and 'Text size' (they exist for screen readers; show text on long-press). Keep the line layout but join ayahs into one flowing paragraph per page. |
| P3 | Bookmarks cannot be removed from the Bookmarks list, and are not grouped. | Swipe to remove, group by surah, newest first. |

## G. Adhkar

Categories, then one category with a counter per dhikr.

Screenshots: `shots/r_adhkar.png` (Categories), `shots/r_adhkar_morning.png` (Morning), `shots/r_adhkar_morning_tap.png` (After tapping (Done)), `shots/r_adhkar_source.png` (Source opened)

**What works**

- Each dhikr shows Arabic, transliteration, meaning, how many times, and its hadith source behind 'Source'.
- Only reviewed content is open; other categories say 'Content pending review'. Nothing is invented.
- A haptic tick when a count is finished.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | Counters reset when you scroll. We tapped the first dhikr (Done), scrolled to the end and back: it showed '0 / 1' again. The count lives in each card, and the list rebuilds cards. | Keep counts in a provider keyed by category + dhikr + today's date, saved on the phone. Reset each day. |
| P2 | No overall progress and no way to reset all. | Show '5 of 26 done' at the top with a thin ring, and a 'Start again' button. After a dhikr is done, scroll to the next one. |
| P2 | 5 of 7 categories are greyed 'Content pending review' rows; they take most of the page. | Show Morning and Evening as two large glass cards. Put the rest under one 'Coming soon' line. Question for the owner: which licensed source should we use for After prayer, Before sleep, On waking, Home and Travel? (For example, ask the author of the current MIT dataset whether more categories exist, or get written permission from the publisher of an English Hisn al-Muslim translation.) |
| P2 | The screen does not know the time of day. | Highlight Morning from Fajr to noon and Evening from Asr, using the prayer times already in the app. Question for the owner: do you want a daily reminder? |
| P3 | Arabic size is fixed at 22 and ignores the reader's text-size setting. | Use the same text size as the Quran reader. |

## H. Tasbeeh

After-prayer sequence or your own dhikr, with daily totals.

Screenshots: `shots/r_tasbeeh.png` (After prayer), `shots/r_tasbeeh_tapped.png` (After 7 taps), `shots/r_tasbeeh_own.png` (My own dhikr)

**What works**

- Big count in a thin dial ring: very Style A. Step 1 of 3 for the after-prayer sequence. Daily total is kept.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | The selected target chip (33) cannot be read (black on black). See A. | Theme fix in A. |
| P2 | Only the circle counts a tap. The large empty area below does nothing. | Make the whole area from the title to 'Start again' tappable, with a light haptic each tap and a stronger one at the target. Optional: volume keys on Android. |
| P2 | History shows 'Today: 7' and then '2026-12-22 ... 7' (the same number twice, ISO date). | One list: 'Today 7', 'Yesterday 99', 'Mon 21 Dec 33'. |
| P3 | The after-prayer sequence is 33 / 33 / 34. | Question for the owner: please have the checking teacher confirm the sequence and whether to offer the 33 / 33 / 33 + closing words form. We do not add any text without that review. |
| P3 | The pencil chip 'SubhanAllah' looks like a tag, not an edit button. | Label it 'Change dhikr'. |

## I. Learn (enrol for classes)

The reader's 'Learn' tab, then the enrol dialog.

Screenshots: `shots/r_learn.png` (Learn), `shots/r_learn_2.png` (Prices and buttons), `shots/r_learn_enrol_dialog.png` (Enrol dialog), `shots/r_enrol_onboarding.png` (After 'Continue')

**What works**

- Explains classes in one paragraph, lists courses and prices, sibling discount, and says bookmarks stay.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | Pressing 'Continue' turns the account into a parent account at once. The Quran, Adhkar and Tasbeeh tabs disappear and the person lands on 'Step 1 of 3' with only Sign out. If they stop there, they cannot get back to their reading. | Change the role only when onboarding is finished. Until then keep the reader tabs and add 'Back to reading' on step 1. (Business check with the owner.) |
| P2 | Prices show all four currencies on every line: '£80.00 · €90.00 · $100.00 · CA$135.00'. | Show the reader's own currency (from the phone's region), with a small 'Change currency' link. |
| P2 | Courses have check-circle icons, so they look like ticked boxes. | Use small glass cards with a one-line description per course. Question for the owner: please supply the one-line descriptions. |
| P2 | 'Enroll myself (adult)' has a pale grey fill and looks disabled. | Use the Style A secondary button: clear glass with a 1 px ink border and ink text. |
| P2 | The page does not answer the next questions: is there a free trial or assessment class? Can I choose a female teacher? What happens after I pay? | Questions for the owner. Then add a short 'How it works' (3 steps) and an FAQ. |
| P3 | Onboarding step 1 says 'Your family' even when an adult enrols themselves. | Use 'About you' for the adult path. |

## J. Account (reader)

Name, Scholars, About the text, Bookmarks, Sign out, Delete my account.

Screenshots: `shots/r_account.png` (Account), `shots/r_account_delete.png` (Delete my account)

**What works**

- Delete my account explains what is erased and asks you to type DELETE.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | The delete dialog says 'any monthly gift is stopped', but My donations says 'To stop a monthly gift, contact the academy office'. A donor cannot stop their own monthly gift in the app. | Add 'Stop monthly gift' on each monthly gift in My donations (cancel the Stripe subscription). Business and consumer-law check with the owner. |
| P2 | Account is thin: no edit name, email, change password, notification settings, prayer location and method, reading settings, privacy notice, terms, contact us, or app version. | Group into glass sections: Profile, Reading, Prayer, Notifications, Help and legal, Account (Sign out, Delete). |
| P2 | 'Gifts are kept for the accounts, without your name.' is unclear. The red Delete button works before DELETE is typed (it then shows an error). | Subtitle: 'Erases your login, bookmarks, notes and reading place. Records of past gifts stay in the academy's accounts without your name.' Enable the button only when DELETE is typed. |
| P3 | Sign out is here and in the app bar, with no confirm. | Keep it here only, with 'Sign out of Rattil?'. |

## K. Notifications (reader)

Bell in the app bar.

Screenshots: `shots/r_notifications.png` (Empty), `shots/y_reader_notif.png` (After a scholar answered)

**What works**

- A notification arrived when the scholar answered (sync works).

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | The notification says 'Open Scholars to read it' instead of opening the answer. | Tapping it opens Scholars > Questions and scrolls to that question. |
| P3 | Empty state is only 'Nothing yet' at the top left. | Centre it with an icon: 'No notifications yet. We tell you here when a scholar answers or a call is near.' |

## L. Ask a scholar (reader side)

Scholars > Questions > Ask a question.

Screenshots: `shots/r_scholars.png` (Questions, empty), `shots/r_ask_typed.png` (Ask form), `shots/r_ask_sent.png` (Sent), `shots/y_reader_answer.png` (Answered)

**What works**

- Clear options: keep my name private, female scholar, allow in the Q&A library, 18 or over.
- Sets the expectation: 'usually answers within 72 hours', 'general guidance, not a formal fatwa'.
- Follow-up is possible after an answer.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | 'Send question' is greyed out until '18 or over' is ticked, and nothing says why. | Keep the button active; on tap, show 'Please confirm you are 18 or over' next to the checkbox. Or put the checkbox right above the button. |
| P2 | The question card shows a bare 'Allow in the library' text button, which repeats the form switch and does not show its state. | Show a status line: 'Not in the library' with 'Share without my name', or 'Shared in the library (waiting for approval)'. |
| P2 | Topic comes before the question, and the box has no example. | Put the question first with a hint: 'For example: Can I pray sitting on a long flight?' Then topic. |
| P2 | The empty Questions tab does not point to existing answers. | Add 'See answered questions in the Library' under the intro. |
| P3 | Under-18s are told to ask a parent, but a reader account cannot link to a parent. | Question for the owner: should under-18s be able to ask through a parent's account only? |

## M. Book a call (reader side)

Scholars > Calls > Book a call.

Screenshots: `shots/r_book.png` (Pick a scholar), `shots/r_book_slots.png` (Pick a time), `shots/r_book_confirm.png` (Confirm), `shots/r_book_done.png` (Booked)

**What works**

- Simple flow: scholar, day, time, confirm. Times are in your own time zone. Move and Cancel are there. Free and not recorded is stated.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | The selected day chip is unreadable (black on black). See A. | Theme fix in A. |
| P2 | Time chips have uneven widths and two different fills (3:00, 5:00 and 7:00 PM look brighter) with no legend. | Fixed 3-column grid, one chip style. Group under 'Morning', 'Afternoon', 'Evening'. |
| P2 | 'Join call' shows a day before the call; tapping it only says 'Please wait'. | Before the window, show 'Join opens at 9:50 AM' as disabled text. Add 'Add to calendar'. |
| P2 | The topic field hint is cut: 'What would you like to talk about? (op...'. | Hint: 'Topic (optional)'. |
| P3 | Scholar card has only a letter avatar 'S'. | Allow a photo (optional) and show the next free time on the card: 'Next free: Wed 9:00 AM'. |

## N. Q&A library (reader side)

Scholars > Library.

Screenshots: `shots/r_library.png` (Library at 360 px)

**What works**

- Search box and topic chips; answers expand in place.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | The selected 'All' chip is unreadable. See A. | Theme fix in A. |
| P3 | Collapsed rows show only the question. | Show the scholar name and date, and the first line of the answer. |

## O. Donations

Donate button (app bar) > Give / My donations.

Screenshots: `shots/r_donate.png` (Give), `shots/r_donate_ready.png` (Ready to give), `shots/r_donate_after.png` (After giving), `shots/r_donate_mine.png` (My donations)

**What works**

- Cause cards with a progress bar, preset amounts, one-off or monthly, anonymous switch, message. The button says the amount ('Donate £10.00'). Receipt icon in My donations. Gift Aid appears only when the academy is a charity.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | The selected amount (£10.00) is unreadable. See A. | Theme fix in A. |
| P1 | A monthly gift cannot be stopped by the donor (see J). | Add 'Stop monthly gift' in My donations. |
| P2 | Progress reads '£0.00 of £1000.00' in tiny grey text. | '£0 raised of £1,000' and a thicker bar. |
| P2 | There is no review step before paying (in demo it is marked paid at once). | Question for the owner: in live mode, does Stripe Checkout or Apple Pay / Google Pay open? Show a short review sheet: cause, amount, monthly or one-off, then pay. |
| P3 | Donate is also in the Scholar app bar. | Question for the owner: should staff see Donate? If not, hide it for staff roles. |

## P. Explore Islam free (guest) and the companion home

/#/explore without signing in; the same hub opens from the compass icon for signed-in people.

Screenshots: `shots/e_home.png` (Explore home), `shots/e_home_2.png` (Explore home, lower), `shots/e_home_360.png` (At 360 px), `shots/e_signin.png` ('Sign in' leads here)

**What works**

- A good 'Today' card: Hijri date, date, next prayer with countdown and place.
- Clear tiles, and 'About the content' with sources and licences. Location stays on the phone.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | 'Sign in' in the app bar is white text on light glass, so it is invisible. (ExploreScreen sets foregroundColor: Colors.white.) | Remove the white override. Use a small black pill 'Sign in'. |
| P2 | 13 tiles with equal weight. Quran, Search, Pages and Listen are four tiles for one feature; 99 Names and Hadith open 'Coming soon'. | Tiles: Quran (with Search, Pages, Listen inside), Prayer times, Qibla, Adhkar, Tasbeeh, Hijri, Zakat, My notes. Hide 99 Names and Hadith until ready (the switch exists) or show one 'Coming soon' row. |
| P2 | There is no clear invitation to create the free account; only a sentence at the very bottom. | Glass card after the tiles: 'Keep your bookmarks and notes safe. Create a free account' with a black pill. |
| P2 | The 'Learn with Rattil' banner appears on almost every companion screen (Prayer times, Qibla, Zakat, 99 Names, Hadith). | Show it on the hub and after Zakat/Quran only. Question for the owner: how much promotion do you want on worship screens? |
| P3 | The Today card is a flat box. | Make it the hero: big next-prayer time, countdown, and a faint large word behind it (as in Style A screen A2). |

## Q. Prayer times

Explore > Prayer times.

Screenshots: `shots/e_prayer_times.png` (Prayer times), `shots/e_place.png` (Change place), `shots/e_method.png` (How times are worked out), `shots/e_prayer_360.png` (At 360 px)

**What works**

- Six times with icons, next prayer and countdown, day arrows, method sheet with a high-latitude rule, and an honest note about local mosque timetables.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | The day being shown is not written; only 'Today' between arrows. After tapping the arrow it is unclear which date it is. | Show 'Tue 22 Dec · 13 Rajab' between the arrows, with 'Today' as a link back. |
| P2 | No prayer reminders or adhan notifications. | Question for the owner: is a reminder before each prayer in scope? It is the most-used feature in companion apps. |
| P2 | Only 13 fixed cities; no search. The place line shows raw coordinates ('51.51, -0.13'). | Add city search (on-phone list) and show 'London, UK' only. |
| P2 | Default method is Muslim World League for everyone. Many UK and Irish mosques publish other timetables. | Question for the owner and teacher: which default per country (method, Asr school, high-latitude rule)? Ask at first use: 'Which mosque timetable do you follow?' |
| P3 | The next prayer is only bold. | Put the next prayer in a glass pill row and grey out the ones already passed. |

## R. Qibla

Explore > Qibla (tested with location London; this browser has no compass).

Screenshots: `shots/e_qibla.png` (Qibla), `shots/e_qibla_360.png` (At 360 px)

**What works**

- Clear bearing (119° from true north), distance, and a useful fallback: 'No compass reading. Face 119° clockwise from north'. Calibration tip and 'works offline'.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | The arrow is a plain black triangle with no Kaaba marker, and there is no guidance when the phone moves. | Add a Kaaba marker on the ring, 'Turn left / Turn right' text, and a haptic tick plus 'Facing the Qibla' when within 3°. Test on real phones (we could not test sensors). |
| P2 | No explanation before the location permission prompt. | Before asking, show: 'We use your location only on this phone to find the Qibla and prayer times.' |
| P3 | '119.0°' and '4794 km'. | '119°' and '4,794 km'. |

## S. Hijri calendar

Explore > Hijri calendar.

Screenshots: `shots/e_hijri_calendar.png` (Month), `shots/e_hijri_calendar_2.png` (Main dates)

**What works**

- Month grid with today marked, Gregorian day under each Hijri day, main dates for the year, and a note about moon sighting and the academy's adjustment.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | The Gregorian numbers under each day are very faint (well below 4.5:1 contrast). | Use ink2 (#6E6E73) at 11 px. |
| P3 | 'Main dates' starts with dates already past (Islamic New Year, 16 Jun 2026) with no marking. | Grey out past dates or start from the next one. Write 'Dhu al-Hijjah' (not 'Dhu Al-Hijjah'). |
| P3 | Tapping a day does nothing. | Show the full date in both calendars in a small sheet. |
| P2 | Which moon-sighting authority the academy follows is not stated. | Question for the owner: name the authority used for the adjustment, and show it under the note. |

## T. Zakat calculator

Explore > Zakat.

Screenshots: `shots/e_zakat.png` (Empty), `shots/e_zakat_filled.png` (Filled (12,000 cash, 20 g gold, 1,500 debts))

**What works**

- Our test gave the right result: (12,000 + 20 g x 85) - 1,500 = 12,200; 2.5% = 305. Silver/gold nisab switch and a clear 'guide only' note.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | Gold and Silver are weights, but the empty fields look like money fields; 'grams' appears only after typing. | Always show the suffix and a helper: 'Weight in grams'. |
| P2 | 'GBP 12200.00' and 'Zakat due: GBP 305.00'. | '£12,200' and 'Zakat due: £305'. |
| P2 | Gold and silver prices are set by the academy, with no date. | Show 'Prices on 22 Dec 2026'. Question for the owner: who updates the prices and how often? |
| P3 | No next step after the result. | Question for the owner: should 'Pay Zakat through Rattil' link to Donate (there is a Zakat policy there)? |

## U. 99 Names and Hadith

Explore > 99 Names, Explore > Hadith.

Screenshots: `shots/e_99_names.png` (99 Names), `shots/e_hadith.png` (Hadith)

**What works**

- Honest 'Coming soon' text that explains why (licensed source and teacher check). Nothing is invented.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | Hadith shows six rows, each 'Coming soon', that look tappable. | One card: 'Coming soon: Bukhari, Muslim, Abu Dawud, Tirmidhi, Nasa'i, Ibn Majah'. Or hide the tile until ready. |
| P2 | Content needs a licensed source. | Questions for the owner: 99 Names: should a teacher of the academy write the English meanings (the academy then owns them), or should we license a published set? Hadith: should we ask sunnah.com for API access under its terms, or license a translation from a publisher? Please confirm before any text is added. |

## V. Scholar role: Questions, Calls, Profile

/#/login/staff > Continue as Scholar.

Screenshots: `shots/s_questions.png` (Questions), `shots/y_taken.png` (After 'Take this question'), `shots/y_answer_dialog.png` (Answer box), `shots/x_taken.png` (Female-scholar request)

**What works**

- Three clear groups: Waiting for your answer, Open questions, Answered, with due times and overdue in red.
- Male scholar is stopped from taking a question that asked for a female scholar.
- Warm empty state: 'Nothing waiting. JazakAllahu khayran.'

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | The answer is typed in a small dialog with a two-line box. Answers are long; tapping outside loses the text; there is no draft, no references field and no preview. | Full-screen composer: question at the top, large answer field, optional 'References' field, autosave draft, 'Preview' and 'Send answer'. |
| P2 | The female-request question still shows 'Take this question' to a male scholar; he only learns he cannot from a message. | Hide the button for scholars who cannot take it and show 'Waiting for a female scholar'. If no female scholar is active, tell the asker and the Admin. |
| P2 | Questions have no filter or sort, and the tab has no count badge. | Badge on the Questions tab with the number waiting. Chips: Due soon, Topic. |
| P3 | Answered items run question and answer together with a thin line. | Label 'Your answer · 22 Dec' and show 'In the library' when approved. |

## W. Scholar: Calls and Profile

Scholar Calls and Profile tabs.

Screenshots: `shots/y_scholar_calls.png` (Calls), `shots/y_meet.png` (Add Meet link), `shots/s_profile.png` (Profile), `shots/y_aboutme.png` (About me dialog)

**What works**

- Booked calls appear at once for the scholar (sync works). Meet link dialog explains the steps and opens Google Meet.
- Weekly times are simple to add and remove.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P1 | A call with no Meet link looks normal; 'Add Meet link' is plain text. If the scholar forgets, the caller's 'Join call' only says 'Please wait' and the call fails. | Show a warning row 'No Meet link yet' with a black 'Add link' pill, and remind the scholar 24 hours and 1 hour before. Or default to the in-app room when no link is set. |
| P1 | The 'About me' dialog saves the text with buttons named '15-minute calls' and '30-minute calls'. It is unclear how to just save, and easy to change the call length by mistake. | Split it: 'About me' with Save, and a separate 'Call length' segmented control (15 / 30 min) on the Profile page. |
| P2 | A scholar cannot move or cancel a booked call, block time off, or mark a no-show. | Question for the owner: which of these should scholars do themselves, and which go through the Admin? |
| P2 | Times are written two ways: 'Mon 09:00 to 21:00' (24 h) on Profile and '10:00 AM' on Calls. Profile says 'Europe/London' while Calls says 'Coordinated Universal Time'. | One time format for the app. Use the scholar's saved time zone in both places. |
| P2 | Removing a weekly time (X) has no confirm or undo. | Show 'Removed Mon 09:00-21:00' with Undo. |
| P2 | Calls show only 'With Hamza'; no topic preview if empty, no age or parent-present note when relevant, no past calls. | Show topic (or 'No topic given'), the parent-present line, and a 'Past calls' section. |
| P3 | Scholar app bar shows unlabeled book, bell, Donate and Sign out icons. | Keep bell and book; move Donate and Sign out to Profile. |

## X. Sync between reader, scholar and admin (tested in one session)

Reader asks and books, signs out; Scholar signs in on the same page; then the reader signs in again.

Screenshots: `shots/x_scholar_questions.png` (Scholar sees the new question), `shots/y_answered.png` (Scholar answered), `shots/y_reader_answer.png` (Reader sees the answer), `shots/x_scholar_calls.png` (Scholar sees the booking)

**What works**

- Question: reader > Open questions (scholar) > Take > Answer > reader card 'Answered' + notification. Works.
- Call: reader books > scholar Calls shows it with Join and Add Meet link. Works.
- Female-scholar preference is enforced on claim.

**Problems and suggestions**

| Sev | Problem | Suggestion |
|---|---|---|
| P2 | Reader's answer notification does not open the question (see K). | Deep link to the question. |
| P2 | 'Allow in the library' needs Admin approval, but the reader never sees whether it was approved. | Show the library status on the reader's question card, and notify on approval. |
