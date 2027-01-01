import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:url_launcher/url_launcher.dart' as url_launcher;

import '../models/saved_images.dart';
import '../utils/book_folder_name.dart';

/// Opens what a save wrote: a picture in the system's image viewer, a book's
/// folder in the file manager.
abstract class FileLauncher {
  /// Whether this platform can open anything at all.
  bool get canOpen;

  /// Whether [saved] is something this launcher will open.
  bool canOpenSaved(SavedImages saved);

  /// Opens [saved]; false when nothing opened it.
  Future<bool> open(SavedImages saved);
}

const _pictureExtensions = {
  '.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp', //
  '.svg', '.avif', '.jxl', '.tif', '.tiff',
};

/// Whether [name] is a picture by its extension. Names come from the EPUB, so
/// anything else (`.terminal`, `.app`) is never handed to the system to open.
bool canOpenName(String name) {
  final base = path.basenameWithoutExtension(name);
  return base.isNotEmpty &&
      _pictureExtensions.contains(path.extension(name).toLowerCase());
}

const _androidAppFolder = 'Pictures/EpubImageExtractor/';
const _androidDocuments =
    'content://com.android.externalstorage.documents/document/';

/// [FileLauncher] on `package:url_launcher`.
///
/// On Android url_launcher sends `ACTION_VIEW` with the URI only (no type, no
/// read grant), so a viewer opens a MediaStore picture with its own media
/// access. If that does not hold on devices, plan B is a native channel.
class UrlLauncherFileLauncher implements FileLauncher {
  UrlLauncherFileLauncher({
    Future<bool> Function(Uri uri)? launch,
    bool? isAndroid,
    bool? isMacOS,
  }) : _launch = launch ?? url_launcher.launchUrl,
       _isAndroid = isAndroid ?? Platform.isAndroid,
       _isMacOS = isMacOS ?? Platform.isMacOS;

  final Future<bool> Function(Uri uri) _launch;
  final bool _isAndroid;
  final bool _isMacOS;

  @override
  bool get canOpen => _isAndroid || _isMacOS;

  @override
  bool canOpenSaved(SavedImages saved) {
    if (_isAndroid) {
      return switch (saved) {
        SavedOne(:final ref, :final name) => _isMedia(ref) && canOpenName(name),
        SavedFolder(:final folderRef, :final firstRef) =>
          _isMedia(firstRef) && _isAndroidBookFolder(folderRef),
      };
    }
    if (_isMacOS) {
      return switch (saved) {
        SavedOne(:final ref) => path.isAbsolute(ref) && canOpenName(ref),
        SavedFolder(:final folderRef) =>
          path.isAbsolute(folderRef) && _isCleanName(path.basename(folderRef)),
      };
    }
    return false;
  }

  @override
  Future<bool> open(SavedImages saved) async {
    if (!canOpenSaved(saved)) return false;
    if (_isAndroid) {
      return switch (saved) {
        SavedOne(:final ref) => _tryLaunch(Uri.parse(ref)),
        SavedFolder(:final folderRef, :final firstRef) =>
          await _tryLaunch(_androidFolderUri(folderRef)) ||
              await _tryLaunch(Uri.parse(firstRef)),
      };
    }
    return switch (saved) {
      SavedOne(:final ref) => _tryLaunch(Uri.file(ref)),
      SavedFolder(:final folderRef) => _tryLaunch(Uri.file(folderRef)),
    };
  }

  Future<bool> _tryLaunch(Uri uri) async {
    try {
      return await _launch(uri);
    } on PlatformException {
      return false;
    }
  }

  static bool _isMedia(String ref) {
    final uri = Uri.tryParse(ref);
    return uri != null && uri.scheme == 'content' && uri.host == 'media';
  }

  static bool _isAndroidBookFolder(String folderRef) {
    if (!folderRef.startsWith(_androidAppFolder)) return false;
    return _isCleanName(folderRef.substring(_androidAppFolder.length));
  }

  /// A folder name that [bookFolderName] would leave as it is, so it holds
  /// no `/`, is not `.`/`..` and ends in no bundle extension.
  static bool _isCleanName(String name) => bookFolderName(name) == name;

  /// The folder as one external-storage document, its id percent-encoded as
  /// one component, as `DocumentsContract.buildDocumentUri` builds it.
  static Uri _androidFolderUri(String folderRef) =>
      Uri.parse(_androidDocuments + Uri.encodeComponent('primary:$folderRef'));
}
