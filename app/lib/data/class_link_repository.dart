import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/demo_people.dart';
import '../core/shift.dart';
import '../core/roles.dart';
import '../core/session.dart';
import 'class_item.dart';
import 'modules_repository.dart' show demoClassPeople;
import 'sample_data.dart';
import 'video_repository.dart';

/// How a class is joined. With Google Meet the QC pastes the meeting link
/// and everyone's Join class button opens it. With in-app video (LiveKit)
/// the class runs inside the app. The Admin decides which are on; each
/// class follows how its QC started it (or the default until then).
class ClassLink {
  const ClassLink({required this.provider, required this.role, this.meetUrl, this.canJoin = false, bool? started})
      : started = started ?? meetUrl != null;
  final String provider; // google_meet | livekit
  final String role; // family | teacher | qc | observer
  final String? meetUrl;
  final bool canJoin;

  /// The QC started the class: a Meet link is set, or the in-app room is live.
  final bool started;

  bool get isMeet => provider != inAppVideo;
}

/// A Meet room the QC made and kept, to use for classes or a test.
class MeetingRoom {
  const MeetingRoom({required this.id, required this.label, required this.url, this.lastUsedAt, this.teamRoom = false});
  final String id;
  final String label;
  final String url;
  final DateTime? lastUsedAt;

  /// The team's room (B-138): one per QC, offered first on Start class.
  final bool teamRoom;
}

/// What happened to one class when a room was put on tonight's classes.
class RoomAttach {
  const RoomAttach({required this.sessionId, required this.studentName, required this.attached, this.reason});
  final String sessionId;
  final String studentName;
  final bool attached;
  final String? reason;
}

/// An upcoming class and the link attached to it, if any.
class UpcomingLink {
  const UpcomingLink({required this.item, this.meetUrl});
  final ClassItem item;
  final String? meetUrl;
}

abstract class ClassLinkRepository {
  Future<ClassLink> info(String sessionId);

  /// Saves the Meet link the QC pasted; returns it cleaned up. Set more
  /// than 10 minutes before the class, it waits: the family and Teacher see
  /// Join class from 10 minutes before the start.
  Future<String> setLink(String sessionId, String url);

  /// Removes a class's link (a wrong one prepared ahead).
  Future<void> clearLink(String sessionId);

  /// The QC starts the class in the in-app room (when in-app video is on).
  /// Everyone in the class gets Join class at once.
  Future<void> startInApp(String sessionId);

  /// The link this family used last with this team, to reuse one Meet room
  /// (B-009: never another family's room).
  Future<String?> lastLink(String sessionId);

  /// The QC's saved Meet rooms.
  Future<List<MeetingRoom>> rooms();
  Future<MeetingRoom> saveRoom(String label, String url);
  Future<void> deleteRoom(String id);

  /// The QC's classes in the next [days] days with their links.
  Future<List<UpcomingLink>> upcoming({int days = 7});

  /// Makes a saved room the team room (B-138).
  Future<void> setTeamRoom(String id);

  /// B-138: puts [url] on every class of the QC's starting in [from, to)
  /// that has not ended. A class of another family that used the room is
  /// skipped (B-009), with the reason.
  Future<List<RoomAttach>> useRoomForClasses(String url, DateTime from, DateTime to);
}

/// Join opens 10 minutes before the start for the Teacher and family.
bool linkOpenFor(String role, DateTime startsAt, [DateTime? now]) =>
    role == 'qc' || role == 'observer' || !(now ?? clock.now()).toUtc().isBefore(startsAt.toUtc().subtract(const Duration(minutes: 10)));

/// B-009: a Meet room another family used in the last 60 days is refused
/// with this message (the same words as the server).
const meetRoomOtherFamily = 'This room belongs to another family. Make a new meeting.';
const meetRoomFamilyDays = 60;

/// What the QC checks before letting people in from the Meet lobby.
const meetAdmitChecklist = 'Admit only the learner, parent and your Teacher.';

