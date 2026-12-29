import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/lasso_fill.dart';

/// The corners of a box.
List<Offset> box(double l, double t, double r, double b) => [
  Offset(l, t),
  Offset(r, t),
  Offset(r, b),
  Offset(l, b),
];

/// An arc of [degrees] round (100, 100).
List<Offset> arc(double degrees, {double radius = 40}) => [
  for (var a = 0.0; a <= degrees; a += 5)
    Offset(
      100 + radius * math.cos(a * math.pi / 180),
      100 + radius * math.sin(a * math.pi / 180),
    ),
];

/// A swipe 250 px to the right, bent by [bend] in the middle.
List<Offset> swipe(double bend) => [
  for (var i = 0; i <= 50; i++)
    Offset(i * 5, 100 + 4 * bend * (i / 50) * (1 - i / 50)),
];

void main() {
  group('rasterizeLasso', () {
    /// The coverage as a [w] x [h] picture's rows.
    List<List<int>> rows(
      List<Offset> loop,
      int w,
      int h, [
      List<Offset>? hole,
    ]) {
      final fill = rasterizeLasso([loop, ?hole], w, h);
      return [
        for (var y = 0; y < h; y++)
          [
            for (var x = 0; x < w; x++)
              if (fill != null &&
                  x >= fill.left &&
                  x < fill.left + fill.width &&
                  y >= fill.top &&
                  y < fill.top + fill.height)
                fill.coverage[(y - fill.top) * fill.width + x - fill.left]
              else
                0,
          ],
      ];
    }

    test('(a) whole pixels are full, those cut by the line in part', () {
      expect(rows(box(1, 1, 3.5, 2.5), 5, 4), [
        [0, 0, 0, 0, 0],
        [0, 255, 255, 128, 0],
        [0, 128, 128, 64, 0],
        [0, 0, 0, 0, 0],
      ]);
    });

    test('(b) it covers no more than the loop\'s own box', () {
      final fill = rasterizeLasso([box(10, 20, 14, 23)], 100, 100)!;
      expect((fill.left, fill.top, fill.width, fill.height), (10, 20, 4, 3));
    });

    test('(c) what lies beside the picture is left out', () {
      expect(rows(box(-5, -5, 1, 1), 2, 2), [
        [255, 0],
        [0, 0],
      ]);
      expect(rows(box(1, 1, 9, 9), 2, 2), [
        [0, 0],
        [0, 255],
      ]);
      expect(rasterizeLasso([box(5, 5, 9, 9)], 2, 2), isNull);
      expect(rasterizeLasso([box(-9, 0, -5, 2)], 2, 2), isNull);
    });

    test('(d) a loop drawn twice round is still full', () {
      final twice = [...box(1, 1, 3, 3), ...box(1, 1, 3, 3)];
      expect(rows(twice, 4, 4)[1], [0, 255, 255, 0]);
    });

    test('(e) both halves of an eight are full', () {
      // The halves turn opposite ways.
      const eight = [Offset(0, 0), Offset(8, 8), Offset(8, 0), Offset(0, 8)];
      final r = rows(eight, 8, 8);
      expect((r[4][0], r[4][7]), (255, 255));
      expect(r[0][4], 0);
    });

    test('(m) a line the other way round is a hole, and may be apart', () {
      final hole = box(2, 2, 4, 4).reversed.toList();
      final r = rows(box(1, 1, 6, 6), 7, 7, hole);
      expect(r[3], [0, 255, 0, 0, 255, 255, 0]);
      expect(r[5], [0, 255, 255, 255, 255, 255, 0]);
      final parts = rows(box(0, 0, 1, 1), 7, 2, box(5, 0, 7, 1));
      expect(parts[0], [255, 0, 0, 0, 0, 255, 255]);
    });
  });

  test('(o) whole pixels: those with their middle inside', () {
    List<int> row(List<Offset> loop) =>
        lassoPixels([loop], 5, 3).sublist(5, 10);
    expect(row(box(1, 0, 3.4, 3)), [0, 1, 1, 0, 0]);
    expect(row(box(1, 0, 3.6, 3)), [0, 1, 1, 1, 0]);
    expect(row(box(0.6, 0, 3, 3)), [0, 1, 1, 0, 0]);
    expect(row(box(-9, -9, 2, 1.4)), [0, 0, 0, 0, 0]);
    expect(row(box(-9, -9, 2, 1.6)), [1, 1, 0, 0, 0]);
    expect(row(box(3, -9, 9, 9)), [0, 0, 0, 1, 1]);
    final ring = [box(0, 0, 5, 3), box(1, 0, 4, 3).reversed.toList()];
    expect(lassoPixels(ring, 5, 3).sublist(5, 10), [1, 0, 0, 0, 1]);
  });

  test('(f) contains: inside, outside, and in the notch of a U', () {
    const u = [
      Offset(0, 0),
      Offset(3, 0),
      Offset(3, 7),
      Offset(7, 7),
      Offset(7, 0),
      Offset(10, 0),
      Offset(10, 10),
      Offset(0, 10),
    ];
    expect(lassoContains([u], const Offset(1, 5)), isTrue);
    expect(lassoContains([u], const Offset(9, 5)), isTrue);
    expect(lassoContains([u], const Offset(5, 8)), isTrue);
    expect(lassoContains([u], const Offset(5, 5)), isFalse);
    expect(lassoContains([u], const Offset(11, 5)), isFalse);
    expect(lassoContains([u], const Offset(5, 11)), isFalse);

    final anchor = lassoAnchor([u]);
    expect(lassoContains([u], anchor), isTrue, reason: 'not its middle');
    expect(anchor.dx, closeTo(5, 1e-9));
    expect(anchor.dy, greaterThan(7));

    final upsideDown = [for (final p in u) Offset(p.dx, 10 - p.dy)];
    expect(lassoAnchor([upsideDown]).dy, lessThan(3));
  });

  test('(n) a hole is not inside, and is no place for the anchor', () {
    final ring = [box(0, 0, 10, 10), box(2, 2, 8, 8).reversed.toList()];
    expect(lassoContains(ring, const Offset(5, 5)), isFalse);
    expect(lassoContains(ring, const Offset(1, 5)), isTrue);
    expect(lassoContains(ring, lassoAnchor(ring)), isTrue);
  });

  test('(l) the anchor of an even shape is its middle, not its border', () {
    final anchor = lassoAnchor([box(10, 20, 50, 80)]);
    expect(anchor.dx, closeTo(30, 1e-9));
    expect(anchor.dy, closeTo(50, 1));
    // Nearly as wide everywhere.
    const slanted = [
      Offset(10, 20),
      Offset(52, 20),
      Offset(50, 80),
      Offset(10, 80),
    ];
    expect(lassoAnchor([slanted]).dy, closeTo(50, 1));
  });

  group('isLoop', () {
    test('(g) a swipe is none, bent or not', () {
      for (final bend in [0.0, 20.0, 60.0, 100.0]) {
        expect(isLoop(swipe(bend)), isFalse, reason: 'bent by $bend');
      }
    });

    test('(h) a circle need not be closed, but more than half drawn', () {
      expect(isLoop(arc(180)), isFalse);
      expect(isLoop(arc(270)), isTrue);
      expect(isLoop(arc(360)), isTrue);
      expect(isLoop(arc(720)), isTrue, reason: 'twice round');
    });

    test('(i) going to and fro on a line is none, a slim loop is one', () {
      final there = [for (var i = 0; i <= 40; i++) Offset(i * 5, 100)];
      expect(isLoop([...there, ...there.reversed]), isFalse);
      expect(isLoop(box(0, 0, 200, 6)), isTrue);
      expect(isLoop([...box(0, 0, 6, 200), Offset.zero]), isTrue);
      expect(isLoop(box(0, 0, 200, 0.9)), isFalse);
      expect(isLoop(box(0, 0, 200, 1.1)), isTrue);
    });

    test('(j) an eight is one: its halves do not cancel out', () {
      expect(
        isLoop(const [
          Offset(0, 0),
          Offset(80, 80),
          Offset(80, 0),
          Offset(0, 80),
          Offset(0, 0),
        ]),
        isTrue,
      );
    });

    test('(k) too few points are none', () {
      expect(isLoop(const []), isFalse);
      expect(isLoop(const [Offset(1, 1)]), isFalse);
      expect(isLoop(const [Offset(1, 1), Offset(9, 9)]), isFalse);
      expect(isLoop(List.filled(5, const Offset(3, 3))), isFalse);
    });
  });
}
