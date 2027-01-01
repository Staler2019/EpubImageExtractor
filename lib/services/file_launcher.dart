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

const _androidChannel = MethodChannel(
  'com.staler2019.epud_image_extractor/file_launcher',
);

Future<bool> _openAndroidPictureNatively(String ref) async =>
    await _androidChannel.invokeMethod<bool>('open', {'ref': ref}) ?? false;

/// [FileLauncher] on `package:url_launcher`, except an Android picture.
///
/// url_launcher's Android `ACTION_VIEW` carries no read grant, and Google
/// Photos refuses a MediaStore picture without one (measured on API 33), so a
/// picture goes to `FileLauncherChannel.kt`, which grants read. A folder needs
/// no grant and stays on url_launcher.
class UrlLauncherFileLauncher implements FileLauncher {
  UrlLauncherFileLauncher({
    Future<bool> Function(Uri uri)? launch,
    Future<bool> Function(String ref)? openAndroidPicture,
    bool? isAndroid,
    bool? isMacOS,
  }) : _launch = launch ?? url_launcher.launchUrl,
       _openAndroidPicture = openAndroidPicture ?? _openAndroidPictureNatively,
       _isAndroid = isAndroid ?? Platform.isAndroid,
       _isMacOS = isMacOS ?? Platform.isMacOS;

  final Future<bool> Function(Uri uri) _launch;
  final Future<bool> Function(String ref) _openAndroidPicture;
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
        SavedFolder(:final folderRef) => _isMacFolder(folderRef),
      };
    }
    return false;
  }

  @override
  Future<bool> open(SavedImages saved) async {
    if (!canOpenSaved(saved)) return false;
    if (_isAndroid) {
      return switch (saved) {
        SavedOne(:final ref, :final folderRef) =>
          await _tryOpenAndroidPicture(ref) ||
              (folderRef != null &&
                  _isAndroidBookFolder(folderRef) &&
                  await _tryLaunch(_androidFolderUri(folderRef))),
        SavedFolder(:final folderRef, :final firstRef) =>
          await _tryLaunch(_androidFolderUri(folderRef)) ||
              await _tryOpenAndroidPicture(firstRef),
      };
    }
    return switch (saved) {
      SavedOne(:final ref, :final folderRef) =>
        await _tryLaunch(Uri.file(ref)) ||
            (folderRef != null &&
                _isMacFolder(folderRef) &&
                await _tryLaunch(Uri.file(folderRef))),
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

  Future<bool> _tryOpenAndroidPicture(String ref) async {
    try {
      return await _openAndroidPicture(ref);
    } on PlatformException {
      return false;
    }
  }

  static bool _isMedia(String ref) {
    final uri = Uri.tryParse(ref);
    return uri != null && uri.scheme == 'content' && uri.host == 'media';
  }

  static bool _isMacFolder(String folderRef) =>
      path.isAbsolute(folderRef) && _isCleanName(path.basename(folderRef));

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
