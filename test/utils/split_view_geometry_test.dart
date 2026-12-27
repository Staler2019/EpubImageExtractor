import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/split_view_geometry.dart';

void main() {
  for (final (w, s) in [(1280.0, 300.0), (800.0, 280.0)]) {
    group('SplitViewGeometry at W=$w S=$s', () {
      SplitViewGeometry at(double o, [double c = 0]) =>
          SplitViewGeometry.compute(
            totalWidth: w,
            sidebarWidth: s,
            openProgress: o,
            collapseProgress: c,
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

      test('collapse 0 keeps the U6a values', () {
        for (final o in [0.0, 0.5, 1.0]) {
          final g = at(o);
          expect(g.galleryLeft, g.sidebarWidth);
          expect(g.paneWidth, w - 421);
        }
      });

      test('fully open and collapsed', () {
        final g = at(1, 1);
        expect(g.galleryLeft, -421);
        expect(g.paneLeft, 0);
        expect(g.paneWidth, w);
        expect(g.handleLeft, 0);
      });

      test('fully open and expanded puts the handle on the divider', () {
        expect(at(1, 0).handleLeft, 396);
      });

      test('half collapsed is halfway', () {
        final g = at(1, 0.5);
        expect(g.galleryLeft, -210.5);
        expect(g.paneLeft, 210.5);
        expect(g.handleLeft, 185.5);
      });

      test('collapse is scaled by open progress', () {
        final half = at(0.5, 1);
        final base = at(0.5);
        expect(
          half.galleryLeft,
          base.sidebarWidth - (base.galleryWidth + 1) * 0.5,
        );
        expect(half.paneLeft, base.paneLeft - 421 * 0.5);
        expect(half.paneWidth, w - 421 + 421 * 0.5);
      });

      test('collapse is clamped to 0..1', () {
        for (final o in [0.5, 1.0]) {
          expect(at(o, 2).galleryLeft, at(o, 1).galleryLeft);
          expect(at(o, 2).paneLeft, at(o, 1).paneLeft);
          expect(at(o, 2).handleLeft, at(o, 1).handleLeft);
          expect(at(o, -1).galleryLeft, at(o, 0).galleryLeft);
          expect(at(o, -1).paneWidth, at(o, 0).paneWidth);
        }
      });

      test('handle left is never negative', () {
        for (final o in [0.0, 0.3, 1.0]) {
          for (final c in [0.0, 0.5, 0.9, 1.0, 2.0]) {
            expect(at(o, c).handleLeft, greaterThanOrEqualTo(0));
          }
        }
      });
    });
  }

  group('usesSplitView', () {
    bool uses(double w, double h) =>
        SplitViewGeometry.usesSplitView(w, h, minWidth: 600);

    test('tablet landscape uses the split view', () {
      expect(uses(1280, 800), isTrue);
    });

    test('tablet portrait does not', () {
      expect(uses(800, 1280), isFalse);
    });

    test('phone landscape wider than 600 uses the split view', () {
      expect(uses(915, 412), isTrue);
    });

    test('phone portrait does not', () {
      expect(uses(412, 915), isFalse);
    });

    test('narrower than minWidth does not, even when wider than tall', () {
      expect(uses(599, 300), isFalse);
    });

    test('exactly minWidth and wider than tall does', () {
      expect(uses(600, 599), isTrue);
    });

    test('a square screen does not', () {
      expect(uses(600, 600), isFalse);
    });
  });
}
