import 'package:shared_preferences/shared_preferences.dart';

import '../reader_repository.dart';
import 'notes_repository.dart';

/// Where a guest's reading is kept on the phone (Explore Islam free, B-078):
/// the Read side repository and the notes repository as used with no one
/// signed in.
const guestReaderId = 'nobody';
const guestNotesId = 'guest';

/// What [carryGuestReading] copied.
class GuestCarry {
  const GuestCarry({this.bookmarks = 0, this.notes = 0, this.place = false, this.leftOnPhone = false});
  final int bookmarks;
  final int notes;
  final bool place;

  /// The account refused something (for example Quran reading is off for
  /// this person), so the guest copy stays on the phone for next time.
  final bool leftOnPhone;

  bool get any => bookmarks > 0 || notes > 0 || place;
}

/// When a guest signs in or signs up, the bookmarks, notes and reading place
/// they kept on this phone move into the account: merged, no duplicates. A
/// bookmark the account already has is skipped; a note on an ayah that
/// already has a different note is added under it (an identical one is
/// skipped); the place is used only when the account has none. Then the
/// guest copy is removed. If the account refuses anything, nothing is
/// removed, so it can be tried again at the next sign-in.
Future<GuestCarry> carryGuestReading({required ReaderRepository reader, required NotesRepository notes}) async {
  final prefs = await SharedPreferences.getInstance();
  final guestReader = DemoReaderRepository(guestReaderId);
  final guestNotes = LocalNotesRepository(guestNotesId);
  final marks = await guestReader.bookmarks();
  final texts = await guestNotes.notes();
  final place = await guestReader.place();
  if (marks.isEmpty && texts.isEmpty && place == null) return const GuestCarry();

  var addedMarks = 0, addedNotes = 0, movedPlace = false;
  try {
    final have = (await reader.bookmarks()).toSet();
    // Oldest first, so the newest guest bookmark ends up newest.
    for (final m in marks.reversed) {
      if (have.add(m)) {
        await reader.setBookmark(m, true);
        addedMarks++;
      }
    }
    final mine = await notes.notes();
    for (final e in texts.entries) {
      final guest = e.value.trim();
      final current = mine[e.key]?.trim();
      if (guest.isEmpty || current == guest || (current != null && current.contains(guest))) continue;
      await notes.save(e.key, current == null || current.isEmpty ? guest : '$current\n\n$guest');
      addedNotes++;
    }
    if (place != null && await reader.place() == null) {
      await reader.savePlace(place);
      movedPlace = true;
    }
  } catch (_) {
    return GuestCarry(bookmarks: addedMarks, notes: addedNotes, place: movedPlace, leftOnPhone: true);
  }
  for (final k in ['reader.$guestReaderId.bookmarks', 'reader.$guestReaderId.place', 'companion.$guestNotesId.notes']) {
    await prefs.remove(k);
  }
  return GuestCarry(bookmarks: addedMarks, notes: addedNotes, place: movedPlace);
}
