import 'dart:async' show TimeoutException;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException, PostgrestException;

// plural() lives with the other formats (B-108); kept importable from here.
export '../core/formats.dart' show plural;

/// A plain-English reason for an error, safe to show to anyone: the message
/// the server or a repository wrote for people, or a short generic line.
/// Never an exception class name or a stack trace.
String friendlyError(Object e) {
  if (e is PostgrestException) return e.message;
  if (e is AuthException) return e.message;
  if (e is StateError) return e.message;
  if (e is TimeoutException) return 'This is taking too long. Check your connection and try again.';
  final s = '$e';
  if (s.contains('SocketException') || s.contains('ClientException') || s.contains('Failed host lookup') || s.contains('XMLHttpRequest')) {
    return 'No connection. Check your internet and try again.';
  }
  // Exceptions written for people (e.g. RoomClosed) print just their message.
  if (!s.contains('Exception') && !s.contains('Error') && !s.contains('#0') && s.length < 200) return s;
  return 'Something went wrong. Please try again.';
}

/// B-107: a failed load says what could not load, a plain reason ("Check
/// your internet.") and Retry. A list, so pull-to-refresh still works.
class LoadError extends StatelessWidget {
  const LoadError({super.key, required this.what, required this.error, this.onRetry});

  /// "your classes", "the timetable", "messages".
  final String what;
  final Object error;
  final VoidCallback? onRetry;

  /// The reason in a few words: no connection reads "Check your internet."
  static String reason(Object e) {
    final f = friendlyError(e);
    return f.startsWith('No connection') ? 'Check your internet.' : f;
  }

  @override
  Widget build(BuildContext context) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.cloud_off_outlined, size: 36),
          const SizedBox(height: 8),
          Text('Could not load $what. ${reason(error)}', textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            Center(child: OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Retry'))),
          ],
        ],
      );
}

/// Loading, error with retry, or the data.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.onRetry, required this.builder, this.what = 'this page'});
  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  /// What failed to load, for the error line (B-107).
  final String what;

  @override
  Widget build(BuildContext context) => value.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: what, error: e, onRetry: onRetry),
        data: builder,
      );
}

String money(int cents, String currency) {
  final symbol = {'GBP': '£', 'EUR': '€', 'USD': r'$', 'CAD': r'CA$'}[currency] ?? '$currency ';
  final whole = cents ~/ 100, part = (cents % 100).abs().toString().padLeft(2, '0');
  return '$symbol$whole.$part';
}

