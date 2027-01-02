# Rounds

One line per round, newest last. See [../decision-records.md](../decision-records.md) for how to add one.
- 2026-12-25 — [fix/epub3-without-nav](2026-12-25-fix-epub3-without-nav.md) — 缺少 nav 文件的 EPUB 3 無法開啟；只用公開 API，於記憶體補空 nav 後重試（PR #9）
- 2026-12-25 — [docs/decision-records](2026-12-25-docs-decision-records.md) — 新增 docs/records、docs/ledger、docs/rules 與 scripts/check-rule-pins.py；INDEX.md 以 union 合併（PR #10）
- 2026-12-26 — [feat/android-self-update](2026-12-26-feat-android-self-update.md) — Android 開 App 檢查 GitHub release、詢問後背景下載並自行安裝，裝好發通知；release 改用固定 key 簽章（PR #12）
- 2026-12-28 — [feat/gallery-redesign](2026-12-28-feat-gallery-redesign.md) — 圖庫改方格與下方操作列；全螢幕看圖與縮圖列；平板分割檢視（收合、直向改手機版、點照片收起上下列、縮圖飛行）；圖庫雙指縮放 3/4/7、4/5/9、5/7/12 並記住檔位，以左上角為中心
- 2026-12-28 — [feat/object-cutout](2026-12-28-feat-object-cutout.md) — 圖片檢視器長按摳出物件，可加選、排除、調整範圍、復原並存成透明 PNG；macOS 27 以 Vision 在本機執行，其他平台暫無反應；CI 與 release 升到 Flutter 3.47.7
- 2026-12-29 — [feat/object-cutout-android](2026-12-29-feat-object-cutout-android.md) — Android 9 以上可長按摳圖（MediaPipe，獨立程序，GPU 逾時改 CPU）；第一次先徵求同意、可撤回；首頁 About cutout、授權頁、PRIVACY.md；發行檔只含 arm64 並檢查內容
- 2026-12-29 — [fix/cutout-taps](2026-12-29-fix-cutout-taps.md) — 摳圖加點修正：圖片邊緣點得到、Android 上限 32 改 256、macOS 引擎最多 13 點、計算中的點擊排隊並轉圈、沒選進來會說明；手指兩側排除後背景仍會回來，移到套索那輪
- 2026-12-30 — [feat/cutout-lasso](2026-12-30-feat-cutout-lasso.md) — 摳圖可單指畫圈加入或去掉一塊並貼齊附近的邊，新增 Redo 與 Invert；圈得離邊太遠時照畫的留著，往外找邊界試過兩種規則都沒通過沒看過的書，沒有採用
- 2027-01-01 — [fix/android-save-to-gallery](2027-01-01-fix-android-save-to-gallery.md) — Android 存檔直接存進 Pictures/EpubImageExtractor/<書名>，不用每次選資料夾；存完的訊息顯示檔名或張數並可按 Open 開圖或開資料夾，開不了就開資料夾；沒有圖片副檔名的圖依內容補上副檔名
- 2027-01-02 — [fix/update-1.5-to-1.6](2027-01-02-fix-update-1.5-to-1.6.md) — App 內更新被取消或被擋下時，下次開啟會再問；有新版本、下載完成、更新失敗三個彈窗點外面或按返回都關不掉，下載完按「安裝」才裝；版本號 1.6.1
