import 'package:rattil/core/clock.dart';
import 'dart:async';

import 'package:drift/drift.dart' show InsertMode, OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/demo_people.dart';
import '../core/error_reporting.dart';
import '../core/learner_focus.dart';
import '../core/roles.dart';
import '../core/session.dart';
import 'local/app_database.dart';
import 'sample_data.dart';
import 'local/database_provider.dart';
import 'modules_repository.dart';

class ChatInboxItem {
  const ChatInboxItem({required this.studentId, required this.studentName, this.threadId, this.lastBody, this.lastAt, this.unread = 0});
  final String studentId;
  final String studentName;
  final String? threadId;
  final String? lastBody;
  final DateTime? lastAt;
  final int unread;
}

class ChatMessage {
  const ChatMessage({required this.id, required this.senderId, required this.senderName, required this.body, required this.createdAt});
  final String id;
  final String senderId;
  final String senderName;
  final String body;
  final DateTime createdAt;
}

/// Same rule as the server's chat trigger: contact details never travel
/// through chat. Used in demo mode; the server applies it for real.
String scrubContactDetails(String body) => body
    .replaceAll(RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'), '[contact details removed]')
    .replaceAll(RegExp(r'\+?\d[\d\s().-]{7,}\d'), '[contact details removed]');

abstract class ChatRepository {
  Future<List<ChatInboxItem>> inbox();
  Future<String> openChat(String studentId);

  /// Messages oldest first, updating live.
  Stream<List<ChatMessage>> messages(String threadId);
  Future<void> send(String threadId, String body);
  Future<void> markRead(String threadId);
}

/// The chat's people (user id and name), from `chat_participants`.
typedef ChatParticipants = Future<List<dynamic>> Function(String threadId);

/// The thread's rows, updating live, from `chat_messages`.
typedef ChatLiveRows = Stream<List<Map<String, dynamic>>> Function(String threadId);

class SupabaseChatRepository implements ChatRepository {
  /// [participants] and [liveRows] stand in for the server in tests.
  SupabaseChatRepository(this._local, this._me, {this._participants, this._liveRows});
  final AppDatabase _local;
  final String _me;
  final ChatParticipants? _participants;
  final ChatLiveRows? _liveRows;
  SupabaseClient get _db => Supabase.instance.client;

  Future<List<dynamic>> _people(String threadId) async =>
      _participants != null ? _participants(threadId) : await _db.rpc('chat_participants', params: {'p_thread_id': threadId}) as List;

  Stream<List<Map<String, dynamic>>> _rows(String threadId) => _liveRows != null
      ? _liveRows(threadId)
      : _db.from('chat_messages').stream(primaryKey: ['id']).eq('thread_id', threadId).order('created_at');

  @override
  Future<List<ChatInboxItem>> inbox() async {
    final rows = await _db.from('chat_inbox').select().order('last_at', ascending: false, nullsFirst: false);
    return rows
        .map((r) => ChatInboxItem(
              studentId: r['student_id'] as String,
              studentName: r['student_name'] as String,
              threadId: r['thread_id'] as String?,
              lastBody: r['last_body'] as String?,
              lastAt: r['last_at'] == null ? null : DateTime.parse(r['last_at'] as String),
              unread: (r['unread'] as num?)?.toInt() ?? 0,
            ))
        .toList();
  }

  @override
  Future<String> openChat(String studentId) async =>
      await _db.rpc('open_chat', params: {'p_student_id': studentId}) as String;

  @override
  Stream<List<ChatMessage>> messages(String threadId) async* {
    // Offline copy first, so the conversation shows at once.
    final cached = await (_local.select(_local.cachedMessages)
          ..where((m) => m.threadId.equals(threadId))
          ..orderBy([(m) => OrderingTerm.asc(m.createdAt)]))
        .get();
    if (cached.isNotEmpty) {
      yield [
        for (final m in cached)
          ChatMessage(id: m.id, senderId: '', senderName: m.senderName, body: m.body, createdAt: m.createdAt),
      ];
    }

    // R5-12: offline this fails after the saved messages were shown. They
    // stay on screen; senders show as "Academy" until the names load.
    var names = <String, String>{};
    try {
      final people = await _people(threadId);
      names = {for (final p in people.cast<Map<String, dynamic>>()) p['user_id'] as String: p['full_name'] as String};
    } catch (e, s) {
      reportError(e, s, where: 'chatParticipants');
    }

    yield* _rows(threadId).asyncMap((rows) async {
      final list = [
        for (final r in rows)
          ChatMessage(
            id: r['id'] as String,
            senderId: r['sender_id'] as String,
            senderName: r['sender_id'] == _me ? 'You' : names[r['sender_id']] ?? 'Academy',
            body: r['body'] as String,
            createdAt: DateTime.parse(r['created_at'] as String),
          ),
      ];
      await _local.batch((b) => b.insertAll(
            _local.cachedMessages,
            [
              for (final m in list)
                CachedMessagesCompanion.insert(
                    id: m.id, threadId: threadId, senderName: m.senderName, body: m.body, createdAt: m.createdAt),
            ],
            mode: InsertMode.insertOrReplace,
          ));
      return list;
    });
  }

  @override
  Future<void> send(String threadId, String body) =>
      _db.from('chat_messages').insert({'thread_id': threadId, 'sender_id': _me, 'body': body});

  @override
  Future<void> markRead(String threadId) async {
    await _db.rpc('mark_chat_read', params: {'p_thread_id': threadId});
  }
}

/// In-memory chat for demo mode. Unread counts clear when the chat is
/// opened or answered, as on the server.
class DemoChatRepository implements ChatRepository {
  DemoChatRepository([this._meId = 'me', this._meName = 'You']);
  final String _meId;
  final String _meName;

  static final _unread = <String, int>{'demo-thread-Aisha': 1, 'demo-thread-Ibrahim': 1};
  static void resetForTests() {
    _unread
      ..clear()
      ..['demo-thread-Aisha'] = 1
      ..['demo-thread-Ibrahim'] = 1;
  }

  static final _threads = <String, List<ChatMessage>>{
    'demo-thread-Aisha': [
      ChatMessage(id: 'm1', senderId: 'qc', senderName: 'Sana (QC)', body: 'Assalamu alaikum! Aisha did very well today. Please help her revise page 15.',
          createdAt: clock.now().subtract(const Duration(hours: 20))),
    ],
    'demo-thread-Ibrahim': [
      ChatMessage(id: 'm2', senderId: 'qc-usman', senderName: 'Usman (QC)', body: 'Assalamu alaikum! Ibrahim finished Surah Al-Mulk ayah 15 today. Please revise it with him.',
          createdAt: clock.now().subtract(const Duration(hours: 18))),
    ],
  };
  final _controllers = <String, StreamController<List<ChatMessage>>>{};

  @override
  Future<List<ChatInboxItem>> inbox() async => [
        for (final name in [...SampleData.learnerNames]..sort())
          ChatInboxItem(
            studentId: 'demo-$name',
            studentName: name,
            threadId: _threads.containsKey('demo-thread-$name') ? 'demo-thread-$name' : null,
            lastBody: _threads['demo-thread-$name']?.lastOrNull?.body,
            lastAt: _threads['demo-thread-$name']?.lastOrNull?.createdAt,
            unread: _unread['demo-thread-$name'] ?? 0,
          ),
      ];

  @override
  Future<String> openChat(String studentId) async {
    final id = 'demo-thread-${studentId.replaceFirst('demo-', '')}';
    _threads.putIfAbsent(id, () => []);
    return id;
  }

  StreamController<List<ChatMessage>> _controller(String threadId) =>
      _controllers.putIfAbsent(threadId, () => StreamController<List<ChatMessage>>.broadcast());

  @override
  Stream<List<ChatMessage>> messages(String threadId) async* {
    yield _asSeen(_threads[threadId] ?? const []);
    yield* _controller(threadId).stream.map(_asSeen);
  }

  @override
  Future<void> send(String threadId, String body) async {
    DemoModuleStore.requireCurrent(switch (demoPersonById(_meId)?.role) {
      AppRole.parent => 'parent_messages',
      AppRole.learner => 'learner_messages',
      AppRole.teacher => 'teacher_messages',
      AppRole.qc => 'qc_messages',
      _ => '',
    });
    final list = _threads.putIfAbsent(threadId, () => []);
    list.add(ChatMessage(
        id: 'm${list.length + 100}', senderId: _meId, senderName: _meName, body: scrubContactDetails(body), createdAt: clock.now()));
    _controller(threadId).add(List.of(list));
    _unread.remove(threadId);
  }

  @override
  Future<void> markRead(String threadId) async => _unread.remove(threadId);

  /// The signed-in person's own messages show as "You".
  List<ChatMessage> _asSeen(List<ChatMessage> list) => [
        for (final m in list)
          m.senderId == _meId ? ChatMessage(id: m.id, senderId: m.senderId, senderName: 'You', body: m.body, createdAt: m.createdAt) : m,
      ];
}

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null) return DemoChatRepository();
  if (user.demo) return DemoChatRepository(user.id, '${user.name} (${user.role.label})');
  return SupabaseChatRepository(ref.watch(appDatabaseProvider), user.id);
});

/// Learners' chats. In a learner's own app (or the parent's Learner view)
/// only that learner's thread.
final chatInboxProvider = FutureProvider<List<ChatInboxItem>>((ref) async {
  final learner = ref.watch(focusedLearnerProvider);
  final items = await ref.watch(chatRepositoryProvider).inbox();
  return learner == null ? items : items.where((c) => c.studentName == learner).toList();
});
