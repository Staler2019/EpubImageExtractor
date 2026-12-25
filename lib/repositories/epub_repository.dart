import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:epub_parser/epub_parser.dart' as epub;
// epub_parser exports none of the readers below. They are imported directly so
// the book can be opened without its navigation document; see _openBookRef.
// ignore: implementation_imports
import 'package:epub_parser/src/entities/epub_schema.dart';
// ignore: implementation_imports
import 'package:epub_parser/src/readers/content_reader.dart';
// ignore: implementation_imports
import 'package:epub_parser/src/readers/package_reader.dart';
// ignore: implementation_imports
import 'package:epub_parser/src/readers/root_file_path_reader.dart';
// ignore: implementation_imports
import 'package:epub_parser/src/utils/zip_path_utils.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../models/book_model.dart';
import '../models/extraction_result.dart';
import '../utils/epub_metadata.dart';
import '../utils/file_saver.dart';

/// Repository for handling EPUB file operations
class EpubRepository {
  const EpubRepository();

  /// Parses an EPUB from a file path and extracts its metadata.
  ///
  /// Opens the book with [_openBookRef] rather than `readBook()` — see
  /// [extractImages] for why. Only the package metadata is needed here anyway.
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
  /// [_openBookRef] reads only the package document and leaves the content as
  /// lazy refs, so nothing beyond the images this app wants is ever touched.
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
      // Content.AllFiles. The extension whitelist is what separates images from
      // html/css/font entries here: EpubByteContentFileRef is not exported by
      // the package, so it cannot be named in a type test.
      final allFiles = content?.AllFiles;
      if (allFiles != null) {
        for (final entry in allFiles.entries) {
          if (classifiedImages?.containsKey(entry.key) ?? false) continue;
          if (!_unclassifiedImageExtensions.contains(
            path.extension(entry.key).toLowerCase(),
          )) {
            continue;
          }
          images.add(
            _toBookImage(entry.key, await entry.value.readContentAsBytes()),
          );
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
      // Create a directory for the book
      // Sanitize the title to create a valid directory name while preserving non-ASCII characters
      final sanitizedTitle = bookTitle
          .replaceAll(
            RegExp(r'[\\/:*?"<>|]+'),
            '_',
          ) // Replace only invalid file system characters
          .trim();
      // .replaceAll(RegExp(r'\s+'), '_');           // Replace spaces with underscores

      // If the sanitized title is empty or still problematic, use a default name
      final dirName = sanitizedTitle.isEmpty ? 'Untitled_Book' : sanitizedTitle;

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
  BookImage _toBookImage(String href, List<int> bytes) {
    final name = href.split('/').last;
    return BookImage(
      id: href,
      name: name,
      mimeType: _getMimeType(name),
      data: Uint8List.fromList(bytes),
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
        return 'application/octet-stream';
    }
  }
}

/// Opens an EPUB the way [epub.EpubReader.openBook] does, minus the navigation.
///
/// `openBook()` always parses the table of contents, and for an EPUB 3 package
/// it throws unless the manifest has a `properties="nav"` item — so books that
/// ship only an NCX could not be opened at all. This app never reads the table
/// of contents, so [EpubSchema.Navigation] is left null. Everything else is the
/// same sequence of epub_parser readers that `openBook()` itself runs.
Future<epub.EpubBookRef> _openBookRef(Uint8List bytes) async {
  final archive = ZipDecoder().decodeBytes(bytes);

  final rootFilePath = await RootFilePathReader.getRootFilePath(archive);
  if (rootFilePath == null) {
    throw Exception('EPUB parsing error: root file path not found.');
  }
  final package = await PackageReader.readPackage(archive, rootFilePath);

  final bookRef = epub.EpubBookRef(archive)
    ..Schema = (EpubSchema()
      ..ContentDirectoryPath = ZipPathUtils.getDirectoryPath(rootFilePath)
      ..Package = package);

  final metadata = package.Metadata!;
  bookRef
    ..Title = metadata.Titles!.firstOrNull ?? ''
    ..AuthorList = metadata.Creators!.map((creator) => creator.Creator).toList()
    ..Author = bookRef.AuthorList!.join(', ')
    ..Content = ContentReader.parseContentMap(bookRef);
  return bookRef;
}

/// Image extensions that epub_parser does not classify as images.
///
/// Flutter decodes webp and bmp natively; avif, jxl and tiff are extracted and
/// saved byte-for-byte but fall back to ImageGrid's broken-image placeholder in
/// the preview grid, which is still better than dropping them entirely.
const _unclassifiedImageExtensions = <String>{
  '.webp',
  '.bmp',
  '.avif',
  '.jxl',
  '.tif',
  '.tiff',
};
