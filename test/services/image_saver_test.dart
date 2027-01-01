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

  test('the factory picks a folder off Android', () {
    expect(
      ImageSaver.forPlatform(
        pickDirectory: pick,
        repository: EpubRepository(),
        isAndroid: false,
      ),
      isA<PickedFolderImageSaver>(),
    );
  });

  test('the factory saves to the gallery on Android', () {
    expect(
      ImageSaver.forPlatform(
        pickDirectory: pick,
        repository: EpubRepository(),
        isAndroid: true,
      ),
      isA<GalleryImageSaver>(),
    );
  });

  group('PickedFolderImageSaver.saveOne', () {
    test('writes into the picked folder and says where', () async {
      final saved = await saveOne('a.png') as SavedOne;
      final file = File(path.join(dir.path, 'a.png'));
      expect(file.readAsBytesSync(), [9, 9]);
      expect(saved.ref, file.path);
      expect(saved.name, 'a.png');
      expect(picks, 1);
      expect(saved.folderRef, dir.path);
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

  group('GalleryImageSaver', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel(
      'com.staler2019.epud_image_extractor/gallery',
    );
    late List<MethodCall> calls;
    late Object? Function(MethodCall call) reply;
    var nextId = 0;

    setUp(() {
      calls = [];
      nextId = 0;
      reply = (call) => {
        'ref': 'content://media/external/images/media/${++nextId}',
        'name': (call.arguments as Map)['name'],
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return reply(call);
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    ImageSaver gallery() => ImageSaver.forPlatform(
      pickDirectory: pick,
      repository: EpubRepository(),
      isAndroid: true,
    );

    Map<Object?, Object?> args(int i) => calls[i].arguments as Map;

    test('saveOne sends one picture under the clean book name', () async {
      reply = (_) => {
        'ref': 'content://media/external/images/media/5',
        'name': 'a-cutout-2.png',
      };
      final saved =
          await gallery().saveOne(
                book: 'My: Book',
                name: 'a-cutout.png',
                mimeType: 'image/png',
                data: Future.value(Uint8List.fromList([7])),
                keepBoth: true,
              )
              as SavedOne;
      expect(calls.single.method, 'save');
      expect(args(0)['book'], 'My_ Book');
      expect(args(0)['name'], 'a-cutout.png');
      expect(args(0)['bytes'], [7]);
      expect(args(0)['keepBoth'], true);
      expect(saved.ref, 'content://media/external/images/media/5');
      expect(saved.name, 'a-cutout-2.png');
      expect(picks, 0);
      expect(saved.folderRef, 'Pictures/EpubImageExtractor/My_ Book');
    });

    test(
      'saveOne turns a refused permission into SavePermissionDenied',
      () async {
        reply = (_) => throw PlatformException(code: 'permission_denied');
        await expectLater(
          gallery().saveOne(
            book: 'Book',
            name: 'a.png',
            mimeType: 'image/png',
            data: Future.value(Uint8List(0)),
          ),
          throwsA(isA<SavePermissionDenied>()),
        );
      },
    );

    test('saveOne while a prompt is open is a cancel', () async {
      reply = (_) => throw PlatformException(code: 'busy');
      expect(
        await gallery().saveOne(
          book: 'Book',
          name: 'a.png',
          mimeType: 'image/png',
          data: Future.value(Uint8List(0)),
        ),
        isNull,
      );
    });

    test('saveOne reports any other failure with its reason', () async {
      reply = (_) =>
          throw PlatformException(code: 'failed', message: 'disk full');
      await expectLater(
        gallery().saveOne(
          book: 'Book',
          name: 'a.png',
          mimeType: 'image/png',
          data: Future.value(Uint8List(0)),
        ),
        throwsA(
          isA<SaveFailed>().having((e) => e.message, 'message', 'disk full'),
        ),
      );
    });

    test(
      'saveAll sends each picture, replacing, and names the folder',
      () async {
        final saved =
            await gallery().saveAll(
                  book: 'My: Book',
                  images: [_image('1.jpg'), _image('2.jpg')],
                  directoryPath: '/ignored',
                )
                as SavedFolder;
        expect(calls.map((c) => (c.arguments as Map)['name']), [
          '1.jpg',
          '2.jpg',
        ]);
        expect(
          calls.every((c) => (c.arguments as Map)['keepBoth'] == false),
          isTrue,
        );
        expect(
          calls.every((c) => (c.arguments as Map)['book'] == 'My_ Book'),
          isTrue,
        );
        expect(saved.folderRef, 'Pictures/EpubImageExtractor/My_ Book');
        expect(saved.firstRef, 'content://media/external/images/media/1');
        expect(saved.folder, 'My_ Book');
        expect(saved.count, 2);
        expect(saved.skipped, 0);
        expect(saved.extraction, isNull);
        expect(picks, 0);
      },
    );

    test(
      'a picture that fails is skipped and counted, the rest go on',
      () async {
        reply = (call) {
          final name = (call.arguments as Map)['name'];
          if (name != '2.jpg') {
            throw PlatformException(code: 'invalid', message: 'not a picture');
          }
          return {
            'ref': 'content://media/external/images/media/9',
            'name': name,
          };
        };
        final saved =
            await gallery().saveAll(
                  book: 'Book',
                  images: [_image('1.x'), _image('2.jpg'), _image('3.y')],
                )
                as SavedFolder;
        expect(calls, hasLength(3));
        expect(saved.count, 1);
        expect(saved.skipped, 2);
        expect(saved.firstReason, 'not a picture');
        expect(saved.firstRef, 'content://media/external/images/media/9');
      },
    );

    test(
      'when every picture fails, the save fails with the first reason',
      () async {
        reply = (_) =>
            throw PlatformException(code: 'failed', message: 'disk full');
        await expectLater(
          gallery().saveAll(
            book: 'Book',
            images: [_image('1.jpg'), _image('2.jpg')],
          ),
          throwsA(
            isA<SaveFailed>().having(
              (e) => e.message,
              'message',
              'Failed to save images: disk full',
            ),
          ),
        );
      },
    );

    test('a refused permission stops Save All', () async {
      reply = (_) => throw PlatformException(code: 'permission_denied');
      await expectLater(
        gallery().saveAll(
          book: 'Book',
          images: [_image('1.jpg'), _image('2.jpg')],
        ),
        throwsA(isA<SavePermissionDenied>()),
      );
      expect(calls, hasLength(1));
    });

    test(
      'an open prompt stops Save All like a cancel, counting nothing',
      () async {
        reply = (call) {
          if ((call.arguments as Map)['name'] == '2.jpg') {
            throw PlatformException(code: 'busy');
          }
          return {
            'ref': 'content://media/external/images/media/1',
            'name': '1.jpg',
          };
        };
        expect(
          await gallery().saveAll(
            book: 'Book',
            images: [_image('1.jpg'), _image('2.jpg'), _image('3.jpg')],
          ),
          isNull,
        );
        expect(calls, hasLength(2));
      },
    );
  });
}
