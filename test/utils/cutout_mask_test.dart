import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/confidence_mask.dart';
import 'package:epud_image_extractor/models/cutout_selection.dart';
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
}
