import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import '../models/confidence_mask.dart';
import '../models/cutout_selection.dart';
import '../models/lasso_region.dart';
import 'lasso_fill.dart';

/// The object cut out of a mask: an opacity per pixel, and the box around the
/// kept pixels ([right] and [bottom] exclusive).
class CutoutShape {
  const CutoutShape({
    required this.width,
    required this.height,
    required this.alpha,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final int width;
  final int height;
  final Uint8List alpha;
  final int left;
  final int top;
  final int right;
  final int bottom;
}

/// Opacity from which a pixel belongs to a region (over 5 %).
const _minAlpha = 13;

/// Cuts [mask] at [cut] with a soft edge [halfWidth] wide on each side, and
/// keeps only the regions under [seeds]. Null when no seed is on a region.
///
/// Runs a scanline flood fill from the seeds, so cost follows the size of the
/// kept regions; it runs on every step of the Area slider.
CutoutShape? cleanAlphaMask(
  ConfidenceMask mask, {
  required double cut,
  required double halfWidth,
  required Iterable<SelectionPoint> seeds,
}) {
  final w = mask.width;
  final h = mask.height;
  final values = mask.values;

  final opacity = _opacityTable(cut, halfWidth);
  final minValue = opacity.indexWhere((a) => a > 0);
  if (minValue < 0) return null;

  final stack = <int>[];
  for (final p in seeds) {
    final i = mask.indexAt(p.x, p.y);
    if (i != null && values[i] >= minValue) stack.add(i);
  }
  if (stack.isEmpty) return null;

  // Zero means "not kept yet": every kept opacity is at least _minAlpha.
  final out = Uint8List(w * h);
  var minX = w, minY = h, maxX = -1, maxY = -1;
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    if (out[i] != 0) continue;
    final y = i ~/ w;
    final row = y * w;
    final end = row + w;
    var from = i;
    var to = i + 1;
    while (from > row && values[from - 1] >= minValue) {
      from--;
    }
    while (to < end && values[to] >= minValue) {
      to++;
    }
    for (var p = from; p < to; p++) {
      out[p] = opacity[values[p]];
    }
    minX = math.min(minX, from - row);
    maxX = math.max(maxX, to - row);
    minY = math.min(minY, y);
    maxY = math.max(maxY, y + 1);
    for (final step in [if (y > 0) -w, if (y < h - 1) w]) {
      var inRun = false;
      for (var p = from + step; p < to + step; p++) {
        final open = values[p] >= minValue && out[p] == 0;
        if (open && !inRun) stack.add(p);
        inRun = open;
      }
    }
  }
  return CutoutShape(
    width: w,
    height: h,
    alpha: out,
    left: minX,
    top: minY,
    right: maxX,
    bottom: maxY,
  );
}

/// [shape] with each of [regions] added or taken away, in this order; when
/// [inverted], what that leaves out. Null when nothing is kept.
///
/// The engine's edge and a region's are never quite the same: the thin rest
/// between them goes where one is taken away, and is filled where one is added.
CutoutShape? applyLassoRegions(
  CutoutShape shape, {
  Iterable<LassoRegion> regions = const [],
  required bool inverted,
}) {
  if (regions.isEmpty && !inverted) return shape;
  final w = shape.width;
  final h = shape.height;
  final alpha = regions.isEmpty ? shape.alpha : Uint8List.fromList(shape.alpha);
  for (final region in regions) {
    final fill = rasterizeLasso(
      [
        for (final line in region.lines)
          [for (final p in line) Offset(p.dx * w, p.dy * h)],
      ],
      w,
      h,
    );
    if (fill == null) continue;
    // Adding to the object is taking away from what is left out.
    final flip = region.mode == PointMode.include ? 255 : 0;
    for (var y = 0, j = 0; y < fill.height; y++) {
      var i = (fill.top + y) * w + fill.left;
      for (var x = 0; x < fill.width; x++, i++, j++) {
        final a = alpha[i] ^ flip;
        alpha[i] = math.min(a, 255 - fill.coverage[j]) ^ flip;
      }
    }
    _dropLeftovers(alpha, w, h, fill, flip);
  }
  final out = Uint8List(w * h);
  var minX = w, minY = h, maxX = -1, maxY = -1;
  for (var y = 0, i = 0; y < h; y++) {
    for (var x = 0; x < w; x++, i++) {
      final a = inverted ? 255 - alpha[i] : alpha[i];
      if (a < _minAlpha) continue;
      out[i] = a;
      if (x < minX) minX = x;
      if (x >= maxX) maxX = x + 1;
      if (y < minY) minY = y;
      maxY = y + 1;
    }
  }
  if (maxX < 0) return null;
  return CutoutShape(
    width: w,
    height: h,
    alpha: out,
    left: minX,
    top: minY,
    right: maxX,
    bottom: maxY,
  );
}

/// Takes what is too thin to be meant, right beside [fill], away from [alpha];
/// each value is read and written with [flip].
void _dropLeftovers(
  Uint8List alpha,
  int width,
  int height,
  LassoFill fill,
  int flip,
) {
  // Up to 4 px on the largest picture: as far as the engine's edge was seen off.
  final reach = (math.max(width, height) / 1000).round();
  final beside = 2 * reach + 1;
  final margin = 2 * beside;
  final left = math.max(0, fill.left - margin);
  final top = math.max(0, fill.top - margin);
  final w = math.min(width, fill.left + fill.width + margin) - left;
  final h = math.min(height, fill.top + fill.height + margin) - top;
  final gone = Uint8List(w * h);
  final near = Uint8List(w * h);
  for (var y = 0, i = 0; y < h; y++) {
    for (var x = 0; x < w; x++, i++) {
      if (alpha[(top + y) * width + left + x] == flip) gone[i] = 1;
    }
  }
  for (var y = 0, j = 0; y < fill.height; y++) {
    var i = (fill.top - top + y) * w + fill.left - left;
    for (var x = 0; x < fill.width; x++, i++, j++) {
      if (fill.coverage[j] > 0) near[i] = 1;
    }
  }
  // Thick enough is what a square of 2 * reach + 1 fits into.
  final fits = _grown(gone, w, h, reach, beyond: true);
  for (var i = 0; i < fits.length; i++) {
    fits[i] = 1 - fits[i];
  }
  final thick = _grown(fits, w, h, reach);
  final zone = _grown(near, w, h, beside);
  for (var y = 0, i = 0; y < h; y++) {
    for (var x = 0; x < w; x++, i++) {
      if (zone[i] == 1 && thick[i] == 0) {
        alpha[(top + y) * width + left + x] = flip;
      }
    }
  }
}

/// The ones of [mask] and all up to [reach] away from them, also diagonally;
/// [beyond] tells whether there are ones all round the mask.
Uint8List _grown(
  Uint8List mask,
  int width,
  int height,
  int reach, {
  bool beyond = false,
}) {
  final far = beyond ? 0 : reach + 1;
  Uint8List along(Uint8List from, int lines, int line, int count, int step) {
    final out = Uint8List(from.length);
    for (var l = 0; l < lines; l++) {
      final first = l * line;
      for (final way in [step, -step]) {
        var i = way > 0 ? first : first + (count - 1) * step;
        var since = far;
        for (var n = 0; n < count; n++, i += way) {
          since = from[i] == 1 ? 0 : since + 1;
          if (since <= reach) out[i] = 1;
        }
      }
    }
    return out;
  }

  final rows = along(mask, height, width, width, 1);
  return along(rows, width, 1, height, width);
}

/// Whether cutting [mask] at [cut] takes in [point]: at least as sure as the
/// cut, and not so faint that it is dropped.
bool takesIn(
  ConfidenceMask mask,
  SelectionPoint point, {
  required double cut,
  required double halfWidth,
}) {
  final sure = mask.confidenceAt(point.x, point.y);
  return sure != null &&
      sure >= cut * 255 &&
      _opacityTable(cut, halfWidth)[sure] > 0;
}

/// The opacity for each confidence value: a linear ramp around [cut].
Uint8List _opacityTable(double cut, double halfWidth) {
  final low = math.max(cut - halfWidth, 0.01);
  final high = math.min(cut + halfWidth, 1.0);
  final table = Uint8List(256);
  for (var v = 0; v < 256; v++) {
    final x = v / 255;
    final t = high > low
        ? ((x - low) / (high - low)).clamp(0.0, 1.0)
        : (x >= low ? 1.0 : 0.0);
    final a = (t * 255).round();
    table[v] = a < _minAlpha ? 0 : a;
  }
  return table;
}
