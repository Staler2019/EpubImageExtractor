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

    test('extractImages returns every image', () async {
      final result = await repository.extractImages(noNavFixture());

      expect(result.isSuccess, isTrue, reason: result.message);
      expect(
        result.images!.map((image) => image.name),
        unorderedEquals(<String>['a.png', 'b.webp']),
      );
    });
  });
}
