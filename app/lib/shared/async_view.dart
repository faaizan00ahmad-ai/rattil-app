import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
              Text('Could not load: $e', textAlign: TextAlign.center),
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
