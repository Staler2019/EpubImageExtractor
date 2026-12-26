# feat/android-self-update — Android App 內檢查更新並背景安裝，release 改用固定 key

## Situation

使用者要求「add open app auto check new update and upgrade in background (this app not on play store)」。實測既有 release：v1.1.0 與 v1.1.1 的簽章憑證不同（87946f61… 與 7dd83905…，各自是 CI runner 的 debug key），versionCode 都是 1，所以 App 內覆蓋安裝在 Android 上必然失敗。最新 release asset 有 `digest`（sha256:6d308f56…c165c1），與下載後的 shasum 相符，可當完整性依據。本機預設 Flutter 3.47.7 需要 AGP ≥ 8.11.1，本專案 AGP 8.7.3 無法建置；CI 釘的是 3.44.9。

## Task

使用者裁定：改用固定 release key（使用者提供 SHA-256 E6:B1:…:26:EC）；只做 Android；「先問在更新，要有changes」；下載完就裝、裝好發通知（Android 不會自動重開 App）；用 Samsung 手機做實機測試；用 fvm 3.44.9；使用者未 commit 的 22 個檔案先 stash，整輪結束再還原。拆成兩個 Plan 單元：U1 release 簽章（4 個 commit），U2 App 內更新（6 個 commit），兩者都有風險觸發，各自經 plan-verifier READY 與使用者核准。

## Action

U1（d5f1256..b3e06fe）：versionCode = major*10000 + minor*100 + patch；release signingConfig 讀環境變數，CI 上缺少就失敗；`scripts/verify-apk-cert.sh` 比對唯一簽章者的 SHA-256 與 `android/release-cert.sha256`（31 個測試案例）；`release.yml` action 釘 SHA、`permissions: contents: read`、`environment: release`、keystore 只解到 `$RUNNER_TEMP` 並一律清除。sonnet 第一次嘗試評分通過，但有 2 個突變沒讓任何測試變紅；我當時說成 equivalent mutant，使用者糾正「突變沒過就是失敗 / 不要亂扯」，紀錄已原地劃掉改正，升到 opus 後 14 個突變全紅、verifier CONFIRMED。
U2（40c209f..07afb1a）：`AppRelease.fromGitHubJson` 嚴格解析；`UpdateRepository` 每跳 redirect 檢查 https、Content-Length 與累計位元組上限、用 `package:crypto` 對磁碟上的檔案算 SHA-256，不符就刪檔；`UpdateNotifier` 等抽取或儲存結束才安裝、失敗版本不再提示；Kotlin `ApkInstallerChannel` 只裝 `cacheDir/updates/update.apk`，檢查 packageName 與 versionCode，API 31+ 用 `USER_ACTION_NOT_REQUIRED`；`MY_PACKAGE_REPLACED` receiver 發「已更新到 vX.Y.Z」通知。opus 共三次嘗試：第 1 次只因多一個測試檔不在 inventory 而 scope 失敗；security-reviewer 隨後建議以 `package:crypto` 取代手寫 SHA-256，Plan 修訂 r6–r6e（其中一次 REVISE 是我把 A1b 的驗證數字寫錯，已原地更正）；第 2 次 G2 有 2 個突變存活（兩道超量檢查互為備援，既有測試分不出來）；r7 為兩道檢查各補獨立測試後，第 3 次 45 個計數突變全紅。

## Result

PR #12 合併為 092a69d；CI 的 Analyze、Test、GitGuardian 全過；`flutter test` +194，analyze 0 issue，每個 commit 單獨 checkout 都能 build 與測試。U2 verifier CONFIRMED。Samsung SM-A5360（One UI 8.0）實機 1.1.90 → 1.1.91：第一次按「更新」會開啟「安裝未知應用程式」設定頁，使用者開啟後再按一次，約 15 秒內完成安裝且沒有系統確認畫面；通知出現、點擊開啟 App；digest 錯誤時顯示 SnackBar、版本不變、檔案已刪除（SnackBar 只顯示約 4 秒，uiautomator 輪詢抓不到，改用 screenrecord 逐格確認）。debug feed 走 http://127.0.0.1 未被 cleartext 政策擋下。很長的 release notes 可捲動、不溢出，markdown 以原文顯示、沒有捲軸，使用者裁定「no this is acceptable」。延後的 P4：Gradle 錯誤會顯示 key alias；base64 secret 含 CR 時 build 會失敗（fail closed）；未 await 的 `checkForUpdate()` 遇到 PlatformException 會在 log 留下未處理錯誤；update_repository_test 在 inventory 的行數範圍過期。main 上第一次用固定 key 的 release run 51809241744 失敗在 `Verify APK signing certificate`：`expected exactly one signer, found 0`，沒有發佈任何東西。根因是 runner（ubuntu-26.04）的最新 build-tools 37.0.0，apksigner 37 把 `Signer #1 certificate SHA-256 digest:` 改印成 `V2 Signer: certificate SHA-256 digest:`（多簽章者為 `V2 Signer #n:`、v2+v3 同 key 為 `V3.0 Signer:`、rotation 為 `V3.1 Signer: (minSdkVersion=…)`，以拋棄式 key 實測），而 `verify-apk-cert.sh` 只認舊格式；本地最新是 36.0.0，所以 acceptance 沒抓到。修正在 fix/release-apksigner-37：改用 `verify -v`，要求唯一一行 `Number of signers: 1`，納入所有含 ` certificate SHA-256 digest: ` 的行且值必須唯一並等於預期；acceptance 以 apksigner 36 與 37 各跑一次。教訓：外部工具的輸出格式也是依賴，acceptance 應涵蓋 CI 實際會選到的版本。既有 1.1.x 使用者必須先解除安裝一次（主題設定會清除）。使用者的 22 個檔案已還原，雜湊 22/22 相符。使用者另指示：之後 ledger 跟 feature PR 一起上。
