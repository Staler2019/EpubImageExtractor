# 只有裝不起來的安裝失敗才不再提示該版本；更新的三個彈窗只能按按鈕關掉

- **Kind**: ruling
- **Code**: lib/models/install_failure.dart: InstallFailure.fromStatus; lib/providers/update_providers.dart: UpdateNotifier._onInstallFailed, install; lib/widgets/update_prompt.dart; android/app/src/main/kotlin/com/staler2019/epud_image_extractor/InstallFailurePayload.kt

## Situation
1.5.0 升 1.6.0 時，使用者在 SM-S9280（Android 17）上按了「更新」。下載完後 App 直接送去安裝，Play 安全防護的框畫出 8 ms 後就被一次框外的按壓關掉（logcat `handlePointerDownOutsideFocus`），Play 回傳 `vcode: -1`，安裝以 `INSTALL_FAILED_VERIFICATION_FAILURE` 結束。當時任何失敗都寫入 `update.failedVersion`，所以 1.6.0 之後不再提示；失敗的 SnackBar 又被看圖層蓋住，使用者什麼都沒看到。

## Task
決定哪些安裝失敗之後還要再問、失敗怎麼讓使用者確實看到，以及怎麼避免系統的框在別的手勢中間跳出來。

## Action
使用者裁定：範圍「abcd」；其他失敗「下次開 App 再問」；C「更新失敗時跳出『更新失敗』彈窗，看圖時也蓋在上面，點外面或按返回都關不掉，只能按『知道了』」；D「下載完不要自己裝，跳出『v1.6.0 下載完成』彈窗，點外面或按返回都關不掉，按『安裝』才裝，按『稍後』就下次開 App 再問」；「有新版本」彈窗返回鍵也關不掉；可重試時的文字「安裝沒有完成，下次開啟 App 會再詢問」。依據：android-36 `PackageManager.java:10745` 把 `INSTALL_FAILED_VERIFICATION_FAILURE` 對到 `STATUS_FAILURE_ABORTED`，而 `PackageInstaller.STATUS_FAILURE_ABORTED` 的說明是使用者拒絕或 session 被放棄，所以 Play 安全防護擋下和使用者取消分不出來，文字不能點名 Play 安全防護。被否決的做法：失敗一律記下（本次的問題本身）；失敗訊息用 SnackBar 或幾秒後消失的橫幅（使用者要「確實看過」）；下載完自動安裝。

## Result
INVALID（4）、CONFLICT（5）、INCOMPATIBLE（7）記下失敗版本，不再提示，較新的版本照常提示；其餘狀態、沒有狀態、`install` 的 PlatformException、下載檔不見都只顯示失敗彈窗，下次開啟再問。App 自己的安裝前檢查中，不是有效 APK、不是本 App、版本沒有較新回報 INVALID。三個彈窗（有新版本、下載完成、更新失敗）都不能點外面或按返回關掉。已知限制：真正由 Play 安全防護擋下的 ABORTED 無法隨時觸發，只由 status 3 的單元測試涵蓋；失敗彈窗開著時，uiautomator 讀不到下層看圖畫面的元素，「蓋在看圖上面」是用彈窗出現前後看圖畫面都開著來佐證。已經記下 1.6.0 的裝置會照常收到 1.6.1 的提示（`update_providers.dart` 只略過不比失敗版本新的版本）。證據：[ledger: fix/update-1.5-to-1.6](../ledger/2027-01-02-fix-update-1.5-to-1.6.md)。
