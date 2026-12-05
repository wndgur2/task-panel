---
name: task-panel
description: Úsalo para consultar, crear, editar o completar las tareas y los pasos de TaskPanel del usuario (el panel flotante de tareas de la esquina superior derecha de la pantalla). Lo que cambies con la CLI `taskpanel` aparece en el panel abierto en menos de un segundo. Úsalo cuando el usuario diga cosas como "añade una tarea", "agrega una tarea", "apunta esto en TaskPanel", "divide esto en pasos", "marca este paso como hecho", "termina esta tarea", "cómo voy con mis tareas", "cambia la fecha límite", "task panel".
---

# TaskPanel

TaskPanel es un panel flotante de macOS que divide tareas grandes en pasos y muestra el ritmo hasta la fecha límite (horas necesarias por día) y la urgencia. La CLI es `{cli}` y usa los mismos datos que la app (`items.json`). La app en ejecución lee los cambios en menos de un segundo, así que no hace falta reiniciarla.

## Lee primero el estado actual

Antes de cambiar nada, lee la lista en JSON para confirmar números, títulos y números de paso.

```bash
{cli} list --json
```

`n` es la posición en el panel (1 = arriba), `currentStep` es el número del paso en curso, `urgency` es relaxed/tight/critical/finished y `hoursPerDay` son las horas necesarias por día hábil hasta la fecha límite. Con los criterios actuales: hasta {relaxed} por día es relaxed, hasta {tight} es tight, y más que eso o con el plazo vencido es critical.

## Comandos

`<task>` se indica con el número en la lista, un prefijo del id de 4 caracteres o más, o parte del título. Si el título coincide con varias tareas, la CLI muestra las candidatas y falla; vuelve a indicarla por número. Todos los comandos aceptan `--json`.

```bash
{cli} add "Nombre de la tarea" --due 2026-12-15 --note "Descripción" --step "Primer paso=3" --step "Segundo paso=4"
{cli} edit <task> [--title T] [--due D] [--note N]
{cli} rm <task>
{cli} move <task> top|bottom|up|down|N   # solo si el orden de tareas es "Manual"
{cli} step add <task> "Nombre del paso" --hours 2 [--at N]
{cli} step edit <task> <n> [--title T] [--hours H]
{cli} step rm <task> <n>
{cli} done <task> [<n>...]     # sin número: el paso actual
{cli} undo <task> <n>...
{cli} complete <task>          # completa toda la tarea → sale del panel y pasa a tareas completadas
{cli} archived                 # tareas completadas, las más recientes primero
{cli} restore <archived>       # devuelve una tarea completada al principio del panel (número según archived)
{cli} help                     # todos los comandos
```

Por defecto el panel se ordena solo "Por D-day" (primero las tareas vencidas, luego por fecha límite más próxima y, el mismo día, la más urgente primero). Por eso, al añadir una tarea o cambiar una fecha límite, los números de la lista cambian: antes del siguiente comando, vuelve a confirmar los números con `list --json`. `move` solo funciona si en Ajustes el orden de tareas es "Manual"; si te piden `move` con el orden "Por D-day", avisa de que hay que cambiar ese ajuste.

Si el usuario dice que terminó toda la tarea ("ya acabé esa tarea"), usa `complete`; si terminó un solo paso, usa `done`. Las tareas completadas no salen en `list`, solo en `archived`.

Las fechas aceptan `YYYY-MM-DD`, `today`, `tomorrow`, `+N` (dentro de N días) o un día de la semana (`fri` = el próximo viernes). Las expresiones vagas como "a fin de mes" conviértelas tú a `YYYY-MM-DD` a partir de hoy y di en la respuesta qué fecha elegiste.

## Dividir una tarea nueva en pasos

Los pasos son opcionales. Si te piden crearla sin pasos, créala sin `--step` (la urgencia se basa solo en la fecha límite). Si añades pasos, divídelos tú y pásalos con `--step "título=horas"`.

- De 3 a 7 pasos, en el orden real de trabajo.
- Títulos cortos que digan qué se termina en cada paso.
- Horas de trabajo concentrado real, en múltiplos de 0.5. No cuentes reuniones ni esperas de revisión.
- Si el usuario indicó pasos u horas, úsalos tal cual.

Si falta la fecha límite, pregúntala una vez antes de crear la tarea. Completa la descripción y los pasos con criterio y créala directamente.

## Después

Resume en pocas palabras la salida de la CLI (los pasos y el ritmo de esa tarea). Si `urgency` es critical, indica cuántas horas por día hacen falta.

## Precauciones

- `rm` no se puede deshacer. Úsalo solo cuando el usuario pida claramente eliminar esa tarea, y confirma antes el título.
- Al completar varios pasos, confirma también los números con `list --json` primero.
- Si no se encuentra el comando, pide al usuario que compruebe que TaskPanel está instalado.
