---
name: task-panel
description: Use when viewing, creating, editing, or completing tasks and steps in the user's TaskPanel (the floating task panel at the top right of the screen). Changes made with the `taskpanel` CLI show up in the open panel within a second. Triggers include phrases like "add a task", "put this on my list", "add it to TaskPanel", "break it into steps", "mark this step done", "I finished this task", "show my progress", "what's due", "change the due date", or "task panel".
---

# TaskPanel

TaskPanel is a floating macOS panel that splits big tasks into steps and shows the pace (hours needed per day) and urgency until each due date. The CLI is `{cli}`, and it works on the same data as the app (`items.json`). The running app picks up changes within a second, so there is no need to restart it.

## Read the current state first

Before changing anything, read the list as JSON to confirm task numbers, titles, and step numbers.

```bash
{cli} list --json
```

`n` is the panel position (1 is the top), `currentStep` is the number of the step in progress, `urgency` is relaxed/tight/critical/finished, and `hoursPerDay` is the hours needed per workday until the due date. The current thresholds are: up to {relaxed} a day is relaxed, up to {tight} is tight, and anything above that or overdue is critical.

## Commands

Specify `<task>` by list number, the first 4+ characters of its id, or part of its title. If a title matches several tasks, the CLI lists the candidates and fails; specify it again by number. Every command accepts `--json`.

```bash
{cli} add "Task name" --due 2026-12-15 --note "Description" --step "First step=3" --step "Second step=4"
{cli} edit <task> [--title T] [--due D] [--note N]
{cli} rm <task>
{cli} move <task> top|bottom|up|down|N   # only when the task order is Manual
{cli} step add <task> "Step name" --hours 2 [--at N]
{cli} step edit <task> <n> [--title T] [--hours H]
{cli} step rm <task> <n>
{cli} done <task> [<n>...]     # without numbers: the current step
{cli} undo <task> <n>...
{cli} complete <task>          # complete the whole task: it leaves the panel and goes to completed tasks
{cli} archived                 # completed tasks, newest first
{cli} restore <archived>       # put a completed task back at the top of the panel (number from archived)
{cli} help                     # all commands
```

By default the task order is By D-day: the panel sorts itself (overdue tasks first, then by nearest due date; on the same day, the more urgent task first). Adding a task or changing a due date therefore changes the list numbers, so check them again with `list --json` before the next command. `move` works only when the task order in Settings is Manual; if asked to `move` while the order is By D-day, tell the user they need to change that setting (Settings → General → Task order).

If the user says the whole task is finished ("I'm done with this task"), use `complete`; if they finished a single step, use `done`. Completed tasks do not appear in `list`, only in `archived`.

Dates accept `YYYY-MM-DD`, `today`, `tomorrow`, `+N` (N days from now), or a weekday (`fri` = the coming Friday). Convert vague phrases like "end of this month" to `YYYY-MM-DD` based on today, and say which date you used in your reply.

## Splitting a new task into steps

Steps are optional. If the user asks for a task without steps, create it without `--step` (its urgency then comes from the due date alone). When you add steps, split the task yourself and pass them as `--step "title=hours"`.

- 3 to 7 steps, in the order they will actually be done.
- Titles are short noun phrases that say what the step delivers.
- Hours are real focused work time, in 0.5 increments. Do not include meetings or waiting for reviews.
- If the user named steps or hours, use them as given.

If the due date is missing, ask once before creating the task. Fill in the description and steps sensibly and create it right away.

## Afterwards

Briefly summarize the CLI output (the task's steps and pace). If `urgency` is critical, point out how many hours a day it needs.

## Cautions

- `rm` cannot be undone. Run it only when the user clearly asks to delete that task, and confirm by title first.
- When completing several steps, check the numbers with `list --json` first.
- If the command is not found, tell the user to check that TaskPanel is installed.
