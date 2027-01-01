# fix/android-save-to-gallery — Android 存進相簿不用選資料夾，存完可直接開

## Situation

使用者一次提了三件事：摳圖的 Edit／Share／Copy（S3）、Android 每次存檔都要選資料夾又要確認、存完只說存好了而不能開。裁定先做後兩件，S3 下一輪。Android 上原本用 file_saver 與系統的資料夾選擇器，沒有持久的位置權限。

## Task

Android 存檔固定存到相簿、不跳選擇畫面；macOS 照舊每次選資料夾。存完的訊息改成可開啟：單張開圖、全部開資料夾；錯誤訊息保留 `Failed to … : <原因>` 的句式與原本的停留時間（3 秒、5 秒、錯誤 4 秒）。之後使用者追加：一張時寫 `1 image`、開不了就開資料夾、沒有圖片副檔名的圖補上正確副檔名、標成圖片但沒有副檔名的 WebP 也要收、語言 hook 改成中文至少 1/3。

## Action

先把書名轉資料夾名抽成 `bookFolderName`，並補上控制字元、雙向文字標記、開頭的點、255 bytes 上限與結尾像套件的副檔名（`.app` → `_app`）。新增 `SavedImages`（單張／資料夾）、`ImageSaver`（macOS 選資料夾、Android 走 `GalleryChannel.kt` 存 MediaStore）、`FileLauncher`。Android 10 以上用 RELATIVE_PATH 與 IS_PENDING 寫入、同名就覆寫；7–9 要 WRITE_EXTERNAL_STORAGE（maxSdkVersion 28）後寫檔並掃描。單張開圖原計畫用 url_launcher，Pixel 4a 模擬器（API 33）實測 Google Photos 因沒有讀取權限關掉，依使用者「實測不行改回b」改成原生 `FileLauncherChannel.kt` 帶讀取權限開啟；SM-S9280 用 url_launcher 可開，但一律走原生。設計稿 5 張經 spec-auditor 核對 61 個值，4 個與 SDK 不符（動作按鈕的內距）已改，17 個沒有來源的色彩以 Flutter 3.47.7 實際算出的值確認。獨立驗證（verifier）結果 INCONCLUSIVE：沒有阻擋問題，但缺 macOS 與部分裝置證據；它指出檔名含 `: * ?` 時第二次 Save All 會多一份，模擬器重現後修正（`GalleryNames.displayName` 先做 MediaStore 同樣的替換），重測只剩一份。之後依使用者追加做了單複數、開不了改開資料夾、依檔頭補副檔名（`detectImageFormat`）、manifest 標為 image/ 且內容確實是圖片才收。語言 hook 在另一個 repo 改，不在這個 PR。

## Result

963 個測試通過、1 個原本就略過；analyze 0 issue；Android JVM 測試全過。突變（跑了幾個／轉紅幾個）：bookFolderName 4/4、強化 7/7、FileLauncher 11/10、原生開圖 Kotlin 4/4 與 Dart 6/6、ImageSaver 11/10、provider 與首頁 13/12、看圖頁 9/9、GalleryNames 11/11 與 3/3、GalleryImageSaver 13/13、lastSaveProvider 1/1、displayName 5/5、單複數 3/3、檔頭辨識 12/12、補副檔名 3/3、開不了改開資料夾 7/7、AllFiles 4/4。沒轉紅的三個都是等效突變：SnackBar 預設就是 4000 ms、`isSuccess` 是多餘判斷、launcher 多餘的 `/` 檢查（已刪掉）。裝置：Pixel 4a 模擬器（API 33）、SM-S9280、API 24 模擬器都確認 Save All 不跳選擇畫面、重存不重複、Open 開資料夾；單張 Save→Open 在 Google Photos／Samsung Gallery 開出圖；API 24 允許與拒絕權限、書名 `..` 存成 `Untitled_Book`；摳圖連存兩次得 `-cutout.png` 與 `-cutout-2.png`、大圖再存小圖後大小是 100 bytes（以實際存檔程式跑，不是點畫面）。macOS debug 版：`probe.terminal` 顯示為 `probe.terminal.png`，存檔要選資料夾，Open 由預設看圖軟體開出；書名 `Probe.app` 的 Save All 顯示 `3 images · Probe_app`，Open 由 Finder 開出資料夾。第一次按單張的 Open 沒反應，因為 3 秒訊息剛好消失。沒有在裝置上跑的：macOS 開圖失敗改開資料夾（無法故意讓它失敗）、macOS 與手機畫面上的摳圖 Open、Android 10 以上解除安裝再重裝後的重複檔（推論會多一份 `name (1).png`，未實測）。留著的缺口：`epub_repository_sanitize_test.dart` 測的是自己複製的一份正規式，不是產品程式；紅色錯誤訊息的對比約 3.55 與 3.24，是原本的樣式，沒有改。教訓：用 url_launcher 開 MediaStore 圖片沒有讀取權限，要實測主流看圖 app 才知道；檔名的替換規則要跟存檔端（MediaStore）一致，否則比對找不到舊檔。
