import 'package:flutter/foundation.dart';

import 'lasso_region.dart';

/// Whether a tapped point belongs to the object or must stay out of it.
enum PointMode {
  include,
  exclude;

  PointMode get opposite => this == include ? exclude : include;
}

/// A tapped point on a picture, in fractions of its width and height.
@immutable
class SelectionPoint {
  const SelectionPoint.include(this.x, this.y) : mode = PointMode.include;
  const SelectionPoint.exclude(this.x, this.y) : mode = PointMode.exclude;

  /// A point of the given [mode].
  factory SelectionPoint.of(PointMode mode, double x, double y) =>
      switch (mode) {
        PointMode.include => SelectionPoint.include(x, y),
        PointMode.exclude => SelectionPoint.exclude(x, y),
      };

  final double x;
  final double y;
  final PointMode mode;

  /// The same place, meant the other way round.
  SelectionPoint get opposite => SelectionPoint.of(mode.opposite, x, y);

  @override
  bool operator ==(Object other) =>
      other is SelectionPoint &&
      other.x == x &&
      other.y == y &&
      other.mode == mode;

  @override
  int get hashCode => Object.hash(x, y, mode);

  @override
  String toString() => '${mode.name}($x, $y)';
}

/// What the user asked to cut out: the tapped points, the confidence at which
/// the engine's soft mask is cut, the regions drawn over the result, and
/// whether the object is kept or the rest.
///
/// Points and regions are kept as the engine takes them: an included one is on
/// the object, also while [inverted]. [baseMode], [toBase] and [markers]
/// translate.
@immutable
class CutoutSelection {
  CutoutSelection._(
    List<SelectionPoint> points,
    this.cut, {
    required this.cutTouched,
    List<LassoRegion> regions = const [],
    this.inverted = false,
  }) : points = List.unmodifiable(points),
       regions = List.unmodifiable(regions);

  /// The selection of the long press that started the cutout.
  factory CutoutSelection.first(SelectionPoint point, {required double cut}) =>
      CutoutSelection._([point], cut, cutTouched: false);

  static const double minArea = 1;
  static const double maxArea = 100;

  final List<SelectionPoint> points;

  /// Added to the object or taken away from it, in this order.
  final List<LassoRegion> regions;

  /// Mask confidence below which a pixel is left out, 0 to 1.
  final double cut;

  /// Whether the user moved the Area slider; the cut is then theirs.
  final bool cutTouched;

  /// Whether the object is left out and the rest of the picture kept.
  final bool inverted;

  /// The Area slider's value, larger where more is kept: a lower cut makes the
  /// object larger, and the rest smaller.
  double get area => inverted ? minArea + 100 * cut : 100 * (1 - cut);

  /// What [mode], as the user means it, does to the object.
  PointMode baseMode(PointMode mode) => inverted ? mode.opposite : mode;

  /// [point] as the user means it, turned into one of [points].
  SelectionPoint toBase(SelectionPoint point) =>
      inverted ? point.opposite : point;

  /// The points and regions to show, as the user means them. The long press has
  /// none, nor has what a later region undid.
  List<SelectionPoint> get markers => [
    for (final p in points.skip(1))
      if (!_isUndone(p, regions)) p,
    for (final (i, r) in regions.indexed)
      if (!_isUndone(r.marker, regions.skip(i + 1))) r.marker,
  ].map(toBase).toList();

  static bool _isUndone(SelectionPoint p, Iterable<LassoRegion> later) =>
      later.any((r) => r.mode != p.mode && r.covers(p));

  /// Whether [point] lies in a region.
  bool isInRegion(SelectionPoint point) => regions.any((r) => r.covers(point));

  Iterable<SelectionPoint> get included =>
      points.where((p) => p.mode == PointMode.include);

  /// Adds [point], one of [toBase]. An included one moves the cut to
  /// [cutAfterInclude], unless the user has set the area. Regions around it
  /// that say the opposite go.
  CutoutSelection addPoint(
    SelectionPoint point, {
    required double cutAfterInclude,
  }) {
    final moves = point.mode == PointMode.include && !cutTouched;
    return CutoutSelection._(
      [...points, point],
      moves ? cutAfterInclude : cut,
      cutTouched: cutTouched,
      regions: [
        for (final r in regions)
          if (!_isUndone(point, [r])) r,
      ],
      inverted: inverted,
    );
  }

  /// Adds [region], of the mode [baseMode] gives.
  CutoutSelection addRegion(LassoRegion region) => CutoutSelection._(
    points,
    cut,
    cutTouched: cutTouched,
    regions: [...regions, region],
    inverted: inverted,
  );

  /// Sets the cut from the Area slider.
  CutoutSelection withArea(double area) {
    final kept = area.clamp(minArea, maxArea);
    return CutoutSelection._(
      points,
      inverted ? (kept - minArea) / 100 : 1 - kept / 100,
      cutTouched: true,
      regions: regions,
      inverted: inverted,
    );
  }

  /// Swaps what is kept and what is left out, along the same edge.
  CutoutSelection invert() => CutoutSelection._(
    points,
    cut,
    cutTouched: cutTouched,
    regions: regions,
    inverted: !inverted,
  );
}
