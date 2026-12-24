import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/companion/companion_repository.dart';
import '../../data/quran_downloads.dart';
import '../../data/reader_repository.dart';
import '../../shared/text_dialog.dart';

/// Checks a reciter's address by asking for Al-Faatiha 1:1 (tests give a fake).
typedef ReciterCheck = Future<bool> Function(Reciter r);

Future<bool> _checkReciter(Reciter r) async {
  try {
    final res = await http.head(Uri.parse(r.urlFor(1, 1, 1))).timeout(const Duration(seconds: 15));
    return res.statusCode == 200;
  } catch (_) {
    return false;
  }
}

final reciterCheckProvider = Provider<ReciterCheck>((ref) => _checkReciter);

/// Admin, Settings: the free Read side. Who reviewed the text, the four
/// switches, and the reciters for listening.
class ReadSideSettingsCard extends ConsumerWidget {
  const ReadSideSettingsCard({super.key});

  static const _labels = {
    'read_quran_enabled': 'Read the Quran',
    'quran_audio_enabled': 'Listen to the Quran',
    audioPermissionKey: 'Recitation host permission on file',
    'read_adhkar_enabled': 'Adhkar',
    'tasbeeh_enabled': 'Tasbeeh counter',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final side = ref.watch(readSideSettingsProvider);
    return side.when(
      loading: () => const LinearProgressIndicator(),
      error: (e, _) => ListTile(title: Text('Could not load the Read side: $e')),
      data: (side) {
        final values = {
          'read_quran_enabled': side.quranSwitch,
          'quran_audio_enabled': side.audioSwitch,
          audioPermissionKey: side.audioPermission,
          'read_adhkar_enabled': side.adhkarSwitch,
          'tasbeeh_enabled': side.tasbeeh,
        };
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('  Read side (free Quran, Adhkar, Tasbeeh)', style: text.titleMedium),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text('Anyone can sign up free to read. A qualified Teacher must check the Quran and Adhkar text '
                'before reading and listening can be turned on.'),
          ),
          ListTile(
            title: const Text('Text reviewed by'),
            subtitle: Text(side.reviewed ? side.reviewedBy! : 'Not reviewed yet'),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _review(context, ref),
          ),
          for (final k in switchKeys)
            SwitchListTile(
              key: ValueKey('switch-$k'),
              title: Text(_labels[k]!),
              subtitle: k == audioPermissionKey
                  ? const Text('Tick once the recitation site (everyayah.com) has allowed streaming in the app. Listening stays off until then.')
                  : null,
              value: values[k]!,
              onChanged: (v) => _run(context, ref, () => ref.read(readerRepositoryProvider).setSwitch(k, v)),
            ),
          ExpansionTile(
            title: Text('Reciters (${side.reciters.length})'),
            subtitle: const Text('Recitations stream from these addresses'),
            children: [
              for (final r in side.reciters)
                ListTile(
                  dense: true,
                  title: Text(r.name),
                  subtitle: Text(r.urlPattern, maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    tooltip: 'Remove reciter',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _run(context, ref,
                        () => ref.read(readerRepositoryProvider).setReciters([...side.reciters]..remove(r))),
                  ),
                ),
              for (final r in wellKnownReciters)
                if (!side.reciters.any((x) => x.urlPattern == r.urlPattern))
                  ListTile(
                    key: ValueKey('suggested-${r.id}'),
                    dense: true,
                    leading: const Icon(Icons.add_circle_outline),
                    title: Text(r.name),
                    subtitle: const Text('Well known, on everyayah.com. Checked before it is added.'),
                    onTap: () => _addChecked(context, ref, side.reciters, r),
                  ),
              TextButton.icon(
                onPressed: () => _addReciter(context, ref, side.reciters),
                icon: const Icon(Icons.add),
                label: const Text('Add a reciter'),
              ),
            ],
          ),
          ListTile(
            key: const ValueKey('mushaf-base-url'),
            title: const Text('Printed pages and translations from'),
            subtitle: Text(side.mushafBaseUrl.isEmpty ? 'This project\'s storage (default)' : side.mushafBaseUrl,
                maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _baseUrl(context, ref, side.mushafBaseUrl),
          ),
        ]);
      },
    );
  }

  Future<void> _addChecked(BuildContext context, WidgetRef ref, List<Reciter> now, Reciter r) async {
    final messenger = ScaffoldMessenger.of(context);
    showMessage(messenger, 'Checking ${r.name}...');
    if (!await ref.read(reciterCheckProvider)(r)) {
      showMessage(messenger, 'Could not play Al-Faatiha 1:1 for ${r.name}, so it was not added. Check your connection and try again.');
      return;
    }
    if (!context.mounted) return;
    await _run(context, ref, () => ref.read(readerRepositoryProvider).setReciters([...now, r]));
  }

  Future<void> _baseUrl(BuildContext context, WidgetRef ref, String now) async {
    final r = await showTextDialog<bool>(
      context,
      title: 'Printed pages and translations',
      message: 'Where the app downloads the mushaf pages and translations. Leave empty for this project\'s storage '
          '(bucket "$quranMushafBucket", filled by scripts/upload_quran_mushaf.sh). Must start with https://',
      label: 'Address',
      initial: now,
      hint: defaultMushafBaseUrl().isEmpty ? 'https://<project>.supabase.co/storage/v1/object/public/$quranMushafBucket' : defaultMushafBaseUrl(),
      actions: const [('Save', true)],
    );
    if (r == null || !context.mounted) return;
    final url = r.$2.trim();
    if (url.isNotEmpty && (!url.startsWith('https://') || url.contains(' '))) {
      showMessage(ScaffoldMessenger.of(context), 'The address must start with https:// and have no spaces.');
      return;
    }
    await _run(context, ref, () async {
      await ref.read(readerRepositoryProvider).setMushafBaseUrl(url);
      ref.invalidate(companionProvider);
    });
  }

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      ref.invalidate(readSideSettingsProvider);
      showMessage(messenger, 'Saved.');
    } on PostgrestException catch (e) {
      showMessage(messenger, e.message);
    } on StateError catch (e) {
      showMessage(messenger, e.message);
    } catch (e) {
      showMessage(messenger, 'Could not save. Check your connection and try again.');
    }
  }

  Future<void> _review(BuildContext context, WidgetRef ref) async {
    final r = await showTextDialog<bool>(
      context,
      title: 'Text reviewed by',
      message: 'The name of the qualified Teacher who checked the Quran and Adhkar text. Leave empty to clear it; '
          'that turns reading and listening off.',
      label: 'Teacher\'s name',
      actions: const [('Save', true)],
    );
    if (r == null || !context.mounted) return;
    await _run(context, ref, () => ref.read(readerRepositoryProvider).setContentReview(r.$2));
  }

  Future<void> _addReciter(BuildContext context, WidgetRef ref, List<Reciter> now) async {
    final name = await showTextDialog<bool>(context, title: 'Reciter', label: 'Name', actions: const [('Next', true)]);
    if (name == null || name.$2.isEmpty || !context.mounted) return;
    final url = await showTextDialog<bool>(
      context,
      title: 'Recitation address',
      message: 'One file per ayah. Use {sss} and {aaa} for the surah and ayah as 3 digits, or {surah}, {ayah} and {n} '
          '(the ayah\'s number in the whole Quran). Must start with https://',
      label: 'Address',
      hint: 'https://everyayah.com/data/<reciter>/{sss}{aaa}.mp3',
      actions: const [('Add', true)],
    );
    if (url == null || !context.mounted) return;
    final pattern = url.$2.trim();
    if (!pattern.startsWith('https://') || pattern.contains(' ')) {
      showMessage(ScaffoldMessenger.of(context), 'The address must start with https:// and have no spaces.');
      return;
    }
    final id = name.$2.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');
    await _run(context, ref,
        () => ref.read(readerRepositoryProvider).setReciters([...now, Reciter(id: id, name: name.$2, urlPattern: pattern)]));
  }
}
