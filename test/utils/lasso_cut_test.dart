import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/lasso_cut.dart';
import 'package:epud_image_extractor/utils/lasso_fill.dart';
import 'package:epud_image_extractor/utils/lasso_snap.dart';

/// The pictures are this large, shown at half the size: 15 px on screen are 30.
const side = 740;
const reach = 30.0;

const skin = [220, 120, 90];
const ink = [30, 20, 20];
const paper = [235, 235, 225];
const sky = [120, 160, 210];

typedef Inside = bool Function(double x, double y);

Uint8List picture(List<int> Function(double x, double y) colour) {
  final out = Uint8List(side * side * 4);
  for (var y = 0, i = 0; y < side; y++) {
    for (var x = 0; x < side; x++, i += 4) {
      out.setRange(i, i + 3, colour(x + 0.5, y + 0.5));
      out[i + 3] = 255;
    }
  }
  return out;
}

double fromMiddle(double x, double y) =>
    math.sqrt(math.pow(x - side / 2, 2) + math.pow(y - side / 2, 2));

/// A line round the middle, [radius] away and [wobble] off to both sides.
List<Offset> round(double radius, {double wobble = 5}) => [
  for (var i = 0; i < 240; i++)
    const Offset(side / 2, side / 2) +
        Offset.fromDirection(
          i * math.pi / 120,
          radius + wobble * math.sin(i * math.pi / 24),
        ),
];

/// How well what [has] says for each pixel's middle agrees with [truth].
double overlap(Inside has, Inside truth) {
  var both = 0, any = 0;
  for (var y = 0.5; y < side; y++) {
    for (var x = 0.5; x < side; x++) {
      final (a, b) = (has(x, y), truth(x, y));
      if (a && b) both++;
      if (a || b) any++;
    }
  }
  return both / any;
}

Inside inMask(LassoInside found) => (x, y) {
  final (:mask, :width, :height, :part) = found;
  if (!part.contains(Offset(x, y))) return false;
  final column = (x - part.left) * width ~/ part.width;
  final row = (y - part.top) * height ~/ part.height;
  return mask[row * width + column] == 1;
};

Inside inLoop(List<Offset> loop) {
  final fill = rasterizeLasso([loop], side, side)!;
  return (x, y) {
    final column = x.floor() - fill.left;
    final row = y.floor() - fill.top;
    if (column < 0 || row < 0) return false;
    if (column >= fill.width || row >= fill.height) return false;
    return fill.coverage[row * fill.width + column] >= 128;
  };
}

