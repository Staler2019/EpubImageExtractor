import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/confidence_mask.dart';
import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/cutout_state.dart';
import 'package:epud_image_extractor/models/lasso_region.dart';
import 'package:epud_image_extractor/services/cutout_controller.dart';
import 'package:epud_image_extractor/services/cutout_renderer.dart';

import '../helpers/cutout_fixture.dart';

const left = SelectionPoint.include(0.1, 0.5);
const right = SelectionPoint.include(0.9, 0.5);
const low = SelectionPoint.include(0.1, 0.9);

/// Holds each cut back until [gate] opens.
class SlowRenderer extends CutoutRenderer {
  Completer<void>? gate;

  @override
  Future<CutoutObject?> cut(
    ConfidenceMask mask, {
    required double cut,
    required double halfWidth,
    required Iterable<SelectionPoint> seeds,
    Iterable<LassoRegion> regions = const [],
    bool inverted = false,
    SelectionPoint? probe,
  }) async {
    await gate?.future;
    return super.cut(
      mask,
      cut: cut,
      halfWidth: halfWidth,
      seeds: seeds,
      regions: regions,
      inverted: inverted,
      probe: probe,
    );
  }
}

/// Holds each cut until its gate opens, or fails it.
class GatedRenderer extends CutoutRenderer {
  bool gated = false;
  Object? error;
  final gates = <Completer<void>>[];

  /// Opens gate [i] once the cut has reached it.
  Future<void> open(int i) async {
    while (gates.length <= i) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    gates[i].complete();
  }

  @override
  Future<CutoutObject?> cut(
    ConfidenceMask mask, {
    required double cut,
    required double halfWidth,
    required Iterable<SelectionPoint> seeds,
    Iterable<LassoRegion> regions = const [],
    bool inverted = false,
    SelectionPoint? probe,
  }) async {
    if (gated) {
      final gate = Completer<void>();
      gates.add(gate);
      await gate.future;
    }
    final e = error;
    if (e != null) throw e;
    return super.cut(
      mask,
      cut: cut,
      halfWidth: halfWidth,
      seeds: seeds,
      regions: regions,
      inverted: inverted,
      probe: probe,
    );
  }
}

/// Keeps loops as drawn, and tells how far they might have moved.
class DrawnRenderer extends GatedRenderer {
  final bands = <double>[];
  Object? snapError;

  /// Where a loop ends up, if not where it was drawn.
  List<ui.Offset>? edge;
  Completer<void>? snapping;

  @override
  Future<List<ui.Offset>> snap(
    CutoutPixels pixels,
    List<ui.Offset> loop, {
    required double band,
  }) async {
    bands.add(band);
    await snapping?.future;
    final e = snapError;
    if (e != null) throw e;
    return edge ?? loop;
  }

  /// How far the finger might have been off, and what was found for it.
  final reaches = <double>[];
  List<List<ui.Offset>>? found;

