import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthRetryableFetchException;

import 'clock.dart';
import 'theme.dart';

/// R5-12: one error the app caught. Only the error's type, where it was
/// caught and when: never the message text, which may hold personal data.
class ReportedError {
  const ReportedError({required this.type, required this.where, required this.at});
  final String type;
  final String? where;
  final DateTime at;
}

const _keep = 20;
final _recent = ListQueue<ReportedError>();

/// The last [_keep] errors, oldest first.
List<ReportedError> recentErrors() => List.unmodifiable(_recent);

@visibleForTesting
void clearRecentErrors() => _recent.clear();

/// The one place every caught error goes (Flutter build errors, platform
/// errors, failed background calls).
void reportError(Object error, StackTrace? stack, {String? where}) {
  final type = error.runtimeType.toString();
  if (kDebugMode) debugPrint('Error caught${where == null ? '' : ' in $where'}: $type');
  _recent.addLast(ReportedError(type: type, where: where, at: clock.now()));
  while (_recent.length > _keep) {
    _recent.removeFirst();
  }
  // Wire the crash tool here once the owner chooses it (Q4-26).
}

/// The call failed for want of internet (and may work later).
bool isOfflineError(Object e) {
  if (e is AuthRetryableFetchException || e is TimeoutException) return true;
  final s = '${e.runtimeType} $e';
  return s.contains('SocketException') || s.contains('ClientException') || s.contains('Failed host lookup');
}

/// Sets the app-wide handlers. main() calls it before any start-up work, so
/// start-up errors are caught too.
void setUpErrorHandlers() {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    reportError(details.exception, details.stack, where: 'flutter');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    reportError(error, stack, where: 'platform');
    return true;
  };
  // In a released app a broken screen shows a small card, not a grey box.
  // Debug builds keep Flutter's red screen, which helps find the bug.
  if (kReleaseMode) ErrorWidget.builder = (_) => const ScreenErrorCard();
}

/// Shown in place of a screen part that failed to build (release only).
class ScreenErrorCard extends StatelessWidget {
  const ScreenErrorCard({super.key});

  static const message = 'Something went wrong on this screen. Go back and try again.';

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Glass(
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: rattilFont, fontSize: 15, height: 1.4, color: RattilColors.ink, decoration: TextDecoration.none),
            ),
          ),
        ),
      ),
    );
  }
}
