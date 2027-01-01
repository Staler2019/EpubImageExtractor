import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/models/saved_images.dart';
import 'package:epud_image_extractor/providers/epub_providers.dart';
import 'package:epud_image_extractor/screens/home_screen.dart';
import 'package:epud_image_extractor/services/file_launcher.dart';
import 'package:epud_image_extractor/widgets/image_grid.dart';

final _images = [
  for (var i = 1; i <= 3; i++)
    BookImage(
      id: '$i',
      name: 'i$i.jpg',
      mimeType: 'image/jpeg',
      data: Uint8List.fromList([1, 2, 3, 4]),
    ),
];

const _folder = SavedImages.folder(
  folderRef: '/out/Book',
  firstRef: '/out/Book/i1.jpg',
  folder: 'Book',
  count: 3,
);

/// Save All ends the way [after] says.
class _Book extends EpubNotifier {
  _Book(this.after);

  final EpubState Function(EpubState) after;

  @override
  EpubState build() => EpubState(
    selectedBook: BookModel(title: 'Book', author: 'A', filePath: '/x.epub'),
    extraction: ExtractionResult.success(images: _images),
  );

  @override
  Future<void> saveImages({String? directoryPath}) async =>
      state = after(state);
}

class _Launcher implements FileLauncher {
  _Launcher({this.opens = true, this.allowed = true});

  final bool opens;
  final bool allowed;
  final opened = <SavedImages>[];

  @override
  bool get canOpen => true;

  @override
  bool canOpenSaved(SavedImages saved) => allowed;

  @override
  Future<bool> open(SavedImages saved) async {
    opened.add(saved);
    return opens;
  }
}

void main() {
  Future<void> saveAll(
    WidgetTester tester,
    EpubState Function(EpubState) after, {
    required _Launcher launcher,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          epubProvider.overrideWith(() => _Book(after)),
          fileLauncherProvider.overrideWithValue(launcher),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.tap(find.text('Save All'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
  }

  SnackBar shown(WidgetTester tester) =>
      tester.widget<SnackBar>(find.byType(SnackBar));

  testWidgets('Save All names what it wrote and offers Open', (tester) async {
    final launcher = _Launcher();
    await saveAll(
      tester,
      (s) => s.copyWith(lastSave: _folder),
      launcher: launcher,
    );

    expect(find.text('3 images · Book'), findsOneWidget);
    expect(shown(tester).duration, const Duration(seconds: 5));
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(launcher.opened, [same(_folder)]);
  });

  testWidgets('no Open when the launcher will not open it', (tester) async {
    await saveAll(
      tester,
      (s) => s.copyWith(lastSave: _folder),
      launcher: _Launcher(allowed: false),
    );
    expect(find.text('3 images · Book'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
  });

  testWidgets('an Open that nothing takes says so in red', (tester) async {
    await saveAll(
      tester,
      (s) => s.copyWith(lastSave: _folder),
      launcher: _Launcher(opens: false),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump(const Duration(milliseconds: 750));
    const text = 'Failed to open image: no app could open it';
    expect(find.text(text), findsOneWidget);
    expect(shown(tester).backgroundColor, Colors.red);
    expect(shown(tester).duration, const Duration(seconds: 4));
  });

  testWidgets('skipped pictures are reported after the written ones', (
    tester,
  ) async {
    const partial = SavedImages.folder(
      folderRef: '/out/Book',
      firstRef: '/out/Book/i1.jpg',
      folder: 'Book',
      count: 1,
      skipped: 2,
      firstReason: 'invalid name',
    );
    await saveAll(
      tester,
      (s) => s.copyWith(lastSave: partial),
      launcher: _Launcher(),
    );
    expect(find.text('1 images · Book'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('Failed to save 2 images: invalid name'), findsOneWidget);
    expect(shown(tester).backgroundColor, Colors.red);
  });

  testWidgets('a refused permission is red and the pictures stay', (
    tester,
  ) async {
    await saveAll(
      tester,
      (s) => s.copyWith(saveError: 'Failed to save image: permission denied'),
      launcher: _Launcher(),
    );
    expect(
      find.text('Failed to save image: permission denied'),
      findsOneWidget,
    );
    expect(shown(tester).backgroundColor, Colors.red);
    expect(shown(tester).duration, const Duration(seconds: 4));
    expect(find.text('Open'), findsNothing);
    expect(
      find.descendant(of: find.byType(ImageGrid), matching: find.byType(Image)),
      findsWidgets,
    );
  });

  testWidgets('a cancelled Save All says nothing', (tester) async {
    await saveAll(tester, (s) => s, launcher: _Launcher());
    expect(find.byType(SnackBar), findsNothing);
  });
}
