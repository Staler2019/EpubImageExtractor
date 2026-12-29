import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/lasso_region.dart';

void main() {
  const square = [
    Offset(0.2, 0.2),
    Offset(0.6, 0.2),
    Offset(0.6, 1),
    Offset(0.2, 1),
  ];

  test('(a) fewer than three points are no region', () {
    expect(
      () => LassoRegion.of(PointMode.include, square.take(2)),
      throwsArgumentError,
    );
    expect(LassoRegion.of(PointMode.include, square.take(3)), isNotNull);
  });

  test('(b) it does not change with the list it was made from', () {
    final points = [...square];
    final region = LassoRegion.of(PointMode.exclude, points);
    points.clear();
    expect(region.lines, [square]);
    expect(() => region.lines.clear(), throwsUnsupportedError);
    expect(() => region.lines.first.clear(), throwsUnsupportedError);
  });

  test('(e) one of several lines: a hole is not covered', () {
    final hole = [
      const Offset(0.3, 0.3),
      const Offset(0.3, 0.9),
      const Offset(0.5, 0.9),
      const Offset(0.5, 0.3),
    ];
    final region = LassoRegion.outlined(PointMode.include, [square, hole]);
    expect(region.lines, [square, hole]);
    expect(region.covers(const SelectionPoint.include(0.4, 0.5)), isFalse);
    expect(region.covers(const SelectionPoint.include(0.25, 0.5)), isTrue);
    expect(region.covers(region.marker), isTrue);
    hole.clear();
    expect(region.lines.last, hasLength(4));
    expect(() => region.lines.last.clear(), throwsUnsupportedError);
  });

  test('(f) no line, or one of two points, is no region', () {
    LassoRegion made(List<List<Offset>> lines) =>
        LassoRegion.outlined(PointMode.include, lines);
    expect(() => made(const []), throwsArgumentError);
    expect(() => made([square, square.take(2).toList()]), throwsArgumentError);
  });

  test('(c) covers what is inside, the picture\'s last row too', () {
    final region = LassoRegion.of(PointMode.include, square);
    expect(region.covers(const SelectionPoint.exclude(0.4, 0.5)), isTrue);
    expect(region.covers(const SelectionPoint.exclude(0.4, 1)), isTrue);
    expect(region.covers(const SelectionPoint.exclude(0.7, 0.5)), isFalse);
    expect(region.covers(const SelectionPoint.exclude(0.4, 0.1)), isFalse);
  });

  test('(d) its marker says what it does, from inside', () {
    final region = LassoRegion.of(PointMode.exclude, square);
    expect(region.marker.mode, PointMode.exclude);
    expect(region.marker.x, closeTo(0.4, 1e-9));
    expect(region.covers(region.marker), isTrue);
  });
}
