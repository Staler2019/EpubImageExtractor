import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/cutout_selection.dart';

void main() {
  const person = SelectionPoint.include(0.3, 0.6);
  const hair = SelectionPoint.include(0.35, 0.2);
  const desk = SelectionPoint.exclude(0.5, 0.9);

  test('(a) the first press holds one point and the given cut', () {
    final s = CutoutSelection.first(person, cut: 0.18);
    expect(s.points, [person]);
    expect(s.cut, 0.18);
    expect(s.area, closeTo(82, 1e-9));
  });

  test('(b) an included point moves the cut to the add-tap value', () {
    final s = CutoutSelection.first(
      person,
      cut: 0.18,
    ).addPoint(hair, cutAfterInclude: 0.5);
    expect(s.points, [person, hair]);
    expect(s.cut, 0.5);
  });

  test('(c) an excluded point keeps the cut', () {
    final s = CutoutSelection.first(
      person,
      cut: 0.18,
    ).addPoint(desk, cutAfterInclude: 0.5);
    expect(s.points, [person, desk]);
    expect(s.cut, 0.18);
  });

  test('(d) after the slider was moved, points no longer change the cut', () {
    final s = CutoutSelection.first(
      person,
      cut: 0.18,
    ).withArea(70).addPoint(hair, cutAfterInclude: 0.5);
    expect(s.cut, closeTo(0.3, 1e-9));
    expect(s.area, closeTo(70, 1e-9));
  });

  test('(e) the area stays within 1 and 100', () {
    final s = CutoutSelection.first(person, cut: 0.18);
    expect(s.withArea(-5).area, closeTo(1, 1e-9));
    expect(s.withArea(130).area, closeTo(100, 1e-9));
  });

  test('(f) a step leaves the earlier selection as it was', () {
    final first = CutoutSelection.first(person, cut: 0.18);
    first.addPoint(hair, cutAfterInclude: 0.5);
    first.withArea(40);
    expect(first.points, [person]);
    expect(first.cut, 0.18);
    expect(() => first.points.add(hair), throwsUnsupportedError);
  });

  test('(g) included lists only the include points', () {
    final s = CutoutSelection.first(
      person,
      cut: 0.4,
    ).addPoint(desk, cutAfterInclude: 0.4).addPoint(hair, cutAfterInclude: 0.4);
    expect(s.included, [person, hair]);
  });
}
