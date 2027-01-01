import 'dart:convert';
import 'dart:typed_data';

/// A picture format: the extension a file of it is saved with, and its type.
final class ImageFormat {
  const ImageFormat._(this.extension, this.mimeType);

  final String extension;
  final String mimeType;

  static const png = ImageFormat._('.png', 'image/png');
  static const jpeg = ImageFormat._('.jpg', 'image/jpeg');
  static const gif = ImageFormat._('.gif', 'image/gif');
  static const webp = ImageFormat._('.webp', 'image/webp');
  static const bmp = ImageFormat._('.bmp', 'image/bmp');
  static const tiff = ImageFormat._('.tif', 'image/tiff');
  static const avif = ImageFormat._('.avif', 'image/avif');
  static const jxl = ImageFormat._('.jxl', 'image/jxl');
  static const svg = ImageFormat._('.svg', 'image/svg+xml');
}

/// The picture format [bytes] start with, or null when they are not one this
/// app saves. Read from the signature, since an EPUB's file name may not say.
ImageFormat? detectImageFormat(Uint8List bytes) {
  bool at(int offset, List<int> signature) {
    if (bytes.length < offset + signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[offset + i] != signature[i]) return false;
    }
    return true;
  }

  List<int> ascii(String s) => latin1.encode(s);

  if (at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return ImageFormat.png;
  }
  if (at(0, const [0xFF, 0xD8, 0xFF])) return ImageFormat.jpeg;
  if (at(0, ascii('GIF87a')) || at(0, ascii('GIF89a'))) return ImageFormat.gif;
  if (at(0, ascii('RIFF')) && at(8, ascii('WEBP'))) return ImageFormat.webp;
  if (at(0, ascii('BM'))) return ImageFormat.bmp;
  if (at(0, const [0x49, 0x49, 0x2A, 0x00]) ||
      at(0, const [0x4D, 0x4D, 0x00, 0x2A])) {
    return ImageFormat.tiff;
  }
  if (at(4, ascii('ftypavif')) || at(4, ascii('ftypavis'))) {
    return ImageFormat.avif;
  }
  if (at(0, const [0xFF, 0x0A]) ||
      at(0, const [0, 0, 0, 0x0C, 0x4A, 0x58, 0x4C, 0x20, 0x0D, 0x0A, 0x87])) {
    return ImageFormat.jxl;
  }
  if (_isSvg(bytes)) return ImageFormat.svg;
  return null;
}

final _svgRoot = RegExp(
  r'^(?:\uFEFF|\xEF\xBB\xBF)?\s*(?:<\?xml[^>]*>\s*)?'
  r'(?:(?:<!--.*?-->|<!DOCTYPE[^>]*>)\s*)*<svg[\s/>]',
  dotAll: true,
);

/// SVG is text: its first element, after an optional declaration, comments
/// and doctype, is `<svg`.
bool _isSvg(Uint8List bytes) {
  final head = latin1.decode(bytes.sublist(0, bytes.length.clamp(0, 1024)));
  return _svgRoot.hasMatch(head);
}