  @override
  Future<List<List<ui.Offset>>> refine(
    CutoutPixels pixels,
    List<ui.Offset> loop, {
    required double reach,
  }) async {
    reaches.add(reach);
    await snapping?.future;
    final e = snapError;
    if (e != null) throw e;
    return found ?? [loop];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSegmentationEngine engine;
  late CutoutController c;
  late ui.Image picture;

  setUp(() async {
    engine = FakeSegmentationEngine();
    c = CutoutController(engine: engine);
    picture = await halvesImage(20, 10);
    await c.checkSupport();
  });

  Future<void> lift() => c.start(picture.clone(), left);

  group('start', () {
    test('(a) finds the object at the pressed point', () async {
      final seen = <CutoutStatus>[];
      c.addListener(() => seen.add(c.state.status));
      await lift();
      expect(seen, [CutoutStatus.analysing, CutoutStatus.lifted]);
      expect((engine.width, engine.height), (20, 10));
      expect(engine.asked, [
        [left],
      ]);
      expect(c.object!.bounds.right, greaterThan(0.5), reason: 'cut 0.2');
      expect(c.area, closeTo(80, 1e-9));
    });

    test('(b) an unsupported engine is never started', () async {
      final none = CutoutController(
        engine: FakeSegmentationEngine(supported: false),
      );
      expect(none.supported, isFalse, reason: 'before the answer');
      await none.checkSupport();
      expect(none.supported, isFalse);
      await none.start(picture.clone(), left);
      expect(none.state.isActive, isFalse);
    });

    test('(c) nothing at the point: back to idle with a notice', () async {
      engine.answer = (_) => null;
      await lift();
      expect(c.state.status, CutoutStatus.idle);
      expect(c.state.notice!.message, 'No object found here');
      expect(engine.releases, 1);
      engine.answer = (_) => ConfidenceMask(2, 1, Uint8List(2));
      await lift();
      expect(c.state.notice!.isError, isFalse);
    });

    test('(d) an engine error: back to idle with the reason', () async {
      engine.loadError = PlatformException(code: 'x', message: 'no memory');
      await lift();
      expect(c.state.status, CutoutStatus.idle);
      expect(c.state.notice!.isError, isTrue);
      expect(c.state.notice!.message, 'Failed to cut out object: no memory');
    });

    test('(e) a picture with too many pixels is refused unread', () async {
      final wide = await halvesImage(24001, 1000);
      await c.start(wide, left);
      expect(engine.loads, 0);
      expect(c.state.notice!.isError, isTrue);
      expect(c.state.notice!.message, contains('too large'));
    });

    test('(f) a second start while active is ignored', () async {
      await lift();
      await c.start(picture.clone(), right);
      expect(engine.loads, 1);
    });

    test('(y) consent gone: back to idle without a word', () async {
      final gone = PlatformException(code: 'NO_CONSENT', message: 'No consent');
      engine.loadError = gone;
      await lift();
      expect(c.state.status, CutoutStatus.idle);
      expect(c.state.notice, isNull);
      expect(c.picture, isNull);

      engine.loadError = null;
      engine.answer = (_) => throw gone;
      await lift();
      expect(c.state.status, CutoutStatus.idle);
      expect(c.state.notice, isNull);
      expect(engine.releases, 2);
    });

    test('(g) a result that comes after close is dropped', () async {
      final late = Completer<ConfidenceMask?>();
      engine.answer = (_) => late.future;
      final started = lift();
      await pumpEventQueue();
      expect(c.state.status, CutoutStatus.analysing);
      c.close();
      expect(c.state.status, CutoutStatus.idle);
      late.complete(engine.half(const [left]));
      await started;
      expect(c.state.status, CutoutStatus.idle);
      expect(c.object, isNull);
      expect(c.state.notice, isNull);
    });
  });

  group('tap', () {
    test('(h) adds the point, asks for all points, moves the cut', () async {
      await lift();
      await c.tap(right);
      expect(engine.asked.last, [left, right]);
      expect(c.area, closeTo(50, 1e-9));
      expect(c.object!.bounds.left, 0.5);
    });

    test('(z) consent gone: the object goes without a word', () async {
      await lift();
      engine.answer = (_) => throw PlatformException(code: 'NO_CONSENT');
      await c.tap(right);
      expect(c.state.status, CutoutStatus.idle);
      expect(c.state.notice, isNull);
      expect(c.object, isNull);
      expect(engine.releases, 1);
    });

    test('(i) an error keeps the lifted object and tells why', () async {
      await lift();
      final before = c.object;
      engine.answer = (_) => throw PlatformException(code: 'lost');
      await c.tap(right);
      expect(c.state.status, CutoutStatus.lifted);
      expect(c.object, same(before));
      expect(c.state.notice!.message, 'Failed to cut out object: lost');
      expect(c.state.canUndo, isFalse);
      expect(c.state.busy, isFalse);
    });

    test('(D) too many points: says how to go on, not as an error', () async {
      await lift();
      final before = c.object;
      engine.answer = (_) => throw PlatformException(code: 'TOO_MANY_POINTS');
      await c.tap(right);
      expect(c.object, same(before));
      expect(c.state.steps, hasLength(1));
      expect(c.state.busy, isFalse);
      expect(
        c.state.notice!.message,
        'Too many points. Undo one to add another.',
      );
      expect(c.state.notice!.isError, isFalse);
    });

    test('(j) nothing left keeps the lifted object with a notice', () async {
      await lift();
      final before = c.object;
      engine.answer = (_) => null;
      await c.tap(const SelectionPoint.exclude(0.1, 0.5));
      expect(c.object, same(before));
      expect(c.state.notice!.isError, isFalse);
    });

    test('(k) taps while one is computed wait, and are a step each', () async {
      await lift();
      final slow = Completer<ConfidenceMask?>();
      engine.answer = (_) => slow.future;
      final first = c.tap(right);
      expect(c.state.busy, isTrue);
      expect(c.state.pressed, right);
      final second = c.tap(low);
      final third = c.tap(left);
      expect(engine.asked, hasLength(2));
      expect(c.state.pressed, right);
      engine.answer = null;
      slow.complete(engine.half(const [right]));
      await Future.wait([first, second, third]);
      expect(engine.asked.skip(1), [
        [left, right],
        [left, right, low],
        [left, right, low, left],
      ]);
      expect(c.state.busy, isFalse);
      expect(c.state.pressed, isNull);
      expect(c.state.steps, hasLength(4));
    });

    test('(H) an included point the object still misses is told', () async {
      await lift();
      final before = c.object;
      // Sure on the left, just below the cut of 0.5 on the right.
      engine.answer = (_) => ConfidenceMask(
        20,
        10,
        Uint8List.fromList([
          for (var i = 0; i < 200; i++) i % 20 < 10 ? 255 : 127,
        ]),
      );
      await c.tap(right);
      expect(
        c.state.notice!.message,
        'Could not include this spot. Try a larger Area.',
      );
      expect(c.state.notice!.isError, isFalse);
      expect(c.object, same(before));
      expect(c.state.steps, hasLength(1));

      // An excluded one is meant to be missed.
      engine.answer = null;
      await c.tap(const SelectionPoint.exclude(0.9, 0.1));
      expect(c.state.notice, isNull);
      expect(c.state.steps, hasLength(2));
    });

    test('(I) one exactly at the cut is in', () async {
      await lift();
      engine.answer = (_) =>
          ConfidenceMask(20, 10, Uint8List(200)..fillRange(0, 200, 128));
      await c.tap(right);
      expect(c.state.notice, isNull);
      expect(c.state.steps, hasLength(2));
    });

    test('(J) at the largest Area, one that stays invisible is told', () async {
      await lift();
      await c.endArea(100);
      final before = c.object;
      for (final sure in [0, 1, 3]) {
        engine.answer = (_) => ConfidenceMask(
          20,
          10,
          Uint8List.fromList([
            for (var i = 0; i < 200; i++) i % 20 < 10 ? 255 : sure,
          ]),
        );
        await c.tap(right);
        // There is no larger Area to try.
        expect(c.state.notice?.message, 'Could not include this spot.');
        expect(c.state.notice!.isError, isFalse);
        expect(c.object, same(before));
        expect(c.state.steps, hasLength(2), reason: 'sure $sure');
      }
    });

    test('(E) a waiting tap goes on after one that failed', () async {
      await lift();
      final slow = Completer<ConfidenceMask?>();
      engine.answer = (_) => slow.future;
      final notices = <String>[];
      c.addListener(() {
        final n = c.state.notice;
        if (n != null) notices.add(n.message);
      });
      final first = c.tap(right);
      final second = c.tap(low);
      engine.answer = null;
      slow.completeError(PlatformException(code: 'lost'));
      await Future.wait([first, second]);
      expect(notices, ['Failed to cut out object: lost']);
      expect(engine.asked.last, [left, low]);
      expect(c.state.steps, hasLength(2));
      expect(c.state.pressed, isNull);
    });

    test('(F) close forgets the taps that wait', () async {
      await lift();
      final slow = Completer<ConfidenceMask?>();
      engine.answer = (_) => slow.future;
      final first = c.tap(right);
      final second = c.tap(low);
      c.close();
      slow.complete(engine.half(const [right]));
      await Future.wait([first, second]);
      expect(engine.asked, hasLength(2));
      engine.answer = null;
      await lift();
      expect(engine.asked, hasLength(3));
      expect(c.state.steps, hasLength(1));
      expect(c.state.busy, isFalse);
    });

    test('(G) a tap during an undo is added to what the undo leaves', () async {
      await lift();
      await c.tap(right);
      final undone = c.undo();
      expect(c.state.busy, isTrue);
      final tapped = c.tap(low);
      await Future.wait([undone, tapped]);
      expect(engine.asked.last, [left, low]);
      expect(c.state.steps, hasLength(2));
    });
  });

  group('area', () {
    test('(l) dragging recuts without asking the engine again', () async {
      await lift();
      expect(c.object!.bounds.right, 1);
      await c.dragArea(40);
      expect(c.object!.bounds.right, 0.5);
      expect(c.area, 40);
      expect(engine.asked, hasLength(1));
      expect(c.state.canUndo, isFalse, reason: 'the drag is not over');
    });

    test('(m) a whole drag is one step', () async {
      await lift();
      await c.dragArea(70);
      await c.dragArea(40);
      await c.endArea(40);
      expect(c.state.steps, hasLength(2));
      await c.undo();
      expect(c.area, closeTo(80, 1e-9));
      expect(c.object!.bounds.right, 1);
      expect(c.state.canUndo, isFalse);
    });

    test('(n) only the last of several quick values is cut', () async {
      await lift();
      var changes = 0;
      final first = c.dragArea(75);
      final before = c.object;
      c.addListener(() {
        if (!identical(c.object, before)) changes++;
      });
      c.dragArea(74);
      c.dragArea(73);
      await c.dragArea(40);
      await first;
      await pumpEventQueue();
      expect(c.area, 40);
      expect(c.object!.bounds.right, 0.5);
      expect(changes, lessThanOrEqualTo(2));
    });

    test('(t) a drag cut short by close does not block the next one', () async {
      final slow = SlowRenderer();
      c = CutoutController(engine: engine, renderer: slow);
      await c.checkSupport();
      await lift();
      slow.gate = Completer<void>();
      final cut = c.dragArea(70);
      c.close();
      final gate = slow.gate!;
      slow.gate = null;
      await lift();
      await c.dragArea(40);
      expect(c.object!.bounds.right, 0.5);
      gate.complete();
      await cut;
      expect(c.object!.bounds.right, 0.5);
      await c.endArea(40);
      expect(c.state.steps, hasLength(2));
    });

    test('(o) an area with nothing in it keeps the outline', () async {
      engine.answer = (_) => ConfidenceMask(2, 1, Uint8List.fromList([102, 0]));
      await lift();
      final before = c.object;
      await c.dragArea(10);
      await c.endArea(10);
      expect(c.object, same(before));
      expect(c.state.steps, hasLength(1));
      expect(c.area, closeTo(80, 1e-9));
    });
  });

  group('overlapping or failing cuts', () {
    late GatedRenderer renderer;
    setUp(() async {
      renderer = GatedRenderer();
      c = CutoutController(engine: engine, renderer: renderer);
      await c.checkSupport();
      await lift();
    });

    test('(u) two quick drags are two steps', () async {
      renderer.gated = true;
      final first = c.dragArea(40);
      final rest = [c.endArea(40), c.dragArea(60), c.endArea(60)];
      renderer.gated = false;
      await renderer.open(0);
      await Future.wait([first, ...rest]);
      expect(c.state.steps, hasLength(3));
      expect(c.area, closeTo(60, 1e-9));
    });

    test('(K) a tap waits for the end of a drag', () async {
      renderer.gated = true;
      final drag = c.dragArea(40);
      final tap = c.tap(right);
      final end = c.endArea(40);
      renderer.gated = false;
      await renderer.open(0);
      await Future.wait([drag, tap, end]);
      expect(c.state.steps, hasLength(3));
      expect(c.state.steps[1].selection.points, hasLength(1));
      expect(c.state.current!.selection.points.last, right);
      expect(c.area, closeTo(40, 1e-9));
    });

    test('(L) a tap in the last cut of a drag is added after it', () async {
      renderer.gated = true;
      final end = c.endArea(70);
      final tap = c.tap(right);
      renderer.gated = false;
      await renderer.open(0);
      await Future.wait([end, tap]);
      expect(c.state.steps, hasLength(3));
      expect(c.state.current!.selection.points.last, right);
    });

    test('(v) no undo under a second drag; the slider goes on', () async {
      renderer.gated = true;
      final first = c.dragArea(40);
      unawaited(c.endArea(40));
      await renderer.open(0);
      while (renderer.gates.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      unawaited(c.dragArea(60));
      await renderer.open(1);
      while (renderer.gates.length < 3) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(c.state.steps, hasLength(2), reason: 'the first drag');
      renderer.gated = false;
      await c.undo();
      expect(c.state.steps, hasLength(2), reason: 'the slider is held');
      await renderer.open(2);
      await first;
      await c.endArea(60);
      expect(c.state.steps, hasLength(3));
      await c.endArea(30);
      expect(c.state.steps, hasLength(4));
    });

    test('(w) an undo that fails says so and changes nothing', () async {
      await c.tap(right);
      final object = c.object;
      renderer.error = StateError('broken');
      await c.undo();
      expect(c.state.busy, isFalse);
      expect(c.state.steps, hasLength(2));
      expect(c.object, same(object));
      expect(c.state.notice!.isError, isTrue);
      renderer.error = null;
      await c.undo();
      expect(c.state.steps, hasLength(1));
    });

    test('(x) a drag that fails says so and lets go of the slider', () async {
      final area = c.area;
      renderer.error = StateError('broken');
      await c.endArea(30);
      expect(c.area, area);
      expect(c.state.steps, hasLength(1));
      expect(c.state.notice!.isError, isTrue);
      renderer.error = null;
      await c.tap(right);
      expect(c.state.steps, hasLength(2));
      await c.endArea(30);
      expect(c.state.steps, hasLength(3));
    });

    test(
      '(A) a value that fails on the way leaves the drag one step',
      () async {
        await c.dragArea(70);
        renderer.error = StateError('broken');
        await c.dragArea(60);
        expect(c.state.notice, isNull, reason: 'the drag may still end well');
        expect(c.state.steps, hasLength(1));
        renderer.error = null;
        await c.dragArea(50);
        await c.endArea(40);
        expect(c.area, closeTo(40, 1e-9));
        expect(c.state.steps, hasLength(2));
        expect(c.state.notice, isNull);
        await c.undo();
        expect(c.area, closeTo(80, 1e-9));
      },
    );

    test('(B) a drag that fails at its end keeps what it had', () async {
      await c.dragArea(70);
      renderer.error = StateError('broken');
      await c.endArea(40);
      expect(c.area, closeTo(70, 1e-9));
      expect(c.state.steps, hasLength(2));
      expect(c.state.notice!.isError, isTrue);
    });

    test('(C) a failed drag does not take the next one with it', () async {
      renderer.gated = true;
      renderer.error = StateError('broken');
      final first = c.endArea(40);
      final rest = [c.dragArea(60), c.endArea(60)];
      await renderer.open(0);
      while (renderer.gates.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      renderer.error = null;
      renderer.gates[1].complete();
      await Future.wait([first, ...rest]);
      expect(c.area, closeTo(60, 1e-9));
      expect(c.state.steps, hasLength(2));
    });
  });

  test('(p) undo takes back a tap', () async {
    await lift();
    await c.tap(right);
    await c.undo();
    expect(c.object!.bounds.left, 0);
    expect(c.state.current!.selection.points, [left]);
  });

  group('redo', () {
    test('(M) brings the undone tap back, without the engine', () async {
      await lift();
      await c.tap(right);
      final step = c.state.current;
      final bounds = c.object!.bounds;
      await c.undo();
      expect(c.object!.bounds, isNot(bounds));
      await c.redo();
      expect(c.state.current, same(step));
      expect(c.object!.bounds, bounds);
      expect(c.state.canRedo, isFalse);
      expect(engine.asked, hasLength(2));
    });

    test('(N) a new tap ends it; one that finds nothing does not', () async {
      await lift();
      await c.tap(right);
      await c.undo();
      engine.answer = (_) => null;
      await c.tap(low);
      expect(c.state.notice, isNotNull);
      expect(c.state.canRedo, isTrue);
      engine.answer = null;
      await c.tap(low);
      expect(c.state.canRedo, isFalse);
      await c.redo();
      expect(c.state.current!.selection.points, [left, low]);
    });

    test('(O) none while the slider is held', () async {
      await lift();
      await c.tap(right);
      await c.undo();
      await c.dragArea(40);
      await c.redo();
      expect(c.state.steps, hasLength(1));
      await c.endArea(40);
      expect(c.state.steps, hasLength(2));
      expect(c.state.canRedo, isFalse);
    });

    test('(P) one that fails says so and can be tried again', () async {
      final renderer = GatedRenderer();
      c = CutoutController(engine: engine, renderer: renderer);
      await c.checkSupport();
      await lift();
      await c.tap(right);
      await c.undo();
      renderer.error = StateError('broken');
      await c.redo();
      expect(c.state.steps, hasLength(1));
      expect(c.state.notice!.isError, isTrue);
      renderer.error = null;
      await c.redo();
      expect(c.state.steps, hasLength(2));
    });
  });

  group('invert', () {
    const inLeft = SelectionPoint.include(0.25, 0.5);

    /// Sure in the columns [sure] says, 0 elsewhere.
    ConfidenceMask columns(bool Function(int x) sure) => ConfidenceMask(
      20,
      10,
      Uint8List.fromList([
        for (var i = 0; i < 200; i++) sure(i % 20) ? 255 : 0,
      ]),
    );

    Future<void> liftLeft() async {
      await lift();
      await c.endArea(40);
      expect(c.object!.bounds, const ui.Rect.fromLTRB(0, 0, 0.5, 1));
    }

    test('(Q) keeps the rest instead, as a step without the engine', () async {
      await liftLeft();
      final asked = engine.asked.length;
      await c.invert();
      expect(c.object!.bounds, const ui.Rect.fromLTRB(0.5, 0, 1, 1));
      expect(c.area, closeTo(61, 1e-9));
      expect(c.state.steps, hasLength(3));
      expect(engine.asked, hasLength(asked));
      await c.invert();
      expect(c.object!.bounds, const ui.Rect.fromLTRB(0, 0, 0.5, 1));
      expect(c.area, closeTo(40, 1e-9));
      await c.undo();
      expect(c.object!.bounds.left, 0.5);
      await c.redo();
      expect(c.object!.bounds.left, 0);
    });

    test('(R) Exclude then takes more out, Include brings back', () async {
      await liftLeft();
      await c.invert();
      // The object grows by a quarter: what is kept shrinks by it.
      engine.answer = (_) => columns((x) => x < 15);
      await c.tap(const SelectionPoint.exclude(0.6, 0.5));
      expect(engine.asked.last.last, const SelectionPoint.include(0.6, 0.5));
      expect(c.object!.bounds.left, 0.75);
      expect(c.state.current!.selection.markers, [
        const SelectionPoint.exclude(0.6, 0.5),
      ]);

      engine.answer = (_) => columns((x) => x < 4);
      await c.tap(inLeft);
      expect(engine.asked.last.last, const SelectionPoint.exclude(0.25, 0.5));
      expect(c.object!.bounds.left, 0.2);
      expect(c.state.current!.selection.markers.last, inLeft);
      expect(c.state.notice, isNull);
    });

    test('(S) a larger Area keeps more', () async {
      engine.answer = (_) => ConfidenceMask(
        20,
        10,
        Uint8List.fromList([for (var i = 0; i < 200; i++) 255 - i % 20 * 12]),
      );
      await lift();
      await c.invert();
      await c.endArea(30);
      final small = c.object!.bounds.left;
      await c.endArea(70);
      expect(c.object!.bounds.left, lessThan(small));
      expect(c.area, closeTo(70, 1e-9));
    });

    test('(T) an Include the rest still misses is told', () async {
      await liftLeft();
      await c.invert();
      final before = c.object;
      // The engine goes on taking the left half.
      await c.tap(inLeft);
      expect(
        c.state.notice!.message,
        'Could not include this spot. Try a larger Area.',
      );
      expect(c.state.notice!.isError, isFalse);
      expect(c.object, same(before));
      expect(c.state.steps, hasLength(3));

      await c.endArea(100);
      await c.tap(inLeft);
      expect(c.state.notice!.message, 'Could not include this spot.');
      expect(c.state.steps, hasLength(4));
    });

    test('(U) one on a sure part apart from the object is in', () async {
      await liftLeft();
      await c.invert();
      engine.answer = (_) => columns((x) => x < 4 || x >= 16);
      await c.tap(const SelectionPoint.include(0.9, 0.5));
      expect(c.state.notice, isNull);
      expect(c.state.steps, hasLength(4));
    });

    test('(V) an Exclude that stays in is told', () async {
      await liftLeft();
      await c.invert();
      final before = c.object;
      engine.answer = (_) => columns((x) => x < 10);
      const spot = SelectionPoint.exclude(0.9, 0.5);
      await c.tap(spot);
      expect(
        c.state.notice!.message,
        'Could not exclude this spot. Try a smaller Area.',
      );
      expect(c.state.notice!.isError, isFalse);
      expect(c.object, same(before));
      expect(c.state.steps, hasLength(3));

      await c.endArea(1);
      await c.tap(spot);
      expect(c.state.notice!.message, 'Could not exclude this spot.');
    });

    test('(W) when nothing would be left, the outline stays', () async {
      engine.answer = (_) => columns((_) => true);
      await lift();
      final before = c.object;
      await c.invert();
      expect(c.object, same(before));
      expect(c.state.notice!.message, 'No object found here');
      expect(c.state.steps, hasLength(1));
      expect(c.state.busy, isFalse);

      engine.answer = null;
      c.close();
      await liftLeft();
      await c.invert();
      engine.answer = (_) => columns((_) => true);
      await c.tap(const SelectionPoint.exclude(0.9, 0.5));
      expect(c.state.notice!.message, 'No object found here');
      expect(c.state.steps, hasLength(3));
    });

    test('(X) not while the slider is held or a point is added', () async {
      await liftLeft();
      await c.dragArea(60);
      await c.invert();
      expect(c.state.current!.selection.inverted, isFalse);
      await c.endArea(60);
      expect(c.state.steps, hasLength(3));

      final slow = Completer<ConfidenceMask?>();
      engine.answer = (_) => slow.future;
      final tap = c.tap(right);
      expect(c.state.canInvert, isFalse);
      await c.invert();
      slow.complete(engine.half(const [right]));
      await tap;
      expect(c.state.steps, hasLength(4));
      expect(c.state.current!.selection.inverted, isFalse);
      expect(c.state.canInvert, isTrue);
    });

    test('(Y) a tap waiting for it is meant as it then stands', () async {
      await liftLeft();
      final inverted = c.invert();
      expect(c.state.busy, isTrue);
      engine.answer = (_) => columns((x) => x < 4);
      final tapped = c.tap(inLeft);
      await Future.wait([inverted, tapped]);
      expect(engine.asked.last.last, const SelectionPoint.exclude(0.25, 0.5));
      expect(c.state.steps, hasLength(4));
    });
  });

  group('lasso', () {
    late DrawnRenderer renderer;
    const include = PointMode.include;
    const exclude = PointMode.exclude;

    /// How large the 20 x 10 picture is on screen.
    const shown = ui.Size(400, 200);

    List<ui.Offset> box(double l, double t, double r, double b) => [
      ui.Offset(l, t),
      ui.Offset(r, t),
      ui.Offset(r, b),
      ui.Offset(l, b),
      ui.Offset(l, t),
    ];

    Future<int> alphaAt(double x, double y) async {
      final image = c.object!.alpha;
      final data = (await image.toByteData())!;
      final at = (y * 10).floor() * 20 + (x * 20).floor();
      return data.getUint8(at * 4 + 3);
    }

    /// Lifts the left half.
    setUp(() async {
      renderer = DrawnRenderer();
      c = CutoutController(engine: engine, renderer: renderer);
      await c.checkSupport();
      await lift();
      await c.endArea(40);
    });

    final corner = box(0, 0, 0.25, 0.5);
    final beside = box(0.6, 0, 1, 0.5);

    test(
      '(a) Exclude takes a part away, as a step without the engine',
      () async {
        final asked = engine.asked.length;
        expect(await alphaAt(0.1, 0.2), 255);
        await c.lasso(exclude, corner, shown: shown, byFinger: false);
        expect(await alphaAt(0.1, 0.2), 0);
        expect(await alphaAt(0.4, 0.2), 255);
        expect(c.state.steps, hasLength(3));
        expect(c.state.current!.selection.markers.single.mode, exclude);
        expect(engine.asked, hasLength(asked));
        expect(c.state.busy, isFalse);
        expect(c.state.notice, isNull);
        await c.undo();
        expect(await alphaAt(0.1, 0.2), 255);
        await c.redo();
        expect(await alphaAt(0.1, 0.2), 0);
      },
    );

    test('(b) Include adds a part', () async {
      await c.lasso(include, beside, shown: shown, byFinger: false);
      expect(await alphaAt(0.8, 0.2), 255);
      expect(await alphaAt(0.8, 0.8), 0);
      expect(c.object!.bounds.right, 1);
    });

    test('(o) the part goes up to the edge found, not the line', () async {
      renderer.edge = box(0, 0, 0.4, 0.5);
      await c.lasso(exclude, corner, shown: shown, byFinger: false);
      expect(await alphaAt(0.35, 0.2), 0);
      expect(await alphaAt(0.45, 0.2), 255);
    });

    test('(c) points elsewhere and the Area leave it as it is', () async {
      await c.lasso(exclude, corner, shown: shown, byFinger: false);
      await c.tap(low);
      expect(c.state.steps, hasLength(4));
      expect(await alphaAt(0.1, 0.2), 0);
      await c.dragArea(70);
      await c.endArea(90);
      expect(await alphaAt(0.1, 0.2), 0);
      expect(await alphaAt(0.1, 0.9), 255);
    });

    test('(d) an opposite point in it brings it back', () async {
      await c.lasso(exclude, corner, shown: shown, byFinger: false);
      await c.tap(const SelectionPoint.include(0.1, 0.2));
      expect(c.state.notice, isNull);
      expect(c.state.current!.selection.regions, isEmpty);
      expect(await alphaAt(0.1, 0.2), 255);
    });

    test('(e) an include point in an added one is in already', () async {
      await c.lasso(include, beside, shown: shown, byFinger: false);
      // The engine goes on with the left half only.
      final mask = engine.half(const [left]);
      engine.answer = (_) => mask;
      await c.tap(const SelectionPoint.include(0.8, 0.2));
      expect(c.state.notice, isNull);
      expect(c.state.steps, hasLength(4));
      await c.tap(const SelectionPoint.include(0.8, 0.9));
      expect(c.state.notice, isNotNull);
    });

    test('(f) inverted, Exclude still takes away and Include adds', () async {
      await c.invert();
      expect(await alphaAt(0.8, 0.2), 255);
      await c.lasso(exclude, beside, shown: shown, byFinger: false);
      expect(await alphaAt(0.8, 0.2), 0);
      await c.lasso(include, corner, shown: shown, byFinger: false);
      expect(await alphaAt(0.1, 0.2), 255);
      expect(c.state.current!.selection.markers.map((m) => m.mode), [
        exclude,
        include,
      ]);
    });

    test(
      '(g) a line that goes round nothing is told, and is no step',
      () async {
        await c.undo();
        final before = c.state.steps;
        final object = c.object;
        for (final line in [
          // A swipe, one to and fro, and one point.
          [const ui.Offset(0.1, 0.5), const ui.Offset(0.8, 0.6)],
          box(0.1, 0.5, 0.9, 0.5),
          [const ui.Offset(0.1, 0.5)],
        ]) {
          await c.lasso(exclude, line, shown: shown, byFinger: false);
          expect(c.state.notice!.message, 'Draw a loop around the area.');
          expect(c.state.notice!.isError, isFalse);
          expect(c.state.steps, before);
          expect(c.state.canRedo, isTrue);
          expect(c.object, same(object));
        }
        expect(renderer.bands, isEmpty);
      },
    );

    test('(h) one drawn meanwhile is told without ending the work', () async {
      final slow = Completer<ConfidenceMask?>();
      engine.answer = (_) => slow.future;
      final tap = c.tap(low);
      await c.lasso(exclude, [ui.Offset.zero], shown: shown, byFinger: false);
      expect(c.state.notice, isNotNull);
      expect((c.state.busy, c.state.pressed), (true, low));
      slow.complete(engine.half(const [low]));
      await tap;
      expect(c.state.steps, hasLength(3));
    });

    test('(i) it may move 5 px on screen: 3 to 16 of the picture', () async {
      for (final width in [10.0, 20.0, 100.0]) {
        await c.lasso(
          exclude,
          corner,
          shown: ui.Size(width, 200),
          byFinger: false,
        );
        await c.undo();
      }
      expect(renderer.bands, [10, 5, 3]);
      await c.lasso(
        exclude,
        corner,
        shown: const ui.Size(5, 200),
        byFinger: false,
      );
      expect(renderer.bands.last, 16);
    });

    test('(j) nothing left: the outline stays, with a notice', () async {
      final before = c.object;
      await c.lasso(exclude, box(0, 0, 1, 1), shown: shown, byFinger: false);
      expect(c.object, same(before));
      expect(c.state.notice!.message, 'No object found here');
      expect(c.state.steps, hasLength(2));
      expect(c.state.busy, isFalse);
    });

    test('(k) one that fails says so; the next goes on', () async {
      renderer.snapError = StateError('broken');
      renderer.snapping = Completer();
      final notices = <String>[];
      c.addListener(() {
        final n = c.state.notice;
        if (n != null) notices.add(n.message);
      });
      final first = c.lasso(exclude, corner, shown: shown, byFinger: false);
      final second = c.tap(low);
      renderer.snapping!.complete();
      await Future.wait([first, second]);
      expect(notices.single, contains('Failed to cut out object: '));
      expect(c.state.steps, hasLength(3));
      expect(c.state.current!.selection.regions, isEmpty);
    });

    test('(l) loops and taps are done in the order they came', () async {
      renderer.snapping = Completer();
      final first = c.lasso(exclude, corner, shown: shown, byFinger: false);
      expect(c.state.busy, isTrue);
      expect(c.state.pressed!.mode, exclude);
      expect(c.state.pressed!.x, closeTo(0.125, 1e-9));
      final second = c.tap(low);
      final third = c.lasso(include, beside, shown: shown, byFinger: false);
      renderer.snapping!.complete();
      await Future.wait([first, second, third]);
      final steps = c.state.steps.skip(2).map((s) => s.selection).toList();
      expect(steps, hasLength(3));
      expect(steps[0].regions.map((r) => r.mode), [exclude]);
      expect(steps[1].points.last, low);
      expect(steps[1].regions, hasLength(1));
      expect(steps[2].regions.map((r) => r.mode), [exclude, include]);
      expect(c.state.pressed, isNull);
    });

    test('(m) one drawn while the slider is held waits for it', () async {
      await c.dragArea(60);
      await c.lasso(exclude, corner, shown: shown, byFinger: false);
      expect(c.state.steps, hasLength(2));
      await c.endArea(60);
      expect(c.state.steps, hasLength(4));
      expect(c.area, closeTo(60, 1e-9));
      expect(await alphaAt(0.1, 0.2), 0);
    });

    group('with a finger', () {
      test('(p) it is up to 15 px off on screen, however large', () async {
        for (final width in [10.0, 20.0, 100.0]) {
          final size = ui.Size(width, 200);
          await c.lasso(exclude, corner, shown: size, byFinger: true);
          await c.undo();
        }
        expect(renderer.reaches, [30, 15, 3]);
        expect(renderer.bands, isEmpty);
      });

      test('(q) the part is what was found, holes left out', () async {
        renderer.found = [
          box(0, 0, 0.5, 1),
          box(0.1, 0.2, 0.3, 0.8).reversed.toList(),
        ];
        await c.lasso(exclude, corner, shown: shown, byFinger: true);
        expect(await alphaAt(0.4, 0.5), 0);
        expect(await alphaAt(0.2, 0.5), 255);
        final region = c.state.current!.selection.regions.single;
        expect(region.lines, renderer.found);
        expect(region.mode, exclude);
        await c.invert();
        await c.lasso(include, corner, shown: shown, byFinger: true);
        expect(c.state.current!.selection.regions.last.mode, exclude);
      });

      test('(r) one that fails says so; the next goes on', () async {
        renderer.snapError = StateError('broken');
        await c.lasso(exclude, corner, shown: shown, byFinger: true);
        expect(c.state.notice!.isError, isTrue);
        expect(c.state.steps, hasLength(2));
        renderer.snapError = null;
        await c.lasso(exclude, corner, shown: shown, byFinger: true);
        expect(c.state.steps, hasLength(3));
      });

      test('(s) in turn with the mouse, and forgotten on close', () async {
        renderer.snapping = Completer();
        final first = c.lasso(exclude, corner, shown: shown, byFinger: true);
        final second = c.lasso(include, beside, shown: shown, byFinger: false);
        expect((renderer.reaches.length, renderer.bands.length), (1, 0));
        renderer.snapping!.complete();
        await Future.wait([first, second]);
        expect((renderer.reaches.length, renderer.bands.length), (1, 1));
        renderer.snapping = Completer();
        final third = c.lasso(exclude, corner, shown: shown, byFinger: true);
        c.close();
        renderer.snapping!.complete();
        await third;
        expect(c.state.status, CutoutStatus.idle);
        expect(c.object, isNull);
      });
    });

    test('(n) close forgets it, and those that wait', () async {
      renderer.snapping = Completer();
      final first = c.lasso(exclude, corner, shown: shown, byFinger: false);
      final second = c.lasso(exclude, beside, shown: shown, byFinger: false);
      c.close();
      renderer.snapping!.complete();
      await Future.wait([first, second]);
      expect(renderer.bands, hasLength(1));
      expect(c.state.status, CutoutStatus.idle);
      expect(c.state.notice, isNull);
      expect(c.object, isNull);
      await c.lasso(exclude, corner, shown: shown, byFinger: false);
      expect(renderer.bands, hasLength(1));
      expect(c.state.status, CutoutStatus.idle);
      await lift();
      expect(c.state.steps, hasLength(1));
    });
  });

  test('(q) close lets go of everything', () async {
    await lift();
    c.close();
    expect(c.object, isNull);
    expect(c.picture, isNull);
    expect(engine.releases, 1);
    await lift();
    expect(c.state.status, CutoutStatus.lifted);
  });

  test('(r) dispose during work neither throws nor notifies', () async {
    final late = Completer<ConfidenceMask?>();
    engine.answer = (_) => late.future;
    final started = lift();
    await pumpEventQueue();
    c.dispose();
    late.complete(engine.half(const [left]));
    await started;
    expect(engine.releases, 1);
  });

  test('(s) the PNG has the object\'s own size', () async {
    await lift();
    await c.endArea(40);
    final png = await c.encodePng();
    final codec = await ui.instantiateImageCodec(png);
    final image = (await codec.getNextFrame()).image;
    expect((image.width, image.height), (10, 10));
  });
}
