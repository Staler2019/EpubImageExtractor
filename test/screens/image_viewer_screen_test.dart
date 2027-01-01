import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/repositories/epub_repository.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/services/directory_selector.dart';
import 'package:epud_image_extractor/utils/hero_rect.dart';
import 'package:epud_image_extractor/widgets/image_viewer_overlay.dart';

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

/// Holds the shown index the way the home screen does; 'open' shows [index].
class _ViewerHost extends StatefulWidget {
  const _ViewerHost({required this.index});

  final int index;

  @override
  State<_ViewerHost> createState() => _ViewerHostState();
}

class _ViewerHostState extends State<_ViewerHost> {
  int? shown;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: TextButton(
              onPressed: () => setState(() => shown = widget.index),
              child: const Text('open'),
            ),
          ),
          Positioned.fill(
            child: ImageViewerOverlay(
              images: images,
              shownIndex: shown,
              directorySelector: FakeSelector('/out'),
              repository: fakeRepo,
              onIndexChanged: (i) {
                changed.add(i);
                setState(() => shown = i);
              },
              onClose: () => setState(() => shown = null),
            ),
          ),
        ],
      ),
    );
  }
}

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
      home: _ViewerHost(index: index),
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

    testWidgets('Close closes the viewer', (tester) async {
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
    testWidgets('Save writes the current picture and names it', (tester) async {
      fakeRepo.saved.clear();
      await openViewer(tester);
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump();
      expect(fakeRepo.saved, ['test_image1.jpg']);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('test_image1.jpg'),
        ),
        findsOneWidget,
      );
    });
  });

  group('embedded', () {
    var closed = 0;
    final notified = <int>[];

    Widget host({
      int initialIndex = 0,
      bool showStrip = true,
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
            onClose: onClose ?? () {},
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

  group('tap hides the bars', () {
    final modes = <String>[];

    void chromeTest(
      String name,
      Future<void> Function(WidgetTester tester) body, {
      TargetPlatform platform = TargetPlatform.android,
    }) {
      testWidgets(name, (tester) async {
        modes.clear();
        debugDefaultTargetPlatformOverride = platform;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
              modes.add(call.arguments as String);
            }
            return null;
          },
        );
        try {
          await body(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        }
      });
    }

    double topH(WidgetTester t) =>
        t.getSize(find.byKey(const Key('viewer-top-bar'))).height;
    double bottomH(WidgetTester t) =>
        t.getSize(find.byKey(const Key('viewer-bottom-bar'))).height;
    double pictureH(WidgetTester t) => t.getSize(find.byType(PageView)).height;
    Offset pictureCentre(WidgetTester t) => t.getCenter(find.byType(PageView));

    Future<void> tapPicture(WidgetTester t) async {
      await t.tapAt(pictureCentre(t));
      await t.pumpAndSettle();
    }

    Future<void> zoomTo2x(WidgetTester t) async {
      final (a, b) = await twoDown(t);
      await moveBoth(t, a, b, const Offset(-40, 0), const Offset(40, 0));
      await a.up();
      await b.up();
      await t.pumpAndSettle();
    }

    void expectShown(WidgetTester t) {
      expect(topH(t), greaterThan(0));
      expect(bottomH(t), greaterThan(0));
    }

    void expectHidden(WidgetTester t) {
      expect(topH(t), 0);
      expect(bottomH(t), 0);
    }

    chromeTest('a: a tap fades the bars and grows the picture to full height', (
      tester,
    ) async {
      await openViewer(tester);
      final shownTop = topH(tester);
      final shownPicture = pictureH(tester);
      await tester.tapAt(pictureCentre(tester));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(topH(tester), inExclusiveRange(0, shownTop));
      expect(pictureH(tester), greaterThan(shownPicture));
      await tester.pumpAndSettle();
      expectHidden(tester);
      expect(pictureH(tester), 854);
      await tester.tap(find.byTooltip('Close'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), viewerOpen);
      expect(modes, ['SystemUiMode.immersiveSticky']);
    });

    chromeTest('b: another tap brings the bars back', (tester) async {
      await openViewer(tester);
      await tapPicture(tester);
      await tapPicture(tester);
      expectShown(tester);
      expect(topH(tester), 56);
      expect(modes, [
        'SystemUiMode.immersiveSticky',
        'SystemUiMode.edgeToEdge',
      ]);
    });

    chromeTest('c: swiping to another picture keeps the bars hidden', (
      tester,
    ) async {
      await openViewer(tester);
      await tapPicture(tester);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
      await tester.pumpAndSettle();
      expect(find.text('Image 2 of 3'), findsOneWidget);
      expectHidden(tester);
    });

    chromeTest('d: drag-down still closes while hidden; reopen shows bars', (
      tester,
    ) async {
      await openViewer(tester);
      await tapPicture(tester);
      final a = await tester.startGesture(const Offset(192, 300));
      await move(tester, a, const Offset(0, 150));
      await tester.pump(const Duration(milliseconds: 300));
      await a.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerScreen), findsNothing);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expectShown(tester);
    });

    chromeTest('e: unmounting while hidden restores the system bars', (
      tester,
    ) async {
      await openViewer(tester);
      await tapPicture(tester);
      await tester.pumpWidget(const SizedBox());
      expect(modes.last, 'SystemUiMode.edgeToEdge');
    });

    chromeTest('f: with animations disabled one pump is enough', (
      tester,
    ) async {
      await openViewer(tester, disableAnimations: true);
      await tester.tapAt(pictureCentre(tester));
      await tester.pump();
      expectHidden(tester);
    });

    for (final secondFirst in [true, false]) {
      chromeTest('g: two fingers without travel do not toggle '
          '(${secondFirst ? 'second' : 'first'} finger lifted first)', (
        tester,
      ) async {
        await openViewer(tester);
        final (a, b) = await twoDown(tester);
        if (secondFirst) {
          await b.up();
          await a.up();
        } else {
          await a.up();
          await b.up();
        }
        await tester.pumpAndSettle();
        expectShown(tester);
        expect(modes, isEmpty);
      });
    }

    chromeTest(
      'j: a press longer than the long-press timeout does not toggle',
      (tester) async {
        await openViewer(tester);
        final g = await tester.createGesture();
        await g.down(pictureCentre(tester), timeStamp: Duration.zero);
        await g.up(timeStamp: const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expectShown(tester);
        expect(modes, isEmpty);
      },
    );

    chromeTest('j: a finger moved 30 px then lifted does not toggle', (
      tester,
    ) async {
      await openViewer(tester);
      final a = await tester.startGesture(pictureCentre(tester));
      await move(tester, a, const Offset(0, -30), steps: 3);
      await a.up();
      await tester.pumpAndSettle();
      expectShown(tester);
      expect(modes, isEmpty);
    });

    chromeTest('m: a 12 px fling does not toggle', (tester) async {
      await openViewer(tester);
      await tester.fling(find.byType(PageView), const Offset(12, 0), 1000);
      await tester.pumpAndSettle();
      expectShown(tester);
      expect(modes, isEmpty);
    });

    chromeTest('n: an unmoved tap on a zoomed picture toggles', (tester) async {
      await openViewer(tester);
      await zoomTo2x(tester);
      expectShown(tester);
      expect(currentScale(tester), greaterThan(1.5));
      await tapPicture(tester);
      expectHidden(tester);
    });

    chromeTest('o: dragging a zoomed picture does not toggle', (tester) async {
      await openViewer(tester);
      await zoomTo2x(tester);
      final a = await tester.startGesture(pictureCentre(tester));
      await move(tester, a, const Offset(30, 0), steps: 3);
      await a.up();
      await tester.pumpAndSettle();
      expectShown(tester);
      expect(modes, isEmpty);
    });

    chromeTest(
      'p: a tap inside the system back-gesture inset does not toggle',
      (tester) async {
        await openViewer(tester);
        tester.view.systemGestureInsets = const FakeViewPadding(left: 19);
        await tester.pump();
        await tester.tapAt(const Offset(5, 400));
        await tester.pumpAndSettle();
        expectShown(tester);
        expect(modes, isEmpty);
      },
    );

    chromeTest('k: the bars ignore taps from the moment the hide starts', (
      tester,
    ) async {
      fakeRepo.saved.clear();
      await openViewer(tester);
      await tester.tapAt(pictureCentre(tester));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final bar = tester.getRect(find.byKey(const Key('viewer-bottom-bar')));
      expect(bar.contains(tester.getCenter(find.byTooltip('Close'))), isTrue);
      expect(bar.contains(tester.getCenter(find.text('Save'))), isTrue);
      await tester.tap(find.byTooltip('Close'), warnIfMissed: false);
      await tester.tap(find.text('Save'), warnIfMissed: false);
      await tester.pump();
      expect(find.byType(ImageViewerScreen), viewerOpen);
      expect(fakeRepo.saved, isEmpty);
      await tester.pumpAndSettle();
    });

    chromeTest('l: the drag timing is unchanged (40 px moves the picture 40)', (
      tester,
    ) async {
      await openViewer(tester);
      final a = await tester.startGesture(const Offset(192, 300));
      await move(tester, a, const Offset(0, 40), steps: 4);
      // 40.0 measured at 77434d1 for this same move.
      expect(currentDy(tester), 40.0);
      await a.up();
      await tester.pumpAndSettle();
    });

    chromeTest('h: on macOS a tap hides the bars without a system call', (
      tester,
    ) async {
      await openViewer(tester);
      await tapPicture(tester);
      expectHidden(tester);
      expect(modes, isEmpty);
    }, platform: TargetPlatform.macOS);

    chromeTest('i: onChromeHiddenChanged reports true then false', (
      tester,
    ) async {
      final calls = <bool>[];
      tester.view.physicalSize = const Size(384, 854);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: ImageViewerScreen(
            images: images,
            initialIndex: 0,
            directorySelector: FakeSelector('/out'),
            repository: fakeRepo,
            onClose: () {},
            onChromeHiddenChanged: calls.add,
          ),
        ),
      );
      await tapPicture(tester);
      await tapPicture(tester);
      expect(calls, [true, false]);
    });
  });

  group('probe', () {
    const picture = Size(300, 400);
    final area = find.byKey(const Key('viewer-picture-area'));

    Future<ViewerPictureProbe> pumpProbed(
      WidgetTester tester, {
      bool hidePicture = false,
    }) async {
      final probe = ViewerPictureProbe();
      tester.view.physicalSize = const Size(384, 854);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: ImageViewerScreen(
            images: images,
            initialIndex: 0,
            directorySelector: FakeSelector('/out'),
            repository: fakeRepo,
            onClose: () {},
            probe: probe,
            hidePicture: hidePicture,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return probe;
    }

    Finder hiddenCurrentImage() => find.ancestor(
      of: find.descendant(
        of: find.byKey(const Key('viewer-current-transform')),
        matching: find.byType(Image),
      ),
      matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0),
    );

    testWidgets('(o) areaRect is the picture area on screen', (tester) async {
      final probe = await pumpProbed(tester);
      expect(probe.areaRect(), tester.getRect(area));
    });

    testWidgets('(a) unzoomed, pictureRect is the contain fit in the area', (
      tester,
    ) async {
      final probe = await pumpProbed(tester);
      expect(
        probe.pictureRect(picture),
        containFitRect(picture, tester.getRect(area)),
      );
    });

    testWidgets('(b) zoomed 2x about the centre, the rect is transformed', (
      tester,
    ) async {
      final probe = await pumpProbed(tester);
      final box = tester.getRect(area);
      final c = box.center;
      final a = await tester.startGesture(c - const Offset(40, 0));
      final b = await tester.startGesture(c + const Offset(40, 0));
      await moveBoth(tester, a, b, const Offset(-40, 0), const Offset(40, 0));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      final m = currentTransform(tester).storage;
      final s = m[0];
      expect(s, greaterThan(1.5));
      final fit = containFitRect(picture, Offset.zero & box.size);
      final expected = Rect.fromLTWH(
        fit.left * s + m[12],
        fit.top * s + m[13],
        fit.width * s,
        fit.height * s,
      ).shift(box.topLeft);
      final got = probe.pictureRect(picture)!;
      expect(got.left, closeTo(expected.left, 0.01));
      expect(got.top, closeTo(expected.top, 0.01));
      expect(got.width, closeTo(expected.width, 0.01));
      expect(got.height, closeTo(expected.height, 0.01));
      expect(got.width, closeTo(fit.width * 2, fit.width * 0.1));
    });

    testWidgets('(c) hidePicture draws the current page at opacity 0 and '
        'still pages', (tester) async {
      await pumpProbed(tester);
      expect(hiddenCurrentImage(), findsNothing);
      await pumpProbed(tester, hidePicture: true);
      expect(hiddenCurrentImage(), findsOneWidget);
      await flingLeft(tester);
      expect(find.text('Image 2 of 3'), findsOneWidget);
      expect(hiddenCurrentImage(), findsOneWidget);
    });
  });
}
