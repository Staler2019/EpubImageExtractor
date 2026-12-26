import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/screens/image_viewer_route.dart';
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
          home: Scaffold(body: ImageGrid(images: [])),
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
          home: Scaffold(body: ImageGrid(images: testImages)),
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

    testWidgets('opens the full-screen viewer when an image is tapped', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ImageGrid(images: testImages)),
        ),
      );

      // Each cell carries a Hero for the open/close flight
      expect(find.byType(Hero), findsNWidgets(testImages.length));
      final hero = tester.widget<Hero>(find.byType(Hero).first);
      expect(hero.tag, imageHeroTag(0));

      await tester.tap(find.bySemanticsLabel('Open image 1'));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(ImageViewerScreen), findsOneWidget);
      expect(find.text('Image 1 of 2'), findsOneWidget);
      expect(find.text('test_image1.jpg'), findsWidgets);
      expect(find.text('image/jpeg · 4 B'), findsOneWidget);

      // Close the viewer
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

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
            body: ImageGrid(images: testImages, crossAxisCount: crossAxisCount),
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
      ValueChanged<int>? onOpen,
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

    testWidgets('onOpen receives the index and no route is pushed', (
      tester,
    ) async {
      final opened = <int>[];
      await pumpGrid(tester, onOpen: opened.add);
      await tester.tap(cell(2));
      await tester.pumpAndSettle();
      expect(opened, [1]);
      expect(find.byType(ImageViewerScreen), findsNothing);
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
}
