<p align="center"><a href="README.md">English</a> · <b>한국어</b> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a></p>

# TaskPanel

화면 우상단에 떠 있는 macOS 작업 패널. 진행 중인 큰 작업들의 **현재 단계 · D-day · 긴급도**를 늘 눈에 보이게 해서, 무엇을 마무리해야 하는지 바로 판단하게 해 줍니다.

<p align="center">
  <img src="site/img/panel.png" width="232" alt="TaskPanel 패널">
  &nbsp;&nbsp;
  <img src="site/img/editor.png" width="460" alt="작업 수정 창">
</p>

**웹페이지:** https://wndgur2.github.io/task-panel/ko/

## 기능

- **플로팅 패널**: 항상 위에 떠 있고, 평소엔 반투명하게 있다가 마우스를 올리면 선명해집니다. 어디든 끌어서 옮기고, 닫으면 화면 우상단 모서리(hot corner)로 다시 엽니다.
- **작업과 단계**: 작업마다 단계와 단계별 예상 시간을 둡니다. 단계는 선택이며, 단계 없는 작업은 마감일만으로 긴급도를 정합니다.
- **긴급도**: 남은 단계 시간 ÷ 마감까지 남은 평일 수. 기본은 하루 2시간 이하 초록, 4시간 이하 노랑, 그 이상이나 기한 초과는 빨강이며 설정 → 일반에서 기준을 바꿀 수 있습니다.
- **D-day 순 정렬**: 패널은 기본적으로 기한이 지난 작업과 마감이 가까운 작업이 위로 오게 스스로 정렬합니다. 설정 → 일반 → 작업 순서를 '직접'으로 바꾸면 우클릭 메뉴와 `taskpanel move`로 순서를 정할 수 있습니다.
- **완료와 아카이브**: 단계나 작업 위에 마우스를 올리면 완료 버튼이 나옵니다. 완료한 작업은 설정 → 완료한 작업 탭에 모이고, 거기서 되돌리거나 삭제할 수 있습니다.
- **AI 초안과 자동완성(선택)**: OpenAI API 키를 설정하면 작업 이름으로 단계 초안을 만들고, 제목·설명 입력에 회색 자동완성을 보여 줍니다(Tab으로 수락).
- **8개 언어**: 한국어, English, 日本語, 简体中文, 繁體中文, Español, Français, Deutsch. 기본은 macOS 언어를 따르고, 설정 → 일반 → 언어에서 바꿉니다(바로 적용). CLI는 앱의 언어를 따르며 `--lang <code>`로 바꿀 수 있습니다.
- **CLI**: 앱 바이너리가 곧 `taskpanel` CLI입니다. CLI로 바꾼 내용은 떠 있는 패널에 1초 안에 반영됩니다.
- **메뉴 막대와 설정**: 메뉴 막대 아이콘에서 새 작업, 패널 보이기/숨기기, 설정(⌘,), 도움말, 정보를 엽니다. 패널 아래 톱니바퀴로도 열립니다. 설정에는 언어, 로그인 시 자동 실행, 메뉴 막대 아이콘, 모서리로 다시 열기, 패널 불투명도, 긴급도 기준, 전역 단축키, OpenAI 키, 에이전트용 스킬(SKILL.md) 복사가 있습니다.

## 키보드

| 키 | 동작 |
|---|---|
| **⌥⌘T** (전역, 설정에서 변경 가능) | 패널을 열고 키보드 포커스를 줍니다. 다시 누르면 원래 앱으로 돌아갑니다 |
| Tab, ↓ / Shift-Tab, ↑ | 작업 → 그 작업의 단계들 → 다음 작업 순으로 이동 |
| Return | 포커스된 작업 수정 (단계면 그 단계 이름에 포커스) |
| ⌘Return | 포커스된 작업 또는 단계 완료 |
| ⌘N | 새 작업 |
| Esc | 원래 앱으로 돌아가기 |
| ⌘W | 패널 닫기 |
| ⌘Z / ⌘⇧Z | 실행 취소 / 다시 실행 (완료·삭제·순서·수정, 설정 창에서도. 마우스로 한 직후엔 우클릭 메뉴의 "실행 취소") |

<img src="site/img/keyboard.png" width="232" alt="키보드 포커스">

작업 창에서는 Tab으로 이름 → 마감일 → 설명 → 버튼 순으로 이동하고, 마감일에서는 ←→(하루) ↑↓(일주일) ⇧←→(한 달) T(오늘)로 날짜를 바꿉니다. ⌘Return으로 저장합니다.

## 설치

요구 사항: macOS 15 이상, Apple Silicon.

### 릴리즈에서 받기

1. [Releases](https://github.com/wndgur2/task-panel/releases)에서 `TaskPanel-v*.zip`을 받아 압축을 풉니다.
2. `TaskPanel.app`을 `~/Applications`(또는 `/Applications`)로 옮깁니다.
3. 앱은 공증(notarize)되지 않은 ad-hoc 서명이라 처음 열 때 macOS가 막습니다. 한 번만 격리 표시를 지워 주세요.

   ```bash
   xattr -dr com.apple.quarantine ~/Applications/TaskPanel.app
   ```

4. 앱을 엽니다. Dock 아이콘 없이 패널만 뜹니다.

CLI로도 쓰려면 바이너리를 PATH에 연결합니다.

```bash
ln -sf ~/Applications/TaskPanel.app/Contents/MacOS/TaskPanel ~/bin/taskpanel
```

### 소스에서 빌드

Xcode 없이 Command Line Tools의 `swiftc`만 있으면 됩니다.

```bash
./build.sh            # ./TaskPanel.app 빌드
./build.sh install    # 빌드 → ~/Applications에 복사 → 재실행 → ~/bin/taskpanel 링크
```

## CLI

```bash
taskpanel list                                     # 작업·단계·페이스
taskpanel add "API 문서 업데이트" --due fri --step "예제 코드 갱신=2" --step "리뷰 반영=1"
taskpanel done 1                                   # 1번 작업의 현재 단계 완료
taskpanel complete 1                               # 1번 작업 완료(아카이브)
taskpanel help                                     # 전체 명령
```

`--json`을 붙이면 기계가 읽기 좋은 출력이 나옵니다. 날짜는 `YYYY-MM-DD`, `today`, `tomorrow`, `+N`, 요일(`fri`)을 받습니다.

## 데이터

모든 데이터는 로컬에 있습니다: `~/Library/Application Support/TaskPanel/`

- `items.json`: 패널의 작업
- `archive.json`: 완료한 작업
- `config.json`: OpenAI API 키와 모델(권한 0600). 메뉴 막대 아이콘 → 설정… → AI에서 입력합니다.

`TASKPANEL_DATA_DIR`을 지정하면 다른 폴더를 씁니다(테스트용).
