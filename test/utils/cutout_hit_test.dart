import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/cutout_hit.dart';

void main() {
  const picture = Rect.fromLTWH(100, 50, 200, 400);

  test('(a) a point on the picture becomes fractions of it', () {
    expect(normalisedImagePoint(const Offset(150, 150), picture), (
      x: 0.25,
      y: 0.25,
    ));
  });

  test('(b) a point beside the picture is null', () {
    expect(normalisedImagePoint(const Offset(99, 150), picture), isNull);
    expect(normalisedImagePoint(const Offset(150, 451), picture), isNull);
  });

  test('(d) within the slack beside it, it is the nearest edge', () {
    ({double x, double y})? at(double x, double y) =>
        normalisedImagePoint(Offset(x, y), picture, slack: 24);
    expect(at(76, 150), (x: 0.0, y: 0.25));
    expect(at(324, 150), (x: 1.0, y: 0.25));
    expect(at(150, 26), (x: 0.25, y: 0.0));
    expect(at(150, 474), (x: 0.25, y: 1.0));
    expect(at(75, 150), isNull);
    expect(at(325, 150), isNull);
    expect(at(150, 25), isNull);
    expect(at(150, 475), isNull);
    expect(at(150, 150), (x: 0.25, y: 0.25));
  });

  test('(c) an unknown or empty picture is null', () {
    expect(normalisedImagePoint(Offset.zero, null), isNull);
    expect(normalisedImagePoint(Offset.zero, Rect.zero), isNull);
  });
}
