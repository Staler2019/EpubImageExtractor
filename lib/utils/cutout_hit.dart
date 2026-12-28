import 'dart:ui';

/// Where the global position [global] lies on a picture drawn at
/// [pictureRect], in fractions of its width and height. Null beside the
/// picture, or when it is not laid out.
({double x, double y})? normalisedImagePoint(Offset global, Rect? pictureRect) {
  if (pictureRect == null ||
      pictureRect.isEmpty ||
      !pictureRect.contains(global)) {
    return null;
  }
  return (
    x: (global.dx - pictureRect.left) / pictureRect.width,
    y: (global.dy - pictureRect.top) / pictureRect.height,
  );
}
