import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../models/confidence_mask.dart';
import '../models/cutout_selection.dart';
import '../models/lasso_region.dart';
import '../utils/cutout_mask.dart';
import '../utils/lasso_cut.dart';
import '../utils/lasso_snap.dart';
import '../utils/mask_outline.dart';

/// A picture's pixels as the engine takes them.
class CutoutPixels {
  const CutoutPixels(this.rgba, this.width, this.height);

  final Uint8List rgba;
  final int width;
  final int height;
}

/// An object lifted out of a picture.
class CutoutObject {
  const CutoutObject({required this.alpha, required this.bounds, this.probed});

  /// White, as opaque as the object is; the picture's shape at the engine's
  /// size.
  final ui.Image alpha;

  /// The box around the object, in fractions of the picture.
  final ui.Rect bounds;

  /// The opacity, 0 to 255, at the spot asked for with the cut.
  final int? probed;

  void dispose() => alpha.dispose();
}

/// Turns pictures into engine input, and masks into objects and PNGs.
class CutoutRenderer {
  const CutoutRenderer();

  /// The engine gets at most this many pixels per side.
  static const int maxSide = 2048;

  /// Pictures with more pixels than this are not cut: every step holds
  /// several full-size copies.
  static const int maxPixels = 24000000;

  static bool isTooLarge(int width, int height) => width * height > maxPixels;

  /// The size the engine works at: [maxSide] or less, same proportions.
  static (int, int) workingSize(int width, int height) {
    final scale = maxSide / math.max(width, height);
    if (scale >= 1) return (width, height);
    return (
      math.max(1, (width * scale).round()),
      math.max(1, (height * scale).round()),
    );
  }

  Future<CutoutPixels> readPixels(ui.Image picture) async {
    final (w, h) = workingSize(picture.width, picture.height);
    final target = ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final image = await _draw(w, h, (canvas) {
      canvas.drawRect(target, ui.Paint());
      canvas.drawImageRect(picture, _whole(picture), target, _smooth());
    });
    try {
      final data = await image.toByteData();
      return CutoutPixels(data!.buffer.asUint8List(), w, h);
    } finally {
      image.dispose();
    }
  }

  /// [loop], in fractions of the picture, moved onto the edges at most [band]
  /// of the [pixels] away.
  Future<List<ui.Offset>> snap(
    CutoutPixels pixels,
    List<ui.Offset> loop, {
    required double band,
  }) async {
    final w = pixels.width;
    final h = pixels.height;
    final line = [for (final p in loop) ui.Offset(p.dx * w, p.dy * h)];
    // Only what lies near the loop goes to the isolate.
    final margin = band + lassoSnapMargin;
    final xs = line.map((p) => p.dx);
    final ys = line.map((p) => p.dy);
    final left = math.max(0, (xs.reduce(math.min) - margin).floor());
    final top = math.max(0, (ys.reduce(math.min) - margin).floor());
    final right = math.min(w, (xs.reduce(math.max) + margin).ceil());
    final bottom = math.min(h, (ys.reduce(math.max) + margin).ceil());
    final part = Uint8List((right - left) * (bottom - top) * 4);
    final row = (right - left) * 4;
    for (var y = top; y < bottom; y++) {
      final from = (y * w + left) * 4;
      part.setRange((y - top) * row, (y - top + 1) * row, pixels.rgba, from);
    }
    final corner = ui.Offset(left.toDouble(), top.toDouble());
    final snapped = await compute(_snap, (
      rgba: part,
      width: right - left,
      height: bottom - top,
      loop: [for (final p in line) p - corner],
      band: band,
    ));
    return [
      for (final p in snapped)
        ui.Offset(
          ((p.dx + left) / w).clamp(0, 1),
          ((p.dy + top) / h).clamp(0, 1),
        ),
    ];
  }

  /// The outlines, in fractions of the picture, of what [loop], drawn up to
  /// [reach] of the [pixels] off, was meant to go round; [loop] itself if that
  /// cannot be told.
  Future<List<List<ui.Offset>>> refine(
    CutoutPixels pixels,
    List<ui.Offset> loop, {
    required double reach,
  }) async {
    final lines = await compute(_refine, (
      pixels: pixels,
      loop: loop,
      reach: reach,
    ));
    return lines.isEmpty ? [loop] : lines;
  }

