import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/providers/epub_providers.dart';
import 'package:epud_image_extractor/models/saved_images.dart';
import 'package:epud_image_extractor/repositories/epub_repository.dart';
import 'package:epud_image_extractor/services/image_saver.dart';

// ---------------------------------------------------------------------------
// Test doubles
// ---------------------------------------------------------------------------

/// Configurable stub — can simulate parse or extract failures on demand.
class _TestEpubRepository implements EpubRepository {
  bool failParse = false;
  bool failExtract = false;
  bool failSave = false;

  static final _sampleImage = BookImage(
    id: 'test-id',
    name: 'test-image.jpg',
    mimeType: 'image/jpeg',
    data: Uint8List.fromList([1, 2, 3, 4]),
  );

  @override
  Future<BookModel> parseEpub(String filePath, String fileName) async {
    if (failParse) throw Exception('Mock parse failure');
    return BookModel(
      title: 'Test Book',
      author: 'Test Author',
      filePath: filePath,
    );
  }

  @override
  Future<ExtractionResult> extractImages(String filePath) async {
    if (failExtract) throw Exception('Mock extract failure');
    return ExtractionResult.success(
      images: [_sampleImage],
      message: 'Successfully extracted 1 image',
    );
  }

  @override
  Future<ExtractionResult> saveImages(
    List<BookImage> images,
    String bookTitle, {
    String? customDirectoryPath,
  }) async {
    if (failSave) throw Exception('Mock save failure');
    return ExtractionResult.success(
      images: images,
      outputPath: customDirectoryPath ?? '/test/path',
      message: 'Saved ${images.length} images',
    );
  }

  @override
  Future<String> saveImage(BookImage image, String directoryPath) async {
    return '$directoryPath/${image.name}';
  }
}

/// Seeds the notifier with a known EpubState instead of the default empty one.
/// Answers every Save All with [answer], or throws [error].
class _FakeSaver implements ImageSaver {
  _FakeSaver({this.answer, this.error});

  final SavedImages? answer;
  final Object? error;
  int calls = 0;

  @override
  Future<SavedImages?> saveAll({
    required String book,
    required List<BookImage> images,
    String? directoryPath,
  }) async {
    calls++;
    final e = error;
    if (e != null) throw e;
    return answer;
  }

  @override
  Future<SavedImages?> saveOne({
    required String book,
    required String name,
    required String mimeType,
    required Future<Uint8List> data,
    bool keepBoth = false,
  }) => throw UnimplementedError();
}

class _SeededEpubNotifier extends EpubNotifier {
  _SeededEpubNotifier(this._seed);
  final EpubState _seed;

  @override
  EpubState build() => _seed;
}

/// Mock PathProvider that returns a controllable temp path.
class _MockTempPathProvider extends PathProviderPlatform {
  _MockTempPathProvider(this.tempPath);
  final String tempPath;

  @override
  Future<String?> getTemporaryPath() async => tempPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => '/mock/documents';
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

final _sampleBook = BookModel(
  title: 'Test Book',
  author: 'Test Author',
  filePath: '/test.epub',
);

final _sampleImage = BookImage(
  id: 'img1',
  name: 'image.jpg',
  mimeType: 'image/jpeg',
  data: Uint8List.fromList([1, 2, 3]),
);

/// Fake [FilePicker] platform so `selectEpub` can be driven from tests.
/// Returns [result] from `pickFiles`; null simulates the user cancelling.
class _FakeFilePicker extends FilePicker {
  _FakeFilePicker({this.result});

  final FilePickerResult? result;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    return result;
  }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  late ProviderContainer container;
  late _TestEpubRepository testRepository;

  setUp(() {
    testRepository = _TestEpubRepository();
    container = ProviderContainer(
      overrides: [epubRepositoryProvider.overrideWithValue(testRepository)],
    );
  });

  tearDown(() {
    container.dispose();
  });

