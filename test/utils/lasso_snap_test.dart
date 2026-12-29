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
    final f = rasterizeLasso(loop, _side, _side)!;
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
