/// The folder a book's pictures are saved in: [title] with each run of the
/// characters a file system forbids replaced by `_`, trimmed, and
/// `Untitled_Book` when nothing is left. Non-ASCII titles are kept as they are.
String bookFolderName(String title) {
  final name = title.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_').trim();
  return name.isEmpty ? 'Untitled_Book' : name;
}