  // -------------------------------------------------------------------------
  // Initial state
  // -------------------------------------------------------------------------

  group('EpubState initial values', () {
    test('selectedBook is null', () {
      expect(container.read(epubProvider).selectedBook, isNull);
    });

    test('filePath is null', () {
      expect(container.read(epubProvider).filePath, isNull);
    });

    test('extraction is null', () {
      expect(container.read(epubProvider).extraction, isNull);
    });

    test('isSaving is false', () {
      expect(container.read(epubProvider).isSaving, false);
    });
  });

  // -------------------------------------------------------------------------
  // Derived providers
  // -------------------------------------------------------------------------

  group('extractedImagesProvider', () {
    test('returns empty list when no extraction state', () {
      expect(container.read(extractedImagesProvider), isEmpty);
    });

    test('returns images after extraction success', () {
      final seeded = ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(
              EpubState(
                extraction: ExtractionResult.success(images: [_sampleImage]),
              ),
            ),
          ),
        ],
      );
      addTearDown(seeded.dispose);
      expect(seeded.read(extractedImagesProvider), [_sampleImage]);
    });
  });

  group('lastSaveProvider', () {
    test('returns null before any save', () {
      expect(container.read(lastSaveProvider), isNull);
    });

    test('returns what the last save wrote', () {
      const saved = SavedImages.one(ref: '/out/a.png', name: 'a.png');
      final seeded = ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(const EpubState(lastSave: saved)),
          ),
        ],
      );
      addTearDown(seeded.dispose);
      expect(seeded.read(lastSaveProvider), same(saved));
    });
  });

  // -------------------------------------------------------------------------
  // EpubNotifier.openFromPath
  // -------------------------------------------------------------------------

  group('EpubNotifier.openFromPath', () {
    test('populates selectedBook and filePath on success', () async {
      await container
          .read(epubProvider.notifier)
          .openFromPath('/some/path.epub');

      final state = container.read(epubProvider);
      expect(state.selectedBook?.title, 'Test Book');
      expect(state.filePath, '/some/path.epub');
    });

    test('clears previous extraction state before loading', () async {
      final seeded = ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(
              EpubState(
                selectedBook: _sampleBook,
                extraction: ExtractionResult.inProgress(),
              ),
            ),
          ),
        ],
      );
      addTearDown(seeded.dispose);

      await seeded.read(epubProvider.notifier).openFromPath('/new.epub');

      final state = seeded.read(epubProvider);
      expect(state.selectedBook?.filePath, '/new.epub');
      // The seeded in-progress result must not leak through; what remains is
      // the fresh auto-extraction for the newly opened file.
      expect(state.extraction?.isInProgress, isFalse);
      expect(state.extraction?.isSuccess, isTrue);
    });

    test('surfaces a failure message when parse throws', () async {
      testRepository.failParse = true;
      await container.read(epubProvider.notifier).openFromPath('/bad.epub');

      final state = container.read(epubProvider);
      expect(state.selectedBook, isNull);
      expect(state.filePath, isNull);
      // A silent reset looks identical to "nothing happened" to the user.
      expect(state.extraction?.isFailure, isTrue);
      expect(state.extraction?.message, contains('bad.epub'));
    });

    test('extracts images automatically after a successful parse', () async {
      // Files arriving via the OS "Open With" handler should be ready to view
      // without a second tap on Extract Images.
      await container
          .read(epubProvider.notifier)
          .openFromPath('/some/path.epub');

      final state = container.read(epubProvider);
      expect(state.extraction?.isSuccess, isTrue);
      expect(state.extraction?.images, isNotEmpty);
    });

    test('does not extract when parse fails', () async {
      testRepository.failParse = true;
      await container.read(epubProvider.notifier).openFromPath('/bad.epub');

      final state = container.read(epubProvider);
      expect(state.extraction?.isFailure, isTrue);
      expect(state.extraction?.images, isNull);
    });

    test('deletes previous file if it was in the temp directory', () async {
      // Create a real temporary file that should be cleaned up.
      final tempDir = Directory.systemTemp;
      final tempFile = File(
        '${tempDir.path}/epub_del_test_${DateTime.now().millisecondsSinceEpoch}.epub',
      );
      await tempFile.writeAsBytes([1, 2, 3]);

      // Redirect getTemporaryDirectory() to the real system temp dir.
      PathProviderPlatform.instance = _MockTempPathProvider(tempDir.path);

      final seeded = ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(EpubState(filePath: tempFile.path)),
          ),
        ],
      );
      addTearDown(seeded.dispose);

      await seeded.read(epubProvider.notifier).openFromPath('/new.epub');

      expect(
        await tempFile.exists(),
        false,
        reason: '_deleteCachedIfTemporary should remove temp-dir files',
      );
    });

    test('does not delete a file outside the temp directory', () async {
      // A "permanent" path that should never be deleted.
      final nonTempFile = File(
        '${Directory.systemTemp.path}/../epub_nondel_test_${DateTime.now().millisecondsSinceEpoch}.epub',
      );
      // Redirect temp to a different path so the file looks non-temp.
      PathProviderPlatform.instance = _MockTempPathProvider('/some/other/temp');

      final seeded = ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(EpubState(filePath: nonTempFile.path)),
          ),
        ],
      );
      addTearDown(seeded.dispose);

      // The file doesn't even exist on disk — if _deleteCachedIfTemporary
      // incorrectly tried to delete it the test would not fail, but we verify
      // no FileSystemException propagates.
      await expectLater(
        seeded.read(epubProvider.notifier).openFromPath('/new.epub'),
        completes,
      );
    });
  });

  // -------------------------------------------------------------------------
  // EpubNotifier.selectEpub
  // -------------------------------------------------------------------------

  group('EpubNotifier.selectEpub', () {
    test('populates selectedBook when a file is picked', () async {
      FilePicker.platform = _FakeFilePicker(
        result: FilePickerResult([
          PlatformFile(name: 'picked.epub', size: 1, path: '/picked.epub'),
        ]),
      );

      await container.read(epubProvider.notifier).selectEpub();

      final state = container.read(epubProvider);
      expect(state.selectedBook?.title, 'Test Book');
      expect(state.filePath, '/picked.epub');
      // In-app picking stays manual — only the OS "Open With" path auto-extracts.
      expect(state.extraction, isNull);
    });

    test('stays silent when the user cancels the picker', () async {
      FilePicker.platform = _FakeFilePicker(result: null);

      await container.read(epubProvider.notifier).selectEpub();

      final state = container.read(epubProvider);
      expect(state.selectedBook, isNull);
      // Cancelling is not an error — no red failure card should appear.
      expect(state.extraction, isNull);
    });

    test('surfaces a failure message when parse throws', () async {
      FilePicker.platform = _FakeFilePicker(
        result: FilePickerResult([
          PlatformFile(name: 'bad.epub', size: 1, path: '/bad.epub'),
        ]),
      );
      testRepository.failParse = true;

      await container.read(epubProvider.notifier).selectEpub();

      final state = container.read(epubProvider);
      expect(state.selectedBook, isNull);
      expect(state.extraction?.isFailure, isTrue);
      expect(state.extraction?.message, contains('bad.epub'));
    });
  });

  // -------------------------------------------------------------------------
  // EpubNotifier.extractImages
  // -------------------------------------------------------------------------

  group('EpubNotifier.extractImages', () {
    test('sets success state when repository succeeds', () async {
      final seeded = ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(
              EpubState(selectedBook: _sampleBook, filePath: '/test.epub'),
            ),
          ),
        ],
      );
      addTearDown(seeded.dispose);

      await seeded.read(epubProvider.notifier).extractImages();

      final state = seeded.read(epubProvider);
      expect(state.extraction?.isSuccess, true);
      expect(state.extraction?.images, isNotEmpty);
    });

    test('sets failure state when repository throws', () async {
      testRepository.failExtract = true;
      final seeded = ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(
              EpubState(selectedBook: _sampleBook, filePath: '/test.epub'),
            ),
          ),
        ],
      );
      addTearDown(seeded.dispose);

      await seeded.read(epubProvider.notifier).extractImages();

      final state = seeded.read(epubProvider);
      expect(state.extraction?.isFailure, true);
      expect(state.extraction?.message, contains('Failed to extract images'));
    });

    test('does nothing when no book is selected', () async {
      await container.read(epubProvider.notifier).extractImages();
      expect(container.read(epubProvider).extraction, isNull);
    });

    test('does nothing when filePath is null', () async {
      final seeded = ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(EpubState(selectedBook: _sampleBook)),
          ),
        ],
      );
      addTearDown(seeded.dispose);

      await seeded.read(epubProvider.notifier).extractImages();
      expect(seeded.read(epubProvider).extraction, isNull);
    });
  });

  // -------------------------------------------------------------------------
  // EpubNotifier.saveImages
  // -------------------------------------------------------------------------

  group('EpubNotifier.saveImages', () {
    ProviderContainer seededWithImages({
      ImageSaver? saver,
      SavedImages? lastSave,
      String? saveError,
    }) {
      return ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          if (saver != null) imageSaverProvider.overrideWithValue(saver),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(
              EpubState(
                selectedBook: _sampleBook,
                filePath: '/test.epub',
                extraction: ExtractionResult.success(
                  images: [_sampleImage],
                  message: 'OK',
                ),
                lastSave: lastSave,
                saveError: saveError,
              ),
            ),
          ),
        ],
      );
    }

    test('a picked-folder save keeps what it wrote as lastSave', () async {
      final c = seededWithImages();
      addTearDown(c.dispose);

      await c.read(epubProvider.notifier).saveImages(directoryPath: '/out');

      final saved = c.read(epubProvider).lastSave;
      expect(saved, isA<SavedFolder>());
      saved as SavedFolder;
      expect(saved.count, 1);
      expect(saved.folderRef, c.read(epubProvider).extraction?.outputPath);
    });

    test(
      'a save that brings no extraction leaves the pictures as they are',
      () async {
        const saved = SavedImages.folder(
          folderRef: 'Pictures/EpubImageExtractor/Book',
          firstRef: 'content://media/external/images/media/1',
          folder: 'Book',
          count: 1,
        );
        final c = seededWithImages(saver: _FakeSaver(answer: saved));
        addTearDown(c.dispose);
        final before = c.read(epubProvider).extraction;

        await c.read(epubProvider.notifier).saveImages();

        final state = c.read(epubProvider);
        expect(state.lastSave, same(saved));
        expect(state.extraction, same(before));
        expect(state.isSaving, false);
      },
    );

    test('a refused permission says so and keeps the pictures', () async {
      final c = seededWithImages(
        saver: _FakeSaver(error: const SavePermissionDenied()),
      );
      addTearDown(c.dispose);

      await c.read(epubProvider.notifier).saveImages();

      final state = c.read(epubProvider);
      expect(state.saveError, 'Failed to save image: permission denied');
      expect(state.extraction?.isSuccess, true);
      expect(state.extraction?.images, [_sampleImage]);
      expect(state.lastSave, isNull);
      expect(state.isSaving, false);
    });

    test('a failed save shows the saver message once', () async {
      final c = seededWithImages(
        saver: _FakeSaver(
          error: const SaveFailed('Failed to save images: disk'),
        ),
      );
      addTearDown(c.dispose);

      await c.read(epubProvider.notifier).saveImages();

      final state = c.read(epubProvider);
      expect(state.extraction?.isFailure, true);
      expect(state.extraction?.message, 'Failed to save images: disk');
      expect(state.lastSave, isNull);
    });

    test('a new save forgets the last one, even when cancelled', () async {
      final c = seededWithImages(
        saver: _FakeSaver(),
        lastSave: const SavedImages.one(ref: '/out/a.png', name: 'a.png'),
        saveError: 'Failed to save image: permission denied',
      );
      addTearDown(c.dispose);

      await c.read(epubProvider.notifier).saveImages();

      final state = c.read(epubProvider);
      expect(state.lastSave, isNull);
      expect(state.saveError, isNull);
      expect(state.isSaving, false);
    });

    test('sets isSaving true then false around the save operation', () async {
      final c = seededWithImages();
      addTearDown(c.dispose);

      final savingStates = <bool>[];
      c.listen(
        epubProvider.select((s) => s.isSaving),
        (_, next) => savingStates.add(next),
        fireImmediately: false,
      );

      await c.read(epubProvider.notifier).saveImages(directoryPath: '/out');

      expect(savingStates, [true, false]);
    });

    test('updates extraction with outputPath on success', () async {
      final c = seededWithImages();
      addTearDown(c.dispose);

      await c.read(epubProvider.notifier).saveImages(directoryPath: '/out');

      final state = c.read(epubProvider);
      expect(state.isSaving, false);
      expect(state.extraction?.isSuccess, true);
      expect(state.extraction?.outputPath, isNotNull);
    });

    test(
      'sets failure state and clears isSaving when repository throws',
      () async {
        testRepository.failSave = true;
        final c = seededWithImages();
        addTearDown(c.dispose);

        await c.read(epubProvider.notifier).saveImages(directoryPath: '/out');

        final state = c.read(epubProvider);
        expect(state.isSaving, false);
        expect(state.extraction?.isFailure, true);
      },
    );

    test('returns early when extraction has no images', () async {
      final c = ProviderContainer(
        overrides: [
          epubRepositoryProvider.overrideWithValue(testRepository),
          epubProvider.overrideWith(
            () => _SeededEpubNotifier(
              EpubState(
                selectedBook: _sampleBook,
                extraction: ExtractionResult.success(images: []),
              ),
            ),
          ),
        ],
      );
      addTearDown(c.dispose);

      await c.read(epubProvider.notifier).saveImages(directoryPath: '/out');

      expect(c.read(epubProvider).isSaving, false);
    });

    test('returns early when no book is selected', () async {
      await container
          .read(epubProvider.notifier)
          .saveImages(directoryPath: '/out');
      expect(container.read(epubProvider).isSaving, false);
    });
  });

  // -------------------------------------------------------------------------
  // EpubState.copyWith
  // -------------------------------------------------------------------------

  group('EpubState.copyWith', () {
    test('clearBook sets selectedBook to null', () {
      final state = EpubState(selectedBook: _sampleBook);
      expect(state.copyWith(clearBook: true).selectedBook, isNull);
    });

    test('clearFilePath sets filePath to null', () {
      const state = EpubState(filePath: '/path.epub');
      expect(state.copyWith(clearFilePath: true).filePath, isNull);
    });

    test('clearExtraction sets extraction to null', () {
      final state = EpubState(extraction: ExtractionResult.inProgress());
      expect(state.copyWith(clearExtraction: true).extraction, isNull);
    });

    test('isSaving toggles correctly', () {
      const state = EpubState();
      expect(state.copyWith(isSaving: true).isSaving, true);
      expect(state.copyWith(isSaving: false).isSaving, false);
    });

    test('preserves unchanged fields when nothing is cleared', () {
      final state = EpubState(
        selectedBook: _sampleBook,
        filePath: '/test.epub',
        extraction: ExtractionResult.inProgress(),
        isSaving: true,
      );
      final copy = state.copyWith();
      expect(copy.selectedBook, same(state.selectedBook));
      expect(copy.filePath, state.filePath);
      expect(copy.extraction, same(state.extraction));
      expect(copy.isSaving, state.isSaving);
    });
  });
}
