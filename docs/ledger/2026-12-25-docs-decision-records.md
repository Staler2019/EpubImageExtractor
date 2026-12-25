# docs/decision-records — 仿 git-branch-manager 建立 decision record 結構與規則 pin 檢查

## Situation

使用者要求「add decision record folder like git-branch-manager」。本 repo 原本沒有任何 decision record 系統，上一輪 fix/epub3-without-nav 的使用者裁定（epub_parser 只用公開 API）沒有地方記錄。

## Task

使用者選定範圍「1文件 + pin 檢查」：文件結構加上規則 pin 檢查腳本；不含 instruction-budget 腳本，不改 CI。

## Action

依可逆順序拆成四個 commit：

- `e14be78`：`scripts/check-rule-pins.py` 掃描 `docs/rules/*.md` 與 `.claude/rules/*.md`，略過 code fence 與 code span，遇到懸空或重複 pin 時 exit 1；附 `scripts/test_check_rule_pins.py` 5 個 unittest。
- `a859f9d`：CLAUDE.md 新增 `## Memory filing`（L0 上限 8,000 字元），新增 `docs/decision-records.md`（ledger、records、rules 的格式與理由，pin 前綴表 `EPUB-` → `docs/rules/epub-parsing.md`）與 `docs/ledger/INDEX.md`。各資料夾的 README 無法經 memory.py 寫入，因此合併進 `docs/decision-records.md`。
- `053f2ab`：補上一輪的 ledger、record `epub-parser-public-api-only`、規則 `[EPUB-public-api-only]`，CLAUDE.md 以 `@docs/rules/epub-parsing.md` 匯入，並在 `_openBookRef` 上方加註裁定出處。
- `14621c7`：`.gitattributes` 只對 `docs/ledger/INDEX.md` 設 `merge=union`，讓平行分支各自 append 的那一行不會衝突。此 commit 走 Plan 流程：plan-verifier 第一次 REVISE（A1 缺確切指令、缺 Budget 與 Stops、「小寫路徑會紅」的說法在 macOS 實測為假，因 `core.ignorecase=true`），修正後 READY；executor 以 haiku 一次完成。

## Result

PR #10 合併為 `bddb621`，CI 的 Analyze、Test、GitGuardian 全過。

- pin 檢查突變 4 次，每次 1 紅。
- union 實驗：有屬性 `merge_exit=0`；無屬性 `merge_exit=1` 並出現衝突標記。
- `.gitattributes` 突變 3 次，3 次皆紅（小寫路徑 → A3；`merge=binary` → A1 A2 A3；`docs/**` → A2 A3）。
- verifier CONFIRMED；P4 建議（macOS 不分大小寫）延後，因檔案系統上本來就是同一個檔案。
- `flutter test` 93 全過，`flutter analyze` 0 issue，`check-rule-pins.py` 輸出「1 rules, 0 references, 0 dangling, 0 duplicate」。

過程：score-attempt 第一次因工作目錄有 23 個未 commit 項目而 `clean` 失敗；其中 `analysis_options.yaml`、`pubspec.lock`、`ios/Flutter/*` 是本 session 執行 `flutter test` 造成，`macos/`、`.claude/settings.json`、`.java-version`、`devtools_options.yaml` 早於本 session。經使用者同意 stash 後重新評分通過，再 `stash pop` 還原並比對雜湊。此 repo 也在使用者同意下安裝了 dev-harness git hooks（commit 與 push 前做機密掃描）。
