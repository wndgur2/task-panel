---
name: task-panel
description: Verwenden, um Aufgaben und Schritte im TaskPanel des Benutzers (schwebendes Aufgaben-Panel oben rechts auf dem Bildschirm) abzurufen, anzulegen, zu bearbeiten oder zu erledigen. Änderungen über die `taskpanel`-CLI erscheinen innerhalb einer Sekunde im geöffneten Panel. Verwenden bei Formulierungen wie „Füg eine Aufgabe hinzu“, „Trag das als To-do ein“, „Pack das ins TaskPanel“, „Teil das in Schritte auf“, „Dieser Schritt ist erledigt“, „Zeig mir den Fortschritt“, „Verschieb die Frist“, „task panel“.
---

# TaskPanel

TaskPanel ist ein schwebendes macOS-Panel, das große Aufgaben in Schritte aufteilt und das Tagespensum bis zur Fälligkeit (benötigte Stunden pro Tag) sowie die Dringlichkeit anzeigt. Die CLI ist `{cli}` und arbeitet mit denselben Daten wie die App (`items.json`). Die laufende App liest Änderungen innerhalb einer Sekunde ein, ein Neustart ist nicht nötig.

## Zuerst den aktuellen Stand lesen

Bevor du etwas änderst, lies die Liste als JSON und prüfe Nummern, Titel und Schrittnummern.

```bash
{cli} list --json
```

`n` ist die Position im Panel (1 = ganz oben), `currentStep` die Nummer des laufenden Schritts, `urgency` ist relaxed/tight/critical/finished, `hoursPerDay` die pro Werktag bis zur Fälligkeit benötigten Stunden. Aktuelle Schwellen: bis {relaxed} pro Tag relaxed, bis {tight} pro Tag tight, darüber oder überfällig critical.

## Befehle

`<task>` ist die Listennummer, ein ID-Präfix (mindestens 4 Zeichen) oder ein Teil des Titels. Passt ein Titel zu mehreren Aufgaben, zeigt die CLI die Kandidaten und bricht ab; gib dann die Nummer an. Jeder Befehl akzeptiert `--json`.

```bash
{cli} add "Aufgabenname" --due 2026-12-15 --note "Beschreibung" --step "Erster Schritt=3" --step "Zweiter Schritt=4"
{cli} edit <task> [--title T] [--due D] [--note N]
{cli} rm <task>
{cli} move <task> top|bottom|up|down|N   # nur bei Reihenfolge „Manuell“
{cli} step add <task> "Schrittname" --hours 2 [--at N]
{cli} step edit <task> <n> [--title T] [--hours H]
{cli} step rm <task> <n>
{cli} done <task> [<n>...]     # ohne Nummer: der aktuelle Schritt
{cli} undo <task> <n>...
{cli} complete <task>          # ganze Aufgabe erledigen → verlässt das Panel, landet bei den erledigten Aufgaben
{cli} archived                 # erledigte Aufgaben, neueste zuerst
{cli} restore <archived>       # erledigte Aufgabe oben ins Panel zurückholen (Nummer laut archived)
{cli} help                     # alle Befehle
```

Standardmäßig sortiert sich das Panel selbst „Nach D-day“ (überfällige Aufgaben → nach Nähe der Fälligkeit, bei gleichem Datum die dringendere zuerst). Wenn du eine Aufgabe hinzufügst oder ein Fälligkeitsdatum änderst, ändern sich deshalb die Listennummern; prüfe sie vor dem nächsten Befehl erneut mit `list --json`. `move` funktioniert nur, wenn die Reihenfolge in den Einstellungen auf „Manuell“ steht. Wird bei „Nach D-day“ ein `move` verlangt, weise darauf hin, dass die Einstellung geändert werden muss.

Sagt der Benutzer, dass eine ganze Aufgabe fertig ist („Die Aufgabe ist erledigt“), nimm `complete`; geht es um einen einzelnen Schritt, nimm `done`. Erledigte Aufgaben erscheinen nicht in `list`, nur in `archived`.

Datumsangaben: `YYYY-MM-DD`, `today`, `tomorrow`, `+N` (in N Tagen) oder ein Wochentag (`fri` = kommender Freitag). Unscharfe Angaben wie „Ende des Monats“ rechnest du ausgehend von heute in `YYYY-MM-DD` um und nennst in der Antwort das gewählte Datum.

## Schritte für eine neue Aufgabe

Schritte sind optional. Soll die Aufgabe ohne Schritte angelegt werden, lass `--step` weg (die Dringlichkeit ergibt sich dann nur aus dem Fälligkeitsdatum). Mit Schritten teilst du die Aufgabe selbst auf und übergibst sie als `--step "Titel=Stunden"`.

- 3–7 Schritte, in der tatsächlichen Reihenfolge.
- Titel: kurze Nominalphrase, die zeigt, was der Schritt abschließt.
- Stunden: echte konzentrierte Arbeitszeit, in Einheiten von 0,5 Stunden. Meetings und Warten auf Reviews zählen nicht.
- Hat der Benutzer Schritte oder Stunden genannt, übernimm sie unverändert.

Fehlt das Fälligkeitsdatum, frag einmal nach, bevor du die Aufgabe anlegst. Beschreibung und Schritte füllst du sinnvoll aus und legst die Aufgabe direkt an.

## Danach

Fasse die CLI-Ausgabe (Schritte und Tagespensum der Aufgabe) kurz zusammen. Ist `urgency` critical, nenne auch, wie viele Stunden pro Tag nötig sind.

## Vorsicht

- `rm` lässt sich nicht rückgängig machen. Nur ausführen, wenn der Benutzer ausdrücklich das Löschen dieser Aufgabe verlangt, und vorher anhand des Titels bestätigen.
- Auch beim Erledigen mehrerer Schritte zuerst die Nummern mit `list --json` prüfen.
- Wird der Befehl nicht gefunden, weise den Benutzer darauf hin, dass TaskPanel womöglich nicht installiert ist.
