import 'dart:typed_data';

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
}
