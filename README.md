<p align="center"><b>English</b> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a></p>

# TaskPanel

A macOS task panel that floats at the top right of your screen. It keeps the **current step · D-day · urgency** of your big tasks in view, so you can tell at a glance what to wrap up next.

<p align="center">
  <img src="site/img/panel.png" width="232" alt="TaskPanel panel">
  &nbsp;&nbsp;
  <img src="site/img/editor.png" width="460" alt="Edit Task window">
</p>

**Website:** https://wndgur2.github.io/task-panel/

## Features

- **Floating panel**: Always on top. It stays translucent and turns solid when you hover over it. Drag it anywhere; after you close it, reopen it from the top-right corner of the screen (hot corner).
- **Tasks and steps**: Each task has steps, each with an estimated number of hours. Steps are optional; a task without steps gets its urgency from the due date alone.
- **Urgency**: Remaining step hours ÷ workdays left until the due date. By default, up to 2 hours a day is green, up to 4 hours is yellow, and anything above that or overdue is red. Change the thresholds in Settings → General.
- **Sorted by D-day**: By default the panel sorts itself so overdue tasks and tasks due soon come first. Set Settings → General → Task order to Manual to arrange tasks yourself from the right-click menu or with `taskpanel move`.
- **Completing and archiving**: Hover over a step or task to show the Done button. Completed tasks collect in the Completed tab in Settings, where you can restore or delete them.
- **AI drafts and autocomplete (optional)**: With an OpenAI API key, TaskPanel drafts steps from a task name and shows gray inline suggestions as you type a title or description (press Tab to accept).
- **8 languages**: 한국어, English, 日本語, 简体中文, 繁體中文, Español, Français, Deutsch. TaskPanel follows your macOS language by default; change it in Settings → General → Language (applies right away). The CLI follows the app's language; override it with `--lang <code>`.
- **CLI**: The app binary is the `taskpanel` CLI. Changes made with the CLI show up in the open panel within a second.
- **Menu bar and Settings**: The menu bar icon opens New Task, Show/Hide Panel, Settings (⌘,), Help, and About. The gear button under the panel opens Settings too. Settings covers language, open at login, the menu bar icon, reopening from the screen corner, panel opacity, urgency thresholds, the global shortcut, your OpenAI key, and copying the agent skill (SKILL.md).

## Keyboard

| Key | Action |
|---|---|
| **⌥⌘T** (global, configurable in Settings) | Opens the panel and gives it keyboard focus. Press again to return to the previous app |
| Tab, ↓ / Shift-Tab, ↑ | Move from a task → its steps → the next task |
| Return | Edit the focused task (for a step, focuses that step's name) |
| ⌘Return | Complete the focused task or step |
| ⌘N | New task |
| Esc | Return to the previous app |
| ⌘W | Close the panel |
| ⌘Z / ⌘⇧Z | Undo / Redo (complete, delete, reorder, edit; also in the Settings window. Right after a mouse action, use Undo in the right-click menu) |

<img src="site/img/keyboard.png" width="232" alt="Keyboard focus">

In the task window, Tab moves through Name → Due date → Description → Buttons. In the due date field, ←→ (1 day), ↑↓ (1 week), ⇧←→ (1 month), and T (today) change the date. ⌘Return saves.

## Installation

Requirements: macOS 15 or later, Apple Silicon.

### Download a release

1. Download `TaskPanel-v*.zip` from [Releases](https://github.com/wndgur2/task-panel/releases) and unzip it.
2. Move `TaskPanel.app` to `~/Applications` (or `/Applications`).
3. The app is ad-hoc signed and not notarized, so macOS blocks it the first time you open it. Clear the quarantine flag once:

   ```bash
   xattr -dr com.apple.quarantine ~/Applications/TaskPanel.app
   ```

4. Open the app. Only the panel appears, with no Dock icon.

To use the CLI too, link the binary into your PATH:

```bash
ln -sf ~/Applications/TaskPanel.app/Contents/MacOS/TaskPanel ~/bin/taskpanel
```

### Build from source

No Xcode needed, just `swiftc` from the Command Line Tools.

```bash
./build.sh            # build ./TaskPanel.app
./build.sh install    # build → copy to ~/Applications → relaunch → link ~/bin/taskpanel
```

## CLI

```bash
taskpanel list                                     # tasks, steps, and pace
taskpanel add "Update API docs" --due fri --step "Refresh code samples=2" --step "Address review comments=1"
taskpanel done 1                                   # complete the current step of task 1
taskpanel complete 1                               # complete task 1 (archive it)
taskpanel help                                     # all commands
```

Add `--json` for machine-readable output. Dates accept `YYYY-MM-DD`, `today`, `tomorrow`, `+N`, or a weekday (`fri`).

## Data

All data stays local: `~/Library/Application Support/TaskPanel/`

- `items.json`: tasks on the panel
- `archive.json`: completed tasks
- `config.json`: OpenAI API key and model (permissions 0600). Enter them in menu bar icon → Settings… → AI.

Set `TASKPANEL_DATA_DIR` to use a different folder (for testing).
