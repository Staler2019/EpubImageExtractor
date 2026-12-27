import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/utils/gallery_zoom.dart';
import 'package:epud_image_extractor/widgets/image_grid.dart';

void main() {
  group('ImageGrid', () {
    // Create test images
    final testImages = [
      BookImage(
        id: 'image1',
        name: 'test_image1.jpg',
        mimeType: 'image/jpeg',
        data: Uint8List.fromList([1, 2, 3, 4]),
      ),
      BookImage(
        id: 'image2',
        name: 'test_image2.png',
        mimeType: 'image/png',
        data: Uint8List.fromList([5, 6, 7, 8]),
      ),
    ];

    testWidgets('displays message when no images are available', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ImageGrid(images: [], onOpen: _ignore),
          ),
        ),
      );

      // Verify empty message is shown
      expect(find.text('No images found'), findsOneWidget);
    });

    testWidgets('displays grid of images when images are available', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImageGrid(images: testImages, onOpen: _ignore),
          ),
        ),
      );

      // Verify grid is shown with correct number of items
      expect(find.byType(GridView), findsOneWidget);
      expect(find.byType(Card), findsNothing);
      expect(
        find.descendant(
          of: find.byType(GridView),
          matching: find.byType(InkWell),
        ),
        findsNWidgets(testImages.length),
      );

      // No filename caption in the gallery
      expect(find.text('test_image1.jpg'), findsNothing);
      expect(find.text('test_image2.png'), findsNothing);

      // Tight square table: 2px gaps, aspect ratio 1
      final gridView = tester.widget<GridView>(find.byType(GridView));
      final delegate =
          gridView.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisSpacing, 2);
      expect(delegate.mainAxisSpacing, 2);
      expect(delegate.childAspectRatio, 1);
    });

    testWidgets('a tap reports the cell', (WidgetTester tester) async {
      final opened = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImageGrid(images: testImages, onOpen: opened.add),
          ),
        ),
      );

      expect(find.byType(Hero), findsNothing);

      await tester.tap(find.bySemanticsLabel('Open image 2'));
      await tester.pumpAndSettle();

      expect(opened, [1]);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(ImageViewerScreen), findsNothing);
      expect(find.byType(GridView), findsOneWidget);
    });

    testWidgets('respects crossAxisCount parameter', (
      WidgetTester tester,
    ) async {
      const crossAxisCount = 2;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImageGrid(
              images: testImages,
              crossAxisCount: crossAxisCount,
              onOpen: _ignore,
            ),
          ),
        ),
      );

      // Get the GridView widget
      final gridView = tester.widget<GridView>(find.byType(GridView));

      // Verify the grid has the correct number of columns
      final delegate =
          gridView.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, crossAxisCount);
    });
  });

  group('ImageGrid selection', () {
    final many = [
      for (var i = 1; i <= 30; i++)
        BookImage(
          id: 'image$i',
          name: 'test_image$i.jpg',
          mimeType: 'image/jpeg',
          data: Uint8List.fromList([1, 2, 3, 4]),
        ),
    ];

    Future<void> pumpGrid(
      WidgetTester tester, {
      double width = 1200,
      int columns = 6,
      int? selected,
      int request = 0,
      ValueChanged<int> onOpen = _ignore,
      bool showRing = true,
      bool disableAnimations = false,
    }) async {
      tester.view.physicalSize = const Size(1200, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: disableAnimations),
            child: child!,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                height: 400,
                child: ImageGrid(
                  images: many,
                  crossAxisCount: columns,
                  selectedIndex: selected,
                  scrollRequest: request,
                  onOpen: onOpen,
                  showRing: showRing,
                ),
              ),
            ),
          ),
        ),
      );
    }

    Finder cell(int n) => find.bySemanticsLabel('Open image $n');
    Finder cell13() => cell(13);

    Finder ring(WidgetTester tester, int n) {
      final primary = Theme.of(
        tester.element(find.byType(GridView)),
      ).colorScheme.primary;
      return find.descendant(
        of: cell(n),
        matching: find.byWidgetPredicate((w) {
          if (w is! Container) return false;
          final d = w.foregroundDecoration;
          if (d is! BoxDecoration) return false;
          final b = d.border;
          return b is Border && b.top.width == 3 && b.top.color == primary;
        }),
      );
    }

    bool inView(WidgetTester tester, int n) {
      if (cell(n).evaluate().isEmpty) return false;
      final r = tester.getRect(cell(n));
      return r.top >= 0 && r.bottom <= 400.5;
    }

    testWidgets('selectedIndex draws a 3 dp primary ring on that cell only', (
      tester,
    ) async {
      await pumpGrid(tester, selected: 1);
      expect(ring(tester, 2), findsOneWidget);
      expect(ring(tester, 1), findsNothing);
    });

    testWidgets('no selection draws no ring', (tester) async {
      await pumpGrid(tester);
      expect(ring(tester, 1), findsNothing);
    });

    testWidgets('showRing false draws no ring on the selected cell', (
      tester,
    ) async {
      await pumpGrid(tester, selected: 1, showRing: false);
      expect(ring(tester, 2), findsNothing);
    });

    double pixels(WidgetTester tester) => tester
        .widget<GridView>(find.byType(GridView))
        .controller!
        .position
        .pixels;

    testWidgets('selecting a cell below the fold scrolls it into view', (
      tester,
    ) async {
      await pumpGrid(tester, selected: 0);
      expect(inView(tester, 30), isFalse);
      await pumpGrid(tester, selected: 29);
      await tester.pumpAndSettle();
      expect(inView(tester, 30), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with animations disabled it jumps after two pumps', (
      tester,
    ) async {
      await pumpGrid(tester, selected: 0, disableAnimations: true);
      await pumpGrid(tester, selected: 29, disableAnimations: true);
      await tester.pump();
      expect(inView(tester, 30), isTrue);
    });

    testWidgets('animated scroll is not instant', (tester) async {
      await pumpGrid(tester, selected: 0);
      await pumpGrid(tester, selected: 29);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final mid = pixels(tester);
      await tester.pumpAndSettle();
      final end = pixels(tester);
      expect(mid, greaterThan(0));
      expect(mid, lessThan(end));
    });

    testWidgets('bumping scrollRequest rescrolls an unchanged selection', (
      tester,
    ) async {
      await pumpGrid(tester, selected: 29);
      await tester.pumpAndSettle();
      expect(inView(tester, 30), isFalse);

      await pumpGrid(tester, selected: 29, request: 1);
      await tester.pumpAndSettle();
      expect(inView(tester, 30), isTrue);
    });

    testWidgets('selecting from no selection does not scroll', (tester) async {
      await pumpGrid(tester);
      await pumpGrid(tester, selected: 29);
      await tester.pumpAndSettle();
      expect(pixels(tester), 0);
      expect(inView(tester, 30), isFalse);
    });

    testWidgets('a width and column change keeps the selected cell in place', (
      tester,
    ) async {
      await pumpGrid(tester, selected: 12, columns: 5);
      final cell = (1200 - 8) / 5;
      final controller = tester
          .widget<GridView>(find.byType(GridView))
          .controller!;
      controller.jumpTo(2 * (cell + 2) - 100);
      await tester.pump();
      double offset() =>
          tester.getTopLeft(cell13()).dy -
          tester.getTopLeft(find.byType(GridView)).dy;
      expect(offset(), closeTo(100, 1));

      await pumpGrid(tester, selected: 12, width: 420, columns: 3);
      expect(offset(), closeTo(100, 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a selection a resize leaves the offset alone', (
      tester,
    ) async {
      await pumpGrid(tester, columns: 5);
      tester.widget<GridView>(find.byType(GridView)).controller!.jumpTo(300);
      await tester.pump();
      await pumpGrid(tester, width: 420, columns: 3);
      expect(pixels(tester), 300);
    });

    testWidgets('scrolling does not throw with the desktop scrollbar', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await pumpGrid(tester, selected: 0);
        await pumpGrid(tester, selected: 29);
        await tester.pumpAndSettle();
        expect(inView(tester, 30), isTrue);
        await pumpGrid(tester, selected: 0);
        await tester.pumpAndSettle();
        expect(inView(tester, 1), isTrue);
        await pumpGrid(tester, selected: 12, width: 420, columns: 3);
        await pumpGrid(tester, selected: 12, columns: 5);
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('probe', () {
    final many = [
      for (var i = 1; i <= 30; i++)
        BookImage(
          id: 'image$i',
          name: 'test_image$i.jpg',
          mimeType: 'image/jpeg',
          data: Uint8List.fromList([1, 2, 3, 4]),
        ),
    ];

    Widget grid(ImageGridProbe probe, {Key? key}) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 20, top: 30),
            child: SizedBox(
              width: 400,
              height: 400,
              child: ImageGrid(
                key: key,
                images: many,
                crossAxisCount: 3,
                cacheImageWidth: 120,
                probe: probe,
                onOpen: _ignore,
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> pumpGrid(WidgetTester tester, ImageGridProbe probe) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(grid(probe));
    }

    Finder cell(int n) => find.bySemanticsLabel('Open image $n');

    testWidgets('(a) a visible cell reports its on-screen rect', (
      tester,
    ) async {
      final probe = ImageGridProbe();
      await pumpGrid(tester, probe);
      expect(probe.cellRect(0), tester.getRect(cell(1)));
      expect(probe.cellRect(4), tester.getRect(cell(5)));
    });

    testWidgets('(b) a cell scrolled out of the viewport reports null', (
      tester,
    ) async {
      final probe = ImageGridProbe();
      await pumpGrid(tester, probe);
      tester.widget<GridView>(find.byType(GridView)).controller!.jumpTo(300);
      await tester.pump();
      expect(probe.cellRect(0), isNull);
      expect(probe.cellRect(9), tester.getRect(cell(10)));
      expect(probe.cellRect(29), isNull);
    });

    testWidgets("(c) thumbnail is the provider of the cell's Image", (
      tester,
    ) async {
      final probe = ImageGridProbe();
      await pumpGrid(tester, probe);
      final image = tester.widget<Image>(
        find.descendant(of: cell(3), matching: find.byType(Image)),
      );
      expect(probe.thumbnail(2), image.image);
    });

    testWidgets('(d) after the grid is disposed the probe reports null', (
      tester,
    ) async {
      final probe = ImageGridProbe();
      await pumpGrid(tester, probe);
      expect(probe.cellRect(0), isNotNull);
      await tester.pumpWidget(const SizedBox());
      expect(probe.cellRect(0), isNull);
    });

    testWidgets('(e) a new grid taking over the probe keeps it attached', (
      tester,
    ) async {
      final probe = ImageGridProbe();
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(grid(probe, key: const ValueKey('A')));
      expect(probe.cellRect(0), isNotNull);
      await tester.pumpWidget(grid(probe, key: const ValueKey('B')));
      expect(probe.cellRect(0), isNotNull);
    });
  });

  group('pinch', () {
    final sixty = [
      for (var i = 1; i <= 60; i++)
        BookImage(
          id: 'image$i',
          name: 'test_image$i.jpg',
          mimeType: 'image/jpeg',
          data: Uint8List.fromList([1, 2, 3, 4]),
        ),
    ];
    final hostKey = GlobalKey<_PinchHostState>();
    final transform = find.byKey(const Key('gallery-pinch-transform'));

    Future<_PinchHostState> pumpPinch(
      WidgetTester tester, {
      List<int> levels = const [3, 4, 7],
      bool disableAnimations = false,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: _PinchHost(
              key: hostKey,
              images: sixty,
              levels: levels,
              disableAnimations: disableAnimations,
            ),
          ),
        ),
      );
      return hostKey.currentState!;
    }

    Rect cell(WidgetTester tester, int index) =>
        tester.getRect(find.bySemanticsLabel('Open image ${index + 1}'));

    Matrix4 pinchMatrix(WidgetTester tester) =>
        tester.widget<Transform>(transform).transform;

    ScrollPosition position(WidgetTester tester) =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position;

    /// Puts two fingers [start] apart around [center], then moves them
    /// symmetrically to [end] apart.
    Future<(TestGesture, TestGesture)> pinch(
      WidgetTester tester,
      Offset center,
      double start,
      double end,
    ) async {
      final g1 = await tester.startGesture(
        center - Offset(start / 2, 0),
        pointer: 1,
      );
      final g2 = await tester.startGesture(
        center + Offset(start / 2, 0),
        pointer: 2,
      );
      await tester.pump();
      await g1.moveTo(center - Offset(end / 2, 0));
      await g2.moveTo(center + Offset(end / 2, 0));
      await tester.pump();
      return (g1, g2);
    }

    testWidgets('(a) the grid scales with the fingers about its top-left '
        'corner and snaps on release', (tester) async {
      final host = await pumpPinch(tester);
      const center = Offset(195, 400);
      final (g1, g2) = await pinch(tester, center, 100, 78);
      final m = pinchMatrix(tester);
      expect(m.entry(0, 0), closeTo(0.78, 0.01));
      final mapped = MatrixUtils.transformPoint(m, Offset.zero);
      expect(mapped.dx, closeTo(0, 0.01));
      expect(mapped.dy, closeTo(0, 0.01));

      await g2.up();
      await g1.up();
      await tester.pump();
      expect(host.changes, [1]);
      expect(host.opened, isEmpty);
      await tester.pump(const Duration(milliseconds: 300));
      expect(cell(tester, 3).top, closeTo(cell(tester, 0).top, 0.5));
      expect(cell(tester, 4).top, greaterThan(cell(tester, 0).top + 10));
      expect(host.opened, isEmpty);
    });

    testWidgets('(b) two fingers moving together do not scroll', (
      tester,
    ) async {
      await pumpPinch(tester);
      position(tester).jumpTo(400);
      await tester.pump();
      final g1 = await tester.startGesture(const Offset(150, 300), pointer: 1);
      final g2 = await tester.startGesture(const Offset(250, 300), pointer: 2);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await g1.moveBy(const Offset(0, 10));
        await g2.moveBy(const Offset(0, 10));
        await tester.pump();
      }
      expect(position(tester).pixels, 400);
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
    });

    testWidgets('(c) a two-finger touch never opens a cell', (tester) async {
      final host = await pumpPinch(tester);
      var g1 = await tester.startGesture(const Offset(40, 60), pointer: 1);
      var g2 = await tester.startGesture(const Offset(90, 60), pointer: 2);
      await tester.pump();
      await g2.up();
      await g1.up();
      await tester.pumpAndSettle();
      expect(host.opened, isEmpty);

      g1 = await tester.startGesture(const Offset(40, 60), pointer: 3);
      g2 = await tester.startGesture(const Offset(90, 60), pointer: 4);
      await tester.pump();
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
      expect(host.opened, isEmpty);

      await tester.tapAt(const Offset(64, 64));
      await tester.pumpAndSettle();
      expect(host.opened, [0]);
      expect(host.changes, isEmpty);
    });

    testWidgets('(d) the scale is bounded by the first and last level', (
      tester,
    ) async {
      final host = await pumpPinch(tester);
      const center = Offset(195, 400);
      final (g1, g2) = await pinch(tester, center, 100, 20);
      expect(pinchMatrix(tester).entry(0, 0), closeTo(3 / 7, 0.01));
      await g1.moveTo(center - const Offset(100, 0));
      await g2.moveTo(center + const Offset(100, 0));
      await tester.pump();
      expect(pinchMatrix(tester).entry(0, 0), closeTo(1.0, 0.01));
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
      expect(host.changes, isEmpty);
    });

    testWidgets('(e) a small pinch springs back to the same level', (
      tester,
    ) async {
      final host = await pumpPinch(tester);
      final (g1, g2) = await pinch(tester, const Offset(195, 400), 100, 95);
      await g2.up();
      await g1.up();
      await tester.pump();
      expect(host.changes, isEmpty);
      await tester.pump(const Duration(milliseconds: 300));
      expect(pinchMatrix(tester), Matrix4.identity());
      expect(cell(tester, 2).top, closeTo(cell(tester, 0).top, 0.5));
      expect(cell(tester, 3).top, greaterThan(cell(tester, 0).top + 10));
    });

    /// Scrolls to 400 (3 columns: row 3, cells 9–11, at the top with 8 px
    /// scrolled off) and pinches around cell 13's centre to 0.78; returns
    /// the cell's rect before the pinch.
    Future<Rect> pinchCell13(WidgetTester tester) async {
      position(tester).jumpTo(400);
      await tester.pump();
      final before = cell(tester, 13);
      final (g1, g2) = await pinch(tester, before.center, 100, 78);
      await g2.up();
      await g1.up();
      return before;
    }

    Offset gridOrigin(WidgetTester tester) =>
        tester.getTopLeft(find.byType(GridView));

    testWidgets('(f) the top-left cell row goes to the top on release', (
      tester,
    ) async {
      final host = await pumpPinch(tester);
      await pinchCell13(tester);
      await tester.pump();
      expect(host.changes, [1]);
      await tester.pump(const Duration(milliseconds: 300));
      final origin = gridOrigin(tester);
      // Cell 9 was at the top-left; at 4 columns its row starts with cell 8.
      expect(cell(tester, 8).top, closeTo(origin.dy, 0.5));
      expect(cell(tester, 8).left, closeTo(origin.dx, 0.5));
      expect(cell(tester, 9).left - cell(tester, 8).left, closeTo(98, 0.5));
    });

    testWidgets('(g) the cells move to their new place over 300 ms', (
      tester,
    ) async {
      await pumpPinch(tester);
      final origin = gridOrigin(tester);
      final before = await pinchCell13(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final mid = cell(tester, 13);
      await tester.pump(const Duration(milliseconds: 150));
      final after = cell(tester, 13);
      final expected = Rect.lerp(
        pinchedRect(before, origin, 0.78),
        after,
        Easing.standard.transform(0.5),
      )!;
      expect(mid.left, closeTo(expected.left, 0.5));
      expect(mid.top, closeTo(expected.top, 0.5));
      expect(mid.width, closeTo(expected.width, 0.5));
      expect(mid.height, closeTo(expected.height, 0.5));
    });

    testWidgets('(h) with animations off the cells land at once', (
      tester,
    ) async {
      final host = await pumpPinch(tester, disableAnimations: true);
      await pinchCell13(tester);
      await tester.pump();
      expect(host.changes, [1]);
      final first = cell(tester, 13);
      expect(cell(tester, 8).top, closeTo(gridOrigin(tester).dy, 0.5));
      await tester.pump(const Duration(milliseconds: 300));
      final last = cell(tester, 13);
      expect(first.left, closeTo(last.left, 0.5));
      expect(first.top, closeTo(last.top, 0.5));
      expect(first.width, closeTo(last.width, 0.5));
    });

    testWidgets('(i) one finger still scrolls', (tester) async {
      final host = await pumpPinch(tester);
      await tester.dragFrom(const Offset(195, 600), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(position(tester).pixels, greaterThan(0));
      expect(host.changes, isEmpty);
    });

    testWidgets('(j) a cancelled pinch springs back without a level change', (
      tester,
    ) async {
      final host = await pumpPinch(tester);
      final (g1, g2) = await pinch(tester, const Offset(195, 400), 100, 78);
      await g1.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(host.changes, isEmpty);
      expect(pinchMatrix(tester), Matrix4.identity());
      await g2.up();
      await tester.pumpAndSettle();
      expect(host.changes, isEmpty);
    });

    testWidgets('(k) without levels a pinch does nothing', (tester) async {
      final host = await pumpPinch(tester, levels: const []);
      final (g1, g2) = await pinch(tester, const Offset(195, 400), 100, 78);
      for (final t in tester.widgetList<Transform>(transform)) {
        expect(t.transform.entry(0, 0), 1);
      }
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
      expect(host.changes, isEmpty);
    });

    testWidgets('(l) a trackpad pinch snaps; a trackpad scroll still scrolls', (
      tester,
    ) async {
      final host = await pumpPinch(tester);
      const at = Offset(195, 400);
      final pinchPad = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await pinchPad.panZoomStart(at);
      await pinchPad.panZoomUpdate(at, scale: 0.78);
      await tester.pump();
      final mapped = MatrixUtils.transformPoint(
        pinchMatrix(tester),
        Offset.zero,
      );
      expect(mapped.dx, closeTo(0, 0.01));
      expect(mapped.dy, closeTo(0, 0.01));
      await pinchPad.panZoomEnd();
      expect(host.changes, [1]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final before = position(tester).pixels;
      final scrollPad = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await scrollPad.panZoomStart(at);
      await scrollPad.panZoomUpdate(at, pan: const Offset(0, -100));
      await tester.pump();
      await scrollPad.panZoomUpdate(at, pan: const Offset(0, -200));
      await tester.pump();
      await scrollPad.panZoomEnd();
      expect(position(tester).pixels, closeTo(before + 200, 1));
      expect(host.changes, [1]);
      await tester.pumpAndSettle();
    });

    Future<void> scrollWheel(WidgetTester tester, double dy) =>
        tester.sendEventToBinding(
          PointerScrollEvent(
            position: const Offset(195, 400),
            scrollDelta: Offset(0, dy),
          ),
        );

    testWidgets(
      '(m) on macOS ⌘ + wheel steps one level per notch',
      (tester) async {
        final host = await pumpPinch(tester);
        await simulateKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        await scrollWheel(tester, 40);
        expect(host.changes, [1]);
        expect(position(tester).pixels, 0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await scrollWheel(tester, -40);
        expect(host.changes, [1, 0]);
        await simulateKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      '(n) on macOS without ⌘ the wheel scrolls',
      (tester) async {
        final host = await pumpPinch(tester);
        await scrollWheel(tester, 40);
        await tester.pump();
        expect(position(tester).pixels, 40);
        expect(host.changes, isEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      '(n) on Android ⌘ + wheel scrolls',
      (tester) async {
        final host = await pumpPinch(tester);
        await simulateKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        await scrollWheel(tester, 40);
        await tester.pump();
        expect(position(tester).pixels, 40);
        expect(host.changes, isEmpty);
        await simulateKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      '(o) a wheel step during a settle is ignored',
      (tester) async {
        final host = await pumpPinch(tester);
        await simulateKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        await scrollWheel(tester, 40);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await scrollWheel(tester, 40);
        expect(host.changes, [1]);
        await simulateKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      '(p) a ⌘ + wheel step puts the top-left cell row at the top',
      (tester) async {
        final host = await pumpPinch(tester);
        await simulateKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        position(tester).jumpTo(400);
        await tester.pump();
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: cell(tester, 13).center,
            scrollDelta: const Offset(0, 40),
          ),
        );
        expect(host.changes, [1]);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        final origin = gridOrigin(tester);
        expect(cell(tester, 8).top, closeTo(origin.dy, 0.5));
        expect(cell(tester, 9).left - cell(tester, 8).left, closeTo(98, 0.5));
        await simulateKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  });
}

void _ignore(int index) {}

/// Holds the zoom level the way the home screen does and records the grid's
/// callbacks.
class _PinchHost extends StatefulWidget {
  const _PinchHost({
    super.key,
    required this.images,
    required this.levels,
    required this.disableAnimations,
  });

  final List<BookImage> images;
  final List<int> levels;
  final bool disableAnimations;

  @override
  State<_PinchHost> createState() => _PinchHostState();
}

class _PinchHostState extends State<_PinchHost> {
  int level = 0;
  final changes = <int>[];
  final opened = <int>[];

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(disableAnimations: widget.disableAnimations),
      child: ImageGrid(
        images: widget.images,
        crossAxisCount: widget.levels.isEmpty ? 3 : widget.levels[level],
        columnLevels: widget.levels,
        onLevelChanged: (l) {
          changes.add(l);
          setState(() => level = l);
        },
        onOpen: opened.add,
      ),
    );
  }
}
