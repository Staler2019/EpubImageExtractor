import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../utils/hero_rect.dart';

/// Draws the line under the finger over a contain-fitted [picture], and draws
/// it again whenever it grows.
class LassoStrokePainter extends CustomPainter {
  const LassoStrokePainter({
    required this.picture,
    required this.stroke,
    required this.scale,
    required this.color,
  }) : super(repaint: stroke);

  final ui.Image picture;

  /// The line so far, in fractions of the picture.
  final ValueListenable<List<Offset>> stroke;

  /// How much the viewer enlarges the picture; the line keeps its width on
  /// screen.
  final double scale;
  final Color color;

  static const double _width = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final points = stroke.value;
    if (points.isEmpty) return;
    final fit = containFitRect(
      Size(picture.width.toDouble(), picture.height.toDouble()),
      Offset.zero & size,
    );
    final path = Path()
      ..addPolygon([
        for (final p in points)
          Offset(fit.left + p.dx * fit.width, fit.top + p.dy * fit.height),
      ], false);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = _width / scale
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(LassoStrokePainter old) =>
      !identical(old.picture, picture) ||
      !identical(old.stroke, stroke) ||
      old.scale != scale ||
      old.color != color;
}
