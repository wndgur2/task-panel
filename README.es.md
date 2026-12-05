<p align="center"><a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.zh-Hant.md">繁體中文</a> · <b>Español</b> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a></p>

# TaskPanel

Un panel de tareas para macOS que flota en la esquina superior derecha de la pantalla. Mantiene siempre a la vista el **paso actual · D-day · urgencia** de tus tareas grandes en curso, para que sepas de un vistazo qué tienes que terminar.

<p align="center">
  <img src="site/img/panel.png" width="232" alt="El panel de TaskPanel">
  &nbsp;&nbsp;
  <img src="site/img/editor.png" width="460" alt="Ventana para editar una tarea">
</p>

**Sitio web:** https://wndgur2.github.io/task-panel/es/

## Funciones

- **Panel flotante**: siempre encima de las demás ventanas; normalmente semitransparente, se vuelve nítido al pasar el puntero. Arrástralo a donde quieras y, si lo cierras, reábrelo llevando el puntero a la esquina superior derecha de la pantalla.
- **Tareas y pasos**: cada tarea tiene pasos con un tiempo estimado. Los pasos son opcionales; en las tareas sin pasos, la urgencia se basa solo en la fecha límite.
- **Urgencia**: horas de pasos restantes ÷ días hábiles hasta la fecha límite. Por defecto, hasta 2 h por día es verde, hasta 4 h amarillo, y más que eso o con el plazo vencido rojo. Puedes cambiar los criterios en Ajustes → General.
- **Orden por D-day**: por defecto el panel se ordena solo, con las tareas vencidas y las de fecha límite más próxima arriba. Si cambias Ajustes → General → Orden de tareas a “Manual”, puedes ordenarlas con el menú del clic derecho y con `taskpanel move`.
- **Completar y archivar**: al pasar el puntero sobre un paso o una tarea aparece el botón “Hecho”. Las tareas completadas se reúnen en la pestaña Ajustes → Completadas, donde puedes reabrirlas o eliminarlas.
- **Borradores con IA y autocompletado (opcional)**: con una clave de API de OpenAI, TaskPanel crea borradores de pasos a partir del nombre de la tarea y sugiere texto en gris al escribir el título y la descripción (Tab para aceptar).
- **8 idiomas**: 한국어, English, 日本語, 简体中文, 繁體中文, Español, Français, Deutsch. Por defecto sigue el idioma de macOS; cámbialo en Ajustes → General → Idioma (se aplica al instante). La CLI sigue el idioma de la app y lo puedes cambiar con `--lang <code>`.
- **CLI**: el binario de la app es también la CLI `taskpanel`. Lo que cambies con la CLI aparece en el panel abierto en menos de un segundo.
- **Barra de menús y Ajustes**: desde el icono de la barra de menús abres Nueva tarea, Mostrar/Ocultar panel, Ajustes (⌘,), Ayuda y Acerca de TaskPanel. También puedes abrir Ajustes con el engranaje de debajo del panel. En Ajustes están el idioma, abrir al iniciar sesión, el icono de la barra de menús, reabrir desde la esquina, la opacidad del panel, los criterios de urgencia, el atajo global, la clave de OpenAI y la copia de la skill para agentes (SKILL.md).

## Teclado

| Tecla | Acción |
|---|---|
| **⌥⌘T** (global, se puede cambiar en Ajustes) | Abre el panel y le da el foco del teclado. Presiónala otra vez para volver a la app anterior |
| Tab, ↓ / Shift-Tab, ↑ | Recorre tarea → pasos de esa tarea → tarea siguiente |
| Return | Edita la tarea con el foco (en un paso, pone el foco en el nombre de ese paso) |
| ⌘Return | Completa la tarea o el paso con el foco |
| ⌘N | Nueva tarea |
| Esc | Vuelve a la app anterior |
| ⌘W | Cierra el panel |
| ⌘Z / ⌘⇧Z | Deshacer / Rehacer (completar, eliminar, ordenar, editar; también en la ventana de Ajustes. Justo después de una acción con el puntero, usa “Deshacer” en el menú del clic derecho) |

<img src="site/img/keyboard.png" width="232" alt="Foco del teclado en el panel">

En la ventana de tarea, Tab recorre Nombre → Fecha límite → Descripción → Botones. En la fecha límite, ←→ (un día), ↑↓ (una semana), ⇧←→ (un mes) y T (hoy) cambian la fecha. ⌘Return guarda.

## Instalación

Requisitos: macOS 15 o posterior, Apple Silicon.

### Desde una versión publicada

1. Descarga `TaskPanel-v*.zip` desde [Releases](https://github.com/wndgur2/task-panel/releases) y descomprímelo.
2. Mueve `TaskPanel.app` a `~/Applications` (o a `/Applications`).
3. La app tiene una firma ad hoc y no está notarizada, así que macOS la bloquea la primera vez. Quita la marca de cuarentena una sola vez:

   ```bash
   xattr -dr com.apple.quarantine ~/Applications/TaskPanel.app
   ```

4. Abre la app. Solo aparece el panel, sin icono en el Dock.

Para usar también la CLI, enlaza el binario en tu PATH:

```bash
ln -sf ~/Applications/TaskPanel.app/Contents/MacOS/TaskPanel ~/bin/taskpanel
```

### Compilar desde el código fuente

No necesitas Xcode: basta con `swiftc` de las Command Line Tools.

```bash
./build.sh            # compila ./TaskPanel.app
./build.sh install    # compila → copia a ~/Applications → reinicia → enlaza ~/bin/taskpanel
```

## CLI

```bash
taskpanel list                                     # tareas, pasos y ritmo
taskpanel add "Actualizar la documentación de la API" --due fri --step "Actualizar el código de ejemplo=2" --step "Incorporar comentarios=1"
taskpanel done 1                                   # completa el paso actual de la tarea 1
taskpanel complete 1                               # completa la tarea 1 (la archiva)
taskpanel help                                     # todos los comandos
```

Con `--json` la salida es legible por máquina. Las fechas aceptan `YYYY-MM-DD`, `today`, `tomorrow`, `+N` o un día de la semana (`fri`).

## Datos

Todos los datos están en tu Mac: `~/Library/Application Support/TaskPanel/`

- `items.json`: las tareas del panel
- `archive.json`: las tareas completadas
- `config.json`: la clave de API de OpenAI y el modelo (permisos 0600). Se configura en icono de la barra de menús → Ajustes… → IA.

Si defines `TASKPANEL_DATA_DIR`, se usa otra carpeta (para pruebas).
