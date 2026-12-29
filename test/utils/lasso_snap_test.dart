import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/lasso_fill.dart';
import 'package:epud_image_extractor/utils/lasso_snap.dart';

const _side = 120;

/// A picture from a colour (0xRRGGBB) per pixel.
Uint8List paint(int Function(double x, double y) colour) {
  final out = Uint8List(_side * _side * 4);
  for (var y = 0, p = 0; y < _side; y++) {
    for (var x = 0; x < _side; x++, p += 4) {
      final c = colour(x + 0.5, y + 0.5);
      out[p] = c >> 16;
      out[p + 1] = c >> 8 & 255;
      out[p + 2] = c & 255;
      out[p + 3] = 255;
    }
  }
  return out;
}

double _radius(double x, double y) =>
    math.sqrt(math.pow(x - 60, 2) + math.pow(y - 60, 2));

/// A circle of [radius] in the middle, [off] px away from it here and there.
List<Offset> circle(double radius, {double off = 0}) => [
  for (var d = 0; d < 360; d += 3)
    Offset.fromDirection(
          d * math.pi / 180,
          radius + off * math.sin(3 * d * math.pi / 180 + 1),
        ) +
        const Offset(60, 60),
];

double iou(List<Offset> a, List<Offset> b, [int side = _side]) {
  Set<int> pixels(List<Offset> loop) {
    final f = rasterizeLasso(loop, side, side)!;
    return {
      for (var i = 0; i < f.coverage.length; i++)
        if (f.coverage[i] >= 128)
          (f.top + i ~/ f.width) * side + f.left + i % f.width,
    };
  }

  final p = pixels(a);
  final q = pixels(b);
  return p.intersection(q).length / p.union(q).length;
}

