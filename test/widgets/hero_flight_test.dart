import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/hero_rect.dart';
import 'package:epud_image_extractor/widgets/hero_flight.dart';

import '../helpers/png_fixture.dart';

const _picture = Size(300, 400);
const _cell = Rect.fromLTWH(10, 10, 100, 100);
const _area = Rect.fromLTWH(0, 0, 400, 600);
final _flight = find.byKey(const Key('hero-flight'));

/// The rects of the flight's first clipRect and drawImageRect, in its local
/// coordinates; null when it drew no picture.
({Rect? clip, Rect? src, Rect? dst}) _painted(WidgetTester tester) {
  Rect? clip;
  Rect? src;
  Rect? dst;
  final box = tester.renderObject<RenderBox>(_flight);
  expect(
    box,
    paints..everything((method, args) {
      if (method == #clipRect && clip == null) clip = args[0] as Rect;
      if (method == #drawImageRect && dst == null) {
        src = args[1] as Rect;
        dst = args[2] as Rect;
      }
      return true;
    }),
  );
  return (clip: clip, src: src, dst: dst);
}

void _expectRect(Rect? actual, Rect expected) {
  expect(actual, isNotNull);
  expect(actual!.left, closeTo(expected.left, 0.01));
  expect(actual.top, closeTo(expected.top, 0.01));
  expect(actual.right, closeTo(expected.right, 0.01));
  expect(actual.bottom, closeTo(expected.bottom, 0.01));
}

void main() {
  late AnimationController controller;
  late MemoryImage image;

  Future<void> pumpFlight(
    WidgetTester tester, {
    Rect? Function()? cell,
    Rect? Function(Size picture)? shown,
    Rect? Function()? area,
  }) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final png = await makePng(tester, 300, 400);
    image = MemoryImage(png);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await precacheThumbnails(tester, tester.element(find.byType(SizedBox)), [
      image,
    ]);
    controller = AnimationController(
      vsync: const TestVSync(),
      duration: const Duration(milliseconds: 400),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Positioned.fill(
              child: HeroFlight(
                image: image,
                progress: controller,
                cell: cell ?? () => _cell,
                shown: shown ?? (size) => containFitRect(size, _area),
                area: area ?? () => _area,
              ),
            ),
          ],
        ),
      ),
    );
  }

  testWidgets('(a) at the start it draws the cover crop into the cell', (
    tester,
  ) async {
    await pumpFlight(tester);
    controller.forward();
    await tester.pump();
    final p = _painted(tester);
    _expectRect(p.dst, toFlightLocal(tester, _cell));
    _expectRect(p.src, coverSourceRect(_picture, _cell.size));
    controller.stop();
  });

  testWidgets('(b) half way the destination is the midpoint', (tester) async {
    await pumpFlight(tester);
    controller.forward();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.value, closeTo(0.5, 1e-9));
    _expectRect(
      _painted(tester).dst,
      toFlightLocal(
        tester,
        Rect.lerp(_cell, containFitRect(_picture, _area), 0.5)!,
      ),
    );
    controller.stop();
  });

  testWidgets('(c) after completion nothing is painted', (tester) async {
    await pumpFlight(tester);
    controller.forward();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.isCompleted, isTrue);
    expect(_flight, paintsNothing);
  });

  testWidgets('(d) a getter returning null paints nothing', (tester) async {
    await pumpFlight(tester, cell: () => null);
    controller.forward();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_flight, paintsNothing);
    controller.stop();
  });

  testWidgets('(e) the getters are read again on every frame', (tester) async {
    var box = _area;
    await pumpFlight(tester, shown: (size) => containFitRect(size, box));
    controller.forward();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final before = _painted(tester).dst;
    box = const Rect.fromLTWH(100, 0, 300, 300);
    await tester.pump(const Duration(milliseconds: 16));
    final after = _painted(tester).dst;
    expect(after, isNot(before));
    _expectRect(
      after,
      toFlightLocal(
        tester,
        Rect.lerp(_cell, containFitRect(_picture, box), controller.value)!,
      ),
    );
    controller.stop();
  });

  testWidgets('(f) near the end the picture is clipped to the area', (
    tester,
  ) async {
    const big = Rect.fromLTWH(-200, -300, 800, 1200);
    await pumpFlight(tester, shown: (size) => big);
    controller.forward();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 399));
    final t = controller.value;
    expect(t, lessThan(1));
    final clip = Rect.lerp(_cell, _area, t)!;
    final dst = Rect.lerp(_cell, big, t)!;
    expect(
      _flight,
      paints
        ..clipRect(rect: toFlightLocal(tester, clip))
        ..drawImageRect(destination: toFlightLocal(tester, dst)),
    );
    controller.stop();
  });
}
