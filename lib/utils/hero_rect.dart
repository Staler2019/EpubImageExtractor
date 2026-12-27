import 'dart:math' as math;
import 'dart:ui';

/// Geometry of the thumbnail flight between a gallery cell and the viewer.
///
/// Pure functions over `dart:ui` values: the flight layer reads the two end
/// rects every frame and draws the picture with [flightFrame].

/// The largest rect of [picture]'s aspect ratio centred in [box], as
/// `BoxFit.contain` shows it.
Rect containFitRect(Size picture, Rect box) {
  if (picture.isEmpty) {
    return Rect.fromCenter(center: box.center, width: 0, height: 0);
  }
  final scale = math.min(
    box.width / picture.width,
    box.height / picture.height,
  );
  return Rect.fromCenter(
    center: box.center,
    width: picture.width * scale,
    height: picture.height * scale,
  );
}

/// The centred crop of [picture] (in picture pixels) with [cell]'s aspect
/// ratio, as `BoxFit.cover` shows it.
Rect coverSourceRect(Size picture, Size cell) {
  final whole = Offset.zero & picture;
  if (cell.isEmpty || picture.isEmpty) return whole;
  final cellAspect = cell.width / cell.height;
  final pictureAspect = picture.width / picture.height;
  if (pictureAspect > cellAspect) {
    final w = picture.height * cellAspect;
    return Rect.fromLTWH((picture.width - w) / 2, 0, w, picture.height);
  }
  final h = picture.width / cellAspect;
  return Rect.fromLTWH(0, (picture.height - h) / 2, picture.width, h);
}

/// One frame of the flight at progress [t] (clamped to 0..1): at 0 the cover
/// crop drawn into [cell], at 1 the whole picture drawn at [shown].
({Rect src, Rect dst}) flightFrame({
  required Size picture,
  required Rect cell,
  required Rect shown,
  required double t,
}) {
  final p = t.clamp(0.0, 1.0);
  return (
    src: Rect.lerp(
      coverSourceRect(picture, cell.size),
      Offset.zero & picture,
      p,
    )!,
    dst: Rect.lerp(cell, shown, p)!,
  );
}
