import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/video_repository.dart';
import '../../shared/text_dialog.dart';
import '../../shared/async_view.dart';

/// Admin Settings, "How classes run": Google Meet and in-app video can each
/// be switched on or off; with both on, the Admin picks the default for new
/// classes (the QC can still choose the other when starting a class).
class VideoSettingsCard extends ConsumerStatefulWidget {
  const VideoSettingsCard({super.key});

  @override
  ConsumerState<VideoSettingsCard> createState() => _VideoSettingsCardState();
}

class _VideoSettingsCardState extends ConsumerState<VideoSettingsCard> {
  bool _saving = false;
  bool _checking = false;

  /// Result of "Check in-app video": true set up, false not, null demo.
  ({bool? configured})? _check;
  String? _checkError;

  static String _error(Object e) => e is PostgrestException
      ? e.message
      : e is StateError
      ? e.message
      : friendlyError(e);

  Future<void> _save(VideoOptions now, {bool? meet, bool? inApp, String? defaultProvider}) async {
    final m = meet ?? now.meetEnabled;
    final a = inApp ?? now.inAppEnabled;
    var d = defaultProvider ?? now.defaultProvider;
    // Switching off the default moves it to the one still on.
    if (!(d == inAppVideo ? a : m)) d = d == inAppVideo ? googleMeet : inAppVideo;
    final messenger = ScaffoldMessenger.of(context);
    final problem = VideoOptions.problem(m, a, d);
    if (problem != null) {
      showMessage(messenger, problem);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(videoRepositoryProvider).saveOptions(meet: m, inApp: a, defaultProvider: d);
      ref.invalidate(videoSettingsProvider);
      if (!a) _check = null;
      showMessage(messenger, 'Saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${_error(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _checkInApp() async {
    setState(() {
      _checking = true;
      _checkError = null;
    });
    try {
      final configured = await ref.read(videoRepositoryProvider).checkInApp();
      if (mounted) setState(() => _check = (configured: configured));
    } catch (e) {
      if (mounted) setState(() => _checkError = _error(e));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final options = ref.watch(videoSettingsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('  How classes run', style: text.titleMedium),
        ...options.when(
          loading: () => [const LinearProgressIndicator()],
          error: (e, _) => [
            ListTile(
              title: Text('Could not load: ${_error(e)}'),
              trailing: TextButton(onPressed: () => ref.invalidate(videoSettingsProvider), child: const Text('Retry')),
            ),
          ],
          data: (o) => [
            SwitchListTile(
              key: const Key('video-meet-switch'),
              secondary: const Icon(Icons.link),
              title: const Text('Google Meet'),
              subtitle: const Text(
                'The QC starts a Google Meet and pastes the link; everyone taps Join class. '
                'The QC marks attendance by hand.',
              ),
              value: o.meetEnabled,
              onChanged: _saving
                  ? null
                  : (v) async {
                      // Off stops every QC starting classes on Meet: ask first.
                      if (!v &&
                          !await confirmAction(context,
                              title: 'Turn off Google Meet?',
                              message: 'QCs can no longer start classes on Google Meet; new classes use in-app video. '
                                  'Classes already started on Meet are not moved.',
                              confirm: 'Turn off')) {
                        return;
                      }
                      await _save(o, meet: v);
                    },
            ),
            SwitchListTile(
              key: const Key('video-inapp-switch'),
              secondary: const Icon(Icons.videocam_outlined),
              title: const Text('In-app video'),
              subtitle: const Text('Classes run inside Rattil. Attendance is recorded automatically from who joins and leaves.'),
              value: o.inAppEnabled,
              onChanged: _saving ? null : (v) => _save(o, inApp: v),
            ),
            if (o.both) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text('Default for new classes', style: text.titleSmall),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: googleMeet, label: Text('Google Meet')),
                    ButtonSegment(value: inAppVideo, label: Text('In-app video')),
                  ],
                  selected: {o.defaultProvider},
                  onSelectionChanged: _saving ? null : (v) => _save(o, defaultProvider: v.first),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Text('The QC can still start any class the other way.', style: text.bodySmall),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(o.inAppEnabled ? 'Every class runs in the app.' : 'Every class runs on Google Meet.', style: text.bodySmall),
              ),
            if (o.inAppEnabled) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _checking ? null : _checkInApp,
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: const Text('Check in-app video'),
                  ),
                ),
              ),
              if (_checkError != null)
                _Note(icon: Icons.error_outline, color: scheme.error, text: 'Could not check: $_checkError')
              else if (_check != null)
                switch (_check!.configured) {
                  true => const _Note(icon: Icons.check_circle, color: RattilColors.good, text: 'In-app video is set up on the server.'),
                  false => _Note(
                    icon: Icons.warning_amber,
                    color: scheme.error,
                    text:
                        'In-app video is not set up on the server yet, so classes can\'t open the room. '
                        'Add the LiveKit settings (see the README) or keep Google Meet on.',
                  ),
                  null => const _Note(
                    icon: Icons.info_outline,
                    color: RattilColors.ink2,
                    text: 'Demo mode: the in-app room is a stand-in. On the live app this checks the server\'s LiveKit settings.',
                  ),
                },
            ],
          ],
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
