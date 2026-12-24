// Web: no phone notifications, downloads or native player; the app shows
// alerts inside itself while it is open.
import 'prayer_adhan.dart';
import 'prayer_alerts.dart';

PrayerAlertScheduler? createScheduler() => null;
AdhanSoundStore? createSoundStore() => null;
AdhanPlayer? createPlayer(AdhanSoundStore store) => null;
