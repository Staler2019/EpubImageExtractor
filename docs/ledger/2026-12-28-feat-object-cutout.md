# feat/object-cutout — 長按摳圖 S1：檢視器浮起與調整、macOS 引擎

## Situation

使用者要在看圖時「長按圖片物件，找出描繪可以摳圖的區塊」再送去編輯或分享，之後補充「我要的是點擊物體，只取那個物體」「只有picture view才可以」。分三段：S1 共用核心與 macOS、S2 Android MediaPipe 與同意畫面、S3 Edit／Share／Copy。設計稿裁定「設計稿ok」，放在 docs/design/object-cutout/。

## Task

S1：檢視器長按浮起、Include／Exclude、Area、Undo、Close、Save，加上 macOS 27 的 Vision 引擎；不支援的平台長按沒有任何反應。過程中使用者另外裁定「本來就要過format不要繞開」與「不然就升級ci format版本跟ci build release版本」。

## Action

依計畫的順序逐一 commit，先寫測試再實作，每個 commit 做變異檢查。與計畫不同之處：檢視器直接把已解碼的圖交給 controller，不做第二次解碼；CI 與 release 由 Flutter 3.44.9 改 3.47.7，連帶 AGP 8.11.1、Kotlin 2.2.20，並實際建出 release APK。另加計畫外的修正，都是執行真的 App 才發現：FlutterAppDelegate 沒有實作 applicationDidFinishLaunching，呼叫 super 丟出例外被 AppKit 吞掉，所有 macOS channel（含既有的 file_opener）都沒建立，3.44.9 與 3.47.7 都一樣；帶按鈕的 SnackBar 預設不會自己消失，會蓋住下方按鈕；全螢幕檢視器的訊息畫在檢視器後面。

使用者裁定「CI 加上格式檢查」，CI 的 Analyze 加上 dart format 檢查。從 Finder 開啟檔案另查出冷啟動不會載入：channel 改在 applicationWillFinishLaunching 建立，Dart 詢問前收到的檔案先保留；用測試 App 實測，冷啟動與執行中都會載入。

## Result

~~612 個測試通過~~ 614 個 Dart 測試與 8 個 RunnerTests 通過，analyze 0 issue。獨立驗證第一次為 REFUTED：放大並靠在邊緣長按後，快速平移會翻頁並丟掉摳圖；修正後另修三個滑桿與復原的重疊問題，第二次獨立驗證為 CONFIRMED，留下一個 P3：拖曳途中重算失敗時，~~一次拖曳可能多出一步復原~~ 這個 P3 已在 feat/object-cutout-android 修正（71b0ee9）。實測（Apple Silicon，profile 版，真的引擎，1145x1626 的書頁）：滑桿每次重算中位數 17 ms、最多 18 ms；長按到浮起扣掉按住的 600 ms 約 0.1 秒，App 剛啟動的第一次約 0.8 秒，這個 App 第一次使用約 6.8 秒；加點 112 到 219 ms；浮起時縮放的 raster 中位數 1.6 ms、p95 2.0 ms；存檔 148 ms。2350 萬像素的圖：浮起約 0.15 秒，存檔 1.9 秒，RSS 由 403 MB 升到峰值 654 MB（不含 GPU 記憶體），24,000,000 像素的上限維持不變。~~未解決：兩人重疊時 Apple 引擎點一下會兩人都選，要再用 Exclude 點另一人；檢視器窄於 600 px~~ 兩人重疊時 Apple 引擎點一下會兩人都選，使用者裁定「重疊的人要能自動分開」後改為自動加排除點重算：六頁多人插圖按 23 處，11 處原本連到別人，10 處分開，1 處（按在被前面的人蓋住的外套上）仍兩人一起；另外 38 頁按 456 處沒有誤切；浮起時間因此由約 0.1 秒變約 0.7 秒。使用者裁定「面板維持現狀」：檢視器窄於 600 px 的分割檢視中，面板比原底部列高 72 px，圖片下緣那一段點不到；~~第 33 個點只顯示 Invalid points~~ 第 33 個點的錯誤已在 fix/cutout-taps 修正：Android 上限改為 256 點，macOS 引擎最多 13 點，超過時提示先 Undo。macOS 26 以下只讀過程式，沒有實機測試。
