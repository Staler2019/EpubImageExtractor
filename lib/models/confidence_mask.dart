import 'dart:math' as math;
import 'dart:typed_data';

/// An engine's answer for one picture: per pixel, how surely it belongs to the
/// selected object (0 to 255), row by row.
class ConfidenceMask {
  ConfidenceMask(this.width, this.height, this.values) {
    if (width < 1 || height < 1 || values.length != width * height) {
      throw ArgumentError(
        'A $width x $height mask cannot hold ${values.length} values',
      );
    }
  }

  final int width;
  final int height;
  final Uint8List values;

  /// The place in [values] of the pixel at ([x], [y]), fractions of the width
  /// and height from 0 to 1. Null beside the mask.
  int? indexAt(double x, double y) {
    if (x < 0 || x > 1 || y < 0 || y > 1) return null;
    final column = math.min((x * width).floor(), width - 1);
    final row = math.min((y * height).floor(), height - 1);
    return row * width + column;
  }

  /// The confidence, 0 to 255, at ([x], [y]). Null beside the mask.
  int? confidenceAt(double x, double y) {
    final i = indexAt(x, y);
    return i == null ? null : values[i];
  }
}
