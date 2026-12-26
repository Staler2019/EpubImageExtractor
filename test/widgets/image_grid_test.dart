import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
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
}

void _ignore(int index) {}
