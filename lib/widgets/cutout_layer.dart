import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/cutout_selection.dart';
import '../services/cutout_renderer.dart';
import '../utils/hero_rect.dart';
import 'lasso_stroke_painter.dart';

/// Lies over a contain-fitted [picture] in the viewer: the object lifted out of
/// the dimmed picture, the line being drawn, and a spinner at the point being
/// worked on.
class CutoutLayer extends StatelessWidget {
  const CutoutLayer({
    super.key,
    required this.picture,
    required this.scale,
    this.pressed,
    this.object,
    this.markers = const [],
    this.inverted = false,
    this.stroke,
  });

  final ui.Image picture;

  /// How much the viewer enlarges this layer; the outline, the markers and the
  /// spinner keep their size on screen.
  final double scale;

  /// Where the spinner turns, while a point is worked on.
  final SelectionPoint? pressed;

  /// The lifted object.
  final CutoutObject? object;

  /// Where the user added to the object or took away from it.
  final List<SelectionPoint> markers;

  /// Whether [object] is the rest of the picture.
  final bool inverted;

  /// The line under the finger, in fractions of the picture.
  final ValueListenable<List<Offset>>? stroke;

  static const double _spinner = 36;

  @override
  Widget build(BuildContext context) {
    final object = this.object;
    final pressed = this.pressed;
    final stroke = this.stroke;
    final cs = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (object != null)
          CustomPaint(
            painter: CutoutPainter(
              picture: picture,
              object: object,
              markers: markers,
              inverted: inverted,
              scale: scale,
              primary: cs.primary,
              onPrimary: cs.onPrimary,
            ),
          ),
        if (stroke != null)
          // The object below is costly to draw, and stays as it is.
          RepaintBoundary(
            child: CustomPaint(
              painter: LassoStrokePainter(
                picture: picture,
                stroke: stroke,
                scale: scale,
                color: cs.primary,
              ),
            ),
          ),
        if (pressed != null)
          LayoutBuilder(
            builder: (context, constraints) => Stack(
              children: [
                Positioned.fromRect(
                  rect: Rect.fromCircle(
                    center: _place(pressed, _fit(picture, constraints.biggest)),
                    radius: _spinner / 2,
                  ),
                  child: Transform.scale(
                    scale: 1 / scale,
                    child: const CircularProgressIndicator(
                      semanticsLabel: 'Finding object',
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

Rect _fit(ui.Image picture, Size box) => containFitRect(
  Size(picture.width.toDouble(), picture.height.toDouble()),
  Offset.zero & box,
);

Offset _place(SelectionPoint p, Rect on) =>
    Offset(on.left + p.x * on.width, on.top + p.y * on.height);

/// Dims the picture and draws the object over it, outlined, with a marker at
/// each of the [markers].
class CutoutPainter extends CustomPainter {
  const CutoutPainter({
    required this.picture,
    required this.object,
    required this.markers,
    required this.inverted,
    required this.scale,
    required this.primary,
    required this.onPrimary,
  });

  final ui.Image picture;
  final CutoutObject object;
  final List<SelectionPoint> markers;

  /// Whether [object] is the rest of the picture: it reaches the picture's
  /// border all round, and gets no outline there.
  final bool inverted;

  final double scale;
  final Color primary;
  final Color onPrimary;

  static const double _outline = 3;
  static const double _marker = 9;
  static const double _dim = 0.4;

  static Rect _whole(ui.Image image) =>
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());

  @override
  void paint(Canvas canvas, Size size) {
    final fit = _fit(picture, size);
    canvas.drawRect(fit, Paint()..color = Colors.black.withValues(alpha: _dim));

    final smooth = Paint()..filterQuality = FilterQuality.medium;
    void shape(Paint paint) =>
        canvas.drawImageRect(object.alpha, _whole(object.alpha), fit, paint);

    final b = object.bounds;
    final radius = _outline / scale;
    final box = Rect.fromLTRB(
      fit.left + b.left * fit.width,
      fit.top + b.top * fit.height,
      fit.left + b.right * fit.width,
      fit.top + b.bottom * fit.height,
    ).inflate(radius + 1);

    canvas.save();
    if (inverted) canvas.clipRect(fit);
    canvas.saveLayer(
      box,
      Paint()
        ..imageFilter = ui.ImageFilter.dilate(radiusX: radius, radiusY: radius)
        ..colorFilter = ColorFilter.mode(primary, BlendMode.srcIn),
    );
    shape(smooth);
    canvas.restore();
    canvas.restore();

    canvas.saveLayer(box, Paint());
    canvas.drawImageRect(picture, _whole(picture), fit, smooth);
    shape(
      Paint()
        ..filterQuality = FilterQuality.medium
        ..blendMode = BlendMode.dstIn,
    );
    canvas.restore();

    for (final p in markers) {
      _drawMarker(canvas, _place(p, fit), p.mode);
    }
  }

  void _drawMarker(Canvas canvas, Offset at, PointMode mode) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(1 / scale);
    canvas.drawCircle(Offset.zero, _marker, Paint()..color = primary);
    final line = Paint()
      ..color = onPrimary
      ..strokeWidth = 2;
    canvas.drawLine(const Offset(-4, 0), const Offset(4, 0), line);
    if (mode == PointMode.include) {
      canvas.drawLine(const Offset(0, -4), const Offset(0, 4), line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CutoutPainter old) =>
      !identical(old.picture, picture) ||
      !identical(old.object, object) ||
      !listEquals(old.markers, markers) ||
      old.inverted != inverted ||
      old.scale != scale ||
      old.primary != primary ||
      old.onPrimary != onPrimary;
}