/// Accepts what people paste: the full link or `meet.google.com/abc-defg-hij`.
/// Returns the room itself (QA-R3-01): `https://meet.google.com/` and the
/// meeting code in lower case, without the query, so one room has one
/// spelling (`?pli=1` or capitals open the same room). Null if it is not a
/// Google Meet link. Same rule as the server (private.clean_meet_url).
String? cleanMeetLink(String raw) {
  var url = raw.trim();
  if (url.isEmpty) return null;
  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(url)) url = 'https://$url';
  url = url.replaceFirst(RegExp(r'^http://', caseSensitive: false), 'https://');
  final m = RegExp(r'^https://meet\.google\.com/([A-Za-z0-9_-]+)(\?[A-Za-z0-9=&_%.-]*)?$').firstMatch(url);
  return m == null ? null : 'https://meet.google.com/${m.group(1)!.toLowerCase()}';
}

class SupabaseClassLinkRepository implements ClassLinkRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<ClassLink> info(String sessionId) async {
    final rows = await _db.rpc('class_join_info', params: {'p_session_id': sessionId}) as List;
    final r = rows.first as Map<String, dynamic>;
    return ClassLink(
      provider: r['provider'] as String? ?? googleMeet,
      role: r['role'] as String,
      meetUrl: r['meet_url'] as String?,
      canJoin: r['can_join'] == true,
      started: r['started'] as bool?,
    );
  }

  @override
  Future<void> startInApp(String sessionId) => _db.rpc('start_in_app_class', params: {'p_session_id': sessionId});

  @override
  Future<String> setLink(String sessionId, String url) async =>
      await _db.rpc('set_class_link', params: {'p_session_id': sessionId, 'p_url': url}) as String;

  @override
  Future<void> clearLink(String sessionId) => _db.rpc('clear_class_link', params: {'p_session_id': sessionId});

  @override
  Future<String?> lastLink(String sessionId) async =>
      await _db.rpc('last_class_link', params: {'p_session_id': sessionId}) as String?;

  @override
  Future<List<MeetingRoom>> rooms() async {
    final rows = await _db.from('meeting_rooms').select().order('last_used_at', ascending: false, nullsFirst: false) as List;
    return [for (final r in rows.cast<Map<String, dynamic>>()) _room(r)];
  }

  static MeetingRoom _room(Map<String, dynamic> r) => MeetingRoom(
        id: r['id'] as String,
        label: r['label'] as String,
        url: r['url'] as String,
        lastUsedAt: r['last_used_at'] == null ? null : DateTime.parse(r['last_used_at'] as String).toUtc(),
        teamRoom: r['team_room'] == true,
      );

  @override
  Future<void> setTeamRoom(String id) async {
    final me = _db.auth.currentUser!.id;
    await _db.from('meeting_rooms').update({'team_room': false}).eq('owner_id', me).eq('team_room', true);
    await _db.from('meeting_rooms').update({'team_room': true}).eq('id', id);
  }

  @override
  Future<List<RoomAttach>> useRoomForClasses(String url, DateTime from, DateTime to) async {
    final rows = await _db.rpc('use_room_for_classes', params: {
      'p_url': url,
      'p_from': from.toUtc().toIso8601String(),
      'p_to': to.toUtc().toIso8601String(),
    }) as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        RoomAttach(
          sessionId: r['session_id'] as String,
          studentName: r['student_name'] as String,
          attached: r['attached'] == true,
          reason: r['reason'] as String?,
        ),
    ];
  }

  @override
  Future<MeetingRoom> saveRoom(String label, String url) async {
    final clean = cleanMeetLink(url);
    if (clean == null) throw StateError('Paste a Google Meet link, like https://meet.google.com/abc-defg-hij');
    final row = await _db
        .from('meeting_rooms')
        .upsert({
          'label': label.trim().isEmpty ? 'Meeting' : label.trim(),
          'url': clean,
          'owner_id': _db.auth.currentUser!.id,
        }, onConflict: 'owner_id,url')
        .select()
        .single();
    return _room(row);
  }

  @override
  Future<void> deleteRoom(String id) => _db.from('meeting_rooms').delete().eq('id', id);

  @override
  Future<List<UpcomingLink>> upcoming({int days = 7}) async {
    final rows = await _db.rpc('upcoming_class_links', params: {'p_days': days}) as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        UpcomingLink(
          item: ClassItem(
            id: r['session_id'] as String,
            studentId: r['student_id'] as String? ?? '',
            studentName: r['student_name'] as String,
            course: r['course'] as String,
            startsAt: DateTime.parse(r['starts_at'] as String).toUtc(),
            endsAt: DateTime.parse(r['ends_at'] as String).toUtc(),
            status: r['is_assessment'] == true ? 'assessment' : 'scheduled',
          ),
          meetUrl: r['meet_url'] as String?,
        ),
    ];
  }
}

