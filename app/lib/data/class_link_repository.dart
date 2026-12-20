import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/session.dart';

/// How a class is joined. With Google Meet (the default) the QC pastes the
/// meeting link and everyone's Join class button opens it. With LiveKit the
/// class runs inside the app.
class ClassLink {
  const ClassLink({required this.provider, required this.role, this.meetUrl, this.canJoin = false});
  final String provider; // google_meet | livekit
  final String role; // family | teacher | qc | observer
  final String? meetUrl;
  final bool canJoin;

  bool get isMeet => provider != 'livekit';
}

abstract class ClassLinkRepository {
  Future<ClassLink> info(String sessionId);

  /// Saves the Meet link the QC pasted; returns it cleaned up.
  Future<String> setLink(String sessionId, String url);

  /// The link this team used last, to reuse one Meet room.
  Future<String?> lastLink(String sessionId);
}

/// Accepts what people paste: the full link or `meet.google.com/abc-defg-hij`.
/// Returns null if it is not a Google Meet link. Same rule as the server.
String? cleanMeetLink(String raw) {
  var url = raw.trim();
  if (url.isEmpty) return null;
  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(url)) url = 'https://$url';
  url = url.replaceFirst(RegExp(r'^http://', caseSensitive: false), 'https://');
  return RegExp(r'^https://meet\.google\.com/[A-Za-z0-9_-]+(\?[A-Za-z0-9=&_%.-]*)?$').hasMatch(url) ? url : null;
}

class SupabaseClassLinkRepository implements ClassLinkRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<ClassLink> info(String sessionId) async {
    final rows = await _db.rpc('class_join_info', params: {'p_session_id': sessionId}) as List;
    final r = rows.first as Map<String, dynamic>;
    return ClassLink(
      provider: r['provider'] as String? ?? 'google_meet',
      role: r['role'] as String,
      meetUrl: r['meet_url'] as String?,
      canJoin: r['can_join'] == true,
    );
  }

  @override
  Future<String> setLink(String sessionId, String url) async =>
      await _db.rpc('set_class_link', params: {'p_session_id': sessionId, 'p_url': url}) as String;

  @override
  Future<String?> lastLink(String sessionId) async =>
      await _db.rpc('last_class_link', params: {'p_session_id': sessionId}) as String?;
}

/// Demo mode: links live on this phone for the whole app run, so you can
/// paste a link as the QC, sign out, and join as the parent or learner.
class DemoClassLinkRepository implements ClassLinkRepository {
  DemoClassLinkRepository(this._role);
  final String _role;
  static final _links = <String, String>{};
  static String? _last;

  /// Demo class ids change per role (today-Aisha etc. are shared), so links
  /// are keyed by the class id.
  @override
  Future<ClassLink> info(String sessionId) async =>
      ClassLink(provider: 'google_meet', role: _role, meetUrl: _links[sessionId], canJoin: _links[sessionId] != null);

  @override
  Future<String> setLink(String sessionId, String url) async {
    final clean = cleanMeetLink(url);
    if (clean == null) throw StateError('Paste a Google Meet link, like https://meet.google.com/abc-defg-hij');
    _links[sessionId] = clean;
    _last = clean;
    return clean;
  }

  @override
  Future<String?> lastLink(String sessionId) async => _last;

  /// The link pasted for a demo class, for the office's class monitor.
  static String? linkFor(String sessionId) => _links[sessionId];

  static void resetForTests() {
    _links.clear();
    _last = null;
  }
}

final classLinkRepositoryProvider = Provider<ClassLinkRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user?.demo ?? true) {
    final role = switch (user?.role.name) { 'teacher' => 'teacher', 'qc' => 'qc', 'admin' || 'coordinator' => 'observer', _ => 'family' };
    return DemoClassLinkRepository(role);
  }
  return SupabaseClassLinkRepository();
});

/// A class's link, for status chips (Started / Not started).
final classLinkProvider =
    FutureProvider.family<ClassLink, String>((ref, sessionId) => ref.watch(classLinkRepositoryProvider).info(sessionId));
