---
name: task-panel
description: 查詢、新增、編輯、完成使用者 TaskPanel（螢幕右上角的浮動任務面板）中的任務與步驟時使用。用 `taskpanel` CLI 做的變更會在 1 秒內反映到面板上。當使用者提到「幫我新增任務」、「加一個待辦」、「放進 TaskPanel」、「拆成步驟加進去」、「這個步驟完成了」、「讓我看進度」、「改截止日」、「task panel」等時使用。
---

# TaskPanel

TaskPanel 是一個 macOS 浮動面板，會把大型任務拆成步驟，並顯示到截止日為止的步調（每天所需時數）與緊急程度。CLI 是 `{cli}`，與 App 使用同一份資料（`items.json`）。執行中的 App 會在 1 秒內讀到變更，所以不需要重新啟動 App。

## 先讀取目前狀態

不論要變更什麼，都先以 JSON 讀取清單，確認編號、標題與步驟編號。

```bash
{cli} list --json
```

`n` 是面板中的順序（1 是最上方），`currentStep` 是進行中的步驟編號，`urgency` 是 relaxed/tight/critical/finished，`hoursPerDay` 是到截止日前每個平日所需的時數。目前的門檻是：每天 {relaxed}以內為 relaxed、{tight}以內為 tight，超過此值或已逾期為 critical。

## 指令

`<task>` 可用清單編號、id 前 4 碼以上，或標題的一部分指定。若標題符合多個任務，CLI 會列出候選並失敗，此時改用編號重新指定。所有指令都可以加上 `--json`。

```bash
{cli} add "任務名稱" --due 2026-12-15 --note "說明" --step "第一步=3" --step "第二步=4"
{cli} edit <task> [--title T] [--due D] [--note N]
{cli} rm <task>
{cli} move <task> top|bottom|up|down|N   # 僅限任務順序為「手動」時
{cli} step add <task> "步驟名稱" --hours 2 [--at N]
{cli} step edit <task> <n> [--title T] [--hours H]
{cli} step rm <task> <n>
{cli} done <task> [<n>...]     # 沒有編號時為目前步驟
{cli} undo <task> <n>...
{cli} complete <task>          # 完成整個任務 → 從面板移除，移入已完成任務
{cli} archived                 # 已完成任務，最新的在前
{cli} restore <archived>       # 將已完成任務放回面板最上方（編號以 archived 為準）
{cli} help                     # 所有指令
```

面板預設「依 D-day」自動排序（逾期任務 → 截止日較近者，同一天則較緊急者優先）。因此新增任務或變更截止日後，清單編號會改變；接著要執行其他指令時，請用 `list --json` 重新確認編號。只有在設定中把任務順序設為「手動」時 `move` 才有作用；若順序為「依 D-day」時收到 `move` 要求，請告知使用者需要先變更設定。

如果使用者說「任務做完了」這類表示整個任務結束的話，用 `complete`；如果是完成其中一個步驟，用 `done`。已完成任務不會出現在 `list` 中，只會在 `archived` 中看到。

日期接受 `YYYY-MM-DD`、`today`、`tomorrow`、`+N`（N 天後）、星期（`fri` = 即將到來的星期五）。「這個月底」這類模糊的說法，請以今天為基準換算成 `YYYY-MM-DD` 再傳入，並在回覆中說明設定成哪一天。

## 拆分新任務的步驟

步驟是選用的。若使用者要求不加步驟，就不帶 `--step` 建立（緊急程度只依截止日決定）。要加入步驟時，自行拆分後以 `--step "標題=時數"` 傳入。

- 3～7 個，依實際進行順序排列。
- 標題用簡短的名詞片語，清楚表示這個步驟要完成什麼。
- 時數是實際專注工作的時間，以 0.5 為單位。不計入會議或等待審查的時間。
- 使用者若已說明步驟或時數，就照著使用。

若缺少截止日，建立前先詢問一次。說明與步驟請合理補上後直接建立。

## 完成之後

簡短摘要 CLI 的輸出（該任務的步驟與步調）告訴使用者。若 `urgency` 是 critical，一併指出每天需要幾小時。

## 注意事項

- `rm` 無法復原。只有在使用者明確表示要刪除該任務時，先用標題確認後才執行。
- 完成多個步驟時，也要先用 `list --json` 確認編號。
- 若找不到指令，請告知使用者確認是否已安裝 TaskPanel。
