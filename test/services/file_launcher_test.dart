import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/saved_images.dart';
import 'package:epud_image_extractor/services/file_launcher.dart';

const _externalStorageDocument =
    'content://com.android.externalstorage.documents/document/';

void main() {
  late List<Uri> launched;
  late bool Function(Uri) answer;
  late List<String> opened;
  late bool pictureAnswer;

  setUp(() {
    launched = [];
    answer = (_) => true;
    opened = [];
    pictureAnswer = true;
  });

  Future<bool> openPicture(String ref) async {
    opened.add(ref);
    return pictureAnswer;
  }

  Future<bool> launch(Uri uri) async {
    launched.add(uri);
    return answer(uri);
  }

  UrlLauncherFileLauncher android() => UrlLauncherFileLauncher(
    launch: launch,
    openAndroidPicture: openPicture,
    isAndroid: true,
    isMacOS: false,
  );
  UrlLauncherFileLauncher macos() =>
      UrlLauncherFileLauncher(launch: launch, isAndroid: false, isMacOS: true);
  UrlLauncherFileLauncher otherPlatform() =>
      UrlLauncherFileLauncher(launch: launch, isAndroid: false, isMacOS: false);

  const androidOne = SavedImages.one(
    ref: 'content://media/external/images/media/7',
    name: 'a-cutout.png',
  );
  const androidFolder = SavedImages.folder(
    folderRef: 'Pictures/EpubImageExtractor/Book',
    firstRef: 'content://media/external/images/media/8',
    folder: 'Book',
    count: 2,
  );

  group('canOpenName', () {
    test('accepts the picture extensions the app extracts', () {
      for (final name in [
        'a.png', 'a.JPG', 'a.jpeg', 'a.gif', 'a.webp', 'a.bmp', //
        'a.svg', 'a.avif', 'a.jxl', 'a.tif', 'a.tiff',
      ]) {
        expect(canOpenName(name), isTrue, reason: name);
      }
    });

    test('refuses anything else', () {
      for (final name in [
        'x.terminal',
        'x.app',
        'x',
        'x.png.command',
        '.png',
      ]) {
        expect(canOpenName(name), isFalse, reason: name);
      }
    });
  });

  group('canOpen', () {
    test('Android and macOS can open, other platforms cannot', () {
      expect(android().canOpen, isTrue);
      expect(macos().canOpen, isTrue);
      expect(otherPlatform().canOpen, isFalse);
      expect(otherPlatform().canOpenSaved(androidOne), isFalse);
    });
  });

  group('Android', () {
    // url_launcher sends no read grant, and Google Photos refuses a picture
    // without one (measured on API 33), so the picture goes native.
    test('a saved picture opens natively by its media URI', () async {
      expect(android().canOpenSaved(androidOne), isTrue);
      expect(await android().open(androidOne), isTrue);
      expect(opened, ['content://media/external/images/media/7']);
      expect(launched, isEmpty);
    });

    test('a picture nothing opens reports false', () async {
      pictureAnswer = false;
      expect(await android().open(androidOne), isFalse);
    });

    test('a picture nothing opens falls back to its folder', () async {
      pictureAnswer = false;
      const saved = SavedImages.one(
        ref: 'content://media/external/images/media/7',
        name: 'a.png',
        folderRef: 'Pictures/EpubImageExtractor/Book',
      );
      expect(await android().open(saved), isTrue);
      expect(opened, ['content://media/external/images/media/7']);
      expect(launched, [
        Uri.parse(
          '${_externalStorageDocument}primary%3APictures%2FEpubImageExtractor%2FBook',
        ),
      ]);
    });

    test('a picture that opens does not open its folder too', () async {
      const saved = SavedImages.one(
        ref: 'content://media/external/images/media/7',
        name: 'a.png',
        folderRef: 'Pictures/EpubImageExtractor/Book',
      );
      expect(await android().open(saved), isTrue);
      expect(launched, isEmpty);
    });

    test('the fallback refuses a folder outside the app folder', () async {
      pictureAnswer = false;
      for (final folderRef in [
        'Download',
        'Pictures/EpubImageExtractor/../Download',
        'Pictures/EpubImageExtractor/Book.app',
      ]) {
        final saved = SavedImages.one(
          ref: 'content://media/external/images/media/7',
          name: 'a.png',
          folderRef: folderRef,
        );
        expect(await android().open(saved), isFalse, reason: folderRef);
      }
      expect(launched, isEmpty);
    });

    test(
      'a file path or another provider is refused and not launched',
      () async {
        for (final ref in [
          '/storage/emulated/0/Pictures/a.png',
          'file:///storage/emulated/0/Pictures/a.png',
          'content://com.example.provider/a.png',
        ]) {
          final saved = SavedImages.one(ref: ref, name: 'a.png');
          expect(android().canOpenSaved(saved), isFalse, reason: ref);
          expect(await android().open(saved), isFalse, reason: ref);
        }
        expect(launched, isEmpty);
        expect(opened, isEmpty);
      },
    );

    test('a picture whose name is not an image is refused', () {
      const saved = SavedImages.one(
        ref: 'content://media/external/images/media/7',
        name: 'x.terminal',
      );
      expect(android().canOpenSaved(saved), isFalse);
    });

    test('a saved folder is accepted by its Pictures path', () {
      expect(android().canOpenSaved(androidFolder), isTrue);
    });

    test(
      'a folder outside the app folder, or not a clean name, is refused',
      () {
        for (final folderRef in [
          'Pictures/Other/Book',
          'Pictures/EpubImageExtractor/../DCIM',
          'Pictures/EpubImageExtractor/a/b',
          'Pictures/EpubImageExtractor/Book.app',
        ]) {
          final saved = SavedImages.folder(
            folderRef: folderRef,
            firstRef: 'content://media/external/images/media/8',
            folder: 'x',
            count: 1,
          );
          expect(android().canOpenSaved(saved), isFalse, reason: folderRef);
        }
      },
    );

    test('a folder whose first picture is not a media URI is refused', () {
      const saved = SavedImages.folder(
        folderRef: 'Pictures/EpubImageExtractor/Book',
        firstRef: '/storage/emulated/0/Pictures/EpubImageExtractor/Book/1.jpg',
        folder: 'Book',
        count: 1,
      );
      expect(android().canOpenSaved(saved), isFalse);
    });

    test('a folder opens as one external-storage document', () async {
      expect(await android().open(androidFolder), isTrue);
      expect(opened, isEmpty);
      expect(launched, [
        Uri.parse(
          '${_externalStorageDocument}primary%3APictures%2FEpubImageExtractor%2FBook',
        ),
      ]);
    });

    test('the book name is percent-encoded inside the document id', () async {
      const saved = SavedImages.folder(
        folderRef: 'Pictures/EpubImageExtractor/C# 畫冊 100%',
        firstRef: 'content://media/external/images/media/8',
        folder: 'C# 畫冊 100%',
        count: 1,
      );
      expect(await android().open(saved), isTrue);
      final uri = launched.single;
      expect(uri.toString(), startsWith(_externalStorageDocument));
      expect(uri.fragment, isEmpty);
      expect(
        uri.pathSegments.last, // already decoded once

        'primary:Pictures/EpubImageExtractor/C# 畫冊 100%',
      );
    });

    test('when no app opens the folder, the first picture opens', () async {
      answer = (_) => false;
      expect(await android().open(androidFolder), isTrue);
      expect(launched, hasLength(1));
      expect(opened, ['content://media/external/images/media/8']);
    });

    test(
      'a thrown folder error also falls back to the first picture',
      () async {
        Future<bool> throwing(Uri uri) async {
          launched.add(uri);
          throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
        }

        final launcher = UrlLauncherFileLauncher(
          launch: throwing,
          openAndroidPicture: openPicture,
          isAndroid: true,
          isMacOS: false,
        );
        expect(await launcher.open(androidFolder), isTrue);
        expect(opened, ['content://media/external/images/media/8']);
      },
    );

    test(
      'when nothing opens, open reports false instead of throwing',
      () async {
        Future<bool> throwing(Uri uri) async =>
            throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
        Future<bool> throwingPicture(String ref) async =>
            throw PlatformException(code: 'error');
        final launcher = UrlLauncherFileLauncher(
          launch: throwing,
          openAndroidPicture: throwingPicture,
          isAndroid: true,
          isMacOS: false,
        );
        expect(await launcher.open(androidOne), isFalse);
        expect(await launcher.open(androidFolder), isFalse);
      },
    );
  });

  group('the native picture channel', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel(
      'com.staler2019.epud_image_extractor/file_launcher',
    );
    late List<MethodCall> calls;
    late Object? reply;

    setUp(() {
      calls = [];
      reply = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return reply;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    UrlLauncherFileLauncher real() => UrlLauncherFileLauncher(
      launch: launch,
      isAndroid: true,
      isMacOS: false,
    );

    test('sends open with the ref and returns its answer', () async {
      expect(await real().open(androidOne), isTrue);
      expect(calls.single.method, 'open');
      expect(calls.single.arguments, {
        'ref': 'content://media/external/images/media/7',
      });
      reply = false;
      expect(await real().open(androidOne), isFalse);
    });

    test('a null answer counts as not opened', () async {
      reply = null;
      expect(await real().open(androidOne), isFalse);
    });
  });

  group('macOS', () {
    test('a saved picture opens as a file URL', () async {
      const saved = SavedImages.one(ref: '/Users/u/Out/a.png', name: 'a.png');
      expect(macos().canOpenSaved(saved), isTrue);
      expect(await macos().open(saved), isTrue);
      expect(launched, [Uri.file('/Users/u/Out/a.png')]);
    });

    test('a picture nothing opens falls back to its folder', () async {
      answer = (uri) => uri.path.endsWith('.png') ? false : true;
      const saved = SavedImages.one(
        ref: '/Users/u/Out/a.png',
        name: 'a.png',
        folderRef: '/Users/u/Out',
      );
      expect(await macos().open(saved), isTrue);
      expect(launched, [
        Uri.file('/Users/u/Out/a.png'),
        Uri.file('/Users/u/Out'),
      ]);
    });

    test('the fallback refuses relative and bundle folders', () async {
      answer = (_) => false;
      for (final folderRef in ['Out', '/Users/u/Out.app']) {
        final saved = SavedImages.one(
          ref: '/Users/u/Out/a.png',
          name: 'a.png',
          folderRef: folderRef,
        );
        expect(await macos().open(saved), isFalse, reason: folderRef);
      }
      expect(launched, [
        Uri.file('/Users/u/Out/a.png'),
        Uri.file('/Users/u/Out/a.png'),
      ]);
    });

    test('a saved folder opens as a file URL', () async {
      const saved = SavedImages.folder(
        folderRef: '/Users/u/Out/Book',
        firstRef: '/Users/u/Out/Book/1.jpg',
        folder: 'Book',
        count: 1,
      );
      expect(await macos().open(saved), isTrue);
      expect(launched, [Uri.file('/Users/u/Out/Book')]);
    });

    test('relative paths, non-images and bundle folders are refused', () async {
      final refused = <SavedImages>[
        const SavedImages.one(ref: 'Out/a.png', name: 'a.png'),
        const SavedImages.one(
          ref: '/Users/u/Out/x.terminal',
          name: 'x.terminal',
        ),
        const SavedImages.folder(
          folderRef: '/Users/u/Out/Book.app',
          firstRef: '/Users/u/Out/Book.app/1.jpg',
          folder: 'Book.app',
          count: 1,
        ),
      ];
      for (final saved in refused) {
        expect(macos().canOpenSaved(saved), isFalse, reason: '$saved');
        expect(await macos().open(saved), isFalse, reason: '$saved');
      }
      expect(launched, isEmpty);
    });
  });
}
