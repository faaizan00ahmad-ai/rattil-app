import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/companion/fajr_alarm.dart';
import '../../../data/companion/fajr_alarm_embedder.dart';
import '../../../data/companion/fajr_alarm_frames.dart';

/// One camera frame: its upright 224 x 224 RGB picture and its embedding
/// (null when the frame is too dark or plain to count).
class WakeFrame {
  const WakeFrame(this.rgb, this.vector);
  final Uint8List rgb;
  final Float32List? vector;
}

/// The back camera with the torch, turned into embeddings a few times a
/// second. Tests and screenshots use a fake.
abstract class WakeVision {
  /// Opens the camera. Returns a message for the person when it cannot.
  Future<String?> start({bool torch = true});
  Widget preview();
  Stream<WakeFrame> get frames;
  WakeFrame? get latest;
  Future<void> dispose();
}

typedef WakeVisionFactory = WakeVision Function();

final wakeVisionProvider = Provider<WakeVisionFactory>((ref) => CameraWakeVision.new);

/// Whether this phone can have the Fajr alarm: Android and iPhone only.
final fajrAlarmSupportedProvider = Provider<bool>((ref) => !kIsWeb && (Platform.isAndroid || Platform.isIOS));

/// One embedder for the app run; the model loads on first use.
Future<WakeEmbedder?>? _embedder;

class CameraWakeVision implements WakeVision {
  CameraController? _camera;
  final _frames = StreamController<WakeFrame>.broadcast();
  WakeFrame? _latest;
  bool _busy = false;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  WakeEmbedder? _model;

  @override
  Stream<WakeFrame> get frames => _frames.stream;

  @override
  WakeFrame? get latest => _latest;

  @override
  Future<String?> start({bool torch = true}) async {
    try {
      _model = await (_embedder ??= loadWakeEmbedder());
      if (_model == null) return 'The photo check could not start on this phone.';
      final cams = await availableCameras();
      final back = cams.where((c) => c.lensDirection == CameraLensDirection.back).firstOrNull ?? cams.firstOrNull;
      if (back == null) return 'No camera found.';
      final c = CameraController(
        back,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.yuv420 : ImageFormatGroup.bgra8888,
      );
      await c.initialize();
      _camera = c;
      if (torch) {
        try {
          await c.setFlashMode(FlashMode.torch);
        } catch (_) {
          // No torch on this camera: the room light has to do.
        }
      }
      await c.startImageStream((img) => _onImage(img, back.sensorOrientation));
      return null;
    } on CameraException catch (e) {
      return e.code.contains('Denied') ? 'Allow the camera for Rattil in the phone settings.' : 'The camera could not open.';
    } catch (_) {
      return 'The camera could not open.';
    }
  }

  Future<void> _onImage(CameraImage img, int rotation) async {
    final now = DateTime.now();
    if (_busy || now.difference(_last) < const Duration(milliseconds: 300)) return;
    _busy = true;
    _last = now;
    try {
      final Uint8List rgb;
      if (img.planes.length >= 3) {
        rgb = yuv420ToRgb(img.width, img.height,
            [for (final p in img.planes) FramePlane(p.bytes, p.bytesPerRow, p.bytesPerPixel ?? 1)],
            rotation: rotation);
      } else {
        rgb = bgraToRgb(img.width, img.height, FramePlane(img.planes[0].bytes, img.planes[0].bytesPerRow, 4), rotation: rotation);
      }
      final vector = usableFrame(rgb) ? await _model!.embed(rgb) : null;
      final f = WakeFrame(rgb, vector);
      _latest = f;
      if (!_frames.isClosed) _frames.add(f);
    } catch (_) {
      // A frame that cannot be read is skipped.
    } finally {
      _busy = false;
    }
  }

  @override
  Widget preview() {
    final c = _camera;
    if (c == null || !c.value.isInitialized) return const ColoredBox(color: Colors.black);
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: c.value.previewSize?.height ?? 300,
          height: c.value.previewSize?.width ?? 400,
          child: CameraPreview(c),
        ),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    final c = _camera;
    _camera = null;
    await _frames.close();
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
      await c.setFlashMode(FlashMode.off);
    } catch (_) {}
    await c.dispose();
  }
}
