import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/split_view_geometry.dart';

void main() {
  for (final (w, s) in [(1280.0, 300.0), (800.0, 280.0)]) {
    group('SplitViewGeometry at W=$w S=$s', () {
      SplitViewGeometry at(double o) => SplitViewGeometry.compute(
        totalWidth: w,
        sidebarWidth: s,
        openProgress: o,
      );

      test('closed puts the pane just off screen', () {
        final g = at(0);
        expect(g.sidebarWidth, s + 1);
        expect(g.galleryWidth, w - s - 1);
        expect(g.paneLeft, w + 1);
      });

      test('open hides the sidebar and fixes the gallery at 420', () {
        final g = at(1);
        expect(g.sidebarWidth, 0);
        expect(g.galleryWidth, 420);
        expect(g.paneLeft, 421);
      });

      test('halfway is halfway', () {
        final g = at(0.5);
        expect(g.sidebarWidth, (s + 1) / 2);
        expect(g.galleryWidth, ((w - s - 1) + 420) / 2);
        expect(g.paneLeft, g.sidebarWidth + g.galleryWidth + 1);
      });

      test('progress is clamped to 0..1', () {
        final lo = at(-1);
        final hi = at(2);
        expect(lo.sidebarWidth, at(0).sidebarWidth);
        expect(lo.galleryWidth, at(0).galleryWidth);
        expect(lo.paneLeft, at(0).paneLeft);
        expect(hi.sidebarWidth, at(1).sidebarWidth);
        expect(hi.galleryWidth, at(1).galleryWidth);
        expect(hi.paneLeft, at(1).paneLeft);
      });

      test('pane width is constant', () {
        for (final o in [-1.0, 0.0, 0.3, 0.5, 1.0, 2.0]) {
          expect(at(o).paneWidth, w - 421);
        }
      });
    });
  }
}
