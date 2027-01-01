import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/saved_images.dart';
import 'package:epud_image_extractor/services/file_launcher.dart';

const _externalStorageDocument =
    'content://com.android.externalstorage.documents/document/';

void main() {
  late List<Uri> launched;
  late bool Function(Uri) answer;

  setUp(() {
    launched = [];
    answer = (_) => true;
  });

  Future<bool> launch(Uri uri) async {
    launched.add(uri);
    return answer(uri);
  }

  UrlLauncherFileLauncher android() =>
      UrlLauncherFileLauncher(launch: launch, isAndroid: true, isMacOS: false);
  UrlLauncherFileLauncher macos() =>
      UrlLauncherFileLauncher(launch: launch, isAndroid: false, isMacOS: true);
  UrlLauncherFileLauncher windows() =>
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
    test('Android and macOS can open, Windows cannot', () {
      expect(android().canOpen, isTrue);
      expect(macos().canOpen, isTrue);
      expect(windows().canOpen, isFalse);
      expect(windows().canOpenSaved(androidOne), isFalse);
    });
  });

  group('Android', () {
    test('a saved picture opens by its media URI', () async {
      expect(android().canOpenSaved(androidOne), isTrue);
      expect(await android().open(androidOne), isTrue);
      expect(launched, [Uri.parse('content://media/external/images/media/7')]);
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
      answer = (uri) => uri.scheme == 'content' && uri.host == 'media';
      expect(await android().open(androidFolder), isTrue);
      expect(
        launched.last,
        Uri.parse('content://media/external/images/media/8'),
      );
    });

    test(
      'a thrown launch error also falls back to the first picture',
      () async {
        Future<bool> throwing(Uri uri) async {
          launched.add(uri);
          if (uri.host != 'media') {
            throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
          }
          return true;
        }

        final launcher = UrlLauncherFileLauncher(
          launch: throwing,
          isAndroid: true,
          isMacOS: false,
        );
        expect(await launcher.open(androidFolder), isTrue);
        expect(launched, hasLength(2));
      },
    );

    test(
      'when nothing opens, open reports false instead of throwing',
      () async {
        Future<bool> throwing(Uri uri) async =>
            throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
        final launcher = UrlLauncherFileLauncher(
          launch: throwing,
          isAndroid: true,
          isMacOS: false,
        );
        expect(await launcher.open(androidOne), isFalse);
        expect(await launcher.open(androidFolder), isFalse);
      },
    );
  });

  group('macOS', () {
    test('a saved picture opens as a file URL', () async {
      const saved = SavedImages.one(ref: '/Users/u/Out/a.png', name: 'a.png');
      expect(macos().canOpenSaved(saved), isTrue);
      expect(await macos().open(saved), isTrue);
      expect(launched, [Uri.file('/Users/u/Out/a.png')]);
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
