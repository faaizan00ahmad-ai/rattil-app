import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/sample_data.dart';
import '../core/demo_people.dart';
import '../core/roles.dart';
import '../core/session.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.read,
    this.route,
  });
  final String id;
  final String kind;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;
  final String? route;

  AppNotification markedRead() =>
      AppNotification(id: id, kind: kind, title: title, body: body, createdAt: createdAt, read: true, route: route);
}

abstract class NotificationsRepository {
  Future<List<AppNotification>> recent();
  Future<void> markRead(String id);
  Future<void> markAllRead();
}

class SupabaseNotificationsRepository implements NotificationsRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<AppNotification>> recent() async => (await _db
          .from('notifications')
          .select('id, kind, title, body, data, read_at, created_at')
          .order('created_at', ascending: false)
          .limit(100))
      .map((r) => AppNotification(
            id: r['id'] as String,
            kind: r['kind'] as String,
            title: r['title'] as String,
            body: r['body'] as String? ?? '',
            createdAt: DateTime.parse(r['created_at'] as String),
            read: r['read_at'] != null,
            route: (r['data'] as Map?)?['route'] as String?,
          ))
      .toList();

  @override
  Future<void> markRead(String id) =>
      _db.from('notifications').update({'read_at': clock.now().toUtc().toIso8601String()}).eq('id', id);

  @override
  Future<void> markAllRead() => _db.rpc('mark_all_notifications_read');
}

class DemoNotificationsRepository implements NotificationsRepository {
  /// [userId] sees the notices sent to them; [classNotices] adds the sample
  /// class, report and billing notices (not for readers and scholars, who
  /// have no classes). Each [role] gets only the notices it would get from
  /// the server (B-154): no "Payment received" for staff, and a learner sees
  /// only their own class.
  DemoNotificationsRepository({this.userId, bool classNotices = true, AppRole? role}) {
    _items = classNotices ? _samples(role, userId) : [];
  }

  static List<AppNotification> _samples(AppRole? role, String? userId) {
    final now = clock.now();
    final names = SampleData.learnerNames;
    AppNotification n(String id, String kind, String title, String body, Duration ago, {bool read = false}) =>
        AppNotification(id: id, kind: kind, title: title, body: body, createdAt: now.subtract(ago), read: read);
    final inFifteen = 'Class at ${_hm(now.add(const Duration(minutes: 15)))}';
    // A family that has just signed up has no classes yet (B-241).
    if (names.isEmpty) {
      return role == AppRole.parent
          ? [n('n1', 'allotment', 'Thank you for signing up', 'A coordinator is choosing a team for your learners. '
              'We will tell you when your team is ready.', const Duration(minutes: 1))]
          : [];
    }
    final soon = names.length > 1 ? names[1] : names.first;
    final first = names.first;
    switch (role) {
      case AppRole.learner:
        final me = userId == null ? null : demoPersonById(userId)?.name;
        final mine = me != null && names.contains(me) ? me : first;
        return [
          n('n1', 'class_reminder', inFifteen, 'Your class starts in 15 minutes.', const Duration(minutes: 1)),
          n('n2', 'homework', 'Homework from your last class', 'Open Homework to see what to practise, $mine.',
              const Duration(hours: 20)),
        ];
      case AppRole.teacher:
        return [
          n('n1', 'class_reminder', inFifteen, '$soon\'s class starts in 15 minutes.', const Duration(minutes: 1)),
          n('n2', 'daily_report', 'Daily report for $first', '${DemoWorld.qcName} sent the report with remarks on your class.',
              const Duration(hours: 20)),
        ];
      case AppRole.qc:
        return [
          n('n1', 'class_reminder', inFifteen, '$soon\'s class starts in 15 minutes.', const Duration(minutes: 1)),
          n('n2', 'attendance_submitted', 'Weekly reports this week', 'Write a weekly report for each learner by Friday.',
              const Duration(hours: 20), read: true),
        ];
      case AppRole.coordinator:
      case AppRole.admin:
        return [
          n('n1', 'allotment', 'New learner', 'Zaid Rahman is waiting for a team.', const Duration(hours: 2)),
        ];
      default:
        return [
          n('n1', 'class_reminder', inFifteen, '$soon\'s class starts in 15 minutes.', const Duration(minutes: 1)),
          n('n2', 'report', 'Daily report for $first', 'Read the report in the Reports tab.', const Duration(hours: 20)),
          n('n3', 'billing', 'Payment received', 'Thank you. Classes continue as normal.', const Duration(days: 3), read: true),
        ];
    }
  }

  late List<AppNotification> _items;
  final String? userId;

  /// Notices sent during the demo (homework done...): to everyone (null) or
  /// to one person.
  static final _sent = <AppNotification>[];
  static final _sentTo = <String, String>{};
  static final _readSent = <String>{};
  static void resetForTests() {
    _sent.clear();
    _sentTo.clear();
    _readSent.clear();
  }

  /// A notice for one person (the demo's stand-in for private.notify).
  static void addFor(String userId, {required String kind, required String title, required String body}) {
    final id = 'sent-${_sent.length}';
    _sent.insert(0, AppNotification(id: id, kind: kind, title: title, body: body, createdAt: clock.now(), read: false));
    _sentTo[id] = userId;
  }

  static void addForEveryone({required String kind, required String title, required String body}) => _sent.insert(
      0, AppNotification(id: 'sent-${_sent.length}', kind: kind, title: title, body: body, createdAt: clock.now(), read: false));

  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Future<List<AppNotification>> recent() async => [
        for (final n in _sent)
          if (_sentTo[n.id] == null || _sentTo[n.id] == userId) _readSent.contains(n.id) ? n.markedRead() : n,
        ..._items,
      ];

  @override
  Future<void> markRead(String id) async {
    if (id.startsWith('sent-')) _readSent.add(id);
    _items = [for (final n in _items) n.id == id ? n.markedRead() : n];
  }

  @override
  Future<void> markAllRead() async {
    _readSent.addAll(_sent.map((n) => n.id));
    _items = [for (final n in _items) n.markedRead()];
  }
}

final notificationsRepositoryProvider = Provider<NotificationsRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user?.demo ?? true) {
    final classes = user == null || (user.role != AppRole.reader && user.role != AppRole.scholar);
    return DemoNotificationsRepository(userId: user?.id, classNotices: classes, role: user?.role);
  }
  return SupabaseNotificationsRepository();
});

final notificationsProvider =
    FutureProvider<List<AppNotification>>((ref) => ref.watch(notificationsRepositoryProvider).recent());

final unreadNotificationsProvider =
    Provider<int>((ref) => ref.watch(notificationsProvider).value?.where((n) => !n.read).length ?? 0);
