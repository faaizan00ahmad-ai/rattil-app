import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/notifications_repository.dart';
import 'config.dart';

/// Push notifications through Firebase Cloud Messaging. The server queues
/// notices in `notifications`; the push-dispatch Edge Function sends them to
/// the tokens registered here. Off in demo mode and when Firebase is not
/// configured.
class PushService {
  PushService(this._ref);
  final Ref _ref;
  String? _token;
  final _subs = <StreamSubscription<Object?>>[];

  /// Route to open when the user taps a notification.
  final tapped = StreamController<String>.broadcast();

  static Future<void> initFirebase() async {
    if (!AppConfig.hasPush) return;
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: AppConfig.firebaseApiKey,
        appId: AppConfig.firebaseAppId,
        messagingSenderId: AppConfig.firebaseSenderId,
        projectId: AppConfig.firebaseProjectId,
      ),
    );
  }

  /// After sign-in: ask permission, register this phone, listen for messages.
  Future<void> register() async {
    if (!AppConfig.hasPush) return;
    try {
      final fm = FirebaseMessaging.instance;
      final settings = await fm.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      // The token API is the default on Android and iOS and is what
      // push-dispatch sends to (FCM HTTP v1 `message.token`). The newer
      // installation-ID registration is opt-in per platform; move to it
      // together with the Edge Function.
      // ignore: deprecated_member_use
      _token = await fm.getToken();
      if (_token != null) await _save(_token!);
      _subs
        // ignore: deprecated_member_use
        ..add(fm.onTokenRefresh.listen((t) {
          _token = t;
          _save(t);
        }))
        ..add(FirebaseMessaging.onMessage.listen((_) => _ref.invalidate(notificationsProvider)))
        ..add(FirebaseMessaging.onMessageOpenedApp.listen(_open));
      final initial = await fm.getInitialMessage();
      if (initial != null) _open(initial);
    } catch (e) {
      // Push is a convenience: the in-app list still has every notice.
      debugPrint('Push setup failed: $e');
    }
  }

  void _open(RemoteMessage m) {
    _ref.invalidate(notificationsProvider);
    final route = m.data['route'];
    if (route is String && route.startsWith('/')) tapped.add(route);
  }

  Future<void> _save(String token) => Supabase.instance.client.rpc('register_device', params: {
        'p_token': token,
        'p_platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
      });

  /// Before sign-out, so the next person on this phone does not get these notices.
  Future<void> unregister() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final token = _token;
    _token = null;
    if (!AppConfig.hasPush || token == null) return;
    try {
      await Supabase.instance.client.rpc('unregister_device', params: {'p_token': token});
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Push unregister failed: $e');
    }
  }
}

final pushServiceProvider = Provider<PushService>((ref) => PushService(ref));
