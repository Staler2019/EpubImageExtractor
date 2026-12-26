import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/providers/epub_providers.dart';
import 'package:epud_image_extractor/screens/home_screen.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';

class _StubbedEpubNotifier extends EpubNotifier {
  _StubbedEpubNotifier(this._seed);
  final EpubState _seed;

  @override
  EpubState build() => _seed;
}

bool _onScreen(WidgetTester tester, Finder f) {
  if (f.evaluate().isEmpty) return false;
  final r = tester.getRect(f.first);
  return r.right > 0 && r.left < 1280 && r.bottom > 0 && r.top < 800;
}

void main() {
  final book = BookModel(
    title: 'Test Book',
    author: 'Test Author',
    filePath: '/path/to/test.epub',
  );
  final images = [
    for (var i = 1; i <= 2; i++)
      BookImage(
        id: 'image$i',
        name: 'test_image$i.jpg',
        mimeType: 'image/jpeg',
        data: Uint8List.fromList([1, 2, 3, 4]),
      ),
  ];

  testWidgets('tapping a cell opens the split view and Close restores', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seed = EpubState(
      selectedBook: book,
      extraction: ExtractionResult.success(images: images),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          epubProvider.overrideWith(() => _StubbedEpubNotifier(seed)),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();

    double headerHeight() =>
        tester.getSize(find.byKey(const Key('split-header-collapse'))).height;

    expect(find.text('2 images found'), findsOneWidget);
    expect(find.text('Extract Images'), findsOneWidget);
    expect(headerHeight(), greaterThan(0));

    await tester.tap(find.bySemanticsLabel('Open image 1'));
    await tester.pumpAndSettle();

    expect(find.byType(ImageViewerScreen), findsOneWidget);
    expect(_onScreen(tester, find.text('Extract Images')), isFalse);
    expect(_onScreen(tester, find.text('Test Book')), isFalse);
    expect(_onScreen(tester, find.text('EPUB Image Extractor')), isFalse);
    expect(headerHeight(), 0);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.byType(ImageViewerScreen), findsNothing);
    expect(_onScreen(tester, find.text('Extract Images')), isTrue);
    expect(_onScreen(tester, find.text('Test Book')), isTrue);
    expect(_onScreen(tester, find.text('EPUB Image Extractor')), isTrue);
    expect(headerHeight(), greaterThan(0));
  });
}
