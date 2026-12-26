import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config.dart';
import 'core/error_reporting.dart';
import 'core/push.dart';
import 'core/session.dart';
import 'features/reader/quran_media_session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // R5-12: before any start-up work, so its errors are caught too.
  setUpErrorHandlers();

  // Without SUPABASE_URL / SUPABASE_ANON_KEY the app runs in demo mode:
  // every screen works with sample data and nothing is sent to a server.
  if (AppConfig.hasBackend) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
    await PushService.initFirebase();
  }

  // The Quran keeps reciting with the app in the background, with controls
  // in the notification and on the lock screen (none on the web).
  final media = await initQuranMediaSession();

  final user = await restoreSavedUser();
  runApp(ProviderScope(
    overrides: [
      initialUserProvider.overrideWithValue(user),
      quranMediaSessionProvider.overrideWithValue(media),
    ],
    child: const RattilApp(),
  ));
}
