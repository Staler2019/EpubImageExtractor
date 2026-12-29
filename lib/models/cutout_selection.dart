import 'package:flutter/foundation.dart';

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
/// the engine's soft mask is cut, and whether the object is kept or the rest.
///
/// The points are kept as the engine takes them: an included one is on the
/// object, also while [inverted]. [toBase] and [markers] translate.
@immutable
class CutoutSelection {
  CutoutSelection._(
    List<SelectionPoint> points,
    this.cut, {
    required this.cutTouched,
    this.inverted = false,
  }) : points = List.unmodifiable(points);

  /// The selection of the long press that started the cutout.
  factory CutoutSelection.first(SelectionPoint point, {required double cut}) =>
      CutoutSelection._([point], cut, cutTouched: false);

  static const double minArea = 1;
  static const double maxArea = 100;

  final List<SelectionPoint> points;

  /// Mask confidence below which a pixel is left out, 0 to 1.
  final double cut;

  /// Whether the user moved the Area slider; the cut is then theirs.
  final bool cutTouched;

  /// Whether the object is left out and the rest of the picture kept.
  final bool inverted;

  /// The Area slider's value, larger where more is kept: a lower cut makes the
  /// object larger, and the rest smaller.
  double get area => inverted ? minArea + 100 * cut : 100 * (1 - cut);

  /// [point] as the user means it, turned into one of [points].
  SelectionPoint toBase(SelectionPoint point) =>
      inverted ? point.opposite : point;

  /// The points to show, as the user means them; the long press has none.
  List<SelectionPoint> get markers => [
    for (final p in points.skip(1)) inverted ? p.opposite : p,
  ];

  Iterable<SelectionPoint> get included =>
      points.where((p) => p.mode == PointMode.include);

  /// Adds [point], one of [toBase]. An included one moves the cut to
  /// [cutAfterInclude], unless the user has set the area.
  CutoutSelection addPoint(
    SelectionPoint point, {
    required double cutAfterInclude,
  }) {
    final moves = point.mode == PointMode.include && !cutTouched;
    return CutoutSelection._(
      [...points, point],
      moves ? cutAfterInclude : cut,
      cutTouched: cutTouched,
      inverted: inverted,
    );
  }

  /// Sets the cut from the Area slider.
  CutoutSelection withArea(double area) {
    final kept = area.clamp(minArea, maxArea);
    return CutoutSelection._(
      points,
      inverted ? (kept - minArea) / 100 : 1 - kept / 100,
      cutTouched: true,
      inverted: inverted,
    );
  }

  /// Swaps what is kept and what is left out, along the same edge.
  CutoutSelection invert() => CutoutSelection._(
    points,
    cut,
    cutTouched: cutTouched,
    inverted: !inverted,
  );
}