  /// The object of [mask] under [seeds] with [regions] added or taken away, or
  /// the rest of the picture when [inverted]. Null when there is none. The
  /// result tells the opacity at [probe].
  Future<CutoutObject?> cut(
    ConfidenceMask mask, {
    required double cut,
    required double halfWidth,
    required Iterable<SelectionPoint> seeds,
    Iterable<LassoRegion> regions = const [],
    bool inverted = false,
    SelectionPoint? probe,
  }) async {
    final made = await compute(_shape, (
      mask: mask,
      cut: cut,
      halfWidth: halfWidth,
      seeds: seeds.toList(),
      regions: regions.toList(),
      inverted: inverted,
      probe: probe,
    ));
    if (made == null) return null;
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      made.rgba,
      mask.width,
      mask.height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return CutoutObject(
      alpha: await done.future,
      bounds: made.bounds,
      probed: made.probed,
    );
  }

  /// The object as a transparent PNG, cropped to its box, at the resolution
  /// of [picture].
  Future<Uint8List> encodePng(ui.Image picture, CutoutObject object) async {
    final w = picture.width;
    final h = picture.height;
    final b = object.bounds;
    final left = (b.left * w).floor();
    final top = (b.top * h).floor();
    final width = math.max(1, (b.right * w).ceil() - left);
    final height = math.max(1, (b.bottom * h).ceil() - top);
    final whole = _whole(picture);
    final image = await _draw(width, height, (canvas) {
      canvas.translate(-left.toDouble(), -top.toDouble());
      canvas.drawImageRect(picture, whole, whole, ui.Paint());
      canvas.drawImageRect(
        object.alpha,
        _whole(object.alpha),
        whole,
        _smooth()..blendMode = ui.BlendMode.dstIn,
      );
    });
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  static ui.Rect _whole(ui.Image image) =>
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());

  static ui.Paint _smooth() =>
      ui.Paint()..filterQuality = ui.FilterQuality.medium;

  static Future<ui.Image> _draw(
    int width,
    int height,
    void Function(ui.Canvas canvas) paint,
  ) async {
    final recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder));
    final drawn = recorder.endRecording();
    try {
      return await drawn.toImage(width, height);
    } finally {
      drawn.dispose();
    }
  }
}

typedef _SnapRequest = ({
  Uint8List rgba,
  int width,
  int height,
  List<ui.Offset> loop,
  double band,
});

List<ui.Offset> _snap(_SnapRequest r) =>
    snapLassoToEdges(r.rgba, r.width, r.height, r.loop, band: r.band);

typedef _RefineRequest = ({
  CutoutPixels pixels,
  List<ui.Offset> loop,
  double reach,
});

/// Runs in a background isolate; empty when there is nothing to tell apart.
List<List<ui.Offset>> _refine(_RefineRequest r) {
  final CutoutPixels(:rgba, :width, :height) = r.pixels;
  final loop = [for (final p in r.loop) p.scale(width * 1.0, height * 1.0)];
  final found = refineLassoInside(rgba, width, height, loop, reach: r.reach);
  if (found == null) return const [];
  final part = found.part;
  final across = part.width / found.width;
  final down = part.height / found.height;
  return [
    for (final line in maskOutlines(found.mask, found.width, found.height))
      [
        for (final p in line)
          ui.Offset(
            (part.left + p.dx * across) / width,
            (part.top + p.dy * down) / height,
          ),
      ],
  ];
}

typedef _ShapeRequest = ({
  ConfidenceMask mask,
  double cut,
  double halfWidth,
  List<SelectionPoint> seeds,
  List<LassoRegion> regions,
  bool inverted,
  SelectionPoint? probe,
});

/// Runs in a background isolate: the shape as premultiplied white pixels.
({Uint8List rgba, ui.Rect bounds, int? probed})? _shape(_ShapeRequest r) {
  final object = cleanAlphaMask(
    r.mask,
    cut: r.cut,
    halfWidth: r.halfWidth,
    seeds: r.seeds,
  );
  if (object == null) return null;
  final shape = applyLassoRegions(
    object,
    regions: r.regions,
    inverted: r.inverted,
  );
  if (shape == null) return null;
  final probe = r.probe;
  final probed = probe == null ? null : r.mask.indexAt(probe.x, probe.y);
  final pixels = Uint32List(shape.alpha.length);
  for (var i = 0; i < pixels.length; i++) {
    pixels[i] = shape.alpha[i] * 0x01010101;
  }
  return (
    rgba: pixels.buffer.asUint8List(),
    bounds: ui.Rect.fromLTRB(
      shape.left / shape.width,
      shape.top / shape.height,
      shape.right / shape.width,
      shape.bottom / shape.height,
    ),
    probed: probed == null ? null : shape.alpha[probed],
  );
}
