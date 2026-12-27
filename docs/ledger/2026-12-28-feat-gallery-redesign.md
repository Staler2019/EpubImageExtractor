# feat/gallery-redesign — 圖庫與看圖改版：方格圖庫、全螢幕看圖、平板分割檢視、縮圖飛行、圖庫雙指縮放

## Situation

使用者要求「gallery view 不要一個照片一個grid 像 table那樣一格格就行 / 按鈕都集中在下方 / 可以放大縮小（最小就是目前這樣的視窗長寬符合），但不能影響左右滑動 / 下拉關閉image view」，之後陸續加上手機縮圖列、平板「點選圖片之後 gallery 移左側 右側為picture view」、平板直向改用手機版看圖、點照片收起上下列、各自的轉場動畫，最後是「因為圖片眾多所以gallery部分要加上可以雙指放大縮小（預設3張，3,4,7張規格可以做，平板請等比例調整相對應張數）」。設計稿用 Claude design system 畫，放在 docs/design/gallery-redesign/，每次裁定記成 README 的 Amendment。開工時使用者有未 commit 的改動，存成 stash `u4-user-dirty`，裁定整輪結束再還原；手機與平板的正式版 1.2.0 先移除改裝測試版，整輪結束再裝回。

## Task

整個改版一個 branch、一個 PR，ledger 是同一個 PR 的最後一個 commit（使用者：「下次ledger跟feature pr一起上」）。拆成 U4（方格圖庫、下方操作列）、U5（全螢幕看圖：縮放、左右滑、下拉關閉、縮圖列）、U6a（平板分割檢視）、U6b（收合圖庫）、U6d（平板直向用手機版看圖，各版面共用同一張顯示中的圖）、U6e（點照片收起上下列）、U6c（圖庫格與看圖之間的縮圖飛行）、U7（圖庫雙指縮放）。每個 UI 單元先畫設計稿、spec-auditor 核對、使用者裁定，再寫 Plan、plan-verifier READY、executor 實作、主 session 跑突變檢查與實機 A4。

## Action

U4–U6 共 30 個 commit（e3b4894..67594c8），其中 629a048 把 macOS 外掛改用 Swift Package Manager、b955844 把 macOS 最低版本提高到 12.0，aeb0b13 統一 Dart 格式。U6c 17/17、U6e 18/18 突變全紅。U7 先畫 GalleryPinch 設計稿，使用者對六條新規則回「ok」；Plan 審查來回多輪（放開時清掉點擊封鎖的時機、⌘ 按下後少一次 pump、settle 的時間基準、兩條 A3 突變無法讓測試變紅、設計稿來源沒引用）。中途電腦斷電，scratchpad 被清掉，U7 Plan 從 ~/Documents/claude-recovered 救回，設計稿重跑腳本重建（sha 與 artifact 相同），program envelope 重建並標明哪些是逐字、哪些是摘要；之後每次改 Plan 都同步備份到 ~/Documents/claude-recovered。U7 第 1 次（opus，1a722c2..02638ea）評分通過，但突變「拿掉讀設定的錯誤處理」沒有讓任何測試變紅：Plan 頭的探針是在 tester.runAsync 裡跑的，在那裡 SharedPreferences.getInstance() 會丟 MissingPluginException；一般 testWidgets 裡它永遠不會完成，錯誤處理根本跑不到。依規則判失敗並停下；Plan 頭那條事實已原地劃掉改正。r5 加一個獨立測試檔，用一般 test() 跑沒有設定外掛的情況，先用探針確認拿掉讀與寫的錯誤處理各自會變紅，第 2 次（sonnet）只做 commit 6（8cd314f），26/26 突變全紅。手機實測後使用者說「捏合時，整個gallery都在動 / 我希望要對齊左上 / 然後縮放的動畫各自設計一下」：畫了 A 滑動、B 交叉淡入淡出、C 依序滑入三種過渡的設計稿（spec-auditor 兩輪；第二輪指出原選項「第一張仍在左上角」在捲動後與新排法的關係寫錯，改成兩種讀法讓使用者選），使用者裁定放大縮小都用 A、關閉動畫時維持直接切換、捲動後那一列放最上面、觸控板與 ⌘ 滾輪也以左上角為中心、半列時整列貼齊頂端。r6 第一次審查 REVISE：pinch (h) 也在檢查舊規則；scout 把所有跟中心或對齊位置有關的檢查列出來後補進 Plan。第 3 次（opus）做 commit 7–8（1fd9b88、c1fb4bd），改寫的 6 個 widget 測試在舊程式上先紅。

## Result

U7 30/30 突變全紅；全部測試 487 通過，analyze 0 issue，U7 的每個 commit 單獨 checkout 都能跑過全部測試（449/459/466/479/484/486/486/487；U4–U6 的逐 commit 結果記在各自單元的 Plan）。實機：SM-S9280 手機與 SM-X710 平板通過，macOS 上觸控板雙指捲動沒有被當成縮放（Plan 的停止條件沒觸發），U6c 縮圖飛行與 U6e 點照片收起上下列也在 macOS 通過。從實際執行而不是讀程式得到的：SharedPreferences 沒有 mock 時在 runAsync 與 testWidgets 下行為不同；PostToolUse 格式化 hook 用 Dart 3.13.5，專案用 3.12.2，兩次讓 executor 交回時工作區有只差排版的變更，主 session 用 3.12.2 在背景重新格式化後才評分；macOS 舊的 debug 行程還開著時，open 只會把舊視窗叫到前面，看起來像新版其實是舊版，要看行程開始時間。我在一則訊息裡把 U6c 和 U6e 的測試內容寫反，已向使用者更正並補測 U6c。整輪結束後待辦：還原 stash `u4-user-dirty`；在 SM-X710、原本的手機與 SM-S9280 裝回正式版 1.2.0。
