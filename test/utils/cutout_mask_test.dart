import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/confidence_mask.dart';
import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/lasso_region.dart';
import 'package:epud_image_extractor/utils/cutout_mask.dart';

/// A mask from rows of digits: 0 is confidence 0, 9 is 1.
ConfidenceMask maskOf(List<String> rows) => ConfidenceMask(
  rows.first.length,
  rows.length,
  Uint8List.fromList([
    for (final row in rows)
      for (final c in row.split('')) (int.parse(c) * 255 / 9).round(),
  ]),
);

/// The kept pixels as rows of # and .
List<String> shown(CutoutShape s) => [
  for (var y = 0; y < s.height; y++)
    [for (var x = 0; x < s.width; x++) s.alpha[y * s.width + x] > 0 ? '#' : '.']
        .join(),
];

/// A seed in the middle of pixel ([x], [y]).
SelectionPoint at(ConfidenceMask m, int x, int y) =>
    SelectionPoint.include((x + 0.5) / m.width, (y + 0.5) / m.height);

void main() {
  CutoutShape? clean(
    ConfidenceMask m,
    List<SelectionPoint> seeds, {
    double cut = 0.4,
    double halfWidth = 0.1,
  }) => cleanAlphaMask(m, cut: cut, halfWidth: halfWidth, seeds: seeds);

  final two = maskOf(['99000', '99009', '00009']);

  test('(a) only the region under the seed is kept', () {
    expect(shown(clean(two, [at(two, 0, 0)])!), ['##...', '##...', '.....']);
    expect(shown(clean(two, [at(two, 4, 2)])!), ['.....', '....#', '....#']);
  });

  test('(b) two seeds keep both regions, a seed off them is ignored', () {
    final s = clean(two, [at(two, 0, 0), at(two, 4, 1), at(two, 2, 2)])!;
    expect(shown(s), ['##...', '##..#', '....#']);
  });

  test('(c) no seed on the object gives nothing', () {
    expect(clean(two, [at(two, 2, 2)]), isNull);
    expect(clean(two, const [SelectionPoint.include(1.5, 0.5)]), isNull);
  });

  test('(d) the bounds enclose the kept pixels, end exclusive', () {
    final s = clean(two, [at(two, 4, 2)])!;
    expect([s.left, s.top, s.right, s.bottom], [4, 1, 5, 3]);
  });

  test('(e) a higher cut keeps less, and the edge stays soft', () {
    final m = maskOf(['95430']);
    final low = clean(m, [at(m, 0, 0)], cut: 0.3)!;
    final high = clean(m, [at(m, 0, 0)], cut: 0.6)!;
    expect(shown(low), ['####.']);
    expect(shown(high), ['##...']);
    expect(low.alpha[0], 255);
    expect(low.alpha[3], inInclusiveRange(1, 254));
  });

  test('(f) regions that touch only at a corner are separate', () {
    final m = maskOf(['90', '09']);
    expect(shown(clean(m, [at(m, 0, 0)])!), ['#.', '..']);
  });

  test('(g) a row end does not run into the next row', () {
    final m = maskOf(['009', '900', '000']);
    expect(shown(clean(m, [at(m, 2, 0)])!), ['..#', '...', '...']);
  });

  test('(h) bends are followed up and down', () {
    final m = maskOf(['90909', '90909', '99999', '00009']);
    expect(shown(clean(m, [at(m, 0, 0)])!), [
      '#.#.#',
      '#.#.#',
      '#####',
      '....#',
    ]);
  });

  test('(i) confidence 0 is never kept, confidence 1 is always opaque', () {
    final m = maskOf(['90']);
    final all = clean(m, [at(m, 0, 0)], cut: 0, halfWidth: 0.15)!;
    expect(all.alpha, [255, 0]);
    final least = clean(m, [at(m, 0, 0)], cut: 0.99, halfWidth: 0.15)!;
    expect(least.alpha, [255, 0]);
  });

  test('(j) the last row and column can be a seed', () {
    final m = maskOf(['99', '99']);
    expect(clean(m, const [SelectionPoint.include(1, 1)]), isNotNull);
  });

  group('applyLassoRegions', () {
    test('(k) inverted keeps what was left out, with its own box', () {
      final m = maskOf(['99999', '93000', '99999']);
      final shape = clean(m, [at(m, 0, 0)], cut: 0.3)!;
      final turned = applyLassoRegions(shape, inverted: true)!;
      expect(shown(turned), ['.....', '.####', '.....']);
      for (var i = 0; i < 15; i++) {
        final rest = 255 - shape.alpha[i];
        expect(turned.alpha[i], rest < 13 ? 0 : rest, reason: 'pixel $i');
      }
      expect(
        (turned.left, turned.top, turned.right, turned.bottom),
        (1, 1, 5, 2),
      );
    });

    test('(n) the box holds every row, not only the last', () {
      final m = maskOf(['900', '999', '099']);
      final turned = applyLassoRegions(
        clean(m, [at(m, 0, 0)])!,
        inverted: true,
      )!;
      expect(shown(turned), ['.##', '...', '#..']);
      expect((turned.left, turned.right), (0, 3));
      expect((turned.top, turned.bottom), (0, 3));
    });

    test('(o) what is left of an all but opaque pixel is dropped', () {
      // Cut at 0.4 with half a width of 0.1, 0.482 is 91 % opaque, 0.498 99 %.
      final m = ConfidenceMask(3, 1, Uint8List.fromList([255, 123, 127]));
      final shape = clean(m, [at(m, 0, 0)])!;
      expect(shape.alpha[2], inInclusiveRange(243, 254));
      final turned = applyLassoRegions(shape, inverted: true)!;
      expect(shown(turned), ['.#.']);
    });

    /// Pixels [l] to [r] and [t] to [b] of a 4 x 2 mask.
    LassoRegion part(PointMode mode, double l, double t, double r, double b) =>
        LassoRegion.of(mode, [
          Offset(l / 4, t / 2),
          Offset(r / 4, t / 2),
          Offset(r / 4, b / 2),
          Offset(l / 4, b / 2),
        ]);

    CutoutShape left() {
      final m = maskOf(['9900', '9900']);
      return clean(m, [at(m, 0, 0)])!;
    }

    test('(p) regions add and take away, in order', () {
      final add = part(PointMode.include, 1, 0, 4, 1);
      final away = part(PointMode.exclude, 0, 0, 3, 1);
      final one = applyLassoRegions(
        left(),
        regions: [add, away],
        inverted: false,
      )!;
      expect(shown(one), ['...#', '##..']);
      expect((one.left, one.top, one.right, one.bottom), (0, 0, 4, 2));
      final other = applyLassoRegions(
        left(),
        regions: [away, add],
        inverted: false,
      )!;
      expect(shown(other), ['.###', '##..']);
    });

    test('(q) they are applied before inverting', () {
      final turned = applyLassoRegions(
        left(),
        regions: [part(PointMode.exclude, 0, 0, 1, 2)],
        inverted: true,
      )!;
      expect(shown(turned), ['#.##', '#.##']);
    });

    test('(r) the edge of a region is soft', () {
      final half = applyLassoRegions(
        left(),
        regions: [
          part(PointMode.exclude, 0, 0, 0.5, 1),
          part(PointMode.include, 2, 0, 2.5, 1),
          part(PointMode.include, 1, 0, 1.5, 1),
        ],
        inverted: false,
      )!;
      expect(half.alpha.take(4), [127, 255, 128, 0]);
    });

    test('(s) the box shrinks; with nothing left there is no shape', () {
      final away = part(PointMode.exclude, 0, 0, 1, 2);
      final s = left();
      final rest = applyLassoRegions(s, regions: [away], inverted: false)!;
      expect((rest.left, rest.right), (1, 2));
      expect(shown(s), ['##..', '##..'], reason: 'the first shape');
      final all = part(PointMode.exclude, 0, 0, 4, 2);
      expect(applyLassoRegions(s, regions: [all], inverted: false), isNull);
    });

    test('(x) a region of several parts changes them all', () {
      final parts = LassoRegion.outlined(PointMode.include, [
        part(PointMode.include, 2, 0, 3, 1).lines.single,
        part(PointMode.include, 3, 1, 4, 2).lines.single,
      ]);
      final s = applyLassoRegions(left(), regions: [parts], inverted: false)!;
      expect(shown(s), ['###.', '##.#']);
    });

    group('leftovers', () {
      const side = 1000;

      /// The object is a square from 200 to 800, and a line 2 px wide below.
      CutoutShape square() {
        final alpha = Uint8List(side * side);
        for (var y = 200; y < 802; y++) {
          for (var x = 200; x < 800; x++) {
            alpha[y * side + x] = 255;
          }
        }
        for (var x = 200; x < 800; x++) {
          alpha[900 * side + x] = alpha[901 * side + x] = 255;
        }
        return CutoutShape(
          width: side,
          height: side,
          alpha: alpha,
          left: 200,
          top: 200,
          right: 800,
          bottom: 902,
        );
      }

      /// Pixels [l] to [r] and [t] to [b].
      LassoRegion region(PointMode mode, int l, int t, int r, int b) =>
          LassoRegion.of(mode, [
            Offset(l / side, t / side),
            Offset(r / side, t / side),
            Offset(r / side, b / side),
            Offset(l / side, b / side),
          ]);

      int Function(int x, int y) apply(
        LassoRegion region, {
        bool inverted = false,
      }) {
        final s = applyLassoRegions(
          square(),
          regions: [region],
          inverted: inverted,
        )!;
        return (x, y) => s.alpha[y * side + x];
      }

      test('(t) a thin edge left along what is taken away goes too', () {
        // The object ends at 802: 2 px are left below.
        final at = apply(region(PointMode.exclude, 500, 600, 900, 800));
        expect([at(502, 800), at(650, 801), at(799, 800)], [0, 0, 0]);
        expect([at(498, 801), at(400, 801)], [255, 255], reason: 'the body');
        expect([at(499, 700), at(700, 599)], [255, 255], reason: 'the edge');
        expect(at(700, 900), 255, reason: 'a thin line elsewhere');
      });

      test('(u) a wider rest stays', () {
        final at = apply(region(PointMode.exclude, 500, 600, 900, 796));
        expect([at(650, 796), at(650, 801), at(799, 801)], [255, 255, 255]);
      });

      test('(y) a thin line a little way off stays', () {
        final at = apply(region(PointMode.exclude, 500, 600, 900, 895));
        expect([at(700, 900), at(700, 901)], [255, 255]);
      });

      test('(v) a thin gap beside what is added is closed', () {
        final at = apply(region(PointMode.include, 802, 300, 900, 500));
        expect([at(800, 302), at(801, 400)], [255, 255]);
        expect([at(801, 298), at(801, 502)], [0, 0]);
        expect([at(901, 400), at(850, 299)], [0, 0]);
        final wide = apply(region(PointMode.include, 806, 300, 900, 500));
        expect([wide(800, 400), wide(805, 400)], [0, 0]);
      });

      test('(w) inverted, it is the same the other way round', () {
        final away = region(PointMode.exclude, 500, 600, 900, 800);
        final at = apply(away);
        final turned = apply(away, inverted: true);
        for (final (x, y) in [(650, 801), (498, 801), (499, 700), (700, 700)]) {
          expect(turned(x, y), 255 - at(x, y), reason: '$x, $y');
        }
      });

      test('(x) a strip left at the picture\'s border goes too', () {
        final alpha = Uint8List(side * side)..fillRange(0, side * side, 255);
        final whole = CutoutShape(
          width: side,
          height: side,
          alpha: alpha,
          left: 0,
          top: 0,
          right: side,
          bottom: side,
        );
        final s = applyLassoRegions(
          whole,
          regions: [region(PointMode.exclude, 2, 100, 400, 998)],
          inverted: false,
        )!;
        expect(s.alpha[500 * side], 0);
        expect(s.alpha[999 * side + 200], 0);
        expect(s.alpha[50 * side], 255);
        expect(s.alpha[999 * side + 500], 255);
      });
    });

    test('(l) not inverted, the shape stays as it is', () {
      final m = maskOf(['90']);
      final shape = clean(m, [at(m, 0, 0)])!;
      final same = applyLassoRegions(shape, inverted: false)!;
      expect(same.alpha, shape.alpha);
      expect((same.left, same.right), (0, 1));
    });

    test('(m) when everything was kept, inverting leaves nothing', () {
      final m = maskOf(['99', '99']);
      final shape = clean(m, [at(m, 0, 0)])!;
      expect(applyLassoRegions(shape, inverted: true), isNull);
    });
  });
}
