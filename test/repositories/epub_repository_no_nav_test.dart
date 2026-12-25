import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/repositories/epub_repository.dart';

import '../helpers/epub_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const repository = EpubRepository();

  // epub_parser's openBook() always reads the navigation document, and for an
  // EPUB 3 package it insists on a manifest item with properties="nav". Books
  // that ship only an NCX failed with "TOC item, not found in EPUB manifest"
  // even though this app never looks at the table of contents.
  //
  // The fixture has no NCX either, so this also covers EPUB 3 books with no
  // table of contents at all.
  group('EpubRepository with an EPUB 3 package that has no nav document', () {
    String noNavFixture() => writeEpubFixture(
      buildEpubBytes(
        includeNav: false,
        title: 'No Nav Book',
        creators: const ['Nav Less'],
        images: {
          'images/a.png': (mediaType: 'image/png', bytes: tinyPngBytes),
          'images/b.webp': (mediaType: 'image/webp', bytes: tinyWebpBytes),
        },
      ),
      addTearDown: addTearDown,
    );

    test('parseEpub reads title and author', () async {
      final book = await repository.parseEpub(noNavFixture(), 'x.epub');

      expect(book.title, 'No Nav Book');
      expect(book.author, 'Nav Less');
    });

    test(
      'extractImages returns every image and nothing it added itself',
      () async {
        final result = await repository.extractImages(noNavFixture());

        expect(result.isSuccess, isTrue, reason: result.message);
        expect(
          result.images!.map((image) => image.name),
          unorderedEquals(<String>['a.png', 'b.webp']),
        );
      },
    );

    test('leaves the file on disk untouched', () async {
      final path = noNavFixture();
      final before = File(path).readAsBytesSync();

      await repository.parseEpub(path, 'x.epub');
      await repository.extractImages(path);

      expect(File(path).readAsBytesSync(), before);
    });
  });

  group('EpubRepository with an EPUB that fails for another reason', () {
    test('reports the original epub_parser error', () async {
      final path = writeEpubFixture(
        buildEpubBytes(version: '4.0'),
        addTearDown: addTearDown,
      );

      expect(
        () => repository.parseEpub(path, 'x.epub'),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Unsupported EPUB version: 4.0'),
          ),
        ),
      );
    });
  });
}
