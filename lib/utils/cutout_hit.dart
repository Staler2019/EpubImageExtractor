import 'dart:ui';

/// Where the global position [global] lies on a picture drawn at
/// [pictureRect], in fractions of its width and height. Up to [slack] beside
/// the picture counts as its nearest edge. Null further away, or when the
/// picture is not laid out.
({double x, double y})? normalisedImagePoint(
  Offset global,
  Rect? pictureRect, {
  double slack = 0,
}) {
  if (pictureRect == null || pictureRect.isEmpty) return null;
  final x = (global.dx - pictureRect.left) / pictureRect.width;
  final y = (global.dy - pictureRect.top) / pictureRect.height;
  final nearest = Offset(
    global.dx.clamp(pictureRect.left, pictureRect.right),
    global.dy.clamp(pictureRect.top, pictureRect.bottom),
  );
  if ((global - nearest).distance > slack) return null;
  return (x: x.clamp(0.0, 1.0), y: y.clamp(0.0, 1.0));
}
