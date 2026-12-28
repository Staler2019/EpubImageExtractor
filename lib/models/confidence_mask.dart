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
}
