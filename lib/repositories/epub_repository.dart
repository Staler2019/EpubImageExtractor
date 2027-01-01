import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:epub_parser/epub_parser.dart' as epub;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../models/book_model.dart';
import '../models/extraction_result.dart';
import '../utils/book_folder_name.dart';
import '../utils/epub_metadata.dart';
import '../utils/file_saver.dart';
import '../utils/image_format.dart';

/// Repository for handling EPUB file operations
class EpubRepository {
  const EpubRepository();

  /// Parses an EPUB from a file path and extracts its metadata.
  ///
  /// Uses [_openBookRef] rather than `readBook()` — see
  /// [extractImages] for why. Only the schema is needed here anyway.
  /// Bytes are read transiently and eligible for GC after the call returns.
  Future<BookModel> parseEpub(String filePath, String fileName) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final bookRef = await _openBookRef(bytes);
      final title =
          normalizeMetadata(bookRef.Title) ??
          path.basenameWithoutExtension(fileName);
      final author = normalizeMetadata(bookRef.Author);

      return BookModel(title: title, author: author, filePath: filePath);
    } catch (e) {
      throw Exception('Failed to parse EPUB file: $e');
    }
  }

  /// Extracts images from an EPUB file at [filePath].
  ///
  /// Deliberately uses [_openBookRef] instead of `readBook()`.
  /// `readBook()` always resolves the cover image and the chapter tree, and
  /// throws when either points at something it cannot classify — so a webp
  /// cover made the whole book unopenable even though every image was intact.
  /// `openBook()` reads only the schema and leaves the content as lazy refs,
  /// so nothing beyond the images this app actually wants is ever touched.
  ///
  /// Bytes are read transiently and eligible for GC once parsing completes.
  Future<ExtractionResult> extractImages(String filePath) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final bookRef = await _openBookRef(bytes);

      final title = normalizeMetadata(bookRef.Title) ?? 'Unknown';

      // Extract images
      final images = <BookImage>[];

      final content = bookRef.Content;
      final classifiedImages = content?.Images;

      if (classifiedImages != null) {
        for (final entry in classifiedImages.entries) {
          images.add(
            _toBookImage(entry.key, await entry.value.readContentAsBytes()),
          );
        }
      }

      // epub_parser only routes gif/jpeg/png/svg into Content.Images; anything
      // else (notably image/webp) is classified as OTHER and only reachable via
      // Content.AllFiles. A picture extension, or a manifest `image/` type,
      // separates images from html/css/font entries here:
      // EpubByteContentFileRef is not exported by the package, so it cannot be
      // named in a type test.
      final allFiles = content?.AllFiles;
      if (allFiles != null) {
        for (final entry in allFiles.entries) {
          if (classifiedImages?.containsKey(entry.key) ?? false) continue;
          final byExtension = _unclassifiedImageExtensions.contains(
            path.extension(entry.key).toLowerCase(),
          );
          final listedAsImage =
              entry.value.ContentMimeType?.toLowerCase().startsWith('image/') ??
              false;
          if (!byExtension && !listedAsImage) continue;
          final bytes = await entry.value.readContentAsBytes();
          // Listed as a picture but named as none: kept only when its content
          // is one, and then named by it (`cover` → `cover.webp`).
          if (!byExtension &&
              detectImageFormat(Uint8List.fromList(bytes)) == null) {
            continue;
          }
          images.add(_toBookImage(entry.key, bytes));
        }
      }

      return ExtractionResult.success(
        images: images,
        message: 'Successfully extracted ${images.length} images from $title',
      );
    } catch (e) {
      return ExtractionResult.failure(message: 'Failed to extract images: $e');
    }
  }

  /// Saves extracted images to the device
  /// If [customDirectoryPath] is provided, images will be saved to that directory
  /// Otherwise, they will be saved to the application documents directory
  Future<ExtractionResult> saveImages(
    List<BookImage> images,
    String bookTitle, {
    String? customDirectoryPath,
  }) async {
    try {
      final dirName = bookFolderName(bookTitle);

      Directory outputDir;

      if (customDirectoryPath != null) {
        // Use the custom directory path if provided
        outputDir = Directory(path.join(customDirectoryPath, dirName));
      } else {
        // Otherwise use the default application documents directory
        final documentsDir = await getApplicationDocumentsDirectory();

        // Create the base directory first
        final baseDir = Directory(path.join(documentsDir.path, 'EpubImages'));
        if (!await baseDir.exists()) {
          await baseDir.create(recursive: true);
        }

        outputDir = Directory(path.join(baseDir.path, dirName));
      }

      // Create the output directory if it doesn't exist
      if (!await outputDir.exists()) {
        await outputDir.create(recursive: true);
      }

      return await _saveImagesToDirectory(images, outputDir);
    } catch (e) {
      return ExtractionResult.failure(message: 'Failed to save images: $e');
    }
  }

  /// Helper method to save images to a directory
  Future<ExtractionResult> _saveImagesToDirectory(
    List<BookImage> images,
    Directory outputDir,
  ) async {
    try {
      final filePathToData = {
        for (final image in images)
          path.join(outputDir.path, image.name): image.data,
      };
      await saveImageFiles(filePathToData);

      return ExtractionResult.success(
        images: images,
        outputPath: outputDir.path,
        message: 'Saved ${images.length} images to ${outputDir.path}',
      );
    } catch (e) {
      return ExtractionResult.failure(
        message: 'Failed to save images to directory: $e',
      );
    }
  }

  /// Saves a single [image] to [directoryPath], creating the directory if needed.
  /// Returns the full path of the saved file.
  Future<String> saveImage(BookImage image, String directoryPath) async {
    final dir = Directory(directoryPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final imagePath = path.join(directoryPath, image.name);
    await saveImageFile(imagePath, image.data);
    return imagePath;
  }

  /// Builds a [BookImage] from an EPUB manifest [href] and its raw bytes.
  // ruling: docs/records/2027-01-01-picture-name-from-content.md
  BookImage _toBookImage(String href, List<int> bytes) {
    final data = Uint8List.fromList(bytes);
    final name = href.split('/').last;
    final mimeType = _getMimeType(name);
    // A listed picture whose name says nothing of it (`probe.terminal`) gets
    // the extension its content has, so it saves and opens as a picture.
    final format = mimeType == _unknownType ? detectImageFormat(data) : null;
    return BookImage(
      id: href,
      name: format == null ? name : '$name${format.extension}',
      mimeType: format?.mimeType ?? mimeType,
      data: data,
    );
  }

  /// Determines the MIME type based on the file extension
  String _getMimeType(String fileName) {
    final extension = path.extension(fileName).toLowerCase();

    switch (extension) {
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.png':
        return 'image/png';
      case '.gif':
        return 'image/gif';
      case '.svg':
        return 'image/svg+xml';
      case '.webp':
        return 'image/webp';
      case '.bmp':
        return 'image/bmp';
      case '.avif':
        return 'image/avif';
      case '.jxl':
        return 'image/jxl';
      case '.tif':
      case '.tiff':
        return 'image/tiff';
      default:
        return _unknownType;
    }
  }
}

