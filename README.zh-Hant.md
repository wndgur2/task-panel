<p align="center"><a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <b>繁體中文</b> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a></p>

# TaskPanel

浮在螢幕右上角的 macOS 任務面板。讓進行中大型任務的**目前步驟、D-day、緊急程度**隨時可見，一眼就能判斷該先收尾哪一件。

<p align="center">
  <img src="site/img/panel.png" width="232" alt="TaskPanel 面板">
  &nbsp;&nbsp;
  <img src="site/img/editor.png" width="460" alt="編輯任務視窗">
</p>

**網頁：** https://wndgur2.github.io/task-panel/zh-Hant/

## 功能

- **浮動面板**：永遠浮在最上層，平常呈半透明，滑鼠移到上方就會變清晰。可拖到任何位置；關閉後，把指標推到螢幕右上角（熱點）就能重新打開。
- **任務與步驟**：每個任務可以有多個步驟，並為每個步驟設定預估時數。步驟是選用的，沒有步驟的任務只依截止日決定緊急程度。
- **緊急程度**：剩餘步驟時數 ÷ 截止前剩餘平日數。預設為每天 2 小時以內綠色、4 小時以內黃色，超過或已逾期為紅色；可在「設定 → 一般」中變更門檻。
- **依 D-day 排序**：面板預設會自動排序，讓逾期與即將截止的任務排在上面。把「設定 → 一般 → 任務順序」改成「手動」後，就能用右鍵選單和 `taskpanel move` 自行決定順序。
- **完成與封存**：滑鼠移到步驟或任務上會出現完成按鈕。完成的任務會集中在「設定 → 已完成任務」標籤頁，可以在那裡復原或刪除。
- **AI 草稿與自動完成（選用）**：設定 OpenAI API 金鑰後，可依任務名稱產生步驟草稿，並在輸入標題與說明時顯示灰色的自動完成建議（按 Tab 接受）。
- **8 種語言**：한국어、English、日本語、简体中文、繁體中文、Español、Français、Deutsch。預設跟隨 macOS 的語言，可在「設定 → 一般 → 語言」中變更（立即生效）。CLI 跟隨 App 的語言，也可用 `--lang <code>` 變更。
- **CLI**：App 的執行檔本身就是 `taskpanel` CLI。用 CLI 做的變更會在 1 秒內反映到面板上。
- **選單列與設定**：從選單列圖像可打開新增任務、顯示／隱藏面板、設定（⌘,）、輔助說明與「關於 TaskPanel」。也可以從面板下方的齒輪打開。設定中有語言、登入時自動打開、選單列圖像、用螢幕角落重新打開、面板不透明度、緊急程度門檻、全域快速鍵、OpenAI 金鑰，以及拷貝代理程式用技能（SKILL.md）。

## 鍵盤

| 按鍵 | 動作 |
|---|---|
| **⌥⌘T**（全域，可在設定中變更） | 打開面板並取得鍵盤焦點。再按一次回到原本的 App |
| Tab、↓ / Shift-Tab、↑ | 依「任務 → 該任務的步驟 → 下一個任務」的順序移動 |
| Return | 編輯焦點所在的任務（若是步驟，焦點會在該步驟名稱上） |
| ⌘Return | 完成焦點所在的任務或步驟 |
| ⌘N | 新增任務 |
| Esc | 回到原本的 App |
| ⌘W | 關閉面板 |
| ⌘Z / ⌘⇧Z | 還原 / 重做（完成、刪除、順序、編輯，在設定視窗中也可用。剛用滑鼠操作過時，可用右鍵選單中的「還原」） |

<img src="site/img/keyboard.png" width="232" alt="鍵盤焦點">

在任務視窗中，按 Tab 依「名稱 → 截止日 → 說明 → 按鈕」的順序移動；在截止日上可用 ←→（一天）、↑↓（一週）、⇧←→（一個月）、T（今天）變更日期。按 ⌘Return 儲存。

## 安裝

系統需求：macOS 15 以上、Apple Silicon。

### 從 Release 下載

1. 從 [Releases](https://github.com/wndgur2/task-panel/releases) 下載 `TaskPanel-v*.zip` 並解壓縮。
2. 把 `TaskPanel.app` 移到 `~/Applications`（或 `/Applications`）。
3. 這個 App 是未經公證（notarize）的 ad-hoc 簽署，第一次打開時會被 macOS 阻擋。請移除一次隔離標記。

   ```bash
   xattr -dr com.apple.quarantine ~/Applications/TaskPanel.app
   ```

4. 打開 App。不會出現 Dock 圖像，只會顯示面板。

若也要使用 CLI，請把執行檔連結到 PATH。

```bash
ln -sf ~/Applications/TaskPanel.app/Contents/MacOS/TaskPanel ~/bin/taskpanel
```

### 從原始碼建置

不需要 Xcode，只要有 Command Line Tools 的 `swiftc` 即可。

```bash
./build.sh            # 建置 ./TaskPanel.app
./build.sh install    # 建置 → 拷貝到 ~/Applications → 重新啟動 → 連結 ~/bin/taskpanel
```

## CLI

```bash
taskpanel list                                     # 任務、步驟、步調
taskpanel add "更新 API 文件" --due fri --step "更新範例程式碼=2" --step "處理審查意見=1"
taskpanel done 1                                   # 完成第 1 個任務的目前步驟
taskpanel complete 1                               # 完成第 1 個任務（封存）
taskpanel help                                     # 所有指令
```

加上 `--json` 會輸出方便機器讀取的格式。日期接受 `YYYY-MM-DD`、`today`、`tomorrow`、`+N`、星期（`fri`）。

## 資料

所有資料都存放在本機：`~/Library/Application Support/TaskPanel/`

- `items.json`：面板中的任務
- `archive.json`：已完成任務
- `config.json`：OpenAI API 金鑰與模型（權限 0600）。從選單列圖像 → 設定… → AI 輸入。

指定 `TASKPANEL_DATA_DIR` 即可改用其他檔案夾（測試用）。
