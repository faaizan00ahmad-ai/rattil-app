import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/push.dart';
import 'core/router.dart';
import 'core/theme.dart';

class RattilApp extends ConsumerStatefulWidget {
  const RattilApp({super.key});

  @override
  ConsumerState<RattilApp> createState() => _RattilAppState();
}

class _RattilAppState extends ConsumerState<RattilApp> {
  StreamSubscription<String>? _taps;

  @override
  void initState() {
    super.initState();
    // A tapped push notification opens its screen; the router's redirect
    // still keeps each role inside its own area.
    _taps = ref.read(pushServiceProvider).tapped.stream.listen((route) => ref.read(routerProvider).go(route));
  }

  @override
  void dispose() {
    _taps?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'Rattil',
      debugShowCheckedModeBanner: false,
      theme: RattilTheme.light(),
      darkTheme: RattilTheme.dark(),
      routerConfig: router,
    );
  }
}