// ruling: docs/records/2026-12-25-epub-parser-public-api-only.md
/// Opens [bytes] with [epub.EpubReader.openBook], retrying once with an empty
/// nav document added when the first attempt fails.
///
/// `openBook()` always parses the table of contents, and for an EPUB 3 package
/// it throws unless the manifest has a `properties="nav"` item — so books that
/// ship only an NCX, or no table of contents at all, could not be opened even
/// though this app never reads it. The retry only patches an in-memory copy;
/// the file on disk is never touched. If the retry fails too, the original
/// error is rethrown so unrelated problems keep their own message.
Future<epub.EpubBookRef> _openBookRef(Uint8List bytes) async {
  try {
    return await epub.EpubReader.openBook(bytes);
  } catch (error, stackTrace) {
    final patched = _withEmptyNav(bytes);
    if (patched == null) Error.throwWithStackTrace(error, stackTrace);
    try {
      return await epub.EpubReader.openBook(patched);
    } catch (_) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }
}

/// Returns a copy of the EPUB in [bytes] whose package document declares an
/// added, empty nav document, or `null` when the package document cannot be
/// located.
List<int>? _withEmptyNav(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);

  final container = archive.findFile('META-INF/container.xml');
  if (container == null) return null;
  final opfPath = RegExp(
    r'''full-path\s*=\s*["']([^"']+)["']''',
  ).firstMatch(utf8.decode(container.content as List<int>))?.group(1);
  if (opfPath == null) return null;
  final opfFile = archive.findFile(opfPath);
  if (opfFile == null) return null;

  final opf = utf8.decode(opfFile.content as List<int>);
  final manifestEnd = RegExp(r'</(\w+:)?manifest\s*>').firstMatch(opf);
  if (manifestEnd == null) return null;
  final prefix = manifestEnd.group(1) ?? '';
  final patchedOpf = opf.replaceRange(
    manifestEnd.start,
    manifestEnd.start,
    '<${prefix}item id="$_addedNavId" href="$_addedNavFileName" '
    'media-type="application/xhtml+xml" properties="nav"/>',
  );

  final opfDir = opfPath.contains('/')
      ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1)
      : '';
  final patched = Archive();
  for (final file in archive.files) {
    patched.addFile(
      file.name == opfPath ? _utf8File(file.name, patchedOpf) : file,
    );
  }
  patched.addFile(_utf8File('$opfDir$_addedNavFileName', _emptyNavXhtml));
  return ZipEncoder().encode(patched);
}

ArchiveFile _utf8File(String name, String content) {
  final bytes = utf8.encode(content);
  return ArchiveFile(name, bytes.length, bytes);
}

const _addedNavId = 'epub-image-extractor-nav';
const _addedNavFileName = 'epub-image-extractor-nav.xhtml';
const _emptyNavXhtml =
    '<?xml version="1.0" encoding="utf-8"?>'
    '<html xmlns="http://www.w3.org/1999/xhtml">'
    '<head><title>Contents</title></head>'
    '<body><nav><ol></ol></nav></body></html>';

/// Image extensions that epub_parser does not classify as images.
///
/// Flutter decodes webp and bmp natively; avif, jxl and tiff are extracted and
/// saved byte-for-byte but fall back to ImageGrid's broken-image placeholder in
/// the preview grid, which is still better than dropping them entirely.
const _unknownType = 'application/octet-stream';

const _unclassifiedImageExtensions = <String>{
  '.webp',
  '.bmp',
  '.avif',
  '.jxl',
  '.tif',
  '.tiff',
};
