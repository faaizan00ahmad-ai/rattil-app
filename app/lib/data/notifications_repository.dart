import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/formats.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/sample_data.dart';
import 'class_item.dart';
import 'reports_repository.dart';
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
    this.data = const {},
  });
  final String id;
  final String kind;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;
  final String? route;

  /// What the notice is about (B-153): session_id, thread_id, request_id or
  /// question_id, as the server sends them.
  final Map<String, dynamic> data;

  String? get sessionId => data['session_id'] as String?;
  String? get threadId => data['thread_id'] as String?;
  String? get requestId => data['request_id'] as String?;

  AppNotification markedRead() =>
      AppNotification(id: id, kind: kind, title: title, body: body, createdAt: createdAt, read: true, route: route, data: data);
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
            data: {...?(r['data'] as Map?)?.cast<String, dynamic>()},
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
  /// have no classes).
  /// [role] picks the sample notices that person would get: a family's
  /// payment and report notices never go to staff or to the child.
  DemoNotificationsRepository({this.userId, bool classNotices = true, AppRole role = AppRole.parent}) {
    final now = clock.now();
    if (!classNotices) {
      _items = [];
      return;
    }
    final names = SampleData.learnerNames;
    // A family that has just signed up has no classes yet (B-241).
    if (names.isEmpty) {
      _items = [
        if (role == AppRole.parent)
          AppNotification(id: 'n1', kind: 'allotment', title: 'Thank you for signing up',
              body: 'A coordinator is choosing a team for your learners. We will tell you when your team is ready.',
              createdAt: now.subtract(const Duration(minutes: 1)), read: false),
      ];
      return;
    }
    final soon = names.length > 1 ? names[1] : names.first;
    final first = names.first;
    // B-154: the notices match the demo: the class time is the one on Today,
    // and the report is the learner's latest sent one.
    final today = SampleData.todayClasses();
    ClassItem? todayOf(String name) => today.where((c) => c.studentName == name).firstOrNull;
    final soonClass = todayOf(soon);
    final firstClass = todayOf(first);
    final lastReport = DemoReportsRepository.latestSent(first);
    final minuteAgo = now.subtract(const Duration(minutes: 1));
    final yesterday = now.subtract(const Duration(hours: 20));
    Map<String, dynamic> about(String? sessionId) => sessionId == null ? const {} : {'session_id': sessionId};
    final reminderTitle = 'Class at ${_hm(soonClass?.startsAt ?? now)}';
    final lessonLine = lastReport?.lesson == null ? 'Read the report' : '${lastReport!.lesson}';
    _items = switch (role) {
      AppRole.learner => [
          AppNotification(id: 'n1', kind: 'class_reminder', title: 'Class at ${_hm(firstClass?.startsAt ?? now)}',
              body: 'Your class starts at ${_hm(firstClass?.startsAt ?? now)}.', createdAt: minuteAgo, read: false,
              data: about(firstClass?.id)),
          AppNotification(id: 'n2', kind: 'report', title: 'Your daily report',
              body: '$lessonLine. See it in Progress.', createdAt: yesterday, read: false, data: about(lastReport?.sessionId)),
        ],
      AppRole.teacher => [
          AppNotification(id: 'n1', kind: 'class_reminder', title: reminderTitle,
              body: '$soon\'s class. Accept it on Today.', createdAt: minuteAgo, read: false, data: about(soonClass?.id)),
          AppNotification(id: 'n2', kind: 'remarks_missing', title: 'Remarks to write',
              body: 'Write your remarks for $first\'s last class.', createdAt: yesterday, read: false),
        ],
      AppRole.qc => [
          AppNotification(id: 'n1', kind: 'class_reminder', title: reminderTitle,
              body: 'Start $soon\'s class on Today.', createdAt: minuteAgo, read: false, data: about(soonClass?.id)),
          AppNotification(id: 'n2', kind: 'report', title: 'Report due for $first',
              body: 'Send the daily report within 2 hours of the class.', createdAt: yesterday, read: false),
        ],
      AppRole.coordinator || AppRole.admin => [
          AppNotification(id: 'n1', kind: 'complaint', title: 'Complaint escalated',
              body: 'A complaint about $soon\'s classes needs you.', createdAt: minuteAgo, read: false),
          AppNotification(id: 'n2', kind: 'class_reminder', title: 'Class started late',
              body: '$first\'s class started late today.', createdAt: yesterday, read: false),
        ],
      _ => [
          AppNotification(id: 'n1', kind: 'class_reminder', title: reminderTitle,
              body: '$soon\'s class starts at ${_hm(soonClass?.startsAt ?? now)}.', createdAt: minuteAgo, read: false,
              data: about(soonClass?.id)),
          AppNotification(id: 'n2', kind: 'report', title: 'Daily report for $first',
              body: '$lessonLine. Read the report in the Reports tab.', createdAt: yesterday, read: false,
              data: about(lastReport?.sessionId)),
          AppNotification(id: 'n3', kind: 'billing', title: 'Payment received',
              body: 'Thank you. Classes continue as normal.', createdAt: now.subtract(const Duration(days: 3)), read: true),
        ],
    };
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
  static void addFor(String userId,
      {required String kind, required String title, required String body, Map<String, dynamic> data = const {}}) {
    final id = 'sent-${_sent.length}';
    _sent.insert(0, AppNotification(id: id, kind: kind, title: title, body: body, createdAt: clock.now(), read: false, data: data));
    _sentTo[id] = userId;
  }

  static void addForEveryone({required String kind, required String title, required String body}) => _sent.insert(
      0, AppNotification(id: 'sent-${_sent.length}', kind: kind, title: title, body: body, createdAt: clock.now(), read: false));

  static String _hm(DateTime t) => localTime(t);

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
    return DemoNotificationsRepository(userId: user?.id, classNotices: classes, role: user?.role ?? AppRole.parent);
  }
  return SupabaseNotificationsRepository();
});

final notificationsProvider =
    FutureProvider<List<AppNotification>>((ref) => ref.watch(notificationsRepositoryProvider).recent());

final unreadNotificationsProvider =
    Provider<int>((ref) => ref.watch(notificationsProvider).value?.where((n) => !n.read).length ?? 0);