/// Demo mode: links live on this phone for the whole app run, so you can
/// paste a link as the QC, sign out, and join as the parent or learner.
class DemoClassLinkRepository implements ClassLinkRepository {
  DemoClassLinkRepository(this._role);
  final String _role;
  static final _links = <String, String>{};

  /// B-009: who used each Meet room, and when (family, time).
  static final _roomUses = <String, List<(String, DateTime)>>{};

  /// How the QC started each class (google_meet or livekit).
  static final _providers = <String, String>{};

  /// Demo class ids change per role (today-Aisha etc. are shared), so links
  /// are keyed by the class id.
  static final _rooms = <MeetingRoom>[];

  @override
  Future<ClassLink> info(String sessionId) async {
    // Today's sample classes are built around now, so in the demo they open
    // at once; links prepared for later days wait as on the server.
    final start = sessionId.startsWith('today-') ? null : SampleData.find(sessionId)?.startsAt;
    final open = start == null || linkOpenFor(_role, start);
    final provider = DemoVideoStore.forClass(sessionId).effective(_providers[sessionId]);
    if (provider == inAppVideo) {
      final live = _providers[sessionId] == inAppVideo;
      return ClassLink(provider: inAppVideo, role: _role, canJoin: live || open, started: live);
    }
    final url = open ? _links[sessionId] : null;
    return ClassLink(provider: googleMeet, role: _role, meetUrl: url, canJoin: url != null);
  }

  @override
  Future<void> startInApp(String sessionId) async {
    if (!DemoVideoStore.options.inAppEnabled) {
      throw StateError('In-app video is switched off. Start the class on Google Meet instead.');
    }
    if (!DemoVideoStore.forClass(sessionId).inAppEnabled) {
      throw StateError('In-app video is switched off for this class. Start it on Google Meet instead.');
    }
    _checkNotEnded(sessionId);
    _providers[sessionId] = inAppVideo;
    _inAppStartedAt.putIfAbsent(sessionId, () => clock.now().toUtc());
  }

  /// When the QC first started each class in the app (as the server keeps it).
  static final _inAppStartedAt = <String, DateTime>{};

  /// When a demo class was started in the app, for the office's monitor.
  static DateTime? inAppStartedAt(String sessionId) => _inAppStartedAt[sessionId];

  /// Today's sample classes stay startable all day, so the demo works at any hour.
  static void _checkNotEnded(String sessionId) {
    final item = sessionId.startsWith('today-') ? null : SampleData.find(sessionId);
    if (item != null && clock.now().toUtc().isAfter(item.endsAt)) throw StateError('This class has ended');
  }

  /// How a demo class was started, for the in-app room's attendance.
  static String? providerFor(String sessionId) => _providers[sessionId];

  @override
  Future<void> clearLink(String sessionId) async => _links.remove(sessionId);

  @override
  Future<List<MeetingRoom>> rooms() async => List.of(_rooms);

  @override
  Future<MeetingRoom> saveRoom(String label, String url) async {
    final clean = cleanMeetLink(url);
    if (clean == null) throw StateError('Paste a Google Meet link, like https://meet.google.com/abc-defg-hij');
    final old = _rooms.where((r) => r.url == clean).firstOrNull;
    _rooms.removeWhere((r) => r.url == clean);
    final room = MeetingRoom(
      id: 'room-${_rooms.length + 1}-${clean.hashCode}',
      label: label.trim().isEmpty ? 'Meeting' : label.trim(),
      url: clean,
      teamRoom: old?.teamRoom ?? false,
    );
    _rooms.insert(0, room);
    return room;
  }

  @override
  Future<void> setTeamRoom(String id) async {
    for (var i = 0; i < _rooms.length; i++) {
      final r = _rooms[i];
      _rooms[i] = MeetingRoom(id: r.id, label: r.label, url: r.url, lastUsedAt: r.lastUsedAt, teamRoom: r.id == id);
    }
  }

