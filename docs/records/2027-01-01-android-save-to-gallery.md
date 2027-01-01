# Android saves straight into Pictures/EpubImageExtractor/<book>; macOS keeps asking for a folder

- **Kind**: ruling
- **Code**: android/app/src/main/kotlin/com/staler2019/epud_image_extractor/GalleryChannel.kt; lib/services/image_saver.dart: GalleryImageSaver; lib/services/file_launcher.dart: UrlLauncherFileLauncher

## Situation
Android 上每次存檔都跳出系統的選資料夾畫面，按「使用這個資料夾」後還要再確認一次；存完只顯示存到哪裡，不能直接開。

## Task
決定 Android 存到哪裡、macOS 要不要一起改，以及存完後的訊息怎麼讓人開檔。

## Action
使用者裁定（原文）：Android「固定存到相簿」、macOS「只改 Android」、開啟「單張開圖、全部開資料夾」、錯誤訊息「錯誤情境跟句式要留著」；單張開圖先用 url_launcher，「ok a 實測不行改回b」。實測 Pixel 4a 模擬器（API 33）的 Google Photos 收到 url_launcher 的開圖要求時沒有讀取權限而關掉，所以單張圖片改由原生的 FileLauncherChannel 帶讀取權限開啟，資料夾仍用 url_launcher。之後使用者再裁定「open fails just redirect to open the folder path」，開圖失敗改開所在資料夾。被否決的做法：macOS 也固定存到某個資料夾（使用者選「只改 Android」）；Android 用 url_launcher 開單張圖（實測被 Google Photos 拒絕）。

## Result
Android 存到 Pictures/EpubImageExtractor/<書名>，不跳選擇畫面；Android 7–9 第一次會要儲存權限，拒絕時顯示 `Failed to save image: permission denied`。macOS 每次仍選資料夾。已知限制：Android 10 以上解除安裝再重裝後，舊檔不再屬於這個 app，Save All 會另存 `name (1).png`，不會取代（依 MediaStore 只查得到自己的列推論，未實測）。證據：[ledger: fix/android-save-to-gallery](../ledger/2027-01-01-fix-android-save-to-gallery.md)。
