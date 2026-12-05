<p align="center"><a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <b>日本語</b> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a></p>

# TaskPanel

画面右上に浮かぶmacOSのタスクパネル。進行中の大きなタスクの**現在のステップ · D-day · 緊急度**を常に目に入る場所に置き、次に何を仕上げるべきかをすぐに判断できるようにします。

<p align="center">
  <img src="site/img/panel.png" width="232" alt="TaskPanelのパネル">
  &nbsp;&nbsp;
  <img src="site/img/editor.png" width="460" alt="タスクの編集ウインドウ">
</p>

**Webページ:** https://wndgur2.github.io/task-panel/ja/

## 機能

- **フローティングパネル**: 常に最前面に表示され、ふだんは半透明で、ポインタを合わせるとはっきり表示されます。どこへでもドラッグして移動でき、閉じても、ポインタを画面右上の隅（ホットコーナー）まで動かせば再び開きます。
- **タスクとステップ**: タスクごとにステップと、ステップごとの見積もり時間を設定します。ステップは任意で、ステップのないタスクは期限だけで緊急度が決まります。
- **緊急度**: 残りのステップ時間 ÷ 期限までの残り平日数。デフォルトでは1日2時間以下が緑、4時間以下が黄、それ以上または期限超過が赤で、基準は設定 → 一般で変更できます。
- **D-day順の並べ替え**: パネルはデフォルトで、期限切れのタスクと期限が近いタスクが上に来るよう自動で並びます。設定 → 一般 → タスクの順序を「手動」に変えると、右クリックメニューと `taskpanel move` で順序を決められます。
- **完了とアーカイブ**: ステップやタスクにポインタを合わせると完了ボタンが表示されます。完了したタスクは設定の「完了タスク」タブに集まり、そこから戻したり削除したりできます。
- **AI下書きと自動補完（任意）**: OpenAI APIキーを設定すると、タスク名からステップの下書きを作成し、タイトル・メモの入力中にグレーの自動補完を表示します（Tabで確定）。
- **8言語**: 한국어、English、日本語、简体中文、繁體中文、Español、Français、Deutsch。デフォルトはmacOSの言語に従い、設定 → 一般 → 言語で変更できます（すぐに反映）。CLIはアプリの言語に従い、`--lang <code>` で変更できます。
- **CLI**: アプリのバイナリがそのまま `taskpanel` CLIです。CLIで変更した内容は、表示中のパネルに1秒以内に反映されます。
- **メニューバーと設定**: メニューバーのアイコンから、新規タスク、パネルの表示/非表示、設定（⌘,）、ヘルプ、「TaskPanelについて」を開きます。パネル下部の歯車ボタンからも開けます。設定には、言語、ログイン時に開く、メニューバーのアイコン、画面の隅で再表示、パネルの不透明度、緊急度の基準、グローバルショートカット、OpenAIキー、エージェント用スキル（SKILL.md）のコピーがあります。

## キーボード

| キー | 動作 |
|---|---|
| **⌥⌘T**（グローバル、設定で変更可） | パネルを開いてキーボードフォーカスを移します。もう一度押すと元のアプリに戻ります |
| Tab、↓ / Shift-Tab、↑ | タスク → そのタスクのステップ → 次のタスクの順に移動 |
| Return | フォーカス中のタスクを編集（ステップならそのステップ名にフォーカス） |
| ⌘Return | フォーカス中のタスクまたはステップを完了 |
| ⌘N | 新規タスク |
| Esc | 元のアプリに戻る |
| ⌘W | パネルを閉じる |
| ⌘Z / ⌘⇧Z | 取り消す / やり直す（完了・削除・並べ替え・編集。設定ウインドウでも可。マウスで操作した直後は右クリックメニューの「取り消す」） |

<img src="site/img/keyboard.png" width="232" alt="キーボードフォーカス">

タスクウインドウでは、Tabで名前 → 期限 → メモ → ボタンの順に移動し、期限の欄では ←→（1日）↑↓（1週間）⇧←→（1か月）T（今日）で日付を変えます。⌘Returnで保存します。

## インストール

動作環境: macOS 15以降、Appleシリコン。

### リリースから入手

1. [Releases](https://github.com/wndgur2/task-panel/releases) から `TaskPanel-v*.zip` をダウンロードして展開します。
2. `TaskPanel.app` を `~/Applications`（または `/Applications`）に移動します。
3. このアプリは公証（notarize）されていないad-hoc署名のため、初回起動時にmacOSにブロックされます。一度だけ隔離属性を削除してください。

   ```bash
   xattr -dr com.apple.quarantine ~/Applications/TaskPanel.app
   ```

4. アプリを開きます。Dockアイコンは出ず、パネルだけが表示されます。

CLIとしても使うには、バイナリをPATHにリンクします。

```bash
ln -sf ~/Applications/TaskPanel.app/Contents/MacOS/TaskPanel ~/bin/taskpanel
```

### ソースからビルド

Xcodeは不要で、Command Line Toolsの `swiftc` があればビルドできます。

```bash
./build.sh            # ./TaskPanel.app をビルド
./build.sh install    # ビルド → ~/Applications にコピー → 再起動 → ~/bin/taskpanel にリンク
```

## CLI

```bash
taskpanel list                                     # タスク・ステップ・ペース
taskpanel add "APIドキュメントの更新" --due fri --step "サンプルコードの更新=2" --step "レビューの反映=1"
taskpanel done 1                                   # 1番目のタスクの現在のステップを完了
taskpanel complete 1                               # 1番目のタスクを完了（アーカイブ）
taskpanel help                                     # 全コマンド
```

`--json` を付けると機械可読の出力になります。日付は `YYYY-MM-DD`、`today`、`tomorrow`、`+N`、曜日（`fri`）を受け付けます。

## データ

すべてのデータはローカルにあります: `~/Library/Application Support/TaskPanel/`

- `items.json`: パネルのタスク
- `archive.json`: 完了タスク
- `config.json`: OpenAI APIキーとモデル（パーミッション0600）。メニューバーのアイコン → 設定… → AI で入力します。

`TASKPANEL_DATA_DIR` を指定すると別のフォルダを使います（テスト用）。
