import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import '../utils/lasso_fill.dart';
import 'cutout_selection.dart';

/// An area the user drew a loop round, to be added to the object or taken away
/// from it.
@immutable
class LassoRegion {
  LassoRegion._(this.mode, this.lines);

  /// The region inside [points], in fractions of the picture's width and
  /// height; the last one is joined to the first.
  factory LassoRegion.of(PointMode mode, Iterable<Offset> points) =>
      LassoRegion.outlined(mode, [points]);

  /// The region inside [lines], each closed like the one of [LassoRegion.of]:
  /// its parts, and the other way round the holes in them.
  factory LassoRegion.outlined(
    PointMode mode,
    Iterable<Iterable<Offset>> lines,
  ) {
    final kept = List<List<Offset>>.unmodifiable(
      lines.map(List<Offset>.unmodifiable),
    );
    if (kept.isEmpty) throw ArgumentError('without a line there is no region');
    for (final line in kept) {
      if (line.length < 3) {
        throw ArgumentError('${line.length} points enclose nothing');
      }
    }
    return LassoRegion._(mode, kept);
  }

  final PointMode mode;
  final List<List<Offset>> lines;

  /// A place inside, to mark the region at.
  late final SelectionPoint marker = _marker();

  SelectionPoint _marker() {
    final at = lassoAnchor(lines);
    return SelectionPoint.of(mode, at.dx, at.dy);
  }

  /// Whether [point] lies inside, whatever its mode.
  bool covers(SelectionPoint point) =>
      // The picture's last row ends at 1, where a line is no longer inside.
      lassoContains(lines, Offset(point.x, math.min(point.y, 1 - 1e-9)));
}
