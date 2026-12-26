import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/billing_repository.dart';
import '../../data/catalog.dart';
import '../../data/modules_repository.dart';
import '../../shared/text_dialog.dart';

/// B-008: the Admin's "Class recordings" switch. Off (the default) the
/// learner form has no "Record classes" option and nobody is charged for
/// it. It is the switch for everyone of the `class_recordings` module, so
/// Modules can still turn it off for one family.
class RecordingsSwitch extends ConsumerWidget {
  const RecordingsSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(recordingsSwitchProvider).value;
    return SwitchListTile(
      secondary: const Icon(Icons.radio_button_checked), // B-182: a record icon
      title: const Text('Class recordings'),
      subtitle: Text(on == true
          ? 'On: families can add "Record classes" and are charged for it'
          : 'Off: not offered and not charged (coming soon)'),
      value: on ?? false,
      onChanged: on == null ? null : (v) => _set(context, ref, v),
    );
  }

  Future<void> _set(BuildContext context, WidgetRef ref, bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(modulesRepositoryProvider).set(recordingsModule, 'global', enabled: on);
      refreshModules(ref);
      ref.invalidate(billingOverviewProvider);
      showMessage(messenger, on ? 'Class recordings on.' : 'Class recordings off. Nobody is charged for them.');
    } on PostgrestException catch (e) {
      showMessage(messenger, userMessage(e));
    } on StateError catch (e) {
      showMessage(messenger, userMessage(e));
    }
  }
}
