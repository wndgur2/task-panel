---
name: task-panel
description: 사용자의 TaskPanel(화면 우상단 플로팅 작업 패널) 작업과 단계를 조회·생성·수정·완료할 때 사용. `taskpanel` CLI로 바꾼 내용은 떠 있는 패널에 1초 안에 반영된다. "작업 추가해줘", "할 일 등록", "TaskPanel에 넣어줘", "단계 쪼개서 등록", "이 단계 완료", "진행 상황 보여줘", "마감 바꿔줘", "task panel" 등을 언급하면 사용.
---

# TaskPanel

TaskPanel은 큰 작업을 단계로 쪼개 마감일까지의 페이스(하루 필요 시간)와 긴급도를 보여 주는 macOS 플로팅 패널이다. CLI는 `{cli}`이고 앱과 같은 데이터(`items.json`)를 다룬다. 실행 중인 앱이 1초 안에 변경을 읽으므로 앱을 다시 켤 필요가 없다.

## 먼저 현재 상태 읽기

무엇을 바꾸든 먼저 목록을 JSON으로 읽어 번호·제목·단계 번호를 확인한다.

```bash
{cli} list --json
```

`n`은 패널 순서(1이 맨 위), `currentStep`은 진행 중인 단계 번호, `urgency`는 relaxed/tight/critical/finished, `hoursPerDay`는 마감까지 평일 하루에 필요한 시간이다. 지금 기준은 하루 {relaxed} 이하 relaxed, {tight} 이하 tight, 그 이상이나 기한 초과는 critical이다.

## 명령

`<task>`는 목록 번호, id 앞 4자 이상, 또는 제목 일부로 지정한다. 제목이 여러 작업과 겹치면 CLI가 후보를 보여 주고 실패하니 번호로 다시 지정한다. 모든 명령에 `--json`을 붙일 수 있다.

```bash
{cli} add "작업 이름" --due 2026-12-15 --note "설명" --step "첫 단계=3" --step "둘째 단계=4"
{cli} edit <task> [--title T] [--due D] [--note N]
{cli} rm <task>
{cli} move <task> top|bottom|up|down|N   # 작업 순서가 '직접'일 때만
{cli} step add <task> "단계 이름" --hours 2 [--at N]
{cli} step edit <task> <n> [--title T] [--hours H]
{cli} step rm <task> <n>
{cli} done <task> [<n>...]     # 번호가 없으면 현재 단계
{cli} undo <task> <n>...
{cli} complete <task>          # 작업 전체 완료 → 패널에서 빠지고 완료한 작업으로
{cli} archived                 # 완료한 작업, 최근 순
{cli} restore <archived>       # 완료한 작업을 패널 맨 위로 (번호는 archived 기준)
{cli} help                     # 전체 명령
```

패널은 기본적으로 D-day 순(기한 지난 작업 → 마감 가까운 순, 같은 날이면 더 급한 작업 먼저)으로 스스로 정렬된다. 그래서 작업을 추가하거나 마감을 바꾸면 목록 번호가 바뀌니, 이어서 다른 명령을 쓸 때는 `list --json`으로 번호를 다시 확인한다. 설정에서 작업 순서가 '직접'일 때만 `move`가 동작하고, D-day 순일 때 `move`를 요청받으면 설정을 바꿔야 한다고 알린다.

"작업 끝났어"처럼 작업 전체를 끝냈다는 말이면 `complete`, 단계 하나를 끝냈다는 말이면 `done`이다. 완료한 작업은 `list`에 나오지 않고 `archived`에서만 보인다.

날짜는 `YYYY-MM-DD`, `today`, `tomorrow`, `+N`(N일 뒤), 요일(`fri` = 다가오는 금요일)을 받는다. "이번 달 말"처럼 애매한 표현은 오늘 기준으로 `YYYY-MM-DD`로 바꿔 넘기고, 어떤 날짜로 잡았는지 응답에 적는다.

## 새 작업의 단계 쪼개기

단계는 선택이다. 단계 없이 등록하라고 하면 `--step` 없이 만든다(긴급도는 마감일로만 정해진다). 단계를 넣을 때는 직접 쪼개서 `--step "제목=시간"`으로 넘긴다.

- 3~7개, 실제 진행 순서대로.
- 제목은 무엇을 끝내는 단계인지 드러나는 짧은 명사구.
- 시간은 실제로 집중할 작업 시간, 0.5 단위. 회의·리뷰 대기는 넣지 않는다.
- 사용자가 단계나 시간을 말했다면 그대로 쓴다.

마감일이 빠졌으면 만들기 전에 한 번 묻는다. 설명과 단계는 합리적으로 채우고 바로 만든다.

## 하고 나서

CLI 출력(그 작업의 단계와 페이스)을 짧게 요약해 알려 준다. `urgency`가 critical이면 하루 몇 시간이 필요한지 함께 짚는다.

## 주의

- `rm`은 되돌릴 수 없다. 사용자가 그 작업을 지우라고 분명히 말했을 때만, 제목으로 확인한 뒤 실행한다.
- 여러 단계를 완료할 때도 `list --json`으로 번호를 먼저 확인한다.
- 명령을 찾을 수 없으면 TaskPanel이 설치되어 있는지 사용자에게 알린다.
