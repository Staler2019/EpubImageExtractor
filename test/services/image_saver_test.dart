import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import 'package:epud_image_extractor/models/book_model.dart';
import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/models/saved_images.dart';
import 'package:epud_image_extractor/repositories/epub_repository.dart';
import 'package:epud_image_extractor/services/image_saver.dart';

BookImage _image(String name, [List<int> bytes = const [1, 2, 3]]) => BookImage(
  id: name,
  name: name,
  mimeType: 'image/jpeg',
  data: Uint8List.fromList(bytes),
);

class _FailingRepository extends EpubRepository {
  @override
  Future<ExtractionResult> saveImages(
    List<BookImage> images,
    String bookTitle, {
    String? customDirectoryPath,
  }) async => ExtractionResult.failure(message: 'Failed to save images: disk');
}

void main() {
  late Directory dir;
  late int picks;
  late String? pickAnswer;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('image_saver_test');
    picks = 0;
    pickAnswer = dir.path;
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<String?> pick() async {
    picks++;
    return pickAnswer;
  }

  ImageSaver saver([EpubRepository? repository]) => ImageSaver.forPlatform(
    pickDirectory: pick,
    repository: repository ?? EpubRepository(),
  );

  Future<SavedImages?> saveOne(String name, {bool keepBoth = false}) =>
      saver().saveOne(
        book: 'Book',
        name: name,
        mimeType: 'image/png',
        data: Future.value(Uint8List.fromList([9, 9])),
        keepBoth: keepBoth,
      );

  test('the factory picks a folder on every platform for now', () {
    expect(saver(), isA<PickedFolderImageSaver>());
  });

  group('PickedFolderImageSaver.saveOne', () {
    test('writes into the picked folder and says where', () async {
      final saved = await saveOne('a.png') as SavedOne;
      final file = File(path.join(dir.path, 'a.png'));
      expect(file.readAsBytesSync(), [9, 9]);
      expect(saved.ref, file.path);
      expect(saved.name, 'a.png');
      expect(picks, 1);
    });

    test('without keepBoth an existing file is replaced', () async {
      File(path.join(dir.path, 'a.png')).writeAsBytesSync([1]);
      final saved = await saveOne('a.png') as SavedOne;
      expect(saved.name, 'a.png');
      expect(File(path.join(dir.path, 'a.png')).readAsBytesSync(), [9, 9]);
    });

    test(
      'with keepBoth an existing file stays and the new one is -2',
      () async {
        File(path.join(dir.path, 'a-cutout.png')).writeAsBytesSync([1]);
        final saved = await saveOne('a-cutout.png', keepBoth: true) as SavedOne;
        expect(saved.name, 'a-cutout-2.png');
        expect(File(path.join(dir.path, 'a-cutout.png')).readAsBytesSync(), [
          1,
        ]);
        expect(saved.ref, path.join(dir.path, 'a-cutout-2.png'));
      },
    );

    test('a cancelled pick saves nothing', () async {
      pickAnswer = null;
      expect(await saveOne('a.png'), isNull);
      pickAnswer = '';
      expect(await saveOne('a.png'), isNull);
      expect(dir.listSync(), isEmpty);
    });

    test('a picker that throws is reported as a pick failure', () async {
      final throwing = ImageSaver.forPlatform(
        pickDirectory: () async => throw PlatformException(code: 'busy'),
        repository: EpubRepository(),
      );
      await expectLater(
        throwing.saveOne(
          book: 'Book',
          name: 'a.png',
          mimeType: 'image/png',
          data: Future.value(Uint8List(0)),
        ),
        throwsA(
          isA<DirectoryPickFailed>().having(
            (e) => e.error,
            'error',
            isA<PlatformException>(),
          ),
        ),
      );
    });
  });

  group('PickedFolderImageSaver.saveAll', () {
    test('writes the book folder and describes it', () async {
      final images = [_image('1.jpg'), _image('2.jpg')];
      final saved =
          await saver().saveAll(book: 'My: Book', images: images)
              as SavedFolder;
      final folder = path.join(dir.path, 'My_ Book');
      expect(saved.folderRef, folder);
      expect(saved.firstRef, path.join(folder, '1.jpg'));
      expect(saved.folder, 'My_ Book');
      expect(saved.count, 2);
      expect(saved.skipped, 0);
      expect(saved.extraction?.isSuccess, isTrue);
      expect(saved.extraction?.outputPath, folder);
      expect(File(path.join(folder, '2.jpg')).existsSync(), isTrue);
    });

    test('a given directoryPath skips the picker', () async {
      final other = dir.createTempSync('given');
      final saved =
          await saver().saveAll(
                book: 'Book',
                images: [_image('1.jpg')],
                directoryPath: other.path,
              )
              as SavedFolder;
      expect(picks, 0);
      expect(saved.folderRef, path.join(other.path, 'Book'));
    });

    test('a cancelled pick saves nothing', () async {
      pickAnswer = null;
      expect(
        await saver().saveAll(book: 'Book', images: [_image('1.jpg')]),
        isNull,
      );
      expect(dir.listSync(), isEmpty);
    });

    test('a repository failure is thrown with its message', () async {
      await expectLater(
        saver(
          _FailingRepository(),
        ).saveAll(book: 'Book', images: [_image('1.jpg')]),
        throwsA(
          isA<SaveFailed>().having(
            (e) => e.message,
            'message',
            'Failed to save images: disk',
          ),
        ),
      );
    });
  });
}
