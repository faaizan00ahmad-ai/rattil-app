import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/class_item.dart';
import 'session.dart';

/// How often an open office screen fetches again when nothing else says
/// it changed (B-156).
const liveRefetch = Duration(seconds: 30);

/// B-157: Teacher and QC Today fetch again this often while a class is live.
const liveClassRefetch = Duration(seconds: 15);

/// True when a class of [items] is live: from 10 minutes before the start
/// to the end.
bool anyClassLive(Iterable<ClassItem> items, DateTime now) => items.any(
    (c) => !now.toUtc().isBefore(c.startsAt.subtract(const Duration(minutes: 10))) && now.toUtc().isBefore(c.endsAt));

/// B-156: a tick for screens that should update by themselves. It fires
/// every 30 seconds while a screen listens, and at once when Supabase
/// Realtime reports a change in [table] (class_sessions, requests or
/// notifications; Row Level Security limits the changes to what the user
/// may see). Demo mode has only the 30-second tick.
///
/// Use: `ref.listen(liveTickProvider('requests'), (_, _) => ref.invalidate(x));`
final liveTickProvider = StreamProvider.autoDispose.family<int, String>((ref, table) {
  final controller = StreamController<int>();
  var n = 0;
  void tick() {
    if (!controller.isClosed) controller.add(++n);
  }

  final timer = Timer.periodic(liveRefetch, (_) => tick());
  RealtimeChannel? channel;
  final user = ref.watch(sessionProvider);
  if (user != null && !user.demo) {
    try {
      final client = Supabase.instance.client;
      channel = client
          .channel('live-$table-${identityHashCode(controller)}')
          .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: table, callback: (_) => tick())
          .subscribe();
    } catch (_) {
      // No Realtime (offline or not set up): the 30-second tick still runs.
    }
  }
  ref.onDispose(() {
    timer.cancel();
    if (channel != null) {
      try {
        Supabase.instance.client.removeChannel(channel);
      } catch (_) {}
    }
    controller.close();
  });
  return controller.stream;
});
