import 'dart:convert';

/// The folder a book's pictures are saved in, from a [title] that anyone who
/// wrote the EPUB controls.
///
/// Each run of the characters a file system forbids becomes `_`; control and
/// bidirectional-control characters are removed; leading dots are dropped, so
/// the folder is neither hidden nor `.`/`..`; a trailing `.ext` loses its dot,
/// so macOS never treats the folder as a bundle when it is opened; the name is
/// cut to 255 UTF-8 bytes. `Untitled_Book` when nothing is left. Non-ASCII
/// titles are otherwise kept as they are.
String bookFolderName(String title) {
  var name = title
      .replaceAll(_controls, '')
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
      .replaceFirst(RegExp(r'^[.\s]+'), '')
      .trim();
  name = _cutToBytes(name, 255).trim();
  name = name.replaceFirstMapped(
    RegExp(r'\.([A-Za-z0-9]+)$'),
    (m) => '_${m[1]}',
  );
  return name.isEmpty ? 'Untitled_Book' : name;
}

final _controls = RegExp(
  '[\u0000-\u001F\u007F\u200E\u200F\u202A-\u202E\u2066-\u2069]',
);

/// The longest prefix of [s] whose UTF-8 form fits in [maxBytes], never
/// splitting a character.
String _cutToBytes(String s, int maxBytes) {
  if (utf8.encode(s).length <= maxBytes) return s;
  final out = StringBuffer();
  var used = 0;
  for (final rune in s.runes) {
    final char = String.fromCharCode(rune);
    final size = utf8.encode(char).length;
    if (used + size > maxBytes) break;
    out.write(char);
    used += size;
  }
  return out.toString();
}
