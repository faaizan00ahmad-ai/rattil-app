import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../data/admin_repository.dart';
import '../../shared/text_dialog.dart';

/// R5-7: the app_settings key that makes office rights need the sign-in code.
const officeMfaKey = 'office_mfa_required';

/// Admin > Settings > People and access: office sign-in needs a code from an
/// authenticator app. Off until the Admin turns it on (go-live checklist).
class OfficeCodeSwitch extends ConsumerWidget {
  const OfficeCodeSwitch({super.key});

  static const title = 'Office sign-in needs a code from an authenticator app';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(settingsProvider).value;
    final on = items == null ? null : items.where((s) => s.key == officeMfaKey).firstOrNull?.value == true;
    return SwitchListTile(
      key: const ValueKey('office-code-switch'),
      secondary: const Icon(Icons.phonelink_lock_outlined),
      title: const Text(title),
      subtitle: Text(AppConfig.hasBackend
          ? 'Turn on once the Admin and every Coordinator have set it up. Without it, a stolen password is enough.'
          : 'Not used in the demo.'),
      isThreeLine: true,
      value: on ?? false,
      onChanged: on == null ? null : (v) => _set(context, ref, v),
    );
  }

  Future<void> _set(BuildContext context, WidgetRef ref, bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    if (on) {
      final ok = await confirmAction(
        context,
        title: 'Turn on sign-in codes?',
        message: 'Office accounts without a code can no longer use office screens.',
        confirm: 'Turn on',
      );
      if (!ok) return;
    }
    try {
      await ref.read(adminRepositoryProvider).saveSetting(officeMfaKey, on);
      ref.invalidate(settingsProvider);
      showMessage(messenger, on ? 'Sign-in codes on for office accounts.' : 'Sign-in codes off.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${userMessage(e)}');
    }
  }
}