  @override
  Future<List<RoomAttach>> useRoomForClasses(String url, DateTime from, DateTime to) async {
    if (_role != 'qc') throw StateError('Only a QC attaches a room to their classes');
    final now = clock.now().toUtc();
    final shift = shiftAt(now);
    final items = [
      ...SampleData.shiftClasses(shift),
      ...SampleData.classesBetween(shift.end, to),
    ].where((c) => !c.startsAt.isBefore(from) && c.startsAt.isBefore(to) && c.endsAt.isAfter(now));
    return [
      for (final c in items)
        await setLink(c.id, url).then(
          (_) => RoomAttach(sessionId: c.id, studentName: c.studentName, attached: true),
          onError: (Object e) =>
              RoomAttach(sessionId: c.id, studentName: c.studentName, attached: false, reason: e is StateError ? e.message : '$e'),
        ),
    ];
  }

  @override
  Future<void> deleteRoom(String id) async => _rooms.removeWhere((r) => r.id == id);

  @override
  Future<List<UpcomingLink>> upcoming({int days = 7}) async {
    final now = clock.now().toUtc();
    final local = now.toLocal();
    final tomorrow = DateTime(local.year, local.month, local.day + 1);
    final items = [
      ...SampleData.todayClasses().where((c) => c.endsAt.isAfter(now)),
      ...SampleData.classesBetween(tomorrow, now.add(Duration(days: days))),
    ];
    return [for (final c in items) UpcomingLink(item: c, meetUrl: _links[c.id])];
  }

  @override
  Future<String> setLink(String sessionId, String url) async {
    final clean = cleanMeetLink(url);
    if (clean == null) throw StateError('Paste a Google Meet link, like https://meet.google.com/abc-defg-hij');
    if (!DemoVideoStore.options.meetEnabled) {
      throw StateError('Google Meet is switched off. Start the class in the app instead.');
    }
    if (!DemoVideoStore.forClass(sessionId).meetEnabled) {
      throw StateError('Google Meet is switched off for this class. Start it in the app instead.');
    }
    _checkNotEnded(sessionId);
    final family = familyOf(sessionId);
    if (usedByOtherFamily(clean, family)) throw StateError(meetRoomOtherFamily);
    _links[sessionId] = clean;
    _providers[sessionId] = googleMeet;
    (_roomUses[clean] ??= []).add((family, clock.now().toUtc()));
    return clean;
  }

  /// The family a demo class belongs to ('khan' or 'rahman').
  static String familyOf(String sessionId) {
    for (final p in demoClassPeople(sessionId)) {
      if (p.role == AppRole.learner && p.family != null) return p.family!;
    }
    return DemoWorld.family;
  }

  /// Did another family use this room in the last 60 days?
  static bool usedByOtherFamily(String url, String family) {
    final since = clock.now().toUtc().subtract(const Duration(days: meetRoomFamilyDays));
    return (_roomUses[url] ?? const []).any((u) => u.$1 != family && u.$2.isAfter(since));
  }

  @override
  Future<String?> lastLink(String sessionId) async {
    final family = familyOf(sessionId);
    String? last;
    DateTime? at;
    for (final e in _roomUses.entries) {
      if (usedByOtherFamily(e.key, family)) continue;
      for (final u in e.value) {
        if (u.$1 == family && (at == null || u.$2.isAfter(at))) {
          at = u.$2;
          last = e.key;
        }
      }
    }
    return last;
  }

  /// The link pasted for a demo class, for the office's class monitor.
  static String? linkFor(String sessionId) => _links[sessionId];

  static void resetForTests() {
    _rooms.clear();
    _links.clear();
    _providers.clear();
    _inAppStartedAt.clear();
    _roomUses.clear();
    DemoVideoStore.resetForTests();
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

final meetingRoomsProvider = FutureProvider<List<MeetingRoom>>((ref) => ref.watch(classLinkRepositoryProvider).rooms());

final upcomingLinksProvider = FutureProvider<List<UpcomingLink>>((ref) => ref.watch(classLinkRepositoryProvider).upcoming());
