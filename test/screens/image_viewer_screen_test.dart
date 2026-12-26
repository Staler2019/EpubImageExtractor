import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/repositories/epub_repository.dart';
import 'package:epud_image_extractor/screens/image_viewer_route.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/services/directory_selector.dart';

class FakeSelector implements DirectorySelector {
  FakeSelector(this.result);
  final String? result;

  @override
  Future<String?> selectDirectory(BuildContext context) async => result;
}

class FakeRepository extends EpubRepository {
  final saved = <String>[];

  @override
  Future<String> saveImage(BookImage image, String directoryPath) async {
    saved.add(image.name);
    return '$directoryPath/${image.name}';
  }
}

final images = [
  for (var i = 1; i <= 3; i++)
    BookImage(
      id: 'image$i',
      name: 'test_image$i.jpg',
      mimeType: 'image/jpeg',
      data: Uint8List.fromList([1, 2, 3, 4]),
    ),
];

final fakeRepo = FakeRepository();
final changed = <int>[];

Future<void> openViewer(
  WidgetTester tester, {
  int index = 0,
  bool disableAnimations = false,
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(384, 854);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  changed.clear();
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              imageViewerRoute(
                context,
                images: images,
                initialIndex: index,
                directorySelector: FakeSelector('/out'),
                repository: fakeRepo,
                onIndexChanged: changed.add,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  if (settle) await tester.pumpAndSettle();
}

Matrix4 currentTransform(WidgetTester tester) => tester
    .widget<Transform>(find.byKey(const Key('viewer-current-transform')))
    .transform;

double currentScale(WidgetTester tester) => currentTransform(tester).storage[0];

double currentDy(WidgetTester tester) => currentTransform(tester).storage[13];

double pagePixels(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView)).controller!.position.pixels;

Matcher get viewerOpen => findsOneWidget;

Future<void> move(
  WidgetTester t,
  TestGesture g,
  Offset total, {
  int steps = 10,
  int ms = 16,
}) async {
  for (var i = 0; i < steps; i++) {
    await g.moveBy(total / steps.toDouble());
    await t.pump(Duration(milliseconds: ms));
  }
}

Future<void> moveBoth(
  WidgetTester t,
  TestGesture a,
  TestGesture b,
  Offset da,
  Offset db, {
  int steps = 10,
}) async {
  for (var i = 0; i < steps; i++) {
    await a.moveBy(da / steps.toDouble());
    await b.moveBy(db / steps.toDouble());
    await t.pump(const Duration(milliseconds: 16));
  }
}

Future<(TestGesture, TestGesture)> twoDown(WidgetTester t) async {
  final a = await t.startGesture(const Offset(152, 400));
  final b = await t.startGesture(const Offset(232, 400));
  return (a, b);
}

/// Pinch out to 2x (finger distance 80 -> 160) and back, ending at scale 1.
Future<void> pinchOutAndBack(
  WidgetTester t,
  TestGesture a,
  TestGesture b, {
  Offset drift = Offset.zero,
}) async {
  await moveBoth(t, a, b, const Offset(-40, 0) + drift, const Offset(40, 0));
  await moveBoth(t, a, b, const Offset(70, 0) - drift, const Offset(-70, 0));
}

Future<void> flingLeft(WidgetTester t) async {
  await t.fling(find.byType(PageView), const Offset(-250, 0), 1500);
  await t.pumpAndSettle();
}

void main() {
  group('layout', () {
    testWidgets('shows title, name, type and size, bars and Save', (
      tester,
    ) async {
      await openViewer(tester);
      expect(find.text('Image 1 of 3'), findsOneWidget);
      expect(find.text('test_image1.jpg'), findsOneWidget);
      expect(find.text('image/jpeg · 4 B'), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(find.byTooltip('Previous image'), findsOneWidget);
      expect(find.byTooltip('Next image'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('background is fixed black', (tester) async {
      await openViewer(tester);
      final m = tester.widget<Material>(
        find.byKey(const Key('viewer-background')),
      );
      expect(m.color, Colors.black);
    });

    testWidgets('Previous disabled on first, Next disabled on last', (
      tester,
    ) async {
      await openViewer(tester);
      IconButton btn(IconData icon) =>
          tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon));
      expect(btn(Icons.chevron_left).onPressed, isNull);
      expect(btn(Icons.chevron_right).onPressed, isNotNull);
    });

    testWidgets('Next disabled on the last picture', (tester) async {
      await openViewer(tester, index: 2);
      expect(find.text('Image 3 of 3'), findsOneWidget);
      final next = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.chevron_right),
      );
      expect(next.onPressed, isNull);
    });

    testWidgets('Next moves to Image 2 of 3 and reports the index', (
      tester,
    ) async {
      await openViewer(tester);
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      expect(find.text('Image 2 of 3'), findsOneWidget);
      expect(changed, [1]);
    });

    testWidgets('Close pops the viewer', (tester) async {
      await openViewer(tester);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), findsNothing);
    });
  });

  group('one finger paging', () {
    testWidgets('fling left changes to the next picture', (tester) async {
      await openViewer(tester);
      await flingLeft(tester);
      expect(find.text('Image 2 of 3'), findsOneWidget);
    });
  });

  group('two fingers', () {
    testWidgets('staggered pinch zooms without paging or dismissing', (
      tester,
    ) async {
      await openViewer(tester);
      final a = await tester.startGesture(const Offset(152, 400));
      await move(tester, a, const Offset(20, 20), steps: 4);
      final b = await tester.startGesture(const Offset(300, 420));
      await moveBoth(tester, a, b, const Offset(-20, 0), const Offset(20, 0));
      await moveBoth(tester, a, b, const Offset(30, 0), const Offset(30, 0));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(find.text('Image 1 of 3'), findsOneWidget);
      expect(currentDy(tester), lessThanOrEqualTo(0));
      expect(currentScale(tester), greaterThan(1));
      expect(find.byType(ImageViewerScreen), viewerOpen);
    });

    testWidgets('fast first finger then a second: viewer stays open', (
      tester,
    ) async {
      await openViewer(tester);
      final a = await tester.startGesture(const Offset(100, 300));
      for (var i = 1; i <= 5; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        await a.moveBy(
          const Offset(15, 15),
          timeStamp: Duration(milliseconds: 8 * i),
        );
      }
      final b = await tester.startGesture(const Offset(250, 300));
      await tester.pump(const Duration(milliseconds: 8));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), viewerOpen);
      expect(find.text('Image 1 of 3'), findsOneWidget);
    });

    for (final drag in [
      ('150 dp down', const Offset(0, 150)),
      ('200 dp sideways', const Offset(-200, 0)),
    ]) {
      testWidgets('lift one after a pinch back to 1x, other drags ${drag.$1}', (
        tester,
      ) async {
        await openViewer(tester);
        final (a, b) = await twoDown(tester);
        await pinchOutAndBack(tester, a, b);
        expect(currentScale(tester), 1);
        for (var i = 1; i <= 3; i++) {
          await b.moveBy(
            const Offset(0, 10),
            timeStamp: Duration(milliseconds: 8 * i),
          );
        }
        await b.up();
        await move(tester, a, drag.$2);
        await tester.pump(const Duration(milliseconds: 300));
        await a.up();
        await tester.pumpAndSettle();
        expect(find.byType(ImageViewerScreen), viewerOpen);
        expect(find.text('Image 1 of 3'), findsOneWidget);
      });
    }

    testWidgets('lift both with no move between: fresh fling still pages', (
      tester,
    ) async {
      await openViewer(tester);
      final (a, b) = await twoDown(tester);
      await pinchOutAndBack(tester, a, b);
      await b.up();
      await a.up();
      await tester.pumpAndSettle();
      await flingLeft(tester);
      expect(find.text('Image 2 of 3'), findsOneWidget);
    });

    testWidgets('lift both with no move between: fresh drag down closes', (
      tester,
    ) async {
      await openViewer(tester);
      final (a, b) = await twoDown(tester);
      await pinchOutAndBack(tester, a, b);
      await b.up();
      await a.up();
      await tester.pumpAndSettle();
      final c = await tester.startGesture(const Offset(192, 300));
      await move(tester, c, const Offset(0, 150));
      await c.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), findsNothing);
    });

    testWidgets('page drag joined by a second finger is put back at once', (
      tester,
    ) async {
      await openViewer(tester);
      final a = await tester.startGesture(const Offset(300, 400));
      await move(tester, a, const Offset(-154, 0));
      expect(pagePixels(tester), greaterThan(0));
      final b = await tester.startGesture(const Offset(100, 600));
      expect(pagePixels(tester), 0);
      await b.up();
      await a.up();
      await tester.pumpAndSettle();
      expect(find.text('Image 1 of 3'), findsOneWidget);
      await flingLeft(tester);
      expect(find.text('Image 2 of 3'), findsOneWidget);
    });

    testWidgets('dismiss drag joined by a second finger is put back at once', (
      tester,
    ) async {
      await openViewer(tester);
      final a = await tester.startGesture(const Offset(192, 300));
      await move(tester, a, const Offset(0, 150));
      expect(currentDy(tester), greaterThan(100));
      final b = await tester.startGesture(const Offset(100, 600));
      await tester.pump();
      expect(currentDy(tester), 0);
      await b.up();
      await a.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), viewerOpen);
    });

    testWidgets('pinch back to 1x with drift leaves no translation', (
      tester,
    ) async {
      await openViewer(tester);
      final (a, b) = await twoDown(tester);
      await pinchOutAndBack(tester, a, b, drift: const Offset(30, 0));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(currentScale(tester), 1);
      expect(currentTransform(tester).storage[12], 0);
      expect(currentDy(tester), 0);
    });

    testWidgets('second finger lands and lifts, first then moves sideways', (
      tester,
    ) async {
      await openViewer(tester);
      final a = await tester.startGesture(const Offset(192, 400));
      final b = await tester.startGesture(const Offset(260, 400));
      await b.up();
      await move(tester, a, const Offset(-200, 0));
      await tester.pump(const Duration(milliseconds: 300));
      await a.up();
      await tester.pumpAndSettle();
      expect(find.text('Image 1 of 3'), findsOneWidget);
    });
  });

  group('zoomed', () {
    testWidgets('pan past the right edge hands over to the next picture', (
      tester,
    ) async {
      await openViewer(tester);
      final (a, b) = await twoDown(tester);
      await moveBoth(tester, a, b, const Offset(-40, 0), const Offset(40, 0));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(currentScale(tester), greaterThan(1.5));
      final c = await tester.startGesture(const Offset(350, 400));
      await move(tester, c, const Offset(-340, 0), steps: 20);
      // Before release the PageView follows the finger past the edge.
      expect(pagePixels(tester), greaterThan(384 * 0.25));
      await c.up();
      await tester.pumpAndSettle();
      expect(find.text('Image 2 of 3'), findsOneWidget);
      expect(currentScale(tester), 1);
    });

    testWidgets('pan past the edge and back inside stays on the picture', (
      tester,
    ) async {
      await openViewer(tester);
      final (a, b) = await twoDown(tester);
      await moveBoth(tester, a, b, const Offset(-40, 0), const Offset(40, 0));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      final c = await tester.startGesture(const Offset(350, 400));
      await move(tester, c, const Offset(-250, 0), steps: 20);
      await move(tester, c, const Offset(250, 0), steps: 20);
      await tester.pump(const Duration(milliseconds: 300));
      await c.up();
      await tester.pumpAndSettle();
      expect(find.text('Image 1 of 3'), findsOneWidget);
    });

    testWidgets('leaving a zoomed page resets its zoom', (tester) async {
      await openViewer(tester);
      final (a, b) = await twoDown(tester);
      await moveBoth(tester, a, b, const Offset(-40, 0), const Offset(40, 0));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(currentScale(tester), greaterThan(1));
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous image'));
      await tester.pumpAndSettle();
      expect(find.text('Image 1 of 3'), findsOneWidget);
      expect(currentScale(tester), 1);
    });
  });

  group('system gesture inset', () {
    testWidgets('one pointer starting in the left inset changes nothing', (
      tester,
    ) async {
      await openViewer(tester, index: 1);
      tester.view.systemGestureInsets = const FakeViewPadding(left: 19);
      await tester.pump();
      final a = await tester.startGesture(const Offset(5, 400));
      await move(tester, a, const Offset(200, 0));
      await tester.pump(const Duration(milliseconds: 300));
      await a.up();
      await tester.pumpAndSettle();
      expect(find.text('Image 2 of 3'), findsOneWidget);
      expect(find.byType(ImageViewerScreen), viewerOpen);
    });
  });

  group('drag down', () {
    testWidgets('150 dp closes the viewer', (tester) async {
      await openViewer(tester);
      final a = await tester.startGesture(const Offset(192, 300));
      await move(tester, a, const Offset(0, 150));
      await tester.pump(const Duration(milliseconds: 300));
      await a.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), findsNothing);
    });

    testWidgets('60 dp slowly springs back', (tester) async {
      await openViewer(tester);
      final a = await tester.startGesture(const Offset(192, 300));
      await move(tester, a, const Offset(0, 60), ms: 100);
      await tester.pump(const Duration(milliseconds: 300));
      await a.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), viewerOpen);
      expect(currentDy(tester), 0);
    });

    testWidgets('dragging up does nothing', (tester) async {
      await openViewer(tester);
      final a = await tester.startGesture(const Offset(192, 500));
      await move(tester, a, const Offset(0, -150));
      await tester.pump(const Duration(milliseconds: 300));
      await a.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), viewerOpen);
      expect(find.text('Image 1 of 3'), findsOneWidget);
      expect(currentDy(tester), 0);
    });
  });

  group('strip', () {
    testWidgets('dragging the strip changes the picture live', (tester) async {
      await openViewer(tester);
      await tester.drag(find.byType(ListView), const Offset(-116, 0));
      await tester.pumpAndSettle();
      expect(find.text('Image 3 of 3'), findsOneWidget);
      expect(changed, contains(2));
    });

    testWidgets('tapping a thumbnail jumps to it', (tester) async {
      await openViewer(tester);
      await tester.tap(find.byKey(const Key('viewer-thumb-2')));
      await tester.pumpAndSettle();
      expect(find.text('Image 3 of 3'), findsOneWidget);
    });
  });

  group('save', () {
    testWidgets('Save writes the current picture and reports the path', (
      tester,
    ) async {
      fakeRepo.saved.clear();
      await openViewer(tester);
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump();
      expect(fakeRepo.saved, ['test_image1.jpg']);
      expect(find.text('Image saved to /out/test_image1.jpg'), findsOneWidget);
    });
  });

  group('route', () {
    testWidgets('with animations on it fades in over time', (tester) async {
      await openViewer(tester, settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final fade = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byType(ImageViewerScreen),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(fade.opacity.value, lessThan(1));
      await tester.pumpAndSettle();
    });

    testWidgets('with animations disabled it settles at once', (tester) async {
      await openViewer(tester, disableAnimations: true, settle: false);
      await tester.pump();
      expect(find.byType(ImageViewerScreen), findsOneWidget);
      final fade = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byType(ImageViewerScreen),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(fade.opacity.value, 1);
    });
  });

  group('embedded', () {
    var closed = 0;
    final notified = <int>[];

    Widget host({
      int initialIndex = 0,
      bool showStrip = true,
      bool useHero = true,
      VoidCallback? onClose,
    }) {
      return MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('HOST')),
          body: ImageViewerScreen(
            images: images,
            initialIndex: initialIndex,
            directorySelector: FakeSelector('/out'),
            repository: fakeRepo,
            showStrip: showStrip,
            useHero: useHero,
            onClose: onClose,
            onIndexChanged: notified.add,
          ),
        ),
      );
    }

    Future<void> pumpHost(WidgetTester tester, Widget w) async {
      tester.view.physicalSize = const Size(384, 854);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      closed = 0;
      notified.clear();
      await tester.pumpWidget(w);
      await tester.pumpAndSettle();
    }

    testWidgets('showStrip false hides the thumbnail strip', (tester) async {
      await pumpHost(tester, host(showStrip: false));
      expect(find.byKey(const Key('viewer-thumb-0')), findsNothing);
    });

    testWidgets('showStrip defaults to showing it', (tester) async {
      await pumpHost(tester, host());
      expect(find.byKey(const Key('viewer-thumb-0')), findsOneWidget);
    });

    testWidgets('useHero false builds no Hero', (tester) async {
      await pumpHost(tester, host(useHero: false));
      expect(find.byType(Hero), findsNothing);
    });

    testWidgets('useHero defaults to wrapping pages in a Hero', (tester) async {
      await pumpHost(tester, host());
      expect(find.byType(Hero), findsWidgets);
    });

    testWidgets('Close calls onClose once and stays on the route', (
      tester,
    ) async {
      await pumpHost(tester, host(onClose: () => closed++));
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(closed, 1);
      expect(find.text('HOST'), findsOneWidget);
      expect(find.byType(ImageViewerScreen), findsOneWidget);
    });

    testWidgets('drag-down 200 dp calls onClose once', (tester) async {
      await pumpHost(tester, host(onClose: () => closed++));
      final a = await tester.startGesture(const Offset(192, 300));
      await move(tester, a, const Offset(0, 200));
      await tester.pump(const Duration(milliseconds: 300));
      await a.up();
      await tester.pumpAndSettle();
      expect(closed, 1);
      expect(find.text('HOST'), findsOneWidget);
    });

    testWidgets('initialIndex 0 to 2 jumps after one extra pump', (
      tester,
    ) async {
      await pumpHost(tester, host());
      await tester.pumpWidget(host(initialIndex: 2));
      await tester.pump();
      expect(find.text('Image 3 of 3'), findsOneWidget);
      expect(notified, isEmpty);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('initialIndex 0 to 1 slides over 300 ms', (tester) async {
      await pumpHost(tester, host());
      await tester.pumpWidget(host(initialIndex: 1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Image 2 of 3'), findsOneWidget);
      expect(pagePixels(tester), 384);
      expect(notified, isEmpty);
    });

    testWidgets('Next still reports the change once', (tester) async {
      await pumpHost(tester, host());
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      expect(notified, [1]);
    });
  });
}