void main() {
  List<Offset> snap(Uint8List picture, List<Offset> loop, double band) =>
      snapLassoToEdges(picture, _side, _side, loop, band: band);

  final pictures = {
    // Skin with a dark line round it: outside the line looks the same.
    'a dark line': paint(
      (x, y) => (_radius(x, y) - 31).abs() < 1.5 ? 0x402820 : 0xF0D0C0,
    ),
    // Equally bright: only the colour changes.
    'two colours': paint((x, y) => _radius(x, y) < 30 ? 0xC86464 : 0x3C8C8C),
  };
  for (final MapEntry(key: name, value: picture) in pictures.entries) {
    for (final off in [3.0, 6.0]) {
      test('(a) $name: a line $off px off is drawn to it', () {
        final truth = circle(30);
        final drawn = circle(30, off: off);
        final snapped = snap(picture, drawn, off + 2);
        final before = iou(drawn, truth);
        final after = iou(snapped, truth);
        expect(after, greaterThan(before + 0.05));
        expect(after, greaterThan(0.9));
      });
    }
  }

  test('(b) where nothing is to be seen the line stays', () {
    final drawn = circle(30, off: 6);
    final snapped = snap(paint((x, y) => 0xF0D0C0), drawn, 8);
    expect(iou(snapped, drawn), greaterThan(0.98));
  });

  test('(c) an edge farther than three times the band is left alone', () {
    final drawn = circle(20);
    final snapped = snap(pictures['two colours']!, drawn, 3);
    expect(iou(snapped, drawn), greaterThan(0.9));
  });

  test('(d) where the drawing began makes no difference', () {
    final drawn = circle(30, off: 6);
    final other = [...drawn.skip(37), ...drawn.take(37)];
    final picture = pictures['a dark line']!;
    expect(
      iou(snap(picture, drawn, 8), snap(picture, other, 8)),
      greaterThan(0.98),
    );
  });

  test('(f) the result is closed where the drawing began', () {
    // The dark line is missing for 38 px from the first point on.
    final picture = paint((x, y) {
      final angle = (math.atan2(y - 60, x - 60) * 180 / math.pi) % 360;
      return _radius(x, y) < 31.5 && _radius(x, y) > 28.5 && angle > 60
          ? 0x402820
          : 0xF0D0C0;
    });
    final snapped = snap(picture, circle(36), 8);
    expect((snapped.first - snapped.last).distance, lessThan(2.5));
  });

  test('(g) a speck beside the line does not draw it away', () {
    final picture = paint(
      (x, y) => (x - 94).abs() < 1 && (y - 60).abs() < 1 ? 0xD0B0A0 : 0xF0D0C0,
    );
    for (final p in snap(picture, circle(30), 8)) {
      expect(_radius(p.dx, p.dy), closeTo(30, 0.6));
    }
  });

  test('(h) edges are as sure as the measured prototype says', () {
    const w = 24, h = 16;
    final picture = Uint8List(w * h * 4);
    for (var y = 0, p = 0; y < h; y++) {
      for (var x = 0; x < w; x++, p += 4) {
        final dark = x >= 9 && x < 15;
        picture[p] = dark ? 110 : 150 + x * 2;
        picture[p + 1] = dark ? 90 : 120 + y * 3;
        picture[p + 2] = dark ? 80 : 100 + x * y % 7;
        picture[p + 3] = 255;
      }
    }
    final edges = lassoEdges(picture, w, h);
    // From OpenCV, which the prototype was made with; it rounds Lab a little.
    const expected = {
      (0, 0): 0.1500,
      (23, 15): 0.0000,
      (3, 8): 0.1277,
      (8, 8): 0.5270,
      (11, 2): 0.7333,
      (12, 8): 0.8500,
      (14, 13): 1.0000,
      (16, 5): 0.2881,
      (20, 0): 0.1167,
      (6, 11): 0.1443,
    };
    for (final MapEntry(key: (x, y), :value) in expected.entries) {
      expect(edges[y * w + x], closeTo(value, 0.005), reason: '($x, $y)');
    }
  });

  test('(i) it does not matter where on the picture the loop lies', () {
    const side = 400;
    List<Offset> at(int dx, int dy) {
      final random = math.Random(3);
      final picture = Uint8List(side * side * 4)
        ..fillRange(0, side * side * 4, 200);
      for (var y = 0; y < 200; y++) {
        for (var x = 0; x < 200; x++) {
          final p = ((y + dy) * side + x + dx) * 4;
          for (var c = 0; c < 3; c++) {
            picture[p + c] = random.nextInt(4) == 0 ? 60 : 200;
          }
        }
      }
      final by = Offset(dx.toDouble(), dy.toDouble());
      final loop = [
        for (var d = 0; d < 360; d += 5)
          Offset.fromDirection(d * math.pi / 180, 70) +
              const Offset(100, 100) +
              by,
      ];
      return [
        for (final p in snapLassoToEdges(picture, side, side, loop, band: 6))
          p - by,
      ];
    }

    final here = at(10, 10);
    for (var d = 14; d < 200; d += 3) {
      final (dx, dy) = (d, 214 - d);
      final there = at(dx, dy);
      expect(there, hasLength(here.length));
      for (final (i, p) in there.indexed) {
        expect((p - here[i]).distance, lessThan(1e-6), reason: '$dx, $dy: $i');
      }
    }
  });

  test('(j) a line is seen whole, though the search ends on it', () {
    // The band ends at 64, where the picture is cut into blocks; the grey line
    // is only a line together with what lies left of there.
    const side = 200;
    final picture = Uint8List(side * side * 4);
    for (var i = 0; i < side * side; i++) {
      final x = i % side;
      picture.fillRange(i * 4, i * 4 + 4, x >= 64 && x < 70 ? 150 : 200);
    }
    final snapped = snapLassoToEdges(picture, side, side, const [
      Offset(71.5, 60),
      Offset(150, 60),
      Offset(150, 140),
      Offset(71.5, 140),
    ], band: 6);
    final left = snapped.where((p) => p.dx < 80 && (p.dy - 100).abs() < 20);
    expect(left, isNotEmpty);
    for (final p in left) {
      expect(p.dx, lessThan(70));
    }
  });

  group('drawn far off', () {
    // A dark line round skin, [radius] away from the middle up to [degrees]
    // round it, and [beyond] from there on; null is no line.
    Uint8List ring(double degrees, double? radius, [double? beyond]) =>
        paint((x, y) {
          final angle = (math.atan2(y - 60, x - 60) * 180 / math.pi) % 360;
          final at = angle < degrees ? radius : beyond;
          return at != null && (_radius(x, y) - at).abs() < 1.5
              ? 0x402820
              : 0xF0D0C0;
        });

    double middle(List<Offset> loop, double from, double to) {
      final far = [
        for (final p in loop)
          if ((p - const Offset(60, 60)).direction * 180 / math.pi % 360
              case final a when a > from && a < to)
            _radius(p.dx, p.dy),
      ];
      return far.reduce((a, b) => a + b) / far.length;
    }

    test('(k) an edge up to three times as far is found', () {
      for (final loop in [circle(41), circle(41).reversed.toList()]) {
        final snapped = snap(ring(360, 30), loop, 4);
        expect(iou(snapped, circle(30)), greaterThan(0.9));
      }
    });

    test('(l) with too little of it on an edge the line stays', () {
      final drawn = circle(41);
      final snapped = snap(ring(240, 30), drawn, 4);
      expect(iou(snapped, drawn), greaterThan(0.98));
    });

    test('(m) with most of it on an edge it is taken', () {
      final snapped = snap(ring(310, 30), circle(41), 4);
      expect(middle(snapped, 60, 250), closeTo(30, 1.5));
    });

    test('(n) a line mostly on an edge is not drawn farther', () {
      final snapped = snap(ring(240, 30, 40), circle(30), 4);
      expect(middle(snapped, 270, 330), closeTo(30, 1));
    });

    test('(o) a line about half on an edge is', () {
      final snapped = snap(ring(195, 30, 40), circle(30), 4);
      expect(middle(snapped, 230, 330), closeTo(40, 1.5));
    });

    test('(r) a loop along the whole border stays there', () {
      final frame = paint((x, y) {
        final edge = [x, y, 120 - x, 120 - y].reduce(math.min);
        return (edge - 11).abs() < 1.5 ? 0x402820 : 0xF0D0C0;
      });
      final snapped = snap(frame, const [
        Offset(1, 1),
        Offset(119, 1),
        Offset(119, 119),
        Offset(1, 119),
      ], 4);
      for (final p in snapped) {
        expect(
          [p.dx, p.dy, 120 - p.dx, 120 - p.dy].reduce(math.min),
          lessThan(3),
        );
      }
    });

    test('(s) also in the blocks of the picture beside the first ones', () {
      // The line lies 16 px inside a frame, across the blocks' ends at 64 and
      // 192.
      const side = 256;
      final frame = const Rect.fromLTRB(56, 56, 200, 200);
      final picture = Uint8List(side * side * 4);
      for (var i = 0; i < side * side; i++) {
        final p = Offset(i % side + 0.5, i ~/ side + 0.5);
        final dark =
            frame.inflate(1.5).contains(p) && !frame.deflate(1.5).contains(p);
        picture.fillRange(i * 4, i * 4 + 4, dark ? 40 : 220);
      }
      final snapped = snapLassoToEdges(picture, side, side, const [
        Offset(72, 72),
        Offset(184, 72),
        Offset(184, 184),
        Offset(72, 184),
      ], band: 6);
      final xs = snapped.map((p) => p.dx);
      final ys = snapped.map((p) => p.dy);
      expect(xs.reduce(math.min), closeTo(56, 2));
      expect(xs.reduce(math.max), closeTo(200, 2));
      expect(ys.reduce(math.min), closeTo(56, 2));
      expect(ys.reduce(math.max), closeTo(200, 2));
    });

    List<Offset> oval(double rx, double ry) => [
      for (var d = 0; d < 360; d += 5)
        Offset(
          60 + rx * math.cos(d * math.pi / 180),
          60 + ry * math.sin(d * math.pi / 180),
        ),
    ];

    for (final (rx, ry) in [(11.0, 40.0), (40.0, 11.0), (10.0, 10.0)]) {
      test(
        '(t) a loop of $rx x $ry over one edge does not fall flat on it',
        () {
          final halves = paint(
            (x, y) => (rx < ry ? x : y) < 60 ? 0x402820 : 0xF0D0C0,
          );
          final drawn = oval(rx, ry);
          for (final loop in [drawn, drawn.reversed.toList()]) {
            expect(iou(snap(halves, loop, 4), drawn), greaterThan(0.8));
          }
        },
      );
    }

    /// A dark [thing] on a light picture.
    Uint8List showing(Rect thing, int width, int height) {
      final out = Uint8List(width * height * 4);
      for (var i = 0; i < width * height; i++) {
        final p = Offset(i % width + 0.5, i ~/ width + 0.5);
        out.fillRange(i * 4, i * 4 + 4, thing.contains(p) ? 90 : 240);
      }
      return out;
    }

    for (final (w, h) in [(60.0, 42.0), (85.0, 28.0), (100.0, 16.0)]) {
      test('(u) a box of $w x $h is found from 25 px outside', () {
        const side = 200;
        const middle = Offset(100, 100);
        final box = Rect.fromCenter(center: middle, width: w, height: h);
        final picture = showing(box, side, side);
        for (final (turn, rounded) in [
          for (var i = 0; i < 6; i++) ...[(i, 1.0), (i, 0.5)],
        ]) {
          double bent(double v) => v.sign * math.pow(v.abs(), rounded);
          // Unevenly far, as a finger goes.
          final loop = [
            for (var d = 0; d < 360; d += 3)
              () {
                final a = d * math.pi / 180;
                final uneven =
                    1 +
                    0.12 * math.sin(2 * a + turn) +
                    0.08 * math.sin(3 * a + turn);
                return middle +
                    Offset(
                      (w / 2 + 25 * uneven) * bent(math.cos(a)),
                      (h / 2 + 25 * uneven) * bent(math.sin(a)),
                    );
              }(),
          ];
          final snapped = snapLassoToEdges(picture, side, side, loop, band: 16);
          final corners = [
            box.topLeft,
            box.topRight,
            box.bottomRight,
            box.bottomLeft,
          ];
          expect(
            iou(snapped, corners, side),
            greaterThan(0.8),
            reason: '$turn, $rounded',
          );
        }
      });
    }

    test('(v) a long loop does not fall flat on an edge for a part of it', () {
      const width = 200, height = 900;
      final picture = showing(
        const Rect.fromLTRB(98, 0, 102, 900),
        width,
        height,
      );
      final loop = [
        for (var i = 0; i < 80; i++)
          Offset(
            105 +
                38.5 *
                    math.cos(i * math.pi / 40) *
                    (1 + 0.05 * math.sin(i * math.pi / 13)),
            450 + 385 * math.sin(i * math.pi / 40),
          ),
      ];
      final snapped = snapLassoToEdges(
        picture,
        width,
        height,
        loop,
        band: 12.8,
      );
      expect(iou(snapped, loop, height), greaterThan(0.8));
    });

    test('(p) what follows the border does not count', () {
      // A thing cut off by the left border, drawn 10 px too large.
      final picture = paint((x, y) {
        final inside = x < 40 && y > 30 && y < 90;
        final within = x < 37 && y > 33 && y < 87;
        return inside && !within ? 0x402820 : 0xF0D0C0;
      });
      final snapped = snap(picture, const [
        Offset(0, 20),
        Offset(50, 20),
        Offset(50, 100),
        Offset(0, 100),
      ], 4);
      final right = snapped.where((p) => p.dx > 20 && (p.dy - 60).abs() < 15);
      expect(right, isNotEmpty);
      for (final p in right) {
        expect(p.dx, closeTo(39, 2));
      }
    });
  });

  test('(e) a loop along the border, and a tiny one, are fine', () {
    final picture = pictures['two colours']!;
    const s = _side * 1.0;
    final all = snap(picture, const [
      Offset(0, 0),
      Offset(s, 0),
      Offset(s, s),
      Offset(0, s),
    ], 5);
    expect(all, hasLength(greaterThan(400)));
    final tiny = snap(picture, const [
      Offset(10, 10),
      Offset(12, 10),
      Offset(12, 12),
    ], 3);
    expect(tiny, isNotEmpty);
    expect(tiny.every((p) => p.isFinite), isTrue);
  });
}
