import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/viewer_gesture_logic.dart';

GestureMode start({
  int pointers = 1,
  double x = 200,
  double width = 384,
  double left = 0,
  double right = 0,
  double scale = 1,
  bool multi = false,
}) => ViewerGestureLogic.startMode(
  pointerCount: pointers,
  startX: x,
  viewportWidth: width,
  insetLeft: left,
  insetRight: right,
  scale: scale,
  multiTouched: multi,
);

void main() {
  group('constants', () {
    test('values come from the measured prototype', () {
      expect(ViewerGestureLogic.dismissDistance, 120);
      expect(ViewerGestureLogic.flingVelocity, 700);
      expect(ViewerGestureLogic.axisSlop, 8);
      expect(ViewerGestureLogic.pageSnapFraction, 0.25);
      expect(ViewerGestureLogic.minScale, 1);
      expect(ViewerGestureLogic.maxScale, 4);
    });
  });

  group('startMode', () {
    test('one pointer at fit size is undecided', () {
      expect(start(), GestureMode.undecided);
    });
    test('two or more pointers zoom', () {
      expect(start(pointers: 2), GestureMode.zoom);
      expect(start(pointers: 3, scale: 2), GestureMode.zoom);
    });
    test('one pointer when zoomed pans (just below / above 1.01)', () {
      expect(start(scale: 1.01), GestureMode.undecided);
      expect(start(scale: 1.011), GestureMode.pan);
    });
    test('left inset start is ignored, boundary exclusive', () {
      expect(start(x: 5, left: 19), GestureMode.ignore);
      expect(start(x: 18.9, left: 19), GestureMode.ignore);
      expect(start(x: 19, left: 19), GestureMode.undecided);
    });
    test('right inset start is ignored, boundary exclusive', () {
      expect(start(x: 380, right: 19), GestureMode.ignore);
      expect(start(x: 365.1, right: 19), GestureMode.ignore);
      expect(start(x: 365, right: 19), GestureMode.undecided);
    });
    test('inset does not ignore a two-finger start', () {
      expect(start(pointers: 2, x: 5, left: 19), GestureMode.zoom);
    });
    test('one pointer in a multi-touched session: inert at 1x', () {
      expect(start(multi: true), GestureMode.inert);
    });
    test('one pointer in a multi-touched session: pan at 2x', () {
      expect(start(multi: true, scale: 2), GestureMode.pan);
    });
    test('multi-touched with two pointers still zooms', () {
      expect(start(pointers: 2, multi: true), GestureMode.zoom);
    });
  });

  group('decideAxis', () {
    test('below 8 dp stays undecided, at 8 decides', () {
      expect(
        ViewerGestureLogic.decideAxis(const Offset(7.9, 0)),
        GestureMode.undecided,
      );
      expect(
        ViewerGestureLogic.decideAxis(const Offset(5, 5)),
        GestureMode.undecided,
      );
      expect(
        ViewerGestureLogic.decideAxis(const Offset(8, 0)),
        GestureMode.page,
      );
    });
    test('horizontal wins on ties and when larger', () {
      expect(
        ViewerGestureLogic.decideAxis(const Offset(-10, 10)),
        GestureMode.page,
      );
      expect(
        ViewerGestureLogic.decideAxis(const Offset(-12, 5)),
        GestureMode.page,
      );
    });
    test('down is dismiss', () {
      expect(
        ViewerGestureLogic.decideAxis(const Offset(2, 9)),
        GestureMode.dismiss,
      );
    });
    test('up is a page decision (inert, nothing applied)', () {
      expect(
        ViewerGestureLogic.decideAxis(const Offset(2, -9)),
        GestureMode.page,
      );
    });
  });

  group('isFinalEnd', () {
    test('only zero fingers is final', () {
      expect(ViewerGestureLogic.isFinalEnd(0), isTrue);
      expect(ViewerGestureLogic.isFinalEnd(1), isFalse);
      expect(ViewerGestureLogic.isFinalEnd(2), isFalse);
    });
  });

  group('TouchSession', () {
    test('idle is empty', () {
      expect(TouchSession.idle.downCount, 0);
      expect(TouchSession.idle.multiTouched, isFalse);
    });
    test('first down starts a fresh single-touch session', () {
      final s = TouchSession.idle.pointerDown();
      expect(s.downCount, 1);
      expect(s.multiTouched, isFalse);
    });
    test('second down makes it multi-touched', () {
      final s = TouchSession.idle.pointerDown().pointerDown();
      expect(s.downCount, 2);
      expect(s.multiTouched, isTrue);
    });
    test('multiTouched survives one lift', () {
      final s = TouchSession.idle.pointerDown().pointerDown().pointerUp();
      expect(s.downCount, 1);
      expect(s.multiTouched, isTrue);
    });
    test('count zero returns to idle', () {
      final s = TouchSession.idle
          .pointerDown()
          .pointerDown()
          .pointerUp()
          .pointerUp();
      expect(s.downCount, 0);
      expect(s.multiTouched, isFalse);
      final fresh = s.pointerDown();
      expect(fresh.downCount, 1);
      expect(fresh.multiTouched, isFalse);
    });
    test('count floors at zero', () {
      final s = TouchSession.idle.pointerUp();
      expect(s.downCount, 0);
      expect(s.multiTouched, isFalse);
    });
  });

  group('clampScale', () {
    test('limits to 1..4', () {
      expect(ViewerGestureLogic.clampScale(0.5), 1);
      expect(ViewerGestureLogic.clampScale(2.5), 2.5);
      expect(ViewerGestureLogic.clampScale(10), 4);
    });
  });

  group('zoomAbout', () {
    test('keeps the content point under the focal point', () {
      const focal = Offset(100, 200);
      const offset = Offset(-30, -40);
      final o = ViewerGestureLogic.zoomAbout(
        scale: 2,
        offset: offset,
        focal: focal,
        focalDelta: Offset.zero,
        newScale: 3,
      );
      final before = (focal - offset) / 2;
      final after = (focal - o) / 3;
      expect((before - after).distance, lessThan(1e-9));
    });
    test('follows the focal point drift', () {
      final o = ViewerGestureLogic.zoomAbout(
        scale: 1,
        offset: Offset.zero,
        focal: const Offset(100, 100),
        focalDelta: const Offset(10, 0),
        newScale: 1,
      );
      expect(o, const Offset(10, 0));
    });
  });

  group('clampOffset', () {
    const viewport = Size(400, 600);
    test('inside the bounds nothing changes', () {
      final r = ViewerGestureLogic.clampOffset(
        const Offset(-100, -200),
        2,
        viewport,
      );
      expect(r.offset, const Offset(-100, -200));
      expect(r.overflowX, 0);
    });
    test('past the left bound overflow is positive', () {
      final r = ViewerGestureLogic.clampOffset(
        const Offset(30, -10),
        2,
        viewport,
      );
      expect(r.offset, const Offset(0, -10));
      expect(r.overflowX, 30);
    });
    test('past the right bound overflow is negative', () {
      final r = ViewerGestureLogic.clampOffset(
        const Offset(-450, -10),
        2,
        viewport,
      );
      expect(r.offset, const Offset(-400, -10));
      expect(r.overflowX, -50);
    });
    test('vertical is clamped without overflow', () {
      final r = ViewerGestureLogic.clampOffset(
        const Offset(-10, 50),
        2,
        viewport,
      );
      expect(r.offset, const Offset(-10, 0));
      expect(r.overflowX, 0);
    });
    test('scale 1 forces offset 0', () {
      final r = ViewerGestureLogic.clampOffset(
        const Offset(25, -12),
        1,
        viewport,
      );
      expect(r.offset, Offset.zero);
      expect(r.overflowX, 25);
    });
  });

  group('accumulateEdge', () {
    test('grows with the same sign', () {
      expect(ViewerGestureLogic.accumulateEdge(10, 5, 5), 15);
      expect(ViewerGestureLogic.accumulateEdge(-10, -5, -5), -15);
    });
    test('starts at the overflow from zero', () {
      expect(ViewerGestureLogic.accumulateEdge(0, 7, 7), 7);
    });
    test('restarts when the sign differs', () {
      expect(ViewerGestureLogic.accumulateEdge(10, -4, -4), -4);
      expect(ViewerGestureLogic.accumulateEdge(-10, 4, 4), 4);
    });
    test('without overflow it follows delta back toward zero', () {
      expect(ViewerGestureLogic.accumulateEdge(10, 0, -4), 6);
      expect(ViewerGestureLogic.accumulateEdge(-10, 0, 4), -6);
    });
    test('returns to zero on reaching or crossing zero', () {
      expect(ViewerGestureLogic.accumulateEdge(10, 0, -10), 0);
      expect(ViewerGestureLogic.accumulateEdge(10, 0, -25), 0);
      expect(ViewerGestureLogic.accumulateEdge(-10, 0, 25), 0);
    });
    test('both zero stays zero', () {
      expect(ViewerGestureLogic.accumulateEdge(0, 0, 12), 0);
    });
  });

  group('pageRelease', () {
    int release(double moved, double vx, {int index = 1, int count = 3}) =>
        ViewerGestureLogic.pageRelease(
          index: index,
          count: count,
          movedPx: moved,
          viewportWidth: 400,
          velocityX: vx,
        );
    test('distance threshold is 25 percent, just below / above', () {
      expect(release(100, 0), 1);
      expect(release(100.1, 0), 0);
      expect(release(-100, 0), 1);
      expect(release(-100.1, 0), 2);
    });
    test('velocity threshold is 700, just below / above', () {
      expect(release(0, 700), 1);
      expect(release(0, 700.1), 0);
      expect(release(0, -700), 1);
      expect(release(0, -700.1), 2);
    });
    test('result is clamped to the list', () {
      expect(release(200, 0, index: 0), 0);
      expect(release(-200, 0, index: 2), 2);
      expect(release(0, 900, index: 0), 0);
    });
  });

  group('dismissRelease', () {
    test('distance threshold 120, just below / above', () {
      expect(ViewerGestureLogic.dismissRelease(120, 0), isFalse);
      expect(ViewerGestureLogic.dismissRelease(120.1, 0), isTrue);
    });
    test('velocity threshold 700, just below / above', () {
      expect(ViewerGestureLogic.dismissRelease(10, 700), isFalse);
      expect(ViewerGestureLogic.dismissRelease(10, 700.1), isTrue);
    });
    test('upward velocity does not close', () {
      expect(ViewerGestureLogic.dismissRelease(10, -1500), isFalse);
    });
  });
}
