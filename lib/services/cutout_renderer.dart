import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../models/confidence_mask.dart';
import '../models/cutout_selection.dart';
import '../utils/cutout_mask.dart';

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

  /// The object of [mask] under [seeds], or the rest of the picture when
  /// [inverted]. Null when there is none. The result tells the opacity at
  /// [probe].
  Future<CutoutObject?> cut(
    ConfidenceMask mask, {
    required double cut,
    required double halfWidth,
    required Iterable<SelectionPoint> seeds,
    bool inverted = false,
    SelectionPoint? probe,
  }) async {
    final made = await compute(_shape, (
      mask: mask,
      cut: cut,
      halfWidth: halfWidth,
      seeds: seeds.toList(),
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

typedef _ShapeRequest = ({
  ConfidenceMask mask,
  double cut,
  double halfWidth,
  List<SelectionPoint> seeds,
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
  final shape = applyLassoRegions(object, inverted: r.inverted);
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
