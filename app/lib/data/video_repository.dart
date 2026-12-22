import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/session.dart';

const googleMeet = 'google_meet';
const inAppVideo = 'livekit';

/// How classes can run, set by the Admin (Settings, "How classes run"):
/// Google Meet, in-app video (LiveKit), or both, and which one a class uses
/// until its QC starts it. At least one is always on and the default is an
/// enabled one (the server checks this too).
class VideoOptions {
  const VideoOptions({this.meetEnabled = true, this.inAppEnabled = false, this.defaultProvider = googleMeet});

  final bool meetEnabled;
  final bool inAppEnabled;
  final String defaultProvider; // google_meet | livekit

  bool get both => meetEnabled && inAppEnabled;

  bool isOn(String provider) => provider == inAppVideo ? inAppEnabled : meetEnabled;

  /// A class's own provider while it is still on, else the default.
  String effective(String? classProvider) => classProvider != null && isOn(classProvider) ? classProvider : defaultProvider;

  /// Same rules as the server's admin_set_video_options. Returns why the
  /// combination is refused, or null if it is fine.
  static String? problem(bool meet, bool inApp, String defaultProvider) {
    if (!meet && !inApp) return 'Keep Google Meet or in-app video switched on.';
    if (defaultProvider != googleMeet && defaultProvider != inAppVideo) return 'Pick Google Meet or in-app video as the default.';
    if (!(defaultProvider == inAppVideo ? inApp : meet)) return 'The default must be one that is switched on.';
    return null;
  }

  factory VideoOptions.fromJson(Map<String, dynamic> j) => VideoOptions(
    meetEnabled: j['meet_enabled'] == true,
    inAppEnabled: j['livekit_enabled'] == true,
    defaultProvider: j['default'] as String? ?? googleMeet,
  );
}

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

  /// A LiveKit ticket for a call with a scholar, or null in demo mode.
  Future<RoomTicket?> callTicket(String bookingId);

  /// The Admin's video settings.
  Future<VideoOptions> options();

  /// Admin (or Coordinator): switch Google Meet and in-app video on or off
  /// and pick the default.
  Future<VideoOptions> saveOptions({required bool meet, required bool inApp, required String defaultProvider});

  /// Whether the server has the LiveKit settings (never their values). Null
  /// in demo mode, where there is no video server.
  Future<bool?> checkInApp();
}

class SupabaseVideoRepository implements VideoRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<RoomTicket?> ticket(String sessionId) => _ticket({'session_id': sessionId});

  @override
  Future<RoomTicket?> callTicket(String bookingId) => _ticket({'booking_id': bookingId});

  Future<RoomTicket?> _ticket(Map<String, String> body) async {
    try {
      final res = await _db.functions.invoke('livekit-token', method: HttpMethod.post, body: body);
      final d = res.data as Map<String, dynamic>;
      return RoomTicket(url: d['url'] as String, token: d['token'] as String, role: d['role'] as String);
    } on FunctionException catch (e) {
      final details = e.details;
      throw RoomClosed(details is Map && details['error'] is String ? details['error'] as String : 'Could not open the class room');
    }
  }

  @override
  Future<VideoOptions> options() async => VideoOptions.fromJson(Map<String, dynamic>.from(await _db.rpc('video_options') as Map));

  @override
  Future<VideoOptions> saveOptions({required bool meet, required bool inApp, required String defaultProvider}) async =>
      VideoOptions.fromJson(
        Map<String, dynamic>.from(
          await _db.rpc('admin_set_video_options', params: {'p_meet': meet, 'p_livekit': inApp, 'p_default': defaultProvider}) as Map,
        ),
      );

  @override
  Future<bool?> checkInApp() async {
    try {
      final res = await _db.functions.invoke('livekit-token', method: HttpMethod.post, body: {'check': true});
      return (res.data as Map)['configured'] == true;
    } on FunctionException catch (e) {
      final details = e.details;
      throw StateError(
        details is Map && details['error'] is String ? details['error'] as String : 'Could not check the in-app video set-up',
      );
    }
  }
}

/// Demo mode: the Admin's switches, kept for the whole app run so the QC,
/// Teacher and family see what the Admin chose. Starts like a new server:
/// Google Meet only.
class DemoVideoStore {
  static VideoOptions options = const VideoOptions();

  static void resetForTests() => options = const VideoOptions();
}

class DemoVideoRepository implements VideoRepository {
  @override
  Future<RoomTicket?> ticket(String sessionId) async => null;

  @override
  Future<RoomTicket?> callTicket(String bookingId) async => null;

  @override
  Future<VideoOptions> options() async => DemoVideoStore.options;

  @override
  Future<VideoOptions> saveOptions({required bool meet, required bool inApp, required String defaultProvider}) async {
    final problem = VideoOptions.problem(meet, inApp, defaultProvider);
    if (problem != null) throw StateError(problem);
    return DemoVideoStore.options = VideoOptions(meetEnabled: meet, inAppEnabled: inApp, defaultProvider: defaultProvider);
  }

  @override
  Future<bool?> checkInApp() async => null;
}

final videoRepositoryProvider = Provider<VideoRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoVideoRepository() : SupabaseVideoRepository();
});

/// The one place the app reads how classes run (Google Meet, in-app video
/// or both). When the Modules system (B-068) arrives, this reads it instead.
final videoOptionsProvider = FutureProvider<VideoOptions>((ref) => ref.watch(videoRepositoryProvider).options());
