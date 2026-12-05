---
name: task-panel
description: À utiliser pour consulter, créer, modifier ou terminer les tâches et étapes TaskPanel de l'utilisateur (panneau de tâches flottant en haut à droite de l'écran). Ce qui est modifié avec la CLI `taskpanel` apparaît dans le panneau ouvert en moins d'une seconde. À utiliser quand l'utilisateur dit par exemple « ajoute une tâche », « note ça dans mes tâches », « mets-le dans TaskPanel », « découpe ça en étapes », « cette étape est terminée », « montre-moi où j'en suis », « change l'échéance », « task panel ».
---

# TaskPanel

TaskPanel est un panneau flottant macOS qui découpe les grosses tâches en étapes et affiche le rythme nécessaire jusqu'à l'échéance (heures par jour) et l'urgence. La CLI est `{cli}` et elle travaille sur les mêmes données que l'app (`items.json`). L'app ouverte relit les changements en moins d'une seconde : inutile de la relancer.

## Lire d'abord l'état actuel

Avant toute modification, lis la liste en JSON pour vérifier les numéros, les titres et les numéros d'étape.

```bash
{cli} list --json
```

`n` est la position dans le panneau (1 = tout en haut), `currentStep` le numéro de l'étape en cours, `urgency` vaut relaxed/tight/critical/finished, et `hoursPerDay` donne les heures nécessaires par jour ouvré jusqu'à l'échéance. Seuils actuels : jusqu'à {relaxed} par jour = relaxed, jusqu'à {tight} = tight, au-delà ou échéance dépassée = critical.

## Commandes

`<task>` se désigne par son numéro dans la liste, au moins les 4 premiers caractères de son id, ou une partie de son titre. Si un titre correspond à plusieurs tâches, la CLI affiche les candidates et échoue : désigne alors la tâche par son numéro. Toutes les commandes acceptent `--json`.

```bash
{cli} add "Nom de la tâche" --due 2026-12-15 --note "Description" --step "Première étape=3" --step "Deuxième étape=4"
{cli} edit <task> [--title T] [--due D] [--note N]
{cli} rm <task>
{cli} move <task> top|bottom|up|down|N   # seulement si l'ordre des tâches est « Manuel »
{cli} step add <task> "Nom de l'étape" --hours 2 [--at N]
{cli} step edit <task> <n> [--title T] [--hours H]
{cli} step rm <task> <n>
{cli} done <task> [<n>...]     # sans numéro : l'étape en cours
{cli} undo <task> <n>...
{cli} complete <task>          # termine toute la tâche → elle quitte le panneau pour les tâches terminées
{cli} archived                 # tâches terminées, les plus récentes d'abord
{cli} restore <archived>       # remet une tâche terminée en haut du panneau (numéro d'après archived)
{cli} help                     # toutes les commandes
```

Par défaut, le panneau se trie tout seul « Par échéance » (tâches en retard → échéances les plus proches ; à date égale, la plus urgente d'abord). Ajouter une tâche ou changer une échéance modifie donc les numéros : avant d'enchaîner une autre commande, revérifie-les avec `list --json`. `move` ne fonctionne que si l'ordre des tâches est « Manuel » dans les réglages ; si on te demande `move` alors que l'ordre est « Par échéance », signale qu'il faut changer ce réglage.

Si l'utilisateur dit avoir fini toute la tâche (« j'ai fini cette tâche »), utilise `complete` ; s'il a fini une seule étape, utilise `done`. Les tâches terminées n'apparaissent plus dans `list`, seulement dans `archived`.

Les dates acceptent `YYYY-MM-DD`, `today`, `tomorrow`, `+N` (dans N jours) ou un jour de la semaine (`fri` = vendredi prochain). Convertis les expressions vagues comme « fin du mois » en `YYYY-MM-DD` à partir d'aujourd'hui, et indique dans ta réponse la date retenue.

## Découper une nouvelle tâche en étapes

Les étapes sont facultatives. Si l'utilisateur veut une tâche sans étapes, crée-la sans `--step` (l'urgence dépend alors uniquement de l'échéance). Pour ajouter des étapes, découpe toi-même et passe-les avec `--step "titre=heures"`.

- De 3 à 7 étapes, dans l'ordre réel de réalisation.
- Un titre court, sous forme nominale, qui dit ce que l'étape permet de terminer.
- Des heures de travail concentré réel, par pas de 0,5. Pas de réunions ni d'attente de relecture.
- Si l'utilisateur a donné des étapes ou des durées, reprends-les telles quelles.

S'il manque l'échéance, demande-la une fois avant de créer la tâche. Remplis la description et les étapes de façon raisonnable et crée la tâche sans attendre.

## Ensuite

Résume brièvement la sortie de la CLI (les étapes de la tâche et son rythme). Si `urgency` vaut critical, précise combien d'heures par jour sont nécessaires.

## Attention

- `rm` est irréversible. Ne l'exécute que si l'utilisateur a clairement demandé de supprimer cette tâche, après avoir vérifié son titre.
- Pour terminer plusieurs étapes, vérifie d'abord les numéros avec `list --json`.
- Si la commande est introuvable, demande à l'utilisateur de vérifier que TaskPanel est installé.
