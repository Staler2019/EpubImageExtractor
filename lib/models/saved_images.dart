import 'extraction_result.dart';

/// What a save wrote, so the message after it can open it.
///
/// A ref is a file path (macOS, or a picked folder) or a `content://media/`
/// URI (Android's shared pictures).
sealed class SavedImages {
  const SavedImages();

  /// One picture, as the viewer's Save and the cutout's Save write it.
  const factory SavedImages.one({
    required String ref,
    required String name,
    String? folderRef,
  }) = SavedOne;

  /// A whole book, as Save All writes it.
  const factory SavedImages.folder({
    required String folderRef,
    required String firstRef,
    required String folder,
    required int count,
    int skipped,
    String? firstReason,
    ExtractionResult? extraction,
  }) = SavedFolder;
}

final class SavedOne extends SavedImages {
  const SavedOne({required this.ref, required this.name, this.folderRef});

  final String ref;

  /// The folder it was saved in, opened when the picture cannot be.
  final String? folderRef;

  /// The saved file's real name, which is also the message.
  final String name;

  @override
  String toString() => 'SavedOne($ref, $name)';
}

final class SavedFolder extends SavedImages {
  const SavedFolder({
    required this.folderRef,
    required this.firstRef,
    required this.folder,
    required this.count,
    this.skipped = 0,
    this.firstReason,
    this.extraction,
  });

  final String folderRef;

  /// The first picture written, opened when the folder cannot be.
  final String firstRef;

  /// The folder's name, shown in the message.
  final String folder;

  /// Pictures written.
  final int count;

  /// Pictures that could not be written, and why the first of them failed.
  final int skipped;
  final String? firstReason;

  /// The repository's result, when a repository wrote the folder.
  final ExtractionResult? extraction;

  @override
  String toString() => 'SavedFolder($folderRef, $count, skipped: $skipped)';
}
