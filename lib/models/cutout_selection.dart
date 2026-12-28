import 'package:flutter/foundation.dart';

/// Whether a tapped point belongs to the object or must stay out of it.
enum PointMode { include, exclude }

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

/// What the user asked to cut out: the tapped points, and the confidence at
/// which the engine's soft mask is cut.
@immutable
class CutoutSelection {
  CutoutSelection._(
    List<SelectionPoint> points,
    this.cut, {
    required this.cutTouched,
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

  /// The Area slider's value: a lower cut keeps a larger area.
  double get area => 100 * (1 - cut);

  Iterable<SelectionPoint> get included =>
      points.where((p) => p.mode == PointMode.include);

  /// Adds [point]. An included one moves the cut to [cutAfterInclude], unless
  /// the user has set the area.
  CutoutSelection addPoint(
    SelectionPoint point, {
    required double cutAfterInclude,
  }) {
    final moves = point.mode == PointMode.include && !cutTouched;
    return CutoutSelection._(
      [...points, point],
      moves ? cutAfterInclude : cut,
      cutTouched: cutTouched,
    );
  }

  /// Sets the cut from the Area slider.
  CutoutSelection withArea(double area) => CutoutSelection._(
    points,
    1 - area.clamp(minArea, maxArea) / 100,
    cutTouched: true,
  );
}
