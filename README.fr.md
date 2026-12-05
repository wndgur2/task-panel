<p align="center"><a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.es.md">Español</a> · <b>Français</b> · <a href="README.de.md">Deutsch</a></p>

# TaskPanel

Un panneau de tâches macOS qui flotte en haut à droite de l'écran. Il garde sous vos yeux **l'étape en cours · l'échéance · l'urgence** de vos grosses tâches, pour que vous sachiez tout de suite ce qu'il faut boucler.

<p align="center">
  <img src="site/img/panel.png" width="232" alt="Le panneau TaskPanel">
  &nbsp;&nbsp;
  <img src="site/img/editor.png" width="460" alt="La fenêtre Modifier la tâche">
</p>

**Site web :** https://wndgur2.github.io/task-panel/fr/

## Fonctionnalités

- **Panneau flottant** : toujours au premier plan, semi-transparent au repos, net dès que la souris le survole. Faites-le glisser où vous voulez ; une fois fermé, rouvrez-le par le coin supérieur droit de l'écran (coin actif).
- **Tâches et étapes** : chaque tâche a des étapes avec une durée estimée. Les étapes sont facultatives ; l'urgence d'une tâche sans étapes ne dépend que de son échéance.
- **Urgence** : heures d'étapes restantes ÷ jours ouvrés avant l'échéance. Par défaut, vert jusqu'à 2 h par jour, jaune jusqu'à 4 h, rouge au-delà ou en cas d'échéance dépassée. Les seuils se règlent dans Réglages → Général.
- **Tri par échéance** : par défaut, le panneau se trie tout seul pour placer en haut les tâches en retard et les échéances proches. Réglez Réglages → Général → Ordre des tâches sur « Manuel » pour choisir l'ordre avec le menu du clic droit ou `taskpanel move`.
- **Terminer et archiver** : survolez une étape ou une tâche pour faire apparaître le bouton Terminer. Les tâches terminées sont rassemblées dans Réglages → onglet Terminées, où vous pouvez les rouvrir ou les supprimer.
- **Brouillon IA et saisie semi-automatique (facultatif)** : avec une clé API OpenAI, TaskPanel rédige un brouillon d'étapes à partir du nom de la tâche et propose une saisie semi-automatique grisée pour le titre et la description (Tab pour accepter).
- **8 langues** : 한국어, English, 日本語, 简体中文, 繁體中文, Español, Français, Deutsch. Par défaut, l'app suit la langue de macOS ; changez-la dans Réglages → Général → Langue (prend effet immédiatement). La CLI suit la langue de l'app ; `--lang <code>` permet d'en choisir une autre.
- **CLI** : le binaire de l'app est aussi la CLI `taskpanel`. Les modifications faites par la CLI apparaissent dans le panneau ouvert en moins d'une seconde.
- **Barre des menus et réglages** : l'icône de la barre des menus donne accès à Nouvelle tâche, Afficher/Masquer le panneau, Réglages (⌘,), Aide et À propos. La roue dentée sous le panneau ouvre aussi les réglages. On y trouve la langue, l'ouverture à la connexion, l'icône de la barre des menus, la réouverture par le coin actif, l'opacité du panneau, les seuils d'urgence, le raccourci global, la clé OpenAI et la copie du skill pour agents (SKILL.md).

## Clavier

| Touche | Action |
|---|---|
| **⌥⌘T** (global, modifiable dans les réglages) | Ouvre le panneau et lui donne le focus clavier. Appuyez à nouveau pour revenir à l'app précédente |
| Tab, ↓ / Maj-Tab, ↑ | Tâche → ses étapes → tâche suivante |
| Retour | Modifier la tâche sélectionnée (pour une étape, place le curseur sur son nom) |
| ⌘Retour | Terminer la tâche ou l'étape sélectionnée |
| ⌘N | Nouvelle tâche |
| Esc | Revenir à l'app précédente |
| ⌘W | Fermer le panneau |
| ⌘Z / ⌘⇧Z | Annuler / Rétablir (terminer, supprimer, réorganiser, modifier, y compris dans la fenêtre des réglages ; juste après une action à la souris, utilisez « Annuler » dans le menu du clic droit) |

<img src="site/img/keyboard.png" width="232" alt="Focus clavier">

Dans la fenêtre de tâche, Tab passe du nom à l'échéance, à la description puis aux boutons. Sur l'échéance, ←→ (un jour), ↑↓ (une semaine), ⇧←→ (un mois) et T (aujourd'hui) changent la date. ⌘Retour enregistre.

## Installation

Configuration requise : macOS 15 ou ultérieur, Apple Silicon.

### Depuis une release

1. Téléchargez `TaskPanel-v*.zip` depuis les [Releases](https://github.com/wndgur2/task-panel/releases) et décompressez-le.
2. Placez `TaskPanel.app` dans `~/Applications` (ou `/Applications`).
3. L'app a une signature ad hoc et n'est pas notarisée : macOS la bloque à la première ouverture. Retirez une seule fois l'attribut de quarantaine :

   ```bash
   xattr -dr com.apple.quarantine ~/Applications/TaskPanel.app
   ```

4. Ouvrez l'app. Seul le panneau apparaît, sans icône dans le Dock.

Pour utiliser aussi la CLI, liez le binaire dans votre PATH :

```bash
ln -sf ~/Applications/TaskPanel.app/Contents/MacOS/TaskPanel ~/bin/taskpanel
```

### Compiler depuis les sources

Pas besoin de Xcode : le `swiftc` des Command Line Tools suffit.

```bash
./build.sh            # compile ./TaskPanel.app
./build.sh install    # compile → copie dans ~/Applications → relance → lien ~/bin/taskpanel
```

## CLI

```bash
taskpanel list                                     # tâches, étapes, rythme
taskpanel add "Mettre à jour la doc de l'API" --due fri --step "Actualiser les exemples=2" --step "Intégrer la relecture=1"
taskpanel done 1                                   # termine l'étape en cours de la tâche 1
taskpanel complete 1                               # termine la tâche 1 (archivée)
taskpanel help                                     # toutes les commandes
```

`--json` donne une sortie lisible par machine. Les dates acceptent `YYYY-MM-DD`, `today`, `tomorrow`, `+N` ou un jour de la semaine (`fri`).

## Données

Toutes les données restent en local : `~/Library/Application Support/TaskPanel/`

- `items.json` : les tâches du panneau
- `archive.json` : les tâches terminées
- `config.json` : la clé API et le modèle OpenAI (permissions 0600). Saisissez-les via l'icône de la barre des menus → Réglages… → IA.

Définissez `TASKPANEL_DATA_DIR` pour utiliser un autre dossier (pour les tests).
