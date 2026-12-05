<p align="center"><a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <b>Deutsch</b></p>

# TaskPanel

Ein schwebendes Aufgaben-Panel für macOS, oben rechts auf dem Bildschirm. Es hält **aktuellen Schritt · D-day · Dringlichkeit** Ihrer großen laufenden Aufgaben ständig im Blick, damit Sie sofort sehen, was als Nächstes fertig werden muss.

<p align="center">
  <img src="site/img/panel.png" width="232" alt="Das TaskPanel-Panel">
  &nbsp;&nbsp;
  <img src="site/img/editor.png" width="460" alt="Fenster „Aufgabe bearbeiten“">
</p>

**Website:** https://wndgur2.github.io/task-panel/de/

## Funktionen

- **Schwebendes Panel**: Bleibt immer im Vordergrund, ist normalerweise halbtransparent und wird deckend, sobald Sie den Zeiger darauf bewegen. Lässt sich an jede Stelle ziehen; ein geschlossenes Panel öffnen Sie über die aktive Ecke oben rechts wieder.
- **Aufgaben und Schritte**: Jede Aufgabe hat Schritte mit geschätzten Stunden. Schritte sind optional; bei Aufgaben ohne Schritte ergibt sich die Dringlichkeit nur aus dem Fälligkeitsdatum.
- **Dringlichkeit**: Offene Schrittstunden ÷ Werktage bis zur Fälligkeit. Standard: bis 2 Stunden pro Tag grün, bis 4 Stunden gelb, darüber oder überfällig rot. Die Schwellen ändern Sie unter Einstellungen → Allgemein.
- **Sortierung nach D-day**: Standardmäßig sortiert sich das Panel selbst, sodass überfällige und bald fällige Aufgaben oben stehen. Stellen Sie unter Einstellungen → Allgemein → Reihenfolge „Manuell“ ein, um die Reihenfolge per Kontextmenü und `taskpanel move` selbst festzulegen.
- **Erledigen und Archiv**: Zeigen Sie auf einen Schritt oder eine Aufgabe, erscheint die Taste „Erledigen“. Erledigte Aufgaben sammeln sich in den Einstellungen im Tab „Erledigt“; dort können Sie sie wieder öffnen oder löschen.
- **KI-Entwurf und Autovervollständigung (optional)**: Mit einem OpenAI-API-Schlüssel entwirft TaskPanel aus dem Aufgabennamen die Schritte und zeigt beim Eingeben von Titel und Beschreibung graue Vorschläge (mit Tab übernehmen).
- **8 Sprachen**: 한국어, English, 日本語, 简体中文, 繁體中文, Español, Français, Deutsch. Standardmäßig gilt die macOS-Sprache; ändern lässt sie sich unter Einstellungen → Allgemein → Sprache (wirkt sofort). Die CLI folgt der Sprache der App und lässt sich mit `--lang <code>` umstellen.
- **CLI**: Das App-Binary ist zugleich die `taskpanel`-CLI. Änderungen über die CLI erscheinen innerhalb einer Sekunde im geöffneten Panel.
- **Menüleiste und Einstellungen**: Über das Symbol in der Menüleiste erreichen Sie „Neue Aufgabe …“, „Panel einblenden/ausblenden“, „Einstellungen …“ (⌘,), „Hilfe“ und „Über TaskPanel“. Die Einstellungen öffnen sich auch über das Zahnrad unten im Panel. Dort stellen Sie Sprache, Öffnen bei der Anmeldung, Menüleistensymbol, aktive Ecke, Panel-Deckkraft, Dringlichkeitsschwellen, globalen Kurzbefehl und OpenAI-Schlüssel ein und kopieren den Skill für Agenten (SKILL.md).

## Tastatur

| Taste | Aktion |
|---|---|
| **⌥⌘T** (global, in den Einstellungen änderbar) | Öffnet das Panel mit Tastaturfokus. Erneut drücken führt zurück zur vorherigen App |
| Tab, ↓ / Shift-Tab, ↑ | Aufgabe → ihre Schritte → nächste Aufgabe |
| Return | Fokussierte Aufgabe bearbeiten (bei einem Schritt: Fokus auf dessen Namen) |
| ⌘Return | Fokussierte Aufgabe bzw. fokussierten Schritt erledigen |
| ⌘N | Neue Aufgabe |
| Esc | Zurück zur vorherigen App |
| ⌘W | Panel schließen |
| ⌘Z / ⌘⇧Z | Widerrufen / Wiederholen (Erledigen, Löschen, Reihenfolge, Bearbeiten – auch im Einstellungsfenster. Direkt nach einer Mausaktion: „… widerrufen“ im Kontextmenü) |

<img src="site/img/keyboard.png" width="232" alt="Tastaturfokus im Panel">

Im Aufgabenfenster wechseln Sie mit Tab zwischen Name → Fälligkeit → Beschreibung → Tasten. Im Datumsfeld ändern ←→ (einen Tag), ↑↓ (eine Woche), ⇧←→ (einen Monat) und T (heute) das Datum. Mit ⌘Return speichern Sie.

## Installation

Voraussetzungen: macOS 15 oder neuer, Apple Silicon.

### Aus einem Release

1. Laden Sie `TaskPanel-v*.zip` unter [Releases](https://github.com/wndgur2/task-panel/releases) herunter und entpacken Sie es.
2. Verschieben Sie `TaskPanel.app` nach `~/Applications` (oder `/Applications`).
3. Die App ist nur ad-hoc signiert und nicht notarisiert, daher blockiert macOS das erste Öffnen. Entfernen Sie einmalig das Quarantäne-Attribut:

   ```bash
   xattr -dr com.apple.quarantine ~/Applications/TaskPanel.app
   ```

4. Öffnen Sie die App. Es erscheint nur das Panel, ohne Symbol im Dock.

Um auch die CLI zu nutzen, legen Sie einen symbolischen Link in einem Ordner Ihres PATH an:

```bash
ln -sf ~/Applications/TaskPanel.app/Contents/MacOS/TaskPanel ~/bin/taskpanel
```

### Aus dem Quellcode

Xcode ist nicht nötig, `swiftc` aus den Command Line Tools genügt.

```bash
./build.sh            # ./TaskPanel.app bauen
./build.sh install    # bauen → nach ~/Applications kopieren → neu starten → ~/bin/taskpanel verlinken
```

## CLI

```bash
taskpanel list                                     # Aufgaben, Schritte, Tagespensum
taskpanel add "API-Dokumentation aktualisieren" --due fri --step "Beispielcode erneuern=2" --step "Review einarbeiten=1"
taskpanel done 1                                   # aktuellen Schritt von Aufgabe 1 erledigen
taskpanel complete 1                               # Aufgabe 1 erledigen (Archiv)
taskpanel help                                     # alle Befehle
```

Mit `--json` erhalten Sie maschinenlesbare Ausgabe. Datumsangaben: `YYYY-MM-DD`, `today`, `tomorrow`, `+N` oder ein Wochentag (`fri`).

## Daten

Alle Daten bleiben lokal: `~/Library/Application Support/TaskPanel/`

- `items.json`: die Aufgaben im Panel
- `archive.json`: erledigte Aufgaben
- `config.json`: OpenAI-API-Schlüssel und Modell (Rechte 0600). Eingabe über das Menüleistensymbol → Einstellungen … → KI.

Mit `TASKPANEL_DATA_DIR` verwendet die App einen anderen Ordner (zum Testen).
