import 'dart:math' as math;
import 'dart:ui';

import 'responsive.dart' show DeviceFormFactor;

/// Geometry of the gallery pinch zoom.
///
/// Pure functions over `dart:ui` values: the level tables, the snap rule on
/// release, the pinch bounds, and the cell slots the settle animation moves
/// between.

/// The phone set of column counts, also used by the split view's narrow
/// left gallery.
const List<int> phoneColumnLevels = [3, 4, 7];

/// The number of zoom levels in every set.
const int galleryZoomLevelCount = 3;

/// The column count of each zoom level for a screen class; level 0 is the
/// default.
List<int> galleryColumnLevels(DeviceFormFactor factor) => switch (factor) {
  DeviceFormFactor.phone => phoneColumnLevels,
  DeviceFormFactor.tablet => const [4, 5, 9],
  DeviceFormFactor.desktop => const [5, 7, 12],
};

/// The level whose column count is nearest to `columns / scale`; a tie goes
/// to the lower index.
int snapZoomLevel(List<int> levels, int columns, double scale) {
  final target = columns / scale;
  var best = 0;
  var bestDistance = double.infinity;
  for (var i = 0; i < levels.length; i++) {
    final d = (levels[i] - target).abs();
    if (d < bestDistance) {
      best = i;
      bestDistance = d;
    }
  }
  return best;
}

/// The pinch scale range at [columns]: down to the last level, up to the
/// first.
({double min, double max}) pinchScaleBounds(List<int> levels, int columns) =>
    (min: columns / levels.last, max: columns / levels.first);

/// Where a square grid's cells are, in viewport coordinates.
class GridSlots {
  /// Creates the slots of a grid of [columns] cells of [cellSize] scrolled to
  /// [scrollOffset].
  const GridSlots({
    required this.columns,
    required this.cellSize,
    this.spacing = 2,
    required this.scrollOffset,
  });

  /// Cells per row.
  final int columns;

  /// Side of one square cell.
  final double cellSize;

  /// Gap between cells, both ways.
  final double spacing;

  /// The grid's scroll offset.
  final double scrollOffset;

  /// The top of [index]'s row in the viewport.
  double rowTop(int index) =>
      (index ~/ columns) * (cellSize + spacing) - scrollOffset;

  /// The rect of the cell at [index] in the viewport.
  Rect cellRect(int index) => Rect.fromLTWH(
    (index % columns) * (cellSize + spacing),
    rowTop(index),
    cellSize,
    cellSize,
  );
}

/// [r] scaled by [scale] about [focal].
Rect pinchedRect(Rect r, Offset focal, double scale) => Rect.fromLTRB(
  focal.dx + (r.left - focal.dx) * scale,
  focal.dy + (r.top - focal.dy) * scale,
  focal.dx + (r.right - focal.dx) * scale,
  focal.dy + (r.bottom - focal.dy) * scale,
);

/// The scroll offset at [columns] of [cellSize] that puts [anchor]'s row top
/// where the pinch drew it on release, clamped to the scroll range.
double anchoredScrollOffset({
  required GridSlots from,
  required int columns,
  required double cellSize,
  required int anchor,
  required Offset focal,
  required double scale,
  required int itemCount,
  required double viewportHeight,
}) {
  final spacing = from.spacing;
  final target = pinchedRect(from.cellRect(anchor), focal, scale).top;
  final rowTop = (anchor ~/ columns) * (cellSize + spacing);
  final rows = (itemCount / columns).ceil();
  final contentHeight = rows * cellSize + math.max(0, rows - 1) * spacing;
  final maxOffset = math.max(0.0, contentHeight - viewportHeight);
  return (rowTop - target).clamp(0.0, maxOffset);
}

/// The index of the cell under [p] (viewport coordinates), clamped to
/// `0..itemCount - 1`.
int cellIndexAt(GridSlots s, Offset p, int itemCount) {
  final pitch = s.cellSize + s.spacing;
  final col = (p.dx / pitch).floor().clamp(0, s.columns - 1);
  final row = math.max(0, ((p.dy + s.scrollOffset) / pitch).floor());
  return (row * s.columns + col).clamp(0, math.max(0, itemCount - 1));
}
