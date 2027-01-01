import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import '../models/book_model.dart';
import '../models/saved_images.dart';
import '../repositories/epub_repository.dart';
import '../utils/book_folder_name.dart';
import '../utils/file_saver.dart';

/// Writes what the user saves, and says where it went so it can be opened.
///
/// Both methods return null when the user cancelled.
abstract class ImageSaver {
  /// The saver for this platform: Android saves into the shared Pictures
  /// folder without asking; elsewhere the user picks a folder each time.
  factory ImageSaver.forPlatform({
    required Future<String?> Function() pickDirectory,
    required EpubRepository repository,
    bool? isAndroid,
    MethodChannel? galleryChannel,
  }) => (isAndroid ?? Platform.isAndroid)
      ? GalleryImageSaver(galleryChannel ?? _galleryChannel)
      : PickedFolderImageSaver(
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
    return SavedImages.one(
      ref: savedPath,
      name: path.basename(savedPath),
      folderRef: directory,
    );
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

const _galleryChannel = MethodChannel(
  'com.staler2019.epud_image_extractor/gallery',
);

const _appFolder = 'Pictures/EpubImageExtractor/';

// ruling: docs/records/2027-01-01-android-save-to-gallery.md
/// Saves into `Pictures/EpubImageExtractor/<book>/` through `GalleryChannel.kt`.
class GalleryImageSaver implements ImageSaver {
  GalleryImageSaver(this._channel);

  final MethodChannel _channel;

  @override
  Future<SavedImages?> saveOne({
    required String book,
    required String name,
    required String mimeType,
    required Future<Uint8List> data,
    bool keepBoth = false,
  }) async {
    try {
      final folder = bookFolderName(book);
      final saved = await _save(folder, name, await data, keepBoth);
      return SavedImages.one(
        ref: saved.ref,
        name: saved.name,
        folderRef: '$_appFolder$folder',
      );
    } on PlatformException catch (e) {
      return switch (e.code) {
        'permission_denied' => throw const SavePermissionDenied(),
        'busy' => null,
        _ => throw SaveFailed(_reason(e)),
      };
    }
  }

  @override
  Future<SavedImages?> saveAll({
    required String book,
    required List<BookImage> images,
    String? directoryPath,
  }) async {
    final folder = bookFolderName(book);
    String? firstRef;
    String? firstReason;
    var count = 0;
    var skipped = 0;
    for (final image in images) {
      try {
        final saved = await _save(folder, image.name, image.data, false);
        firstRef ??= saved.ref;
        count++;
      } on PlatformException catch (e) {
        switch (e.code) {
          case 'permission_denied':
            throw const SavePermissionDenied();
          case 'busy':
            return null;
          default:
            skipped++;
            firstReason ??= _reason(e);
        }
      }
    }
    if (firstRef == null) {
      throw SaveFailed(
        'Failed to save images: ${firstReason ?? 'nothing saved'}',
      );
    }
    return SavedImages.folder(
      folderRef: '$_appFolder$folder',
      firstRef: firstRef,
      folder: folder,
      count: count,
      skipped: skipped,
      firstReason: firstReason,
    );
  }

  Future<({String ref, String name})> _save(
    String book,
    String name,
    Uint8List bytes,
    bool keepBoth,
  ) async {
    final answer = await _channel.invokeMapMethod<String, String>('save', {
      'book': book,
      'name': name,
      'bytes': bytes,
      'keepBoth': keepBoth,
    });
    final ref = answer?['ref'];
    if (ref == null) {
      throw PlatformException(code: 'failed', message: 'no answer');
    }
    return (ref: ref, name: answer?['name'] ?? name);
  }

  static String _reason(PlatformException e) => e.message ?? e.code;
}
