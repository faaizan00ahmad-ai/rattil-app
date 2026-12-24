import 'dart:typed_data';

import 'fajr_alarm_embedder_none.dart' if (dart.library.ffi) 'fajr_alarm_embedder_tflite.dart' as impl;

/// Turns a 224 x 224 RGB frame into an image embedding, on the phone, with
/// the bundled model (assets/models/SOURCE.md).
abstract class WakeEmbedder {
  Future<Float32List> embed(Uint8List rgb);
  void close();
}

/// The phone's embedder, or null where there is none (the web).
Future<WakeEmbedder?> loadWakeEmbedder() => impl.loadWakeEmbedder();
