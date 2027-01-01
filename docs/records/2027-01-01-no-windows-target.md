# Windows is not a target platform; windows/ was removed

- **Kind**: ruling
- **Code**: .metadata; analysis_options.yaml; CLAUDE.md: Platform notes

## Situation
`windows/` 是最早 `feat: init` 時 `flutter create` 產生的，之後沒有改過；CI 與 release 都沒有建置 Windows，README 也沒提，`CLAUDE.md` 只寫「支援但沒測過」。

## Task
決定 Windows 要保留還是移除。

## Action
使用者問「我專案有開windows嗎？我看folder有？」，看過上述情況後裁定（原文）：「移除」。刪除 `windows/`（18 個檔），拿掉 `analysis_options.yaml` 與 `.metadata` 的 windows 項目。`pubspec.lock` 裡的 `*_windows` 套件是 path_provider 等套件自帶的依賴，不能也不必刪。之後若執行 `flutter create .` 之類的指令會把 `windows/` 加回來，不要提交它。

## Result
`flutter analyze` 0 issue、`flutter test` 全過；`flutter pub get` 之後不再產生 `windows/`。`FileLauncher.canOpen` 只在 Android 與 macOS 開檔，其他平台一律不開；存檔設計稿與測試裡的 Windows 說法已拿掉。
