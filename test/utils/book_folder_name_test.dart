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
}
