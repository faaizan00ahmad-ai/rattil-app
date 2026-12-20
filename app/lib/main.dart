import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config.dart';
import 'core/push.dart';
import 'core/session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Without SUPABASE_URL / SUPABASE_ANON_KEY the app runs in demo mode:
  // every screen works with sample data and nothing is sent to a server.
  if (AppConfig.hasBackend) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
    await PushService.initFirebase();
  }

  final user = await restoreSavedUser();
  runApp(ProviderScope(
    overrides: [initialUserProvider.overrideWithValue(user)],
    child: const RattilApp(),
  ));
}
