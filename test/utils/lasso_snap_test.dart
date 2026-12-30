import 'dart:math' as math;
import 'dart:typed_data';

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

double iou(List<Offset> a, List<Offset> b) {
  Set<int> pixels(List<Offset> loop) {
    final f = rasterizeLasso([loop], _side, _side)!;
    return {
      for (var i = 0; i < f.coverage.length; i++)
        if (f.coverage[i] >= 128)
          (f.top + i ~/ f.width) * _side + f.left + i % f.width,
    };
  }

  final p = pixels(a);
  final q = pixels(b);
  return p.intersection(q).length / p.union(q).length;
}

/// An upright box [wide] px wide with its middle at [x], a point every 2 px.
List<Offset> box(double wide, {double x = 60}) => [
  for (var y = 20.0; y < 100; y += 2) Offset(x + wide / 2, y),
  for (var d = wide / 2; d > -wide / 2; d -= 2) Offset(x + d, 100),
  for (var y = 100.0; y > 20; y -= 2) Offset(x - wide / 2, y),
  for (var d = -wide / 2; d < wide / 2; d += 2) Offset(x + d, 20),
];

double area(List<Offset> loop) {
  var sum = 0.0;
  for (final (i, p) in loop.indexed) {
    final q = loop[(i + 1) % loop.length];
    sum += p.dx * q.dy - q.dx * p.dy;
  }
  return sum.abs() / 2;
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

  test('(c) an edge farther than the band is left alone', () {
    final drawn = circle(20);
    final snapped = snap(pictures['two colours']!, drawn, 4);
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

  final upright = {
    'a dark line': paint((x, y) => (x - 60).abs() < 1.5 ? 0x402820 : 0xF0D0C0),
    'two colours': paint((x, y) => x < 60 ? 0xC86464 : 0x3C8C8C),
  };
  for (final MapEntry(key: name, value: picture) in upright.entries) {
    test('(k) $name: a slim loop over it does not fall flat', () {
      for (final wide in [6.0, 8.0, 10.0, 14.0, 20.0]) {
        for (final off in [-0.25, 0.0, 0.25]) {
          final drawn = box(wide, x: 60 + off * wide);
          for (final loop in [drawn, drawn.reversed.toList()]) {
            expect(
              area(snap(picture, loop, 12)) / area(loop),
              greaterThan(0.3),
              reason: '$wide px wide, $off off',
            );
          }
        }
      }
    });
  }

  test('(l) a slim loop round a slim thing is still drawn to it', () {
    final bar = paint(
      (x, y) => (x - 60).abs() < 7 && y > 26 && y < 94 ? 0xC86464 : 0x3C8C8C,
    );
    final snapped = snap(bar, box(26), 8);
    for (final p in snapped.where((p) => (p.dy - 60).abs() < 20)) {
      expect((p.dx - 60).abs(), closeTo(7, 2));
    }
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
