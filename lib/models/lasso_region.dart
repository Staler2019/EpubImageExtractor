import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import '../utils/lasso_fill.dart';
import 'cutout_selection.dart';

/// An area the user drew a loop round, to be added to the object or taken away
/// from it.
@immutable
class LassoRegion {
  LassoRegion._(this.mode, this.outline);

  /// The region inside [points], in fractions of the picture's width and
  /// height; the last one is joined to the first.
  factory LassoRegion.of(PointMode mode, Iterable<Offset> points) {
    final outline = List<Offset>.unmodifiable(points);
    if (outline.length < 3) {
      throw ArgumentError('${outline.length} points enclose nothing');
    }
    return LassoRegion._(mode, outline);
  }

  final PointMode mode;
  final List<Offset> outline;

  /// A place inside, to mark the region at.
  late final SelectionPoint marker = _marker();

  SelectionPoint _marker() {
    final at = lassoAnchor(outline);
    return SelectionPoint.of(mode, at.dx, at.dy);
  }

  /// Whether [point] lies inside, whatever its mode.
  bool covers(SelectionPoint point) =>
      // The picture's last row ends at 1, where a line is no longer inside.
      lassoContains(outline, Offset(point.x, math.min(point.y, 1 - 1e-9)));
}
