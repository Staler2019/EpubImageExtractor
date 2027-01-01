import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:epud_image_extractor/utils/book_folder_name.dart';

void main() {
  group('bookFolderName', () {
    test('keeps non-ASCII titles as they are', () {
      const title = '異世界ゆるっとサバイバル生活～学校の皆と異世界の無人島に転移したけど俺だけ楽勝です～';
      expect(bookFolderName(title), title);
    });

    test('replaces each run of characters a file system forbids with _', () {
      expect(bookFolderName(r'a\b/c:d*?e"f<g>h|i'), 'a_b_c_d_e_f_g_h_i');
    });

    test('trims surrounding spaces', () {
      expect(bookFolderName('  私の本  '), '私の本');
    });

    test('a title of only forbidden characters becomes one _', () {
      expect(bookFolderName('/:*?'), '_');
    });

    test('an empty or blank title becomes Untitled_Book', () {
      expect(bookFolderName(''), 'Untitled_Book');
      expect(bookFolderName('   '), 'Untitled_Book');
    });
  });

  // Titles come from EPUB metadata, which anyone can write.
  group('bookFolderName with hostile titles', () {
    test('a title of only dots and spaces cannot climb out of the folder', () {
      for (final title in ['.', '..', '...', ' . . ']) {
        expect(bookFolderName(title), 'Untitled_Book', reason: title);
      }
    });

    test('leading dots are dropped, so the folder is never hidden', () {
      expect(bookFolderName('.hidden'), 'hidden');
      expect(bookFolderName('..秘密'), '秘密');
    });

    test('control characters are removed', () {
      expect(bookFolderName('a\u0000b\u001Fc\u007Fd'), 'abcd');
    });

    test('bidirectional controls are removed', () {
      const controls = [
        '\u202A', '\u202B', '\u202C', '\u202D', '\u202E', //
        '\u2066', '\u2067', '\u2068', '\u2069', '\u200E', '\u200F',
      ];
      for (final c in controls) {
        expect(
          bookFolderName('a${c}b'),
          'ab',
          reason: c.codeUnits.first.toRadixString(16),
        );
      }
    });

    test('a trailing extension loses its dot, so no folder is a bundle', () {
      expect(bookFolderName('Book.app'), 'Book_app');
      expect(bookFolderName('X.rtfd'), 'X_rtfd');
      expect(bookFolderName('v1.2'), 'v1_2');
    });

    test('a dot not followed by a plain extension stays', () {
      expect(bookFolderName('Vol. 1'), 'Vol. 1');
      expect(bookFolderName('上.下'), '上.下');
    });

    test('a long title is cut to 255 UTF-8 bytes on a character boundary', () {
      final title = '畫' * 100; // 300 bytes
      final name = bookFolderName(title);
      expect(utf8.encode(name).length, lessThanOrEqualTo(255));
      expect(name, '畫' * 85);
    });

    test('a title longer than 255 characters is cut by bytes too', () {
      expect(bookFolderName('畫' * 300), '畫' * 85); // 900 bytes
    });

    test('an ASCII title just over the limit is cut, not rejected', () {
      expect(bookFolderName('a' * 300), 'a' * 255);
    });
  });
}
