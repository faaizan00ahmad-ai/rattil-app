import 'dart:async' show TimeoutException;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException, PostgrestException;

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

/// Loading, error with retry, or the data.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.onRetry, required this.builder});
  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => value.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Could not load. ${friendlyError(e)}', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
            ]),
          ),
        ),
        data: builder,
      );
}

String money(int cents, String currency) {
  final symbol = {'GBP': '£', 'EUR': '€', 'USD': r'$', 'CAD': r'CA$'}[currency] ?? '$currency ';
  final whole = cents ~/ 100, part = (cents % 100).abs().toString().padLeft(2, '0');
  return '$symbol$whole.$part';
}

/// "1 learner", "3 learners": a count with its noun. [many] for irregular
/// plurals ("1 class", "2 classes").
String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';
