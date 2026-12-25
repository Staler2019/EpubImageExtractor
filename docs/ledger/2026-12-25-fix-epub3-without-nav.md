# fix/epub3-without-nav — 只附 NCX 的 EPUB 3 書籍無法開啟，改為補空 nav 後重試

## Situation

使用者回報 `zh.Ys.マケン姫っ！.epub`（8,044,339 bytes）無法讀取。實際跑 `EpubRepository.parseEpub` 與 `extractImages` 重現，錯誤為 `EPUB parsing error: TOC item, not found in EPUB manifest.`。

檔案本身是合法 zip：`mimetype` 正確，`container.xml` 指向 `OEBPS/k0009247000000000000.opf`。OPF 是 `version="3.0"`，manifest 只有 `toc.ncx`（`<spine toc="ncx">`），沒有 `properties="nav"` 的項目。

## Task

讓這類書可以開啟並取圖。限制：`epub_parser` 3.0.1（`flutter pub outdated` 顯示已是最新版）的 `EpubReader.openBook` 只收 bytes，沒有任何選項；`SchemaReader.readSchema` 一律呼叫 `NavigationReader.readNavigation`，EPUB 3 分支只找 `Properties == 'nav'`，不會退回讀 NCX。版本只由 OPF 的 `version` 屬性決定（`package_reader.dart:340-347`），`2.0`／`3.0` 以外直接拋例外。本 app 從未使用目錄。

## Action

第一版（`fe2ec21`）自建 `_openBookRef`，直接 import `package:epub_parser/src/` 底下的 `RootFilePathReader`、`PackageReader`、`ContentReader`、`EpubSchema`，略過 navigation。使用者否決：「not open for use should avoid using, which increase possibility of maintainence」。以 `d14e71d` revert，裁定記在 [records](../records/2026-12-25-epub-parser-public-api-only.md)。

列出只用公開 API 的兩個方案，皆在真實檔案上量過：

- 在記憶體把 OPF `version` 改成 `2.0`：23 張圖。但 EPUB 2 要求 NCX，既無 nav 也無 NCX 的書仍會失敗，且 `<meta>` 改用 2.0 規則解析。
- 在記憶體的 zip 補空 nav 文件與 manifest 項目後重試：23 張圖，含重新打包共 102 ms。

使用者選後者。最終實作（`ff13f9f`）：`_openBookRef` 先照常 `openBook`；失敗時 `_withEmptyNav` 讀 `container.xml` 的 `full-path`，在 `</manifest>`（容許 namespace 前綴）前插入 `epub-image-extractor-nav` 項目並補上 `epub-image-extractor-nav.xhtml`，重試一次；重試仍失敗則以原始 stack trace 拋出原始錯誤。`archive` 由 dev_dependencies 移至 dependencies（版本不變，原本即為傳遞相依）。

測試 fixture 新增 `includeNav` 參數（`115b618`）；`dart format` 的全檔格式化單獨成 `2eed3ca`，因為環境的 hook 每次寫入都會格式化整個檔案。

## Result

PR #9 合併為 `f23d68c`，CI 的 Analyze、Test、GitGuardian 全過。

- 新增 `test/repositories/epub_repository_no_nav_test.dart` 4 個測試；fixture 既無 nav 也無 NCX，因此覆蓋了原本標為「未查證」的情況。
- 實作前 3 紅（皆為 `TOC item` 錯誤）、1 綠（原始錯誤保留，守 rethrow 路徑）。
- 突變檢查 3 次：拿掉重試 → 3 紅；只加 manifest 項目不放 nav 檔 → 3 紅；以重試錯誤取代原始錯誤 → 1 紅。
- `flutter test` 93 全過，`flutter analyze` 0 issue；真實檔案取出 23 張圖。

未納入：`flutter test` 時新版 Flutter SDK 自動改的 `pubspec.lock` 版本與 `analysis_options.yaml`，留在工作目錄未 commit。
