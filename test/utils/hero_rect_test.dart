import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/hero_rect.dart';

void main() {
  group('containFitRect', () {
    test('a portrait picture fills the width, centred vertically', () {
      expect(
        containFitRect(
          const Size(300, 400),
          const Rect.fromLTWH(0, 0, 384, 600),
        ),
        const Rect.fromLTWH(0, 44, 384, 512),
      );
    });

    test('a landscape picture fills the width, centred vertically', () {
      expect(
        containFitRect(
          const Size(400, 300),
          const Rect.fromLTWH(0, 0, 384, 600),
        ),
        const Rect.fromLTWH(0, 156, 384, 288),
      );
    });
  });

  group('coverSourceRect', () {
    test('a portrait picture into a square crops top and bottom', () {
      expect(
        coverSourceRect(const Size(300, 400), const Size(100, 100)),
        const Rect.fromLTWH(0, 50, 300, 300),
      );
    });

    test('a landscape picture into a square crops left and right', () {
      expect(
        coverSourceRect(const Size(400, 300), const Size(100, 100)),
        const Rect.fromLTWH(50, 0, 300, 300),
      );
    });
  });

  group('flightFrame', () {
    const picture = Size(300, 400);
    const cell = Rect.fromLTWH(10, 10, 100, 100);
    const shown = Rect.fromLTWH(0, 44, 384, 512);
    const cover = Rect.fromLTWH(0, 50, 300, 300);
    const full = Rect.fromLTWH(0, 0, 300, 400);

    ({Rect src, Rect dst}) at(double t) =>
        flightFrame(picture: picture, cell: cell, shown: shown, t: t);

    test('t = 0 is the cover crop drawn into the cell', () {
      expect(at(0), (src: cover, dst: cell));
    });

    test('t = 1 is the whole picture drawn at the shown rect', () {
      expect(at(1), (src: full, dst: shown));
    });

    test('t = 0.5 is the midpoint of both', () {
      final f = at(0.5);
      expect(f.dst, Rect.lerp(cell, shown, 0.5));
      expect(f.src, Rect.lerp(cover, full, 0.5));
      expect(f.dst, const Rect.fromLTRB(5, 27, 247, 333));
      expect(f.src, const Rect.fromLTRB(0, 25, 300, 375));
    });

    test('t outside 0..1 is clamped', () {
      expect(at(-1), at(0));
      expect(at(2), at(1));
    });
  });
}
