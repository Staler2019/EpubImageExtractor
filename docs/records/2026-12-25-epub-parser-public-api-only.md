# epub_parser is used through its public API only; never import package:epub_parser/src/

- **Kind**: ruling
- **Pins**: [EPUB-public-api-only] · **Code**: lib/repositories/epub_repository.dart: _openBookRef, _withEmptyNav

## Situation
`epub_parser` 3.0.1 exports `EpubReader` and the ref and entity classes, but none of its readers (`lib/epub_parser.dart`). To open EPUB 3 books without a nav document, commit `fe2ec21` imported five files under `package:epub_parser/src/` (`RootFilePathReader`, `PackageReader`, `ContentReader`, `EpubSchema`, `ZipPathUtils`), each under `// ignore: implementation_imports`, and rebuilt `openBook()` without the navigation step.

## Task
Decide whether reaching into the package's internals is acceptable when the public API cannot express what the app needs.

## Action
使用者裁定（2026-12-25，原文）：「not open for use should avoid using, which increase possibility of maintainence」. `fe2ec21` was reverted by `d14e71d`.

Asked whether the package can be told not to force EPUB 3: it cannot. `openBook(bytes)` and `readBook(bytes)` take no options, and the version comes only from the OPF `version` attribute.

Replaced by a public-API-only fix (`ff13f9f`): call `EpubReader.openBook`; on failure, add an empty nav document to an in-memory copy of the zip with `archive` and retry once, rethrowing the original error if the retry fails. Rejected alternative: rewriting the OPF `version` to `2.0` in memory, because EPUB 2 then requires an NCX and books with neither nav nor NCX would still fail.

## Result
No `package:epub_parser/src/` import remains in `lib/`. The fix is pinned by `test/repositories/epub_repository_no_nav_test.dart`. Evidence: [ledger: fix/epub3-without-nav](../ledger/2026-12-25-fix-epub3-without-nav.md).
