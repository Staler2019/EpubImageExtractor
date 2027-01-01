import 'dart:typed_data';

import 'package:path/path.dart' as path;

import '../models/book_model.dart';
import '../models/saved_images.dart';
import '../repositories/epub_repository.dart';
import '../utils/file_saver.dart';

/// Writes what the user saves, and says where it went so it can be opened.
///
/// Both methods return null when the user cancelled.
abstract class ImageSaver {
  /// The saver for this platform.
  factory ImageSaver.forPlatform({
    required Future<String?> Function() pickDirectory,
    required EpubRepository repository,
  }) => PickedFolderImageSaver(
    pickDirectory: pickDirectory,
    repository: repository,
  );

  /// Saves one picture of [book] as [name]; with [keepBoth] a picture already
  /// there under that name stays and this one gets the next free name.
  Future<SavedImages?> saveOne({
    required String book,
    required String name,
    required String mimeType,
    required Future<Uint8List> data,
    bool keepBoth = false,
  });

  /// Saves every picture of [book] into its own folder.
  Future<SavedImages?> saveAll({
    required String book,
    required List<BookImage> images,
    String? directoryPath,
  });
}

/// The repository could not write the pictures; [message] is the whole text.
class SaveFailed implements Exception {
  const SaveFailed(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The user refused the storage permission the save needs.
class SavePermissionDenied implements Exception {
  const SavePermissionDenied();
}

/// The folder picker itself failed; [error] is what it threw.
class DirectoryPickFailed implements Exception {
  const DirectoryPickFailed(this.error);

  final Object error;

  @override
  String toString() => 'DirectoryPickFailed: $error';
}

/// Asks for a folder on every save, as the app always has.
class PickedFolderImageSaver implements ImageSaver {
  PickedFolderImageSaver({
    required Future<String?> Function() pickDirectory,
    required EpubRepository repository,
  }) : _pickDirectory = pickDirectory,
       _repository = repository;

  final Future<String?> Function() _pickDirectory;
  final EpubRepository _repository;

  @override
  Future<SavedImages?> saveOne({
    required String book,
    required String name,
    required String mimeType,
    required Future<Uint8List> data,
    bool keepBoth = false,
  }) async {
    final directory = await _pick();
    if (directory == null) return null;
    final fileName = keepBoth ? availableFileName(directory, name) : name;
    final savedPath = await _repository.saveImage(
      BookImage(
        id: fileName,
        name: fileName,
        mimeType: mimeType,
        data: await data,
      ),
      directory,
    );
    return SavedImages.one(ref: savedPath, name: path.basename(savedPath));
  }

  @override
  Future<SavedImages?> saveAll({
    required String book,
    required List<BookImage> images,
    String? directoryPath,
  }) async {
    final directory = directoryPath ?? await _pick();
    if (directory == null) return null;
    final result = await _repository.saveImages(
      images,
      book,
      customDirectoryPath: directory,
    );
    final folder = result.outputPath;
    if (!result.isSuccess || folder == null) {
      throw SaveFailed(result.message);
    }
    return SavedImages.folder(
      folderRef: folder,
      firstRef: path.join(folder, images.first.name),
      folder: path.basename(folder),
      count: images.length,
      extraction: result,
    );
  }

  Future<String?> _pick() async {
    final String? picked;
    try {
      picked = await _pickDirectory();
    } on Exception catch (e) {
      throw DirectoryPickFailed(e);
    }
    return picked == null || picked.isEmpty ? null : picked;
  }
}
