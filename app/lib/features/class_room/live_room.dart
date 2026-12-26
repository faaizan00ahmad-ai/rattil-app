import 'dart:convert';

import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../data/class_item.dart';
import '../../data/video_repository.dart';
import 'class_room_screen.dart';
import '../../shared/async_view.dart';

/// A connected LiveKit class room. Attendance is recorded by the server from
/// LiveKit's join and leave events, so nothing is sent from here.
class LiveRoom extends StatefulWidget {
  const LiveRoom({super.key, required this.item, required this.ticket});
  final ClassItem item;
  final RoomTicket ticket;

  @override
  State<LiveRoom> createState() => _LiveRoomState();
}

class _LiveRoomState extends State<LiveRoom> {
  final _room = Room(roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true));
  String? _error;
  bool _connecting = true;

  bool get _observer => widget.ticket.role == 'observer';

  @override
  void initState() {
    super.initState();
    _room.addListener(_changed);
    _connect();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _connect() async {
    try {
      if (!_observer) {
        final statuses = await [Permission.camera, Permission.microphone].request();
        if (statuses.values.any((s) => !s.isGranted)) {
          throw StateError('Allow the camera and microphone to join the class.');
        }
      }
      await _room.connect(widget.ticket.url, widget.ticket.token);
      if (!_observer) {
        await _room.localParticipant?.setCameraEnabled(true);
        await _room.localParticipant?.setMicrophoneEnabled(true);
      }
    } catch (e) {
      _error = e is StateError ? userMessage(e) : 'Could not connect. ${friendlyError(e)}';
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  void dispose() {
    _room.removeListener(_changed);
    _room.disconnect();
    _room.dispose();
    super.dispose();
  }

  String _label(Participant p) {
    final role = switch (p.metadata) {
      final String m when m.isNotEmpty => (jsonDecode(m) as Map<String, dynamic>)['role'] as String?,
      _ => null,
    };
    final suffix = switch (role) { 'teacher' => ' (Teacher)', 'qc' => ' (QC)', 'scholar' => ' (Scholar)', _ => '' };
    return '${p.name.isEmpty ? p.identity : p.name}$suffix';
  }

  Widget _tile(Participant p) {
    final pub = p.videoTrackPublications.where((t) => t.track != null && !t.muted).firstOrNull;
    final track = pub?.track;
    return PlaceholderTile(
      name: _label(p),
      child: track is VideoTrack ? VideoTrackRenderer(track, fit: VideoViewFit.cover) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final local = _room.localParticipant;
    final remotes = _room.remoteParticipants.values.toList();
    return RoomFrame(
      title: widget.item.studentName,
      banner: _connecting
          ? 'Connecting…'
          : _error ?? (remotes.isEmpty ? 'Waiting for the others to join…' : null),
      tiles: [
        if (local != null && !_observer) _tile(local),
        for (final r in remotes.take(_observer ? 3 : 2)) _tile(r),
      ],
      mic: local?.isMicrophoneEnabled() ?? false,
      camera: local?.isCameraEnabled() ?? false,
      onMic: () => local?.setMicrophoneEnabled(!(local.isMicrophoneEnabled())),
      onCamera: () => local?.setCameraEnabled(!(local.isCameraEnabled())),
      onLeave: () => Navigator.of(context).pop(),
    );
  }
}
