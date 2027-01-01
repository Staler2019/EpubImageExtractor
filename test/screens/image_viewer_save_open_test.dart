import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/saved_images.dart';
import 'package:epud_image_extractor/repositories/epub_repository.dart';
import 'package:epud_image_extractor/screens/image_viewer_screen.dart';
import 'package:epud_image_extractor/services/directory_selector.dart';
import 'package:epud_image_extractor/services/file_launcher.dart';
import 'package:epud_image_extractor/services/image_saver.dart';

BookImage _image(String name) => BookImage(
  id: name,
  name: name,
  mimeType: 'image/jpeg',
  data: Uint8List.fromList([1, 2, 3, 4]),
);

class _Selector implements DirectorySelector {
  @override
  Future<String?> selectDirectory(BuildContext context) async => '/out';
}

/// Saves by answering [answer], or throwing [error]; keeps what it was asked.
class _Saver implements ImageSaver {
  _Saver({this.answer, this.error});

  final SavedImages? Function(String name)? answer;
  final Object? error;
  final asked = <({String book, String name, bool keepBoth})>[];

  @override
  Future<SavedImages?> saveOne({
    required String book,
    required String name,
    required String mimeType,
    required Future<Uint8List> data,
    bool keepBoth = false,
  }) async {
    asked.add((book: book, name: name, keepBoth: keepBoth));
    await data;
    final e = error;
    if (e != null) throw e;
    return answer == null
        ? SavedImages.one(ref: '/out/$name', name: name)
        : answer!(name);
  }

  @override
  Future<SavedImages?> saveAll({
    required String book,
    required List<BookImage> images,
    String? directoryPath,
  }) => throw UnimplementedError();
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
  Future<void> save(
    WidgetTester tester, {
    required ImageSaver saver,
    required FileLauncher launcher,
    String name = 'i1.jpg',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ImageViewerScreen(
          images: [_image(name)],
          initialIndex: 0,
          directorySelector: _Selector(),
          repository: EpubRepository(),
          bookTitle: 'Book',
          imageSaver: saver,
          fileLauncher: launcher,
          onClose: () {},
        ),
      ),
    );
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
  }

  SnackBar shown(WidgetTester tester) =>
      tester.widget<SnackBar>(find.byType(SnackBar));

  Finder message(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));

  testWidgets('a saved picture is named and Open opens that one', (
    tester,
  ) async {
    final saver = _Saver();
    final launcher = _Launcher();
    await save(tester, saver: saver, launcher: launcher);

    expect(saver.asked.single, (book: 'Book', name: 'i1.jpg', keepBoth: false));
    expect(message('i1.jpg'), findsOneWidget);
    expect(shown(tester).duration, const Duration(seconds: 3));
    await tester.tap(find.text('Open'));
    await tester.pump();
    final opened = launcher.opened.single as SavedOne;
    expect(opened.ref, '/out/i1.jpg');
  });

  testWidgets('an Open nothing takes says so in red', (tester) async {
    await save(tester, saver: _Saver(), launcher: _Launcher(opens: false));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump(const Duration(milliseconds: 750));
    expect(
      find.text('Failed to open image: no app could open it'),
      findsOneWidget,
    );
    expect(shown(tester).backgroundColor, Colors.red);
  });

  testWidgets('no Open for a name that is not a picture', (tester) async {
    await save(
      tester,
      saver: _Saver(),
      launcher: _Launcher(),
      name: 'x.terminal',
    );
    expect(message('x.terminal'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
  });

  testWidgets('no Open when the launcher will not open it', (tester) async {
    await save(tester, saver: _Saver(), launcher: _Launcher(allowed: false));
    expect(message('i1.jpg'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
  });

  testWidgets('a refused permission is red', (tester) async {
    await save(
      tester,
      saver: _Saver(error: const SavePermissionDenied()),
      launcher: _Launcher(),
    );
    expect(
      find.text('Failed to save image: permission denied'),
      findsOneWidget,
    );
    expect(shown(tester).backgroundColor, Colors.red);
  });

  testWidgets('a picker that fails says so, as before', (tester) async {
    await save(
      tester,
      saver: _Saver(
        error: DirectoryPickFailed(
          PlatformException(code: 'x', message: 'busy'),
        ),
      ),
      launcher: _Launcher(),
    );
    expect(find.text('Unable to open directory picker: busy'), findsOneWidget);
  });

  testWidgets('a cancelled save says nothing', (tester) async {
    await save(
      tester,
      saver: _Saver(answer: (_) => null),
      launcher: _Launcher(),
    );
    expect(find.byType(SnackBar), findsNothing);
  });
}
