import 'dart:typed_data';

/// Turns camera frames into the 224 x 224 RGB square the wake-up photo
/// model reads: the centre square, turned upright by [rotation] (0, 90, 180
/// or 270 degrees clockwise, the camera sensor's orientation). The setup
/// photos and the live frames at Fajr go through the same steps, so they
/// compare like with like.

const frameSide = 224;

/// One plane of a camera frame.
class FramePlane {
  const FramePlane(this.bytes, this.bytesPerRow, [this.bytesPerPixel = 1]);
  final Uint8List bytes;
  final int bytesPerRow;
  final int bytesPerPixel;
}

/// Maps an upright output pixel to the source pixel of the centre square.
(int, int) _source(int ox, int oy, int side, int left, int top, int rotation) {
  final sx = ox * side ~/ frameSide, sy = oy * side ~/ frameSide;
  final last = side - 1;
  final (x, y) = switch (rotation % 360) {
    90 => (sy, last - sx),
    180 => (last - sx, last - sy),
    270 => (last - sy, sx),
    _ => (sx, sy),
  };
  return (left + x, top + y);
}

int _clamp(double v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());

/// Android frames: YUV 4:2:0 in three planes (Y, U, V).
Uint8List yuv420ToRgb(int width, int height, List<FramePlane> planes, {int rotation = 0}) {
  final side = width < height ? width : height;
  final left = (width - side) ~/ 2, top = (height - side) ~/ 2;
  final yP = planes[0], uP = planes[1], vP = planes[2];
  final out = Uint8List(frameSide * frameSide * 3);
  var o = 0;
  for (var oy = 0; oy < frameSide; oy++) {
    for (var ox = 0; ox < frameSide; ox++) {
      final (x, y) = _source(ox, oy, side, left, top, rotation);
      final yy = yP.bytes[y * yP.bytesPerRow + x];
      final ci = (y >> 1) * uP.bytesPerRow + (x >> 1) * uP.bytesPerPixel;
      final cv = (y >> 1) * vP.bytesPerRow + (x >> 1) * vP.bytesPerPixel;
      final u = (ci < uP.bytes.length ? uP.bytes[ci] : 128) - 128;
      final v = (cv < vP.bytes.length ? vP.bytes[cv] : 128) - 128;
      out[o++] = _clamp(yy + 1.402 * v);
      out[o++] = _clamp(yy - 0.344136 * u - 0.714136 * v);
      out[o++] = _clamp(yy + 1.772 * u);
    }
  }
  return out;
}

/// iPhone frames: one BGRA plane.
Uint8List bgraToRgb(int width, int height, FramePlane plane, {int rotation = 0}) {
  final side = width < height ? width : height;
  final left = (width - side) ~/ 2, top = (height - side) ~/ 2;
  final out = Uint8List(frameSide * frameSide * 3);
  var o = 0;
  for (var oy = 0; oy < frameSide; oy++) {
    for (var ox = 0; ox < frameSide; ox++) {
      final (x, y) = _source(ox, oy, side, left, top, rotation);
      final i = y * plane.bytesPerRow + x * 4;
      out[o++] = plane.bytes[i + 2];
      out[o++] = plane.bytes[i + 1];
      out[o++] = plane.bytes[i];
    }
  }
  return out;
}

/// The model's input: RGB in 0..1.
Float32List rgbToInput(Uint8List rgb) {
  final out = Float32List(rgb.length);
  for (var i = 0; i < rgb.length; i++) {
    out[i] = rgb[i] / 255.0;
  }
  return out;
}
