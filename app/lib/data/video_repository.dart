import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/session.dart';

class RoomTicket {
  const RoomTicket({required this.url, required this.token, required this.role});
  final String url;
  final String token;
  final String role; // family | teacher | qc | observer
}

/// Thrown when the room is not open yet (or the class is not the user's).
class RoomClosed implements Exception {
  const RoomClosed(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class VideoRepository {
  /// A LiveKit ticket for this class, or null in demo mode.
  Future<RoomTicket?> ticket(String sessionId);
}

class SupabaseVideoRepository implements VideoRepository {
  @override
  Future<RoomTicket?> ticket(String sessionId) async {
    try {
      final res = await Supabase.instance.client.functions
          .invoke('livekit-token', method: HttpMethod.post, body: {'session_id': sessionId});
      final d = res.data as Map<String, dynamic>;
      return RoomTicket(url: d['url'] as String, token: d['token'] as String, role: d['role'] as String);
    } on FunctionException catch (e) {
      final details = e.details;
      throw RoomClosed(details is Map && details['error'] is String ? details['error'] as String : 'Could not open the class room');
    }
  }
}

class DemoVideoRepository implements VideoRepository {
  @override
  Future<RoomTicket?> ticket(String sessionId) async => null;
}

final videoRepositoryProvider = Provider<VideoRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoVideoRepository() : SupabaseVideoRepository();
});
