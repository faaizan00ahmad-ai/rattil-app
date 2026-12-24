import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'fajr_alarm_embedder.dart';
import 'fajr_alarm_frames.dart';

const wakeModelAsset = 'assets/models/wake_object.tflite';

/// Runs the model with TensorFlow Lite (CPU, two threads; no GPU delegate,
/// which keeps the app smaller).
class TfliteWakeEmbedder implements WakeEmbedder {
  TfliteWakeEmbedder(this._interpreter);
  final Interpreter _interpreter;

  @override
  Future<Float32List> embed(Uint8List rgb) async {
    final input = rgbToInput(rgb);
    _interpreter.getInputTensor(0).data = input.buffer.asUint8List();
    _interpreter.invoke();
    final out = _interpreter.getOutputTensor(0).data;
    return Float32List.fromList(Uint8List.fromList(out).buffer.asFloat32List());
  }

  @override
  void close() => _interpreter.close();
}

Future<WakeEmbedder?> loadWakeEmbedder() async {
  try {
    final options = InterpreterOptions()..threads = 2;
    final it = await Interpreter.fromAsset(wakeModelAsset, options: options);
    it.allocateTensors();
    return TfliteWakeEmbedder(it);
  } catch (_) {
    return null;
  }
}
