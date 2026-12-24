import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:rattil/core/clock.dart';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/class_item.dart';

/// The class a QC is starting while they are away in Google Meet. Saved on
/// the phone, so when they come back with the link (even if Android closed
/// Rattil in the meantime) the Start class sheet opens again for that class.
class PendingMeetStart {
  static const _key = 'pending_meet_start.v1';

  /// A start older than this is forgotten.
  static const maxAge = Duration(hours: 3);

  static Future<void> save(ClassItem item) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _key,
          jsonEncode({
            'id': item.id,
            'student_id': item.studentId,
            'student_name': item.studentName,
            'course': item.course,
            'starts_at': item.startsAt.toUtc().toIso8601String(),
            'ends_at': item.endsAt.toUtc().toIso8601String(),
            'status': item.status,
            'saved_at': clock.now().toUtc().toIso8601String(),
          }));
    } catch (_) {
      // Nothing to do: the sheet still works while the app stays open.
    }
  }

  static Future<ClassItem?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return null;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final saved = DateTime.parse(m['saved_at'] as String);
      if (clock.now().toUtc().difference(saved) > maxAge) {
        await prefs.remove(_key);
        return null;
      }
      return ClassItem(
        id: m['id'] as String,
        studentId: m['student_id'] as String? ?? '',
        studentName: m['student_name'] as String,
        course: m['course'] as String? ?? '',
        startsAt: DateTime.parse(m['starts_at'] as String).toUtc(),
        endsAt: DateTime.parse(m['ends_at'] as String).toUtc(),
        status: m['status'] as String? ?? 'scheduled',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}

/// Finds a Google Meet link in copied text (a Meet invite has more text
/// around it).
String? findMeetLink(String? text) =>
    RegExp(r'(https?://)?meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}\b|(https?://)?meet\.google\.com/[A-Za-z0-9_-]{6,}')
        .firstMatch(text ?? '')
        ?.group(0);

typedef UrlOpener = Future<bool> Function(Uri url, LaunchMode mode);

Future<bool> _defaultOpener(Uri url, LaunchMode mode) => launchUrl(url, mode: mode);

/// Tries each way of opening [url] in turn and returns true once one works.
/// A phone can refuse one way (no Chrome, a vendor block, a missing app)
/// and still allow the next, so a tap never does nothing.
Future<bool> openFirstThatWorks(Uri url, List<LaunchMode> modes, {UrlOpener opener = _defaultOpener}) async {
  for (final mode in modes) {
    try {
      if (await opener(url, mode)) return true;
    } catch (_) {
      // Try the next way.
    }
  }
  return false;
}

/// Starts an installed app by package name (Android); false if none is.
typedef PackageLauncher = Future<bool> Function(List<String> packages);

const _apps = MethodChannel('rattil/apps');

Future<bool> _defaultPackageLauncher(List<String> packages) async {
  if (kIsWeb || !Platform.isAndroid) return false;
  try {
    return await _apps.invokeMethod<bool>('launchPackage', {'packages': packages}) ?? false;
  } catch (_) {
    return false;
  }
}

/// The Google Meet app's packages: today's app, then the older one.
const meetPackages = ['com.google.android.apps.tachyon', 'com.google.android.apps.meetings'];

/// Opens the Google Meet app (the QC's own Google account is already signed
/// in there). On Android the app is started by its package, because some
/// phones show an empty "Open with" list for a plain meet.google.com
/// address. Without the app, Meet opens in Chrome to make a meeting.
Future<bool> openMeetApp({UrlOpener opener = _defaultOpener, PackageLauncher launchPackage = _defaultPackageLauncher}) async {
  if (await launchPackage(meetPackages)) return true;
  if (!kIsWeb && Platform.isIOS) {
    if (await openFirstThatWorks(Uri.parse('https://meet.google.com/'), const [LaunchMode.externalNonBrowserApplication], opener: opener)) {
      return true;
    }
  }
  return openMeetInBrowser(opener: opener);
}

/// Opens meet.google.com/new in Chrome on top of the app (a Custom Tab),
/// falling back to the browser app.
Future<bool> openMeetInBrowser({UrlOpener opener = _defaultOpener}) => openFirstThatWorks(
      Uri.parse('https://meet.google.com/new'),
      const [LaunchMode.inAppBrowserView, LaunchMode.externalApplication, LaunchMode.platformDefault],
      opener: opener,
    );
