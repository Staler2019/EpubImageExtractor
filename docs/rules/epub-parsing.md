# EPUB parsing rules

## [EPUB-public-api-only] epub_parser is used through its public API only

- **Rule**: never import `package:epub_parser/src/...`; only what `package:epub_parser/epub_parser.dart` exports.
- **Consequence**: internals change without notice between versions, and every such import is maintenance the user ruled out.
- **Do**: when the public API cannot express something, adapt the input or output around `EpubReader.openBook` — as `_openBookRef` patches an in-memory zip and retries.
- **Evidence**: [record: epub-parser-public-api-only](../records/2026-12-25-epub-parser-public-api-only.md)
