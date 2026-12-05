---
name: task-panel
description: 在查询、新建、编辑或完成用户 TaskPanel（屏幕右上角的浮动任务面板）中的任务和步骤时使用。通过 `taskpanel` CLI 做的更改会在 1 秒内显示在浮动面板上。用户说“添加任务”“记一个待办”“放进 TaskPanel”“拆成几个步骤加进去”“这个步骤做完了”“看看进度”“改一下截止日期”“task panel”等时使用。
---

# TaskPanel

TaskPanel 是一个 macOS 浮动面板，把大任务拆成步骤，显示到截止日期为止的节奏（每天所需时间）和紧迫度。CLI 是 `{cli}`，与 App 操作同一份数据（`items.json`）。运行中的 App 会在 1 秒内读到更改，无需重新启动 App。

## 先读取当前状态

无论要改什么，都先以 JSON 读取列表，确认编号、标题和步骤编号。

```bash
{cli} list --json
```

`n` 是面板中的顺序（1 为最上面），`currentStep` 是进行中的步骤编号，`urgency` 是 relaxed/tight/critical/finished，`hoursPerDay` 是截止前每个工作日所需的小时数。当前标准：每天 {relaxed}以内为 relaxed，{tight}以内为 tight，超过此值或已逾期为 critical。

## 命令

`<task>` 可以用列表编号、id 的前 4 位以上，或标题的一部分来指定。如果标题同时匹配多个任务，CLI 会列出候选并失败，此时改用编号重新指定。所有命令都可以加 `--json`。

```bash
{cli} add "任务名称" --due 2026-12-15 --note "描述" --step "第一步=3" --step "第二步=4"
{cli} edit <task> [--title T] [--due D] [--note N]
{cli} rm <task>
{cli} move <task> top|bottom|up|down|N   # 仅在“任务顺序”为“手动”时可用
{cli} step add <task> "步骤名称" --hours 2 [--at N]
{cli} step edit <task> <n> [--title T] [--hours H]
{cli} step rm <task> <n>
{cli} done <task> [<n>...]     # 不写编号则为当前步骤
{cli} undo <task> <n>...
{cli} complete <task>          # 完成整个任务 → 从面板移除，移入已完成任务
{cli} archived                 # 已完成任务，最新的在前
{cli} restore <archived>       # 将已完成任务放回面板顶部（编号以 archived 为准）
{cli} help                     # 全部命令
```

面板默认“按 D-day”自动排序（已逾期的任务 → 截止日期近的在前，同一天则更紧急的在前）。因此添加任务或更改截止日期后列表编号会变化，接着执行其他命令前要用 `list --json` 重新确认编号。只有在设置中“任务顺序”为“手动”时 `move` 才有效；若在“按 D-day”时被要求 `move`，要告诉用户需要先更改设置。

如果用户说的是“任务做完了”这类完成整个任务的话，用 `complete`；如果只是完成了某个步骤，用 `done`。已完成任务不会出现在 `list` 中，只能在 `archived` 中看到。

日期接受 `YYYY-MM-DD`、`today`、`tomorrow`、`+N`（N 天后）和星期几（`fri` = 即将到来的星期五）。“这个月底”这类模糊说法，要以今天为基准换算成 `YYYY-MM-DD` 再传入，并在回复中写明定为哪一天。

## 拆分新任务的步骤

步骤是可选的。如果用户要求不带步骤添加，就不加 `--step` 直接创建（紧迫度只按截止日期判断）。需要步骤时，自己拆分后用 `--step "标题=小时数"` 传入。

- 3～7 个，按实际进行顺序排列。
- 标题用简短的名词短语，让人看出这一步要完成什么。
- 时间是实际专注工作的时间，以 0.5 为单位。不计入会议和等待评审的时间。
- 如果用户说了步骤或时间，照用即可。

如果缺少截止日期，创建前问一次。描述和步骤合理补全后直接创建。

## 完成之后

简要总结 CLI 的输出（该任务的步骤和节奏）告诉用户。如果 `urgency` 是 critical，一并指出每天需要几小时。

## 注意

- `rm` 无法撤销。只有在用户明确要求删除该任务时，先用标题确认，再执行。
- 完成多个步骤时，也要先用 `list --json` 确认编号。
- 如果找不到命令，告诉用户检查 TaskPanel 是否已安装。
