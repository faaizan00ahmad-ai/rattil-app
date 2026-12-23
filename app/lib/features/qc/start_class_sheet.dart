import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/clock.dart';
import '../../core/shift.dart';
import '../../core/time_zones.dart';
import '../../data/class_item.dart';
import '../../data/class_link_repository.dart';
import '../../data/classes_repository.dart';
import '../../data/reports_repository.dart';
import '../../data/teacher_repository.dart';
import '../../data/video_repository.dart';
import 'class_people_line.dart';
import '../../shared/join_class.dart';
import '../../shared/meet_start.dart';
import '../../shared/text_dialog.dart';
import '../../core/formats.dart';

/// The QC starts the class, the ways the Admin switched on (Settings, "How
/// classes run"): with both on, "Start on Google Meet" or "Start in-app
/// video"; with one on, only that one.
///
/// On Google Meet:
/// 1. Open the Google Meet app (or Chrome on top of Rattil), signed in to
///    their own Google account, and make a meeting.
/// 2. Copy the meeting link and come back: Rattil pastes it.
/// In the app: one tap opens the class room for everyone.
/// Everyone in the class then gets Join class.
///
/// The class being started is saved on the phone, so if Android closes
/// Rattil while the QC is in Meet, the sheet opens again when they return.
class StartClassSheet extends ConsumerStatefulWidget {
  const StartClassSheet({super.key, required this.item, this.resumed = false});
  final ClassItem item;

  /// Opened again after the QC came back from Google Meet.
  final bool resumed;

  /// True while a sheet is on screen, so it is not opened twice.
  static bool isOpen = false;

  static Future<void> open(BuildContext context, ClassItem item, {bool resumed = false}) async {
    if (isOpen) return;
    isOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => StartClassSheet(item: item, resumed: resumed),
      );
    } finally {
      isOpen = false;
    }
  }

  /// If the QC left to Google Meet to start a class, opens its sheet again.
  static Future<void> resumePending(BuildContext context) async {
    if (isOpen) return;
    final item = await PendingMeetStart.load();
    if (item == null || !context.mounted || isOpen) return;
    await open(context, item, resumed: true);
  }

  @override
  ConsumerState<StartClassSheet> createState() => _StartClassSheetState();
}

class _StartClassSheetState extends ConsumerState<StartClassSheet> with WidgetsBindingObserver {
  final _link = TextEditingController();
  String? _current;
  String? _last;
  bool _loading = true;
  bool _saving = false;
  bool _openedMeet = false;
  bool _fromClipboard = false;
  String? _error;

  /// How the class runs now (its own way, or the default) and whether the
  /// QC started it.
  String _provider = googleMeet;
  bool _started = false;

  /// With both ways on, the QC picked Google Meet.
  bool _meetChosen = false;

