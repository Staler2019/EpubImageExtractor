import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/models/extraction_result.dart';
import 'package:epud_image_extractor/models/saved_images.dart';

void main() {
  test('one saved picture keeps its ref and name', () {
    const saved = SavedImages.one(ref: 'content://media/1', name: 'a.png');
    expect(saved, isA<SavedOne>());
    saved as SavedOne;
    expect(saved.ref, 'content://media/1');
    expect(saved.name, 'a.png');
  });

  test('a saved folder keeps every field, with no skips by default', () {
    const saved = SavedImages.folder(
      folderRef: '/out/Book',
      firstRef: '/out/Book/1.jpg',
      folder: 'Book',
      count: 3,
    );
    saved as SavedFolder;
    expect(saved.folderRef, '/out/Book');
    expect(saved.firstRef, '/out/Book/1.jpg');
    expect(saved.folder, 'Book');
    expect(saved.count, 3);
    expect(saved.skipped, 0);
    expect(saved.firstReason, isNull);
    expect(saved.extraction, isNull);
  });

  test('a saved folder carries skips and the repository result', () {
    final result = ExtractionResult.success(images: const []);
    final saved =
        SavedImages.folder(
              folderRef: 'Pictures/EpubImageExtractor/Book',
              firstRef: 'content://media/1',
              folder: 'Book',
              count: 2,
              skipped: 1,
              firstReason: 'invalid name',
              extraction: result,
            )
            as SavedFolder;
    expect(saved.skipped, 1);
    expect(saved.firstReason, 'invalid name');
    expect(saved.extraction, same(result));
  });
}
