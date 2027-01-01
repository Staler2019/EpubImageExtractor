import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/models/saved_images.dart';
import 'package:epud_image_extractor/providers/epub_providers.dart';
import 'package:epud_image_extractor/repositories/epub_repository.dart';
import 'package:epud_image_extractor/screens/home_screen.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/services/directory_selector.dart';
import 'package:epud_image_extractor/widgets/image_grid.dart';

class _LoadedBook extends EpubNotifier {
  static final images = [
    for (var i = 1; i <= 6; i++)
      BookImage(
        id: '$i',
        name: 'i$i.jpg',
        mimeType: 'image/jpeg',
        data: Uint8List.fromList([1, 2, 3, 4]),
      ),
  ];

  @override
  EpubState build() => EpubState(
    selectedBook: BookModel(title: 'T', author: 'A', filePath: '/x.epub'),
    extraction: ExtractionResult.success(images: images),
  );
}

/// Has saved every picture the moment it is asked to.
class _SavedBook extends _LoadedBook {
  @override
  Future<void> saveImages({String? directoryPath}) async =>
      state = state.copyWith(
        lastSave: const SavedImages.folder(
          folderRef: '/out/T',
          firstRef: '/out/T/i1.jpg',
          folder: 'T',
          count: 6,
        ),
      );
}

class _Selector implements DirectorySelector {
  @override
  Future<String?> selectDirectory(BuildContext context) async => '/out';
}

class _Repository extends EpubRepository {
  @override
  Future<String> saveImage(BookImage image, String directoryPath) async =>
      '$directoryPath/${image.name}';
}

void main() {
  testWidgets('a successful save says so over a full-screen viewer', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            const Scaffold(),
            ImageViewerScreen(
              images: _LoadedBook.images,
              initialIndex: 0,
              directorySelector: _Selector(),
              repository: _Repository(),
              onClose: () {},
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      (find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('i1.jpg'),
      )).hitTestable(),
      findsOneWidget,
    );
    // It covers the bars, so it leaves by itself.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('the Save All message leaves by itself', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [epubProvider.overrideWith(_SavedBook.new)],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.tap(find.text('Save All'));
    await tester.pumpAndSettle();
    expect(find.text('6 images · T'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  // Full-screen viewer over the page, and the split view's pane.
  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('a save message can be seen and tapped at $size', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [epubProvider.overrideWith(_LoadedBook.new)],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(ImageGrid),
              matching: find.byType(Image),
            )
            .first,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      // No directory picker is registered in tests, so Save fails.
      final viewer = find.byType(ImageViewerScreen);
      await tester.tap(
        find.descendant(of: viewer, matching: find.text('Save')),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final message = find.byType(SnackBar);
      expect(message, findsOneWidget);
      expect(message.hitTestable(), findsOneWidget);
      expect(find.descendant(of: viewer, matching: message), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });
  }
}