  /// B-138: the team room was put on tonight's classes this shift.
  bool _usedForShift = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openedMeet = widget.resumed;
    _meetChosen = widget.resumed;
    _load();
    _loadShiftUse();
    if (widget.resumed) _pasteSoon();
  }

  String get _shiftKey => 'team_room_all_${shiftAt().start.toIso8601String()}';

  Future<void> _loadShiftUse() async {
    final used = (await SharedPreferences.getInstance()).getBool(_shiftKey) ?? false;
    if (mounted) setState(() => _usedForShift = used);
  }

  /// B-138: the team room on every class of tonight's shift, in one step.
  Future<void> _useForTonight(MeetingRoom room) async {
    final ok = await confirmAction(context,
        title: 'Use the team room tonight?',
        message: 'Every class of yours tonight that has not ended gets ${room.label}. '
            'You can still change one class with its own link.',
        confirm: 'Use for all');
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final shift = shiftAt();
    setState(() => _saving = true);
    try {
      final results = await ref.read(classLinkRepositoryProvider).useRoomForClasses(room.url, shift.start, shift.end);
      await (await SharedPreferences.getInstance()).setBool(_shiftKey, true);
      ref.invalidate(classLinkProvider);
      ref.invalidate(upcomingLinksProvider);
      ref.invalidate(shiftClassesProvider(shift));
      final done = results.where((r) => r.attached).length;
      final skipped = results.where((r) => !r.attached).toList();
      if (results.any((r) => r.sessionId == widget.item.id && r.attached)) {
        setState(() {
          _current = room.url;
          _provider = googleMeet;
          _started = true;
        });
      }
      if (mounted) setState(() => _usedForShift = true);
      showMessage(
          messenger,
          'Team room added to ${plural(done, 'class', 'classes')}.'
          '${skipped.isEmpty ? '' : ' Skipped ${skipped.map((r) => r.studentName).join(', ')}: ${skipped.first.reason ?? 'not allowed'}'}');
    } on PostgrestException catch (e) {
      showMessage(messenger, e.message);
    } on StateError catch (e) {
      showMessage(messenger, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Back from Google Meet: if a Meet link was copied, put it in the box.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _openedMeet && _link.text.isEmpty) _pasteSoon();
  }

  /// Android lets an app read the clipboard only once its window has focus,
  /// which comes a moment after it resumes: try now and again shortly.
  Future<void> _pasteSoon() async {
    for (final wait in const [Duration(milliseconds: 300), Duration(milliseconds: 1200), Duration(milliseconds: 2500)]) {
      await Future<void>.delayed(wait);
      if (!mounted || _link.text.isNotEmpty) return;
      await _paste(quiet: true);
    }
  }

  Future<void> _load() async {
    final repo = ref.read(classLinkRepositoryProvider);
    try {
      final info = await repo.info(widget.item.id);
      final last = await repo.lastLink(widget.item.id);
      await ref.read(classVideoOptionsProvider(widget.item.id).future);
      if (!mounted) return;
      setState(() {
        _current = info.meetUrl;
        _provider = info.provider;
        _started = info.started;
        _last = last;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Closed on purpose (or started): don't open it again on return.
    // If Android closes the whole app instead, dispose does not run and the
    // saved class reopens the sheet next time.
    PendingMeetStart.clear();
    _link.dispose();
    super.dispose();
  }

  Future<void> _openMeet({required bool app}) async {
    setState(() {
      _openedMeet = true;
      _error = null;
    });
    await PendingMeetStart.save(widget.item);
    final ok = app ? await openMeetApp() : await openMeetInBrowser();
    if (!ok && mounted) {
      setState(
        () => _error = app
            ? 'Could not open Google Meet. Try "Chrome in the app", or open the Meet app yourself.'
            : 'Could not open a browser. Try the Google Meet app, or install Chrome.',
      );
    }
  }

  Future<void> _paste({bool quiet = false}) async {
    String text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    } catch (_) {
      text = '';
    }
    // A copied Meet invite has more text around the link: pick the link out.
    final found = findMeetLink(text);
    if (!mounted || (quiet && found == null)) return;
    setState(() {
      _fromClipboard = quiet;
      _link.text = found ?? text.trim();
      _error = found == null && text.isNotEmpty ? 'That does not look like a Google Meet link.' : null;
    });
  }

  Future<void> _save(String raw) async {
    final clean = cleanMeetLink(raw);
    if (clean == null) {
      setState(() => _error = 'Paste a Google Meet link, like https://meet.google.com/abc-defg-hij');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref.read(classLinkRepositoryProvider).setLink(widget.item.id, clean);
      if (!mounted) return;
      setState(() {
        _current = saved;
        _provider = googleMeet;
        _started = true;
        _meetChosen = false;
      });
      await PendingMeetStart.clear();
      ref.invalidate(classLinkProvider(widget.item.id));
      showMessage(messenger, 'Class started. The Teacher, learner and parent can join now.');
    } on PostgrestException catch (e) {
      setState(() => _error = e.message);
    } on StateError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _startInApp() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(classLinkRepositoryProvider).startInApp(widget.item.id);
      if (!mounted) return;
      setState(() {
        _provider = inAppVideo;
        _started = true;
        _current = null;
        _meetChosen = false;
      });
      await PendingMeetStart.clear();
      ref.invalidate(classLinkProvider(widget.item.id));
      showMessage(messenger, 'Class started in the app. The Teacher, learner and parent can join now.');
    } on PostgrestException catch (e) {
      setState(() => _error = e.message);
    } on StateError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// "Ustadha Amina has not accepted this class" / "... has not joined yet".
  String? _teacherWarning() {
    final item = widget.item;
    final now = clock.now().toUtc();
    if (!now.isBefore(item.endsAt)) return null;
    final accepted = ref.watch(acceptedAtProvider(item.id));
    final checkIns = ref.watch(checkInsProvider(item.id));
    if (accepted.isLoading || checkIns.isLoading) return null;
    final teacher = ref.watch(reportProvider(item.id)).value?.teacherName ?? 'The Teacher';
    if (accepted.value == null) return '$teacher has not accepted this class.';
    final (joined, _) = joinTimes(checkIns.value ?? const []);
    if (joined == null && !now.isBefore(item.startsAt)) return '$teacher has not joined yet.';
    return null;
  }

  Widget _startInAppButton({bool primary = true}) {
    const icon = Icon(Icons.videocam_outlined);
    const label = Text('Start in-app video', maxLines: 1);
    return primary
        ? FilledButton.icon(onPressed: _saving ? null : _startInApp, icon: icon, label: label)
        : FilledButton.tonalIcon(onPressed: _saving ? null : _startInApp, icon: icon, label: label);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final item = widget.item;
    final options = ref.watch(classVideoOptionsProvider(item.id)).value ?? const VideoOptions();
    final inAppLive = _started && _provider == inAppVideo;
    final meetStarted = _current != null;
    // Show the Google Meet steps: Meet is on, and either it is the only
    // way, the QC picked it, or the class already runs on Meet.
    final showMeet = options.meetEnabled && (_meetChosen || (!inAppLive && (meetStarted || !options.inAppEnabled)));
    final chooseWay = options.both && !inAppLive && !meetStarted && !_meetChosen;
    final teamRoom = (ref.watch(meetingRoomsProvider).value ?? const <MeetingRoom>[]).where((r) => r.teamRoom).firstOrNull;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: _loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${item.studentName} · ${localTime(item.startsAt)}', style: text.titleLarge),
                    if (familyLine(item.startsAt, item.homeZone) case final fam?) Text(fam, style: text.bodySmall),
                    const SizedBox(height: 4),
                    // B-132: the same line as the class card.
                    ClassPeopleLine(item: item),
                    // B-038: say so when the Teacher has not accepted or joined.
                    if (_teacherWarning() case final warning?)
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: RattilColors.warn.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(children: [
                          const Icon(Icons.warning_amber_rounded, size: 18, color: RattilColors.warn),
                          const SizedBox(width: 8),
                          Expanded(child: Text(warning, style: const TextStyle(color: RattilColors.warn, fontWeight: FontWeight.w600))),
                        ]),
                      ),
                    const SizedBox(height: 12),
                    if (teamRoom != null && !meetStarted && !inAppLive && options.meetEnabled) ...[
                      // B-138: the team room first.
                      FilledButton.icon(
                        onPressed: _saving ? null : () => _save(teamRoom.url),
                        icon: const Icon(Icons.meeting_room_outlined),
                        label: const Text('Start with Team room', maxLines: 1),
                      ),
                      Text('${teamRoom.label} · ${teamRoom.url.replaceFirst('https://', '')}',
                          style: text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (!_usedForShift)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _saving ? null : () => _useForTonight(teamRoom),
                            icon: const Icon(Icons.playlist_add_check, size: 18),
                            label: const Text('Use for all tonight\'s classes'),
                          ),
                        ),
                      const Divider(height: 20),
                    ],
                    if (inAppLive) ...[
                      const ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.check_circle, color: RattilColors.good),
                        title: Text('Class started in the app'),
                        subtitle: Text('The Teacher, learner and parent can join now. Attendance is recorded automatically.'),
                      ),
                      FilledButton.icon(
                        onPressed: () => joinClass(context, item),
                        icon: const Icon(Icons.video_call),
                        label: const Text('Join class'),
                      ),
                      if (options.meetEnabled && !_meetChosen)
                        TextButton(onPressed: () => setState(() => _meetChosen = true), child: const Text('Use Google Meet instead')),
                      if (_meetChosen) const SizedBox(height: 8),
                    ],
                    if (chooseWay) ...[
                      Text('How do you want to run this class?', style: text.titleSmall),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _saving ? null : () => setState(() => _meetChosen = true),
                        icon: const Icon(Icons.link),
                        label: const Text('Start on Google Meet', maxLines: 1),
                      ),
                      const SizedBox(height: 8),
                      _startInAppButton(primary: false),
                      const SizedBox(height: 6),
                      Text(
                        'Default: ${options.defaultProvider == inAppVideo ? 'in-app video' : 'Google Meet'}. '
                        'In-app video records attendance automatically; on Google Meet you mark it.',
                        style: text.bodySmall,
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        ),
                    ],
                    if (!options.meetEnabled && !inAppLive) ...[
                      const Text(
                        'Classes run in the app. Start the class room and everyone in the class can join. '
                        'Attendance is recorded automatically.',
                      ),
                      const SizedBox(height: 12),
                      _startInAppButton(),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        ),
                    ],
                    if (showMeet && _current != null) ...[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.check_circle, color: RattilColors.good),
                        title: const Text('Class started'),
                        subtitle: Text(_current!),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => joinClass(context, item),
                              icon: const Icon(Icons.video_call),
                              label: const Text('Join class'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              await Clipboard.setData(ClipboardData(text: _current!));
                              showMessage(messenger, 'Link copied');
                            },
                            icon: const Icon(Icons.copy),
                            label: const Text('Copy link'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text('To use a different meeting, paste the new link below.'),
                      if (options.inAppEnabled)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _saving ? null : _startInApp,
                            icon: const Icon(Icons.videocam_outlined, size: 18),
                            label: const Text('Move to in-app video'),
                          ),
                        ),
                      const SizedBox(height: 8),
                    ] else if (showMeet) ...[
                      Text('1. Make a Google Meet', style: text.titleSmall),
                      const Text('In Meet tap New meeting, then "Get a meeting link to share" (or Create), and Copy the link.'),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => _openMeet(app: true),
                              icon: const Icon(Icons.video_call_outlined),
                              label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Meet app', maxLines: 1)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _openMeet(app: false),
                              icon: const Icon(Icons.open_in_browser),
                              label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Chrome in app', maxLines: 1)),
                            ),
                          ),
                        ],
                      ),
                      if (_openedMeet && _link.text.isEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Waiting for your link. Copy it in Meet and come back to Rattil: '
                            'it is pasted here for you. Rattil remembers this class even if the phone closes it.',
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'Nothing opens? Open the Google Meet app from your home screen, make a meeting, '
                            'copy the link and come back here.',
                            style: text.bodySmall,
                          ),
                        ),
                      const SizedBox(height: 16),
                      Text('2. Paste the link here', style: text.titleSmall),
                      const SizedBox(height: 8),
                    ],
                    if (showMeet) ...[
                      TextField(
                        controller: _link,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: 'Google Meet link',
                          hintText: 'https://meet.google.com/abc-defg-hij',
                          errorText: _error,
                          suffixIcon: IconButton(tooltip: 'Paste', icon: const Icon(Icons.content_paste), onPressed: _paste),
                        ),
                      ),
                      if (_fromClipboard)
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text('Link found from what you copied. Check it and start the class.'),
                        ),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: _saving ? null : () => _save(_link.text),
                        child: Text(_current == null ? 'Start class with this link' : 'Use this link instead'),
                      ),
                      ...[
                        for (final r in (ref.watch(meetingRoomsProvider).value ?? const <MeetingRoom>[]).where((r) => r.url != _current && !(r.teamRoom && !meetStarted)))
                          TextButton.icon(
                            onPressed: _saving ? null : () => _save(r.url),
                            icon: const Icon(Icons.bookmark_outline, size: 18),
                            label: Text('Use saved link: ${r.label}', maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      if (_current == null && _last != null) ...[
                        const SizedBox(height: 8),
                        TextButton(onPressed: _saving ? null : () => _save(_last!), child: Text('Use the last meeting again ($_last)')),
                      ],
                      if (options.inAppEnabled && !inAppLive && !meetStarted)
                        TextButton.icon(
                          onPressed: _saving ? null : _startInApp,
                          icon: const Icon(Icons.videocam_outlined, size: 18),
                          label: const Text('Start in-app video instead'),
                        ),
                      const SizedBox(height: 8),
                      const _AdmitChecklist(),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}

/// B-009: the Meet lobby lets anyone with the link knock. The QC admits
/// only the people of this class.
class _AdmitChecklist extends StatelessWidget {
  const _AdmitChecklist();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          // B-101: glass with ink, not a mint fill.
          color: Theme.of(context).colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: RattilColors.glassEdge),
        ),
        child: const Row(children: [
          Icon(Icons.verified_user_outlined, size: 20),
          SizedBox(width: 8),
          Expanded(child: Text(meetAdmitChecklist)),
        ]),
      );
}
