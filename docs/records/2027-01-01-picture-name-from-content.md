# A listed picture without a picture extension is named by its content: probe.terminal becomes probe.terminal.png

- **Kind**: ruling
- **Code**: lib/utils/image_format.dart: detectImageFormat; lib/repositories/epub_repository.dart: _toBookImage, extractImages

## Situation
EPUB 裡標成圖片的檔案，檔名不一定有圖片副檔名（例如 `probe.terminal`）。照原名存下來，系統不會把它當圖片開，Open 也因此被隱藏。

## Task
決定這類檔案存檔時怎麼處理。

## Action
使用者裁定（原文）：「最後面加上正確副檔名 eg probe.terminal.png」，並要求只在 Content.Images 之外、沒有副檔名的圖（例如 WebP）也一起處理（「3 要處理」）。做法是從檔頭辨認 PNG、JPEG、GIF、WebP、BMP、TIFF、AVIF、JPEG XL、SVG，只在副檔名不是圖片時才補；已經是圖片副檔名的照舊。被否決的做法：直接不存、或擷取時就排除（使用者選補副檔名）。

## Result
`probe.terminal` 擷取後叫 `probe.terminal.png`、型別 image/png；在 macOS 存檔後按 Open，預設看圖軟體打開了它。標成圖片但內容不是圖片的、或內容是圖片但沒標成圖片的都不收。測試：test/utils/image_format_test.dart、test/repositories/epub_repository_webp_test.dart。證據：[ledger: fix/android-save-to-gallery](../ledger/2027-01-01-fix-android-save-to-gallery.md)。