void main() {
  LassoInside? refine(Uint8List rgba, List<Offset> loop, {double by = reach}) =>
      refineLassoInside(rgba, side, side, loop, reach: by);

  group('a disc with a dark border before two colours', () {
    bool disc(double x, double y) => fromMiddle(x, y) < 120;
    final page = picture(
      (x, y) => switch (fromMiddle(x, y)) {
        < 116 => skin,
        < 120 => ink,
        _ => x < side / 2 ? paper : sky,
      },
    );

    for (final (name, loop, least) in [
      ('(a) a finger 12 px on screen too far out', round(144), 0.95),
      (
        '(b) one that strays over the border and back',
        round(120, wobble: 22),
        0.95,
      ),
      ('(c) a finger 12 px on screen into it', round(96), 0.9),
    ]) {
      test(name, () {
        expect(overlap(inMask(refine(page, loop)!), disc), greaterThan(least));
        final snapped = snapLassoToEdges(page, side, side, loop, band: 10);
        expect(overlap(inLoop(snapped), disc), lessThan(0.9));
      });
    }

    test('(d) the same each time', () {
      final loop = round(120, wobble: 22);
      expect(refine(page, loop)!.mask, refine(page, loop)!.mask);
    });

    test('(e) too much work gives nothing', () {
      LassoInside? within(int work) => refineLassoInside(
        page,
        side,
        side,
        round(144),
        reach: reach,
        maxWork: work,
      );
      expect(within(1000), isNull);
      expect(within(1000000), isNotNull);
    });

    test('(f) nothing to tell apart gives nothing', () {
      const all = [
        Offset(0, 0),
        Offset(side + 0.0, 0),
        Offset(side + 0.0, side + 0.0),
        Offset(0, side + 0.0),
      ];
      expect(refine(page, all), isNull);
      expect(refine(page, round(0.1, wobble: 0)), isNull);
      expect(refine(page, round(144), by: 0), isNull);
      expect(
        refine(page, [for (final p in all) p - const Offset(2000, 0)]),
        isNull,
      );
    });

    test('(g) a part of its colour that is apart stays out', () {
      // A dot of the disc's colour in the line's reach, away from the disc.
      final spot = picture((x, y) {
        if ((x - 370).abs() < 5 && (y - 212).abs() < 5) return skin;
        return fromMiddle(x, y) < 120 ? skin : paper;
      });
      final found = inMask(refine(spot, round(144))!);
      expect(found(370, 212), isFalse);
      expect(found(370, 270), isTrue);
    });

    test('(h) enlarged, it looks at less, and finer', () {
      const large = 2 * side;
      final rgba = Uint8List(large * large * 4);
      for (var y = 0, i = 0; y < large; y++) {
        for (var x = 0; x < large; x++, i += 4) {
          final d = math.sqrt(math.pow(x - 370, 2) + math.pow(y - 370, 2));
          rgba.setRange(i, i + 3, d < 120 ? skin : paper);
        }
      }
      final loop = round(134);
      final fit = refineLassoInside(rgba, large, large, loop, reach: 60)!;
      expect(fit.part, Rect.fromLTRB(0, 0, large + 0.0, large + 0.0));
      expect((fit.width, fit.height), (768, 768));
      final near = refineLassoInside(rgba, large, large, loop, reach: 22)!;
      expect(near.part.width, 768);
      expect(near.width, 768);
      expect(near.part.contains(const Offset(370, 370)), isTrue);
      expect(overlap(inMask(near), disc), greaterThan(0.97));
    });
  });

  test('(i) a bent thing: the notch stays out', () {
    bool u(double x, double y) =>
        x > 220 &&
        x < 520 &&
        y > 220 &&
        y < 520 &&
        !(x > 320 && x < 420 && y < 420);
    final page = picture((x, y) => u(x, y) ? skin : paper);
    // Well off outside, and through the notch's middle inside.
    const loop = [
      Offset(198, 200),
      Offset(340, 196),
      Offset(345, 398),
      Offset(396, 402),
      Offset(400, 200),
      Offset(544, 198),
      Offset(540, 542),
      Offset(200, 540),
    ];
    expect(overlap(inMask(refine(page, loop)!), u), greaterThan(0.95));
  });

  test('(l) many colours, and noise, on both sides', () {
    const inner = [
      skin,
      ink,
      [90, 200, 80],
      [250, 230, 60],
    ];
    const outer = [
      paper,
      sky,
      [150, 40, 160],
      [110, 110, 110],
    ];
    final random = math.Random(2);
    bool disc(double x, double y) => fromMiddle(x, y) < 120;
    final page = picture((x, y) {
      final colours = disc(x, y) ? inner : outer;
      final colour = colours[(x ~/ 40 + 3 * (y ~/ 40)) % 4];
      return [
        for (final c in colour) (c + random.nextInt(61) - 30).clamp(0, 255),
      ];
    });
    expect(overlap(inMask(refine(page, round(140))!), disc), greaterThan(0.95));
  });

  test('(o) the border found is the cheapest there is, each time', () {
    // Every border on 4 x 3 pixels is tried.
    const w = 4, h = 3, n = w * h;
    final random = math.Random(7);
    for (var picture = 0; picture < 60; picture++) {
      final beside = Int32List(n * 8)..fillRange(0, n * 8, -1);
      final bonds = Float64List(n * 8);
      final pairs = <(int, int, double)>[];
      for (var v = 0; v < n; v++) {
        for (var way = 4; way < 8; way++) {
          final x = v % w + GridCut.dx[way];
          final y = v ~/ w + GridCut.dy[way];
          if (x < 0 || x >= w || y >= h) continue;
          final u = y * w + x;
          final bond = random.nextInt(4) == 0 ? 0.0 : random.nextDouble() * 9;
          beside[v * 8 + way] = u;
          beside[u * 8 + 7 - way] = v;
          bonds[v * 8 + way] = bonds[u * 8 + 7 - way] = bond;
          pairs.add((v, u, bond));
        }
      }
      final cut = GridCut(beside, bonds, 1000000);
      for (var round = 0; round < 3; round++) {
        final leaning = Float64List.fromList([
          for (var v = 0; v < n; v++) random.nextDouble() * 40 - 20,
        ]);
        double cost(bool Function(int) inside) {
          var sum = 0.0;
          for (var v = 0; v < n; v++) {
            if (inside(v) != leaning[v] > 0) sum += leaning[v].abs();
          }
          for (final (v, u, bond) in pairs) {
            if (inside(v) != inside(u)) sum += bond;
          }
          return sum;
        }

        expect(cut.run(leaning), isTrue);
        var least = double.infinity;
        for (var all = 0; all < 1 << n; all++) {
          least = math.min(least, cost((v) => all >> v & 1 == 1));
        }
        expect(cost(cut.isInside), closeTo(least, 1e-6));
      }
    }
  });

  test('(m) a slim loop keeps its middle', () {
    final page = picture((x, y) => sky);
    const slim = [
      Offset(300, 364),
      Offset(440, 364),
      Offset(440, 376),
      Offset(300, 376),
    ];
    final found = inMask(refine(page, slim)!);
    for (var x = 310.0; x < 430; x += 10) {
      expect(found(x, 370), isTrue, reason: '$x');
    }
  });

  test('(n) enlarged, it looks where the loop is', () {
    const large = 2 * side;
    final rgba = Uint8List(large * large * 4);
    final loop = [
      for (final p in round(60)) p + const Offset(large - side + 280, 150),
    ];
    final part = refineLassoInside(rgba, large, large, loop, reach: 22)!.part;
    for (final p in loop) {
      expect(part.contains(p), isTrue, reason: '$p in $part');
    }
    expect(part.right, large);
  });

  test('(j) a hole deep inside is kept: the line goes round it', () {
    final page = picture((x, y) {
      final d = fromMiddle(x, y);
      return d < 160 && d > 60 ? skin : paper;
    });
    final found = inMask(refine(page, round(184))!);
    expect(found(side / 2, side / 2), isTrue);
    expect(overlap(found, (x, y) => fromMiddle(x, y) < 160), greaterThan(0.95));
  });

  test('(k) with one colour all over it draws in, not to nothing', () {
    final page = picture((x, y) => sky);
    final loop = round(100);
    final found = inMask(refine(page, loop)!);
    final drawn = inLoop(loop);
    var kept = 0, all = 0, beyond = 0;
    for (var y = 0.5; y < side; y++) {
      for (var x = 0.5; x < side; x++) {
        if (drawn(x, y)) all++;
        if (!found(x, y)) continue;
        drawn(x, y) ? kept++ : beyond++;
      }
    }
    expect(kept / all, inInclusiveRange(0.35, 1));
    expect(beyond / all, lessThan(0.02));
  });
}
