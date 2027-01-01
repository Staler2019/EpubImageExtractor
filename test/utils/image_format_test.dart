import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/image_format.dart';

import '../helpers/epub_fixture.dart';

Uint8List _bytes(List<int> head) =>
    Uint8List.fromList([...head, ...List.filled(16, 0)]);

Uint8List _ascii(String s) => Uint8List.fromList(latin1.encode(s));

void main() {
  group('detectImageFormat', () {
    final cases = <String, (Uint8List, String, String)>{
      'png': (tinyPngBytes, '.png', 'image/png'),
      'webp': (tinyWebpBytes, '.webp', 'image/webp'),
      'jpeg': (_bytes([0xFF, 0xD8, 0xFF, 0xE0]), '.jpg', 'image/jpeg'),
      'gif87a': (_ascii('GIF87a\x01\x00\x01\x00'), '.gif', 'image/gif'),
      'gif89a': (_ascii('GIF89a\x01\x00\x01\x00'), '.gif', 'image/gif'),
      'bmp': (_bytes([0x42, 0x4D, 0x3A, 0, 0, 0]), '.bmp', 'image/bmp'),
      'tiff little-endian': (
        _bytes([0x49, 0x49, 0x2A, 0]),
        '.tif',
        'image/tiff',
      ),
      'tiff big-endian': (_bytes([0x4D, 0x4D, 0, 0x2A]), '.tif', 'image/tiff'),
      'avif': (
        _bytes([0, 0, 0, 0x1C, ...latin1.encode('ftypavif')]),
        '.avif',
        'image/avif',
      ),
      'avif sequence': (
        _bytes([0, 0, 0, 0x1C, ...latin1.encode('ftypavis')]),
        '.avif',
        'image/avif',
      ),
      'jxl codestream': (_bytes([0xFF, 0x0A]), '.jxl', 'image/jxl'),
      'jxl container': (
        _bytes([0, 0, 0, 0x0C, 0x4A, 0x58, 0x4C, 0x20, 0x0D, 0x0A, 0x87, 0x0A]),
        '.jxl',
        'image/jxl',
      ),
      'svg': (
        _ascii('<svg xmlns="http://www.w3.org/2000/svg"/>'),
        '.svg',
        'image/svg+xml',
      ),
      'svg after xml declaration, BOM and blank lines': (
        Uint8List.fromList([
          0xEF, 0xBB, 0xBF, //
          ...latin1.encode('\n  <?xml version="1.0"?>\n<!-- x -->\n<svg/>'),
        ]),
        '.svg',
        'image/svg+xml',
      ),
    };
    for (final MapEntry(key: label, value: (bytes, ext, mime))
        in cases.entries) {
      test(label, () {
        final format = detectImageFormat(bytes);
        expect(format?.extension, ext);
        expect(format?.mimeType, mime);
      });
    }

    final notPictures = <String, Uint8List>{
      'empty': Uint8List(0),
      'one byte of a jpeg': Uint8List.fromList([0xFF]),
      'text': _ascii('hello world, this is not a picture'),
      'xhtml': _ascii('<?xml version="1.0"?><html><body/></html>'),
      'RIFF that is not WebP': _ascii('RIFF\x10\x00\x00\x00WAVEfmt '),
      'ftyp that is not AVIF': _bytes([
        0,
        0,
        0,
        0x18,
        ...latin1.encode('ftypmp42'),
      ]),
      'an element whose name only starts with svg': _ascii('<svgroot/>'),
      'truncated png signature': Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
    };
    for (final MapEntry(key: label, value: bytes) in notPictures.entries) {
      test('$label is not a picture', () {
        expect(detectImageFormat(bytes), isNull);
      });
    }
  });
}
