import 'package:shared_preferences/shared_preferences.dart';

/// R5-12: the start of every draft key kept on the phone. Drafts hold notes
/// about children and families, so they go at sign-out. Each must match the
/// key its screen uses:
const localDraftPrefixes = [
  // ReportDrafts._key, features/qc/class_report_screen.dart (QC reports).
  'report_draft.',
  // RemarksDrafts._key, features/teacher/lesson_log_screen.dart.
  'remarks_draft.',
  // AnswerDrafts._key, features/scholars/answer_composer_screen.dart.
  'scholar.answer_draft.',
];
// The parent onboarding keeps no draft on the phone (nothing to clear).

/// Removes every draft; other settings on the phone (font size, reciter,
/// prayer place) stay. Never throws.
Future<void> clearLocalDrafts() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => localDraftPrefixes.any(k.startsWith)).toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
  } catch (_) {
    // Nothing more can be done; the next sign-out tries again.
  }
}
