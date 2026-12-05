<p align="center"><a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <b>简体中文</b> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a></p>

# TaskPanel

浮在屏幕右上角的 macOS 任务面板。让进行中大任务的**当前步骤 · D-day · 紧迫度**始终可见，一眼就能判断该先收尾哪件事。

<p align="center">
  <img src="site/img/panel.png" width="232" alt="TaskPanel 面板">
  &nbsp;&nbsp;
  <img src="site/img/editor.png" width="460" alt="编辑任务窗口">
</p>

**网页：** https://wndgur2.github.io/task-panel/zh-Hans/

## 功能

- **浮动面板**：始终浮在最上层，平时半透明，鼠标移上去就变清晰。可拖到任意位置；关闭后，把指针移到屏幕右上角（类似“触发角”）即可重新打开。
- **任务与步骤**：每个任务可以有若干步骤及每步的预计时间。步骤是可选的，没有步骤的任务只按截止日期判断紧迫度。
- **紧迫度**：剩余步骤时间 ÷ 截止前剩余工作日数。默认每天 2 小时以内为绿色，4 小时以内为黄色，超过此值或已逾期为红色，可在“设置”→“通用”中更改标准。
- **按 D-day 排序**：面板默认自动排序，让已逾期和即将截止的任务排在前面。在“设置”→“通用”→“任务顺序”中选择“手动”后，可以用右键菜单和 `taskpanel move` 调整顺序。
- **完成与归档**：把鼠标移到步骤或任务上会出现完成按钮。完成的任务集中在“设置”→“已完成任务”标签页，可在那里恢复或删除。
- **AI 草稿与自动补全（可选）**：设置 OpenAI API 密钥后，可以根据任务名称生成步骤草稿，并在输入标题和描述时显示灰色的自动补全（按 Tab 接受）。
- **8 种语言**：한국어、English、日本語、简体中文、繁體中文、Español、Français、Deutsch。默认跟随 macOS 语言，可在“设置”→“通用”→“语言”中更改（立即生效）。CLI 跟随 App 的语言，也可以用 `--lang <code>` 指定。
- **CLI**：App 的二进制文件本身就是 `taskpanel` CLI。通过 CLI 做的更改会在 1 秒内显示在浮动面板上。
- **菜单栏与设置**：从菜单栏图标可以新建任务、显示/隐藏面板，打开设置（⌘,）、帮助和关于。面板下方的齿轮按钮也能打开设置。设置中包括语言、登录时打开、菜单栏图标、通过屏幕角落重新打开、面板不透明度、紧迫度标准、全局快捷键、OpenAI 密钥，以及拷贝给智能体用的技能（SKILL.md）。

## 键盘

| 按键 | 操作 |
|---|---|
| **⌥⌘T**（全局，可在设置中更改） | 打开面板并获得键盘焦点。再按一次回到原来的 App |
| Tab、↓ / Shift-Tab、↑ | 按“任务 → 该任务的各步骤 → 下一个任务”的顺序移动 |
| Return | 编辑焦点所在的任务（焦点在步骤上时，聚焦到该步骤的名称） |
| ⌘Return | 完成焦点所在的任务或步骤 |
| ⌘N | 新建任务 |
| Esc | 回到原来的 App |
| ⌘W | 关闭面板 |
| ⌘Z / ⌘⇧Z | 撤销 / 重做（完成、删除、顺序、编辑，设置窗口中也可用。刚用鼠标操作后，可用右键菜单中的“撤销”） |

<img src="site/img/keyboard.png" width="232" alt="键盘焦点">

在任务窗口中，按 Tab 依次在“名称 → 截止日期 → 描述 → 按钮”之间移动；在截止日期上，用 ←→（一天）↑↓（一周）⇧←→（一个月）T（今天）更改日期。按 ⌘Return 存储。

## 安装

要求：macOS 15 或更高版本，Apple 芯片。

### 从发布版下载

1. 从 [Releases](https://github.com/wndgur2/task-panel/releases) 下载 `TaskPanel-v*.zip` 并解压。
2. 将 `TaskPanel.app` 移到 `~/Applications`（或 `/Applications`）。
3. 此 App 使用未经公证（notarize）的 ad-hoc 签名，首次打开时会被 macOS 拦截。请清除一次隔离标记。

   ```bash
   xattr -dr com.apple.quarantine ~/Applications/TaskPanel.app
   ```

4. 打开 App。不会出现 Dock 图标，只显示面板。

如果也想使用 CLI，请把二进制文件链接到 PATH 中。

```bash
ln -sf ~/Applications/TaskPanel.app/Contents/MacOS/TaskPanel ~/bin/taskpanel
```

### 从源代码构建

不需要 Xcode，只要有 Command Line Tools 中的 `swiftc` 即可。

```bash
./build.sh            # 构建 ./TaskPanel.app
./build.sh install    # 构建 → 拷贝到 ~/Applications → 重新启动 → 链接 ~/bin/taskpanel
```

## CLI

```bash
taskpanel list                                     # 任务、步骤和节奏
taskpanel add "更新 API 文档" --due fri --step "更新示例代码=2" --step "处理评审意见=1"
taskpanel done 1                                   # 完成 1 号任务的当前步骤
taskpanel complete 1                               # 完成 1 号任务（归档）
taskpanel help                                     # 全部命令
```

加上 `--json` 会输出便于机器读取的格式。日期接受 `YYYY-MM-DD`、`today`、`tomorrow`、`+N` 和星期几（`fri`）。

## 数据

所有数据都保存在本地：`~/Library/Application Support/TaskPanel/`

- `items.json`：面板中的任务
- `archive.json`：已完成任务
- `config.json`：OpenAI API 密钥和模型（权限 0600）。在菜单栏图标 → 设置… → AI 中输入。

设置 `TASKPANEL_DATA_DIR` 后会使用其他文件夹（用于测试）。
