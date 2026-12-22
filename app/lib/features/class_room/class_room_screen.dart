import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/roles.dart';
import '../../core/session.dart';
import '../../data/class_item.dart';
import '../../data/reports_repository.dart';
import '../../data/teacher_repository.dart';
import '../../data/video_repository.dart';
import 'live_room.dart';

/// Opens the class room: asks the server for a ticket, then connects to
/// LiveKit. In demo mode shows the same layout with placeholders.
class ClassRoomScreen extends ConsumerStatefulWidget {
  const ClassRoomScreen({super.key, required this.item});
  final ClassItem item;

  static void open(BuildContext context, ClassItem item) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ClassRoomScreen(item: item)));

  @override
  ConsumerState<ClassRoomScreen> createState() => _ClassRoomScreenState();
}

class _ClassRoomScreenState extends ConsumerState<ClassRoomScreen> {
  late final Future<RoomTicket?> _ticket = ref.read(videoRepositoryProvider).ticket(widget.item.id);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RoomTicket?>(
      future: _ticket,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Scaffold(
            appBar: AppBar(title: Text(widget.item.studentName)),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError) {
          return Scaffold(
            appBar: AppBar(title: Text(widget.item.studentName)),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('${snap.error}', textAlign: TextAlign.center),
              ),
            ),
          );
        }
        final ticket = snap.data;
        return ticket == null ? DemoRoom(item: widget.item) : LiveRoom(item: widget.item, ticket: ticket);
      },
    );
  }
}

/// Demo mode: a stand-in for the in-app room, so the flow can be tried
/// without a video server. It lists who is in the room (from who tapped
/// Join class), records this person's join and leave as attendance (as the
/// server does from LiveKit's events), and has the same controls.
class DemoRoom extends ConsumerStatefulWidget {
  const DemoRoom({super.key, required this.item});
  final ClassItem item;

  @override
  ConsumerState<DemoRoom> createState() => _DemoRoomState();
}

class _DemoRoomState extends ConsumerState<DemoRoom> {
  bool _mic = true;
  bool _camera = true;
  String? _attendee; // student | teacher | qc; null for office observers
  late final String _myRole;

  @override
  void initState() {
    super.initState();
    _myRole = switch (ref.read(sessionProvider)?.role) {
      AppRole.teacher => 'teacher',
      AppRole.qc => 'qc',
      AppRole.learner => 'learner',
      AppRole.admin || AppRole.coordinator => 'office',
      _ => 'parent',
    };
    _attendee = switch (_myRole) {
      'teacher' => 'teacher',
      'qc' => 'qc',
      'office' => null,
      _ => 'student',
    };
    if (ref.read(sessionProvider) != null && _attendee != null) {
      DemoReportsRepository.recordVideoPresence(widget.item.id, _attendee!, joined: true);
    }
  }

  @override
  void dispose() {
    if (_attendee != null) DemoReportsRepository.recordVideoPresence(widget.item.id, _attendee!, joined: false);
    super.dispose();
  }

  /// Who is in the room: this person first, then everyone else who joined.
  List<String> _people() {
    final report = DemoReportsRepository.all().where((r) => r.sessionId == widget.item.id).firstOrNull;
    String name(String role) => switch (role) {
      'teacher' => '${report?.teacherName ?? 'Teacher'} (Teacher)',
      'qc' => '${report?.qcName ?? 'QC'} (QC)',
      _ => widget.item.studentName,
    };
    final others = DemoClassCheckInRepository.checkInsFor(widget.item.id)
        .map((c) => c.role)
        .where((r) => r != _myRole && r != 'office')
        .map(name)
        .toSet();
    return [if (_myRole != 'office') 'You', ...others];
  }

  @override
  Widget build(BuildContext context) {
    final people = _people();
    return RoomFrame(
      title: widget.item.studentName,
      banner:
          'Demo mode: video connects in the live app. Joining records attendance. '
          'In the room: ${people.isEmpty ? 'nobody yet' : people.join(', ')}.',
      tiles: [for (final p in people.take(3)) PlaceholderTile(name: p)],
      mic: _mic,
      camera: _camera,
      onMic: () => setState(() => _mic = !_mic),
      onCamera: () => setState(() => _camera = !_camera),
      onLeave: () => Navigator.of(context).pop(),
    );
  }
}

/// Shared layout: up to three tiles and the control bar.
class RoomFrame extends StatelessWidget {
  const RoomFrame({
    super.key,
    required this.title,
    required this.tiles,
    required this.mic,
    required this.camera,
    required this.onMic,
    required this.onCamera,
    required this.onLeave,
    this.banner,
  });

  final String title;
  final String? banner;
  final List<Widget> tiles;
  final bool mic;
  final bool camera;
  final VoidCallback onMic;
  final VoidCallback onCamera;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Column(
          children: [
            if (banner != null)
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.secondaryContainer,
                padding: const EdgeInsets.all(8),
                child: Text(banner!),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    for (final t in tiles)
                      Expanded(
                        child: Padding(padding: const EdgeInsets.all(4), child: t),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton.filledTonal(
                    tooltip: mic ? 'Mute' : 'Unmute',
                    iconSize: 28,
                    icon: Icon(mic ? Icons.mic : Icons.mic_off),
                    onPressed: onMic,
                  ),
                  IconButton.filledTonal(
                    tooltip: camera ? 'Turn camera off' : 'Turn camera on',
                    iconSize: 28,
                    icon: Icon(camera ? Icons.videocam : Icons.videocam_off),
                    onPressed: onCamera,
                  ),
                  IconButton.filled(
                    tooltip: 'Leave class',
                    iconSize: 28,
                    style: IconButton.styleFrom(backgroundColor: RattilColors.bad, foregroundColor: Colors.white),
                    icon: const Icon(Icons.call_end),
                    onPressed: onLeave,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PlaceholderTile extends StatelessWidget {
  const PlaceholderTile({super.key, required this.name, this.child});
  final String name;
  final Widget? child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: Container(
      color: const Color(0xFF2C2C2E),
      child: Stack(
        fit: StackFit.expand,
        children: [
          child ?? Center(child: CircleAvatar(radius: 32, child: Text(name.characters.first))),
          Positioned(
            left: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              color: Colors.black54,
              child: Text(name, style: const TextStyle(color: Colors.white)),
            ),
          ),
        ],
      ),
    ),
  );
}
