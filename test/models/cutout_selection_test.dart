import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/lasso_region.dart';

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

  group('regions', () {
    LassoRegion box(PointMode mode, double l, double t, double r, double b) {
      final rect = Rect.fromLTRB(l, t, r, b);
      return LassoRegion.of(mode, [
        rect.topLeft,
        rect.topRight,
        rect.bottomRight,
        rect.bottomLeft,
      ]);
    }

    final first = CutoutSelection.first(person, cut: 0.18);
    final away = box(PointMode.exclude, 0.1, 0.1, 0.5, 0.5);

    test('(m) every step keeps them, in order; the cut stays', () {
      final more = box(PointMode.include, 0.6, 0.6, 0.9, 0.9);
      final s = first.addRegion(away).addRegion(more);
      expect(s.regions, [away, more]);
      expect(s.cut, 0.18);
      expect(s.points, [person]);
      expect(first.regions, isEmpty);
      expect(() => s.regions.clear(), throwsUnsupportedError);
      expect(s.withArea(40).regions, s.regions);
      expect(s.invert().regions, s.regions);
      expect(s.invert().addRegion(away).inverted, isTrue);
      expect(s.withArea(40).addRegion(away).cutTouched, isTrue);
      expect(s.addPoint(desk, cutAfterInclude: 0.5).regions, s.regions);
    });

    test('(n) a point in opposite ones takes them all away', () {
      final again = box(PointMode.exclude, 0.3, 0.1, 0.6, 0.3);
      final beside = box(PointMode.exclude, 0.7, 0.7, 0.9, 0.9);
      final under = box(PointMode.include, 0.2, 0.1, 0.5, 0.4);
      final s = first
          .addRegion(under)
          .addRegion(away)
          .addRegion(again)
          .addRegion(beside)
          .addPoint(hair, cutAfterInclude: 0.5);
      expect(s.regions, [under, beside]);
      expect(s.points, [person, hair]);
      expect(s.isInRegion(hair), isTrue);
      expect(s.isInRegion(desk), isFalse);
    });

    test('(o) one of the same kind stays', () {
      final s = first
          .addRegion(away)
          .addPoint(
            const SelectionPoint.exclude(0.2, 0.2),
            cutAfterInclude: 0.5,
          );
      expect(s.regions, [away]);
    });

    test('(p) each is marked, turned by invert', () {
      final s = first.addRegion(away);
      expect(s.markers, [away.marker]);
      expect(away.marker.mode, PointMode.exclude);
      expect(s.invert().markers, [away.marker.opposite]);
    });

    test('(q) what a later opposite one covers has no marker', () {
      final s = first.addPoint(hair, cutAfterInclude: 0.5);
      expect(s.addRegion(away).markers, [away.marker]);
      final same = box(PointMode.include, 0.1, 0.1, 0.5, 0.5);
      expect(s.addRegion(same).markers, [hair, same.marker]);
      final small = box(PointMode.include, 0.25, 0.25, 0.35, 0.35);
      expect(first.addRegion(small).addRegion(away).markers, [away.marker]);
      expect(first.addRegion(away).addRegion(small).markers, [small.marker]);
    });
  });

  group('inverted', () {
    test('(h) invert keeps the points and the cut, twice gives it back', () {
      final s = CutoutSelection.first(
        person,
        cut: 0.18,
      ).addPoint(desk, cutAfterInclude: 0.5);
      final i = s.invert();
      expect((s.inverted, i.inverted), (false, true));
      expect(i.points, s.points);
      expect((i.cut, i.cutTouched), (s.cut, s.cutTouched));
      expect(i.invert().inverted, isFalse);
      expect(i.addPoint(hair, cutAfterInclude: 0.5).inverted, isTrue);
      expect(i.withArea(40).inverted, isTrue);
    });

    test('(i) Area still means how much is kept', () {
      final s = CutoutSelection.first(person, cut: 0.7);
      expect(s.area, closeTo(30, 1e-9));
      final i = s.invert();
      expect(i.area, closeTo(71, 1e-9));
      expect(i.withArea(80).area, closeTo(80, 1e-9));
      expect(i.withArea(80).cut, greaterThan(i.cut));
      expect(i.withArea(80).invert().area, closeTo(21, 1e-9));
    });

    test('(j) its ends are exactly the slider\'s', () {
      final i = CutoutSelection.first(person, cut: 0.7).invert();
      expect(i.withArea(-5).area, CutoutSelection.minArea);
      expect(i.withArea(130).area, CutoutSelection.maxArea);
      expect(i.withArea(1).invert().area, closeTo(100, 1e-9));
      expect(i.withArea(100).invert().area, closeTo(1, 1e-9));
    });

    test('(k) what the user means turns into what the engine is asked', () {
      final s = CutoutSelection.first(person, cut: 0.7);
      expect(s.toBase(hair), hair);
      expect(s.toBase(desk), desk);
      final i = s.invert();
      expect(i.toBase(hair), SelectionPoint.exclude(hair.x, hair.y));
      expect(i.toBase(desk), SelectionPoint.include(desk.x, desk.y));
    });

    test('(l) markers leave the long press out and turn with invert', () {
      final s = CutoutSelection.first(person, cut: 0.7)
          .addPoint(hair, cutAfterInclude: 0.5)
          .addPoint(desk, cutAfterInclude: 0.5);
      expect(s.markers, [hair, desk]);
      expect(s.invert().markers, [
        SelectionPoint.exclude(hair.x, hair.y),
        SelectionPoint.include(desk.x, desk.y),
      ]);
    });
  });
}
