import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_locale.dart';
import 'core/error_reporting.dart';
import 'core/push.dart';
import 'core/router.dart';
import 'core/session.dart';
import 'core/sign_out_auth.dart';
import 'core/theme.dart';
import 'data/companion/guest_carry.dart';
import 'data/companion/notes_repository.dart';
import 'data/reader_repository.dart';
import 'features/companion/fajr_alarm/fajr_ring_screen.dart';
import 'features/companion/prayer_alert_host.dart';

class RattilApp extends ConsumerStatefulWidget {
  const RattilApp({super.key});

  @override
  ConsumerState<RattilApp> createState() => _RattilAppState();
}

class _RattilAppState extends ConsumerState<RattilApp> {
  StreamSubscription<String>? _taps;
  StreamSubscription<AuthState>? _auth;

  @override
  void initState() {
    super.initState();
    // B-114: a reset-password link opens "Set a new password".
    // R5-7: after the sign-in code is accepted, the level is read again.
    // R5-12: a live session that ended outside the app (expired, or ended
    // on the server) clears the phone and returns to Welcome, once.
    _auth = ref.read(signOutAuthProvider).changes?.listen((s) {
      if (s.event == AuthChangeEvent.passwordRecovery) ref.read(routerProvider).go(resetPasswordPath);
      if (s.event == AuthChangeEvent.mfaChallengeVerified) ref.read(sessionProvider.notifier).refreshSecondStep();
      if (s.event == AuthChangeEvent.signedOut) unawaited(_sessionEnded());
    }, onError: (Object e, StackTrace st) {
      reportError(e, st, where: 'authChange');
      // A refresh that failed for want of internet is tried again by
      // Supabase: the person stays signed in and keeps their saved data.
      // Any other refresh failure means the session is gone.
      if (!isOfflineError(e)) unawaited(_sessionEnded());
    });
    // A tapped push notification opens its screen; the router's redirect
    // still keeps each role inside its own area.
    _taps = ref.read(pushServiceProvider).tapped.stream.listen((route) => ref.read(routerProvider).go(route));
  }

  Future<void> _sessionEnded() async {
    final cleared = await ref.read(sessionProvider.notifier).sessionEnded();
    if (cleared && mounted) ref.read(routerProvider).go('/');
  }

  @override
  void dispose() {
    _taps?.cancel();
    _auth?.cancel();
    super.dispose();
  }

  /// B-078: a guest who signs in or signs up keeps the bookmarks, notes and
  /// reading place they made on this phone.
  Future<void> _carryGuestReading(AppUser user) async {
    try {
      final carried = await carryGuestReading(
        // Built for the new user here: the guest Home may still hold the
        // guest's repository while the session changes.
        reader: user.demo ? DemoReaderRepository(user.id) : SupabaseReaderRepository(user.id),
        notes: ref.read(notesRepositoryProvider),
      );
      if (!mounted || !carried.any) return;
      ref.invalidate(bookmarksProvider);
      ref.invalidate(ayahNotesProvider);
      ref.invalidate(readingPlaceProvider);
    } catch (_) {
      // Kept on the phone; tried again at the next sign-in.
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (before, now) {
      if (before == null && now != null) _carryGuestReading(now);
    });
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'Rattil',
      debugShowCheckedModeBanner: false,
      theme: RattilTheme.light(),
      darkTheme: RattilTheme.dark(),
      themeMode: ThemeMode.light,
      // B-109: British English, so date pickers start on Monday. Times and
      // dates on screen come from core/formats.dart (12-hour, "Tue 22 Dec").
      locale: appLocale,
      supportedLocales: const [appLocale],
      localizationsDelegates: appLocalizationsDelegates,
      // The blurred room behind every page (see RattilBackdrop). Prayer
      // alerts are scheduled and shown in-app from here; a ringing Fajr
      // alarm shows its wake-up check over everything.
      builder: (context, child) => RattilBackdrop(
          child: PrayerAlertHost(child: FajrAlarmGate(child: child ?? const SizedBox.shrink()))),
      routerConfig: router,
    );
  }
}
