import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/lasso_fill.dart';
import 'package:epud_image_extractor/utils/mask_outline.dart';

/// A mask from rows of '#' (in) and '.' (out).
Uint8List mask(List<String> rows) => Uint8List.fromList([
  for (final row in rows)
    for (final c in row.split('')) c == '#' ? 1 : 0,
]);

/// The pixels whose middle is inside the outlines of [rows].
List<String> again(List<String> rows) {
  final w = rows.first.length;
  final lines = maskOutlines(mask(rows), w, rows.length);
  return [
    for (var y = 0; y < rows.length; y++)
      [
        for (var x = 0; x < w; x++)
          lines.isNotEmpty && lassoContains(lines, Offset(x + 0.5, y + 0.5))
              ? '#'
              : '.',
      ].join(),
  ];
}

double signedArea(List<Offset> line) {
  var sum = 0.0;
  for (var i = 0; i < line.length; i++) {
    final a = line[i];
    final b = line[(i + 1) % line.length];
    sum += a.dx * b.dy - b.dx * a.dy;
  }
  return sum / 2;
}

void main() {
  test('(a) nothing has no outline', () {
    expect(maskOutlines(mask(['...', '...']), 3, 2), isEmpty);
  });

  test('(b) the whole picture is its border, corners included', () {
    final line = maskOutlines(mask(['###', '###']), 3, 2).single;
    expect(line, containsAll(const [Offset(0, 0), Offset(3, 0), Offset(3, 2)]));
    expect(line, contains(const Offset(0, 2)));
    expect(signedArea(line).abs(), closeTo(6, 1e-9));
    expect(line.length, lessThan(6), reason: 'none along a straight stretch');
  });

  test('(c) a part at the border goes right up to it', () {
    const rows = ['...###', '...###', '......', '......', '###...', '###...'];
    for (final r in [rows, rows.reversed.toList()]) {
      final points = maskOutlines(mask(r), 6, 6).expand((l) => l).toList();
      for (final v in points.expand((p) => [p.dx, p.dy])) {
        if (v < 0.5) expect(v, 0);
        if (v > 5.5) expect(v, 6);
      }
      expect(points.map((p) => p.dx), containsAll([0, 6]));
      expect(points.map((p) => p.dy), containsAll([0, 6]));
    }
  });

  test('(d) filled again it is the same, but for its sharp corners', () {
    const rows = [
      '..........',
      '..#####...',
      '..#######.',
      '..#######.',
      '..#######.',
      '....#####.',
      '....#####.',
      '..........',
    ];
    expect(again(rows), rows);
  });

  test('(e) a hole stays one: its line goes the other way round', () {
    const rows = [
      '###########',
      '###########',
      '###########',
      '###.....###',
      '###.....###',
      '###.....###',
      '###.....###',
      '###########',
      '###########',
      '###########',
    ];
    final lines = maskOutlines(mask(rows), 11, 10);
    expect(lines, hasLength(2));
    expect(signedArea(lines[0]) * signedArea(lines[1]), lessThan(0));
    expect(again(rows)[4], '###.....###');
  });

  test('(f) parts that touch at a corner do not cross', () {
    const rows = ['###...', '###...', '###...', '...###', '...###', '...###'];
    for (final r in [rows, rows.reversed.toList()]) {
      final lines = maskOutlines(mask(r), 6, 6);
      final signs = lines.map((l) => signedArea(l).sign).toSet();
      expect(signs, hasLength(1), reason: 'no part is turned over');
      expect(again(r), r);
    }
  });

  test('(g) the edge is smooth: a slope has no steps', () {
    const side = 40;
    for (final flat in [true, false]) {
      final slope = Uint8List(side * side);
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          if (x + 2 * y < 60) slope[flat ? y * side + x : x * side + y] = 1;
        }
      }
      final line = maskOutlines(slope, side, side).single;
      for (final p in line) {
        final (x, y) = flat ? (p.dx, p.dy) : (p.dy, p.dx);
        if (x < 4 || y < 12) continue;
        final off = (x - 0.5 + 2 * (y - 0.5) - 59.5).abs() / math.sqrt(5);
        expect(off, lessThan(0.12), reason: '$p');
      }
    }
  });

  test('(h) one pixel alone is lost in the smoothing', () {
    expect(maskOutlines(mask(['...', '.#.', '...']), 3, 3), isEmpty);
  });

  test('(i) a random mask filled again is itself after the smoothing', () {
    const w = 60, h = 41;
    final random = math.Random(5);
    final m = Uint8List.fromList([
      for (var i = 0; i < w * h; i++) random.nextInt(2),
    ]);
    int at(int x, int y) =>
        m[y.clamp(0, h - 1).toInt() * w + x.clamp(0, w - 1).toInt()];
    final lines = maskOutlines(m, w, h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var sum = 0;
        for (final (dx, dy, k) in const [
          (-1, -1, 1), (0, -1, 2), (1, -1, 1), //
          (-1, 0, 2), (0, 0, 4), (1, 0, 2),
          (-1, 1, 1), (0, 1, 2), (1, 1, 1),
        ]) {
          sum += k * at(x + dx, y + dy);
        }
        if (sum == 8) continue;
        expect(
          lassoContains(lines, Offset(x + 0.5, y + 0.5)),
          sum > 8,
          reason: '$x, $y',
        );
      }
    }
    expect(maskOutlines(m, w, h), lines, reason: 'the same each time');
  });
}
