import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/confidence_mask.dart';
import 'package:epud_image_extractor/models/cutout_selection.dart';
import 'package:epud_image_extractor/models/cutout_state.dart';
import 'package:epud_image_extractor/services/cutout_controller.dart';
import 'package:epud_image_extractor/services/cutout_renderer.dart';

import '../helpers/cutout_fixture.dart';

const left = SelectionPoint.include(0.1, 0.5);
const right = SelectionPoint.include(0.9, 0.5);

/// Holds each cut back until [gate] opens.
class SlowRenderer extends CutoutRenderer {
  Completer<void>? gate;

  @override
  Future<CutoutObject?> cut(
    ConfidenceMask mask, {
    required double cut,
    required double halfWidth,
    required Iterable<SelectionPoint> seeds,
  }) async {
    await gate?.future;
    return super.cut(mask, cut: cut, halfWidth: halfWidth, seeds: seeds);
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

    test('(j) nothing left keeps the lifted object with a notice', () async {
      await lift();
      final before = c.object;
      engine.answer = (_) => null;
      await c.tap(const SelectionPoint.exclude(0.1, 0.5));
      expect(c.object, same(before));
      expect(c.state.notice!.isError, isFalse);
    });

    test('(k) a tap while one is computed is ignored', () async {
      await lift();
      final slow = Completer<ConfidenceMask?>();
      engine.answer = (_) => slow.future;
      final first = c.tap(right);
      expect(c.state.busy, isTrue);
      await c.tap(left);
      expect(engine.asked, hasLength(2));
      slow.complete(engine.half(const [right]));
      await first;
      expect(c.state.busy, isFalse);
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

  test('(p) undo takes back a tap', () async {
    await lift();
    await c.tap(right);
    await c.undo();
    expect(c.object!.bounds.left, 0);
    expect(c.state.current!.selection.points, [left]);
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
