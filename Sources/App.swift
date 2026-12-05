import AppKit
import Carbon.HIToolbox
import SwiftUI

@main
struct TaskPanelMain {
    @MainActor
    static func main() {
        // build.sh: `TaskPanel __iconset <dir>` writes the icon's PNGs for iconutil.
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "__iconset" {
            do { try AppIcon.writeIconset(to: args[2]) } catch { fputs("iconset: \(error)\n", stderr); exit(1) }
            return
        }
        if CLI.run() { return }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// Borderless and key only while ⌥⌘T has handed it the keyboard, so clicking it doesn't
/// steal focus from the app you're working in. Pressing anywhere and moving a few points
/// drags the whole panel — rows included — while a press without movement stays a
/// normal click for SwiftUI.
final class FloatingPanel: NSPanel {
    var acceptsKeyboard = false
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    private var pressed: NSEvent?
    private var movingWindow = false

    /// The panel is following a drag. The window server moves it, so the mouse-up may
    /// never reach this window; the held button says when the drag is over.
    var isDraggingWindow: Bool { movingWindow && NSEvent.pressedMouseButtons & 1 != 0 }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            pressed = event
            movingWindow = false
        case .leftMouseDragged:
            if movingWindow { return }
            if let pressed, hypot(event.locationInWindow.x - pressed.locationInWindow.x,
                                  event.locationInWindow.y - pressed.locationInWindow.y) > 3 {
                movingWindow = true
                cancelPress(like: event)
                performDrag(with: event)
                return
            }
        case .leftMouseUp:
            pressed = nil
            if movingWindow {
                movingWindow = false
                return
            }
        default:
            break
        }
        super.sendEvent(event)
    }

    /// Ends SwiftUI's press far outside every view, so the tap or button under the
    /// pointer doesn't fire when the drag finishes.
    private func cancelPress(like event: NSEvent) {
        guard let up = NSEvent.mouseEvent(
            with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000),
            modifierFlags: event.modifierFlags, timestamp: event.timestamp,
            windowNumber: windowNumber, context: nil, eventNumber: event.eventNumber,
            clickCount: 1, pressure: 0) else { return }
        super.sendEvent(up)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let store = Store()
    private let state = PanelState()
    private var panel: FloatingPanel!
    private var contentSize = CGSize(width: PanelMetrics.width, height: 40)
    private var panelShown = true
    private var poller: Timer?
    private var clock: Timer?
    private var editorWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var preferences: PreferencesModel?
    private var statusItem: NSStatusItem?
    private var shortcut: Shortcut? = ShortcutStore.load()
    private var hotCornerEnabled = AppPrefs.hotCorner
    private let debug = DebugOptions()
    private let launchedAt = Date()
    private var hotKey: HotKey?
    private var keyMonitor: Any?
    /// The app that had the keyboard before ⌥⌘T, given it back on Esc.
    private var previousApp: NSRunningApplication?
    /// Set by ⌘N in keyboard mode: when the editor closes, the keyboard comes back to the
    /// panel, on `resumeCursor` (the new task after a save, else where it was).
    private var resumeKeyboard = false
    private var resumeCursor: KeyCursor?
    /// When the pointer left the panel while it was hovered; hover ends `hoverGrace` later.
    private var hoverLeftAt: Date?
    /// The settings window is recording a new global shortcut (Esc cancels it there).
    private var recordingShortcut = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.applicationIconImage = AppIcon.image
        buildMenu()
        buildStatusItem()
        buildPanel()
        startTimers()
        startKeyboard()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(languageChanged), name: L10n.didChange, object: nil)
        applyDebugOptions()
    }

    // MARK: Panel

    private func buildPanel() {
        let actions = PanelActions(
            add: { [weak self] in self?.openEditor(nil) },
            edit: { [weak self] item in self?.openEditor(item) },
            close: { [weak self] in self?.hidePanel() },
            settings: { [weak self] in self?.openSettings() },
            help: { [weak self] in self?.openSettings(tab: .help) },
            archive: { [weak self] in self?.openSettings(tab: .archive) },
            quit: { NSApp.terminate(nil) },
            resize: { [weak self] size in
                // The window never resizes with its content (that made it twitch);
                // only the clickable area follows the content.
                self?.contentSize = size
            },
            undo: { [weak self] in self?.undoTasks(redo: false) },
            redo: { [weak self] in self?.undoTasks(redo: true) })
        let hosting = NSHostingView(rootView: PanelView(store: store, state: state, actions: actions))
        hosting.sizingOptions = []

        panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 40),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = true
        panel.isMovableByWindowBackground = false
        panel.delegate = self
        panel.contentView = hosting
        layoutPanel()
        panel.orderFrontRegardless()
    }

    private var homeScreen: NSScreen? { NSScreen.screens.first }

    // The panel is pinned by its top-right corner and its window reaches down to the
    // bottom of that screen, so content grows and shrinks inside a window that never
    // changes size. The corner is saved after each move.
    private static let anchorKey = "panelTopRight"
    private var settleWork: DispatchWorkItem?

    private var anchorAndScreen: (NSPoint, NSRect)? {
        if let saved = AppPaths.defaults.array(forKey: Self.anchorKey) as? [Double], saved.count == 2 {
            let point = NSPoint(x: saved[0], y: saved[1])
            if let screen = NSScreen.screens.first(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(NSPoint(x: point.x - 1, y: point.y - 1)) }) {
                let visible = screen.visibleFrame
                let clamped = NSPoint(
                    x: min(max(point.x, visible.minX + PanelMetrics.width), visible.maxX),
                    y: min(max(point.y, visible.minY + 120), visible.maxY))
                return (clamped, visible)
            }
        }
        guard let visible = homeScreen?.visibleFrame else { return nil }
        return (NSPoint(x: visible.maxX - PanelMetrics.margin, y: visible.maxY - PanelMetrics.margin), visible)
    }

    private func layoutPanel() {
        guard let panel, let (top, visible) = anchorAndScreen else { return }
        let frame = NSRect(x: top.x - PanelMetrics.width, y: visible.minY,
                           width: PanelMetrics.width, height: top.y - visible.minY)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// The part of the window the content actually covers, in screen coordinates.
    private var contentFrame: NSRect {
        let height = ceil(contentSize.height)
        return NSRect(x: panel.frame.minX, y: panel.frame.maxY - height, width: panel.frame.width, height: height)
    }

    @objc private func screensChanged() { layoutPanel() }

    private func hidePanel() {
        panelShown = false
        state.hovering = false
        hoverLeftAt = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                if !self.panelShown { self.panel.orderOut(nil) }
            }
        }
    }

    private func showPanel() {
        panelShown = true
        layoutPanel()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 1
        }
    }

    /// Polling the pointer needs no Accessibility or Input Monitoring permission and
    /// works while this app is inactive, which tracking areas in a non-key panel don't.
    private func startTimers() {
        let poller = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(poller, forMode: .common)
        self.poller = poller

        let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let store = self?.store else { return }
                store.reloadIfChanged()
                if !Calendar.current.isDate(store.now, inSameDayAs: Date()) { store.now = Date() }
            }
        }
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
    }

    private func poll() {
        let point = NSEvent.mouseLocation
        if panelShown {
            // While dragging, the window trails the mouse, so the pointer's place in the
            // panel jitters; tracking it flipped hover and focus between rows and made the
            // drag stutter. Everything holds still until the button is released.
            if panel.isDraggingWindow { return }
            let content = contentFrame
            // Clicks fall through the transparent part of the tall window.
            let overContent = content.contains(point)
            if debug.snapshotDir == nil, panel.ignoresMouseEvents == overContent { panel.ignoresMouseEvents = !overContent }

            let slop = PanelMetrics.hoverSlop
            let inside = debug.forceHover || state.keyboardActive || content.insetBy(dx: -slop, dy: -slop).contains(point)
            // Hover starts at once but ends only after the pointer has stayed out for a
            // moment, so slipping just past the edge doesn't collapse the rows under it.
            if inside { hoverLeftAt = nil } else if state.hovering, hoverLeftAt == nil { hoverLeftAt = Date() }
            let hovering = inside || (hoverLeftAt.map { Date().timeIntervalSince($0) < PanelMetrics.hoverGrace } ?? false)
            if hovering != state.hovering {
                withAnimation(.snappy(duration: 0.22)) { state.hovering = hovering }
                if debug.logHover { print("hover", hovering, String(format: "%.2f", Date().timeIntervalSince(launchedAt))); fflush(stdout) }
            }
            if !hovering { hoverLeftAt = nil }
            // SwiftUI global space for the hosting view: origin top-left of the window.
            var pointer: CGPoint?
            if overContent {
                let local = panel.convertPoint(fromScreen: point)
                pointer = CGPoint(x: local.x, y: panel.frame.height - local.y)
            }
            // Applied a moment after launch, like a real pointer arriving after the panel opened.
            if let forced = debug.pointer, Date().timeIntervalSince(launchedAt) > 0.8 { pointer = forced }
            if pointer != state.pointer { state.pointer = pointer }
        } else if hotCornerEnabled, let screen = homeScreen {
            let frame = screen.frame
            if point.x >= frame.maxX - 2 && point.y >= frame.maxY - 2 { showPanel() }
        }
    }

    // MARK: Keyboard (⌥⌘T)

    private func startKeyboard() {
        if !registerHotKey() { NSLog("TaskPanel: could not register \(shortcut?.display ?? "")") }
        // A local monitor sees keys before the menu's key equivalents (⌘W) and before
        // SwiftUI's own Tab handling.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            nonisolated(unsafe) let event = event
            return MainActor.assumeIsolated {
                guard let self else { return event }
                // Esc closes the settings window from anywhere in it (SwiftUI's exit command
                // only fires when a control has focus), except while recording a shortcut,
                // where Esc cancels the recording.
                if let settings = self.settingsWindow, event.window === settings, !self.recordingShortcut,
                   Int(event.keyCode) == kVK_Escape,
                   event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                    settings.close()
                    return nil
                }
                guard self.state.keyboardActive, event.window === self.panel else { return event }
                return self.handlePanelKey(event) ? nil : event
            }
        }
    }

    /// (Re)registers the saved global shortcut; false if the system refused it.
    @discardableResult
    private func registerHotKey() -> Bool {
        hotKey?.unregister()
        hotKey = nil
        guard let shortcut else { return true }
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            self?.toggleKeyboard()
        }
        return hotKey != nil
    }

    /// From the settings window. Returns why the shortcut wasn't taken, or nil.
    private func applyShortcut(_ new: Shortcut?) -> String? {
        if let problem = new?.problem { return problem }
        let old = shortcut
        shortcut = new
        if registerHotKey() {
            ShortcutStore.save(new)
            return nil
        }
        shortcut = old
        registerHotKey()
        return L("macOS가 이 조합을 받지 않았어요. 다른 조합을 골라 주세요.")
    }

    /// The global shortcut is off while the settings window records a new one.
    private func setRecordingShortcut(_ recording: Bool) {
        recordingShortcut = recording
        if recording {
            hotKey?.unregister()
            hotKey = nil
        } else {
            registerHotKey()
        }
    }

    /// The global shortcut: opens the panel if needed and gives it the keyboard; pressed again, gives it back.
    private func toggleKeyboard() {
        if state.keyboardActive {
            endKeyboard(restoreFocus: true)
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
        // Start on the open task if there is one, else the top task.
        let start = store.items.first { $0.id == state.expanded } ?? store.items.first
        enterKeyboard(cursor: start.map { .task($0.id) })
    }

    private func enterKeyboard(cursor: KeyCursor?) {
        if !panelShown { showPanel() }
        panel.acceptsKeyboard = true
        state.keyboardActive = true
        withAnimation(.snappy(duration: 0.22)) { state.hovering = true }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        setCursor(cursor)
    }

    private func endKeyboard(restoreFocus: Bool) {
        guard state.keyboardActive else { return }
        state.keyboardActive = false
        state.cursor = nil
        state.cursorByPointer = false
        panel.acceptsKeyboard = false
        if restoreFocus {
            if let previousApp, !previousApp.isTerminated { previousApp.activate() } else { NSApp.deactivate() }
        }
        // Kept while the editor is open, so Esc after it still returns to that app.
        if !resumeKeyboard { previousApp = nil }
    }

    /// Tab / ↓ and Shift-Tab / ↑: task → its steps → next task.
    /// Return: edit what's focused. ⌘Return: complete it. ⌘N: new task. Esc: back. ⌘W: close.
    private func handlePanelKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command)
        switch Int(event.keyCode) {
        case kVK_Escape:
            endKeyboard(restoreFocus: true)
        case kVK_Tab:
            moveCursor(by: flags.contains(.shift) ? -1 : 1)
        case kVK_DownArrow:
            moveCursor(by: 1)
        case kVK_UpArrow:
            moveCursor(by: -1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if command { completeCursor() } else { editCursor() }
        case kVK_ANSI_N where command:
            // The editor takes the key window, which ends keyboard mode until it closes.
            resumeKeyboard = true
            resumeCursor = state.cursor
            openEditor(nil)
        case kVK_ANSI_W where command:
            endKeyboard(restoreFocus: true)
            hidePanel()
        case kVK_ANSI_Z where command:
            undoTasks(redo: flags.contains(.shift))
        default:
            return false
        }
        return true
    }

    private var cursorStops: [KeyCursor] {
        store.items.flatMap { item in
            [KeyCursor.task(item.id)] + item.steps.map { KeyCursor.step(task: item.id, step: $0.id) }
        }
    }

    private func setCursor(_ cursor: KeyCursor?) {
        state.cursor = cursor
        state.cursorByPointer = false
        if let cursor, state.expanded != cursor.taskID {
            withAnimation(.snappy(duration: 0.22)) { state.expanded = cursor.taskID }
        }
    }

    private func moveCursor(by delta: Int) {
        let stops = cursorStops
        guard !stops.isEmpty else { return }
        guard let cursor = state.cursor, let i = stops.firstIndex(of: cursor) else {
            setCursor(stops.first)
            return
        }
        setCursor(stops[(i + delta + stops.count) % stops.count])
    }

    /// Opens the focused task's editor (on the focused step's name, for a step). The
    /// keyboard comes back to the same place when the editor closes.
    private func editCursor() {
        guard let cursor = state.cursor, let item = store.items.first(where: { $0.id == cursor.taskID }) else {
            NSSound.beep()
            return
        }
        resumeKeyboard = true
        resumeCursor = cursor
        var focusStep: UUID?
        if case .step(_, let stepID) = cursor { focusStep = stepID }
        openEditor(item, focusStep: focusStep)
    }

    private func completeCursor() {
        switch state.cursor {
        case .task(let id)?:
            guard let i = store.items.firstIndex(where: { $0.id == id }) else { return }
            withAnimation(.snappy(duration: 0.22)) { store.complete(id) }
            // The keyboard lands on the task that moved up into its place.
            let items = store.items
            setCursor(items.isEmpty ? nil : .task(items[min(i, items.count - 1)].id))
        case .step(let taskID, let stepID)?:
            guard let step = store.items.first(where: { $0.id == taskID })?.steps.first(where: { $0.id == stepID }) else { return }
            // Reopening a step stays a mouse action.
            if step.done { NSSound.beep(); return }
            store.setDone(taskID, step: stepID, true)
        case nil:
            NSSound.beep()
        }
    }

    // MARK: Windows

    @discardableResult
    private func openEditor(_ item: WorkItem?, focusStep: UUID? = nil) -> EditorModel {
        editorWindow?.close()
        let model = EditorModel(item: item, now: store.now,
                                context: CompletionContext.make(from: store.items, excluding: item?.id))
        model.initialFocusStep = focusStep
        let view = EditorView(
            model: model,
            now: store.now,
            onSave: { [weak self] saved in
                // A new task gets the keyboard; an edited one keeps it where it was.
                if self?.resumeKeyboard == true, self?.store.items.contains(where: { $0.id == saved.id }) == false {
                    self?.resumeCursor = .task(saved.id)
                }
                self?.store.upsert(saved)
                self?.editorWindow?.close()
            },
            onDelete: { [weak self] in
                guard let self, let id = model.id else { return }
                if self.state.expanded == id { self.state.expanded = nil }
                self.store.delete(id)
                self.editorWindow?.close()
            },
            onCancel: { [weak self] in self?.editorWindow?.close() },
            onGenerate: { [weak self] in self?.generate(model) },
            onOpenSettings: { [weak self] in self?.openSettings(tab: .ai) })
        let window = makeWindow(title: item == nil ? L("새 작업") : L("작업 수정"), content: view)
        editorWindow = window
        present(window)
        return model
    }

    private func generate(_ model: EditorModel) {
        let title = model.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            model.needsKey = false
            model.error = L("작업 이름을 입력하세요.")
            return
        }
        let config = ConfigStore.load()
        guard !config.apiKey.isEmpty else {
            model.needsKey = true
            model.error = DraftError.missingKey.errorDescription
            return
        }
        model.error = nil
        model.needsKey = false
        model.generating = true
        let note = model.note, due = model.due, now = store.now
        Task {
            do {
                let steps = try await OpenAI.draftSteps(title: title, note: note, due: due, now: now, config: config)
                model.steps = steps.map { Step(title: $0.title, hours: $0.hours) }
            } catch {
                model.error = error.localizedDescription
            }
            model.generating = false
        }
    }

    private func openSettings(tab: PreferencesModel.Tab = .general) {
        store.reloadIfChanged()
        if let settingsWindow, let preferences {
            preferences.tab = tab
            present(settingsWindow)
            return
        }
        let model = PreferencesModel(
            tab: tab, shortcut: shortcut,
            onMenuBarIconChange: { [weak self] visible in self?.statusItem?.isVisible = visible },
            onHotCornerChange: { [weak self] on in self?.hotCornerEnabled = on },
            onUrgencyChange: { [weak self] rule in self?.store.urgencyRule = rule },
            onTaskOrderChange: { [weak self] order in
                withAnimation(.snappy(duration: 0.22)) { self?.store.order = order }
            },
            applyShortcut: { [weak self] new in self?.applyShortcut(new) },
            setRecording: { [weak self] recording in self?.setRecordingShortcut(recording) })
        preferences = model
        let view = PreferencesView(model: model, store: store, onClose: { [weak self] in self?.settingsWindow?.close() })
        let window = makeWindow(title: L("설정"), content: view)
        settingsWindow = window
        present(window)
    }

    private func showAbout() {
        let credits = NSMutableAttributedString()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style,
        ]
        credits.append(NSAttributedString(string: L("진행 중인 작업의 현재 단계·D-day·긴급도를 늘 보이게.") + "\n", attributes: base))
        credits.append(NSAttributedString(string: L("웹페이지"), attributes: base.merging([.link: AppPrefs.website]) { $1 }))
        credits.append(NSAttributedString(string: "  ·  ", attributes: base))
        credits.append(NSAttributedString(string: "GitHub", attributes: base.merging([.link: AppPrefs.repository]) { $1 }))
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationIcon: AppIcon.image,
            .applicationName: "TaskPanel",
            .applicationVersion: AppPrefs.version,
            .version: "",
            .credits: credits,
        ])
    }

    // MARK: Menu bar

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = AppIcon.menuBarImage
        item.button?.toolTip = "TaskPanel"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        item.isVisible = AppPrefs.showsMenuBarIcon
        statusItem = item
    }

    /// Rebuilt on every open, so titles follow the panel and the current shortcut.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusItem?.menu else { return }
        menu.removeAllItems()
        func add(_ title: String, _ symbol: String, _ action: Selector, key: String = "") {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        // Clicking the menu bar icon doesn't take the keyboard either, so the last
        // change can be undone from here too.
        if let title = store.undoTitle { add(title, "arrow.uturn.backward", #selector(menuUndoTasks)) }
        if let title = store.redoTitle { add(title, "arrow.uturn.forward", #selector(menuRedoTasks)) }
        if store.undoTitle != nil || store.redoTitle != nil { menu.addItem(.separator()) }
        add(L("새 작업…"), "plus", #selector(menuNewTask))
        add(panelShown ? L("패널 숨기기") : L("패널 보이기"), panelShown ? "eye.slash" : "eye", #selector(menuTogglePanel))
        add(L("키보드로 다루기"), "keyboard", #selector(menuKeyboard))
        if let shortcut, let keyItem = menu.items.last {
            // Shown for reference, right-aligned like a key equivalent; the global shortcut does the work.
            let style = NSMutableParagraphStyle()
            style.tabStops = [NSTextTab(textAlignment: .right, location: 190)]
            let title = NSMutableAttributedString(string: L("키보드로 다루기") + "\t", attributes: [
                .font: NSFont.menuFont(ofSize: 0), .paragraphStyle: style,
            ])
            title.append(NSAttributedString(string: shortcut.display, attributes: [
                .font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.tertiaryLabelColor, .paragraphStyle: style,
            ]))
            keyItem.attributedTitle = title
        }
        add(L("완료한 작업…"), "archivebox", #selector(menuArchive))
        menu.addItem(.separator())
        add(L("설정…"), "gearshape", #selector(openSettingsAction), key: ",")
        add(L("도움말"), "questionmark.circle", #selector(menuHelp))
        add(L("TaskPanel 정보"), "info.circle", #selector(menuAbout))
        menu.addItem(.separator())
        add(L("TaskPanel 종료"), "power", #selector(NSApplication.terminate(_:)), key: "q")
        menu.items.last?.target = NSApp
    }

    @objc private func menuNewTask() { openEditor(nil) }
    @objc private func menuTogglePanel() { panelShown ? hidePanel() : showPanel() }
    @objc private func menuKeyboard() { if !state.keyboardActive { toggleKeyboard() } }
    @objc private func menuArchive() { openSettings(tab: .archive) }
    @objc private func menuHelp() { openSettings(tab: .help) }
    @objc private func menuAbout() { showAbout() }

    /// Titled for a real key window, shadow and rounded corners, but with the title bar
    /// and traffic lights hidden so the translucent SwiftUI sheet fills the whole window.
    private func makeWindow<V: View>(title: String, content: V) -> NSWindow {
        let host = NSHostingController(rootView: content)
        host.sizingOptions = .preferredContentSize
        host.safeAreaRegions = []
        let window = NSWindow(contentViewController: host)
        window.title = title
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        // Stay on screen when another app takes focus; there's no Dock icon to bring it back.
        window.level = .floating
        window.hidesOnDeactivate = false
        window.delegate = self
        return window
    }

    /// Sheet windows keep their center point: they open in the middle of the screen
    /// under the pointer and grow evenly up and down as steps are added.
    private var sheetCenters: [ObjectIdentifier: NSPoint] = [:]

    private func present(_ window: NSWindow) {
        if sheetCenters[ObjectIdentifier(window)] == nil {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let visible = screen?.visibleFrame {
                let center = NSPoint(x: visible.midX, y: visible.midY)
                sheetCenters[ObjectIdentifier(window)] = center
                recenter(window, on: center)
            }
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func recenter(_ window: NSWindow, on center: NSPoint) {
        let size = window.frame.size
        let origin = NSPoint(x: (center.x - size.width / 2).rounded(), y: (center.y - size.height / 2).rounded())
        if window.frame.origin != origin { window.setFrameOrigin(origin) }
    }

    func windowDidResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window !== panel,
              let center = sheetCenters[ObjectIdentifier(window)] else { return }
        recenter(window, on: center)
    }

    func windowDidMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === panel {
            AppPaths.defaults.set([Double(panel.frame.maxX), Double(panel.frame.maxY)], forKey: Self.anchorKey)
            // Once a drag settles, stretch the window back down to the screen's bottom.
            settleWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.layoutPanel() }
            settleWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        } else if sheetCenters[ObjectIdentifier(window)] != nil {
            sheetCenters[ObjectIdentifier(window)] = NSPoint(x: window.frame.midX, y: window.frame.midY)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        // Clicking another app or opening a sheet ends keyboard mode; that app keeps focus.
        if (notification.object as? NSWindow) === panel, state.keyboardActive { endKeyboard(restoreFocus: false) }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        sheetCenters[ObjectIdentifier(window)] = nil
        if window === editorWindow {
            editorWindow = nil
            if resumeKeyboard {
                resumeKeyboard = false
                // After the window has finished closing, so the panel can take the key.
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    // The step may have been deleted in the editor, or the whole task.
                    let stops = self.cursorStops
                    let cursor = self.resumeCursor.flatMap { c in
                        stops.contains(c) ? c : stops.first { $0 == .task(c.taskID) }
                    }
                    self.enterKeyboard(cursor: cursor ?? stops.first)
                }
                return
            }
        }
        if window === settingsWindow {
            settingsWindow = nil
            preferences = nil
        }
        if editorWindow == nil && settingsWindow == nil { NSApp.deactivate() }
    }

    @objc private func openSettingsAction() { openSettings() }

    // MARK: Undo

    /// ⌘Z: text undo while typing in a field (the editor, the API key), else the last
    /// change to tasks. Sent here directly: AppKit's own undo: route doesn't reach a
    /// window of this accessory app, so nothing would happen.
    @objc private func undoAction(_ sender: Any?) { menuUndo(redo: false) }
    @objc private func redoAction(_ sender: Any?) { menuUndo(redo: true) }

    private func menuUndo(redo: Bool) {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView, let manager = text.undoManager,
           redo ? manager.canRedo : manager.canUndo {
            redo ? manager.redo() : manager.undo()
            return
        }
        // Task history only where tasks are shown: the panel and settings (archive).
        guard let window = NSApp.keyWindow, window === panel || window === settingsWindow else { return }
        undoTasks(redo: redo)
    }

    @objc private func menuUndoTasks() { undoTasks(redo: false) }
    @objc private func menuRedoTasks() { undoTasks(redo: true) }

    /// Steps the task history (keyboard mode, the panel's and the menu bar's menus).
    private func undoTasks(redo: Bool) {
        if !(redo ? store.redo() : store.undo()) { NSSound.beep() }
        if let cursor = state.cursor, !cursorStops.contains(cursor) {
            setCursor(store.items.first.map { .task($0.id) })
        }
    }

    /// SwiftUI redraws itself; the AppKit menus and window titles are rebuilt here.
    @objc private func languageChanged() {
        buildMenu()
        settingsWindow?.title = L("설정")
    }

    // MARK: Menu (key equivalents only; the app shows no menu bar of its own)

    private func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L("설정…"), action: #selector(openSettingsAction), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("창 닫기"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: L("TaskPanel 종료"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: L("편집"))
        edit.addItem(withTitle: L("실행 취소"), action: #selector(undoAction(_:)), keyEquivalent: "z").target = self
        // Uppercase means ⇧: "z" with a ⇧ mask doesn't match the "Z" a real ⌘⇧Z reports.
        edit.addItem(withTitle: L("실행 복귀"), action: #selector(redoAction(_:)), keyEquivalent: "Z").target = self
        edit.addItem(.separator())
        edit.addItem(withTitle: L("오려두기"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("복사하기"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("붙여넣기"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("전체 선택"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        NSApp.mainMenu = main
    }

    // MARK: Debug hooks (screenshots and manual checks)

    private func applyDebugOptions() {
        // TASKPANEL_DEBUG_ESC=1 (with TASKPANEL_DEBUG_EDITOR=settings): press Esc in the
        // settings window through the event queue and print whether it closed.
        if ProcessInfo.processInfo.environment["TASKPANEL_DEBUG_ESC"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let window = self?.settingsWindow else { print("no settings window"); return }
                print("settings visible before Esc:", window.isVisible)
                let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                           charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: UInt16(kVK_Escape))!
                NSApp.postEvent(esc, atStart: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    print("settings visible after Esc:", window.isVisible)
                    NSApp.terminate(nil)
                }
            }
        }
        // TASKPANEL_DEBUG_SWITCH_LANG=<code>: switch the language while running, before the
        // snapshot, to see every window redraw without a restart.
        if let tag = ProcessInfo.processInfo.environment["TASKPANEL_DEBUG_SWITCH_LANG"], let language = Language(tag: tag) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { L10n.switchTo(language) }
        }
        if let index = debug.expandIndex, store.items.indices.contains(index) {
            state.expanded = store.items[index].id
        }
        switch debug.editor {
        case "new":
            let model = openEditor(nil)
            // TASKPANEL_DEBUG_GHOST="title|title ghost|note|note ghost" for alignment snapshots.
            let parts = (ProcessInfo.processInfo.environment["TASKPANEL_DEBUG_GHOST"] ?? "")
                .split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if parts.count == 4 {
                // After the title field has taken focus, or it would push back its empty text.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    model.title = parts[0]
                    model.note = parts[2]
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    model.autocomplete.debugSet(.title, base: parts[0], text: parts[1])
                    model.autocomplete.debugSet(.note, base: parts[2], text: parts[3])
                }
            }
        case "settings": openSettings()
        case "settings-shortcuts": openSettings(tab: .shortcuts)
        case "settings-ai": openSettings(tab: .ai)
        case "help": openSettings(tab: .help)
        case "archive": openSettings(tab: .archive)
        case let value?:
            if let index = Int(value), store.items.indices.contains(index) { openEditor(store.items[index]) }
        case nil: break
        }
        // TASKPANEL_DEBUG_UNDO=1 (with TASKPANEL_DEBUG_EDITOR=archive): delete, ⌘Z, ⌘⇧Z through the menu.
        if ProcessInfo.processInfo.environment["TASKPANEL_DEBUG_UNDO"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, let first = self.store.archive.first else { return }
                print("key window is settings:", NSApp.keyWindow === self.settingsWindow, "isActive:", NSApp.isActive)
                print("window undoManager is store's:", self.settingsWindow?.undoManager === self.store.undoManager)
                self.store.deleteArchived(first.id)
                print("after delete:", self.store.archive.count, "| undo title:", self.store.undoTitle ?? "nil")
                let z = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                         windowNumber: self.settingsWindow?.windowNumber ?? 0, context: nil,
                                         characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!
                let target = NSApp.target(forAction: Selector(("undo:")))
                print("undo: target:", target.map { String(describing: type(of: $0)) } ?? "nil",
                      "firstResponder:", self.settingsWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")
                print("menu handled:", NSApp.mainMenu?.performKeyEquivalent(with: z) ?? false)
                print("canUndo after menu:", self.store.undoManager.canUndo)
                print("after ⌘Z:", self.store.archive.count, "| redo title:", self.store.redoTitle ?? "nil")
                let shiftZ = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0,
                                              windowNumber: self.settingsWindow?.windowNumber ?? 0, context: nil,
                                              characters: "Z", charactersIgnoringModifiers: "Z", isARepeat: false, keyCode: 6)!
                _ = NSApp.mainMenu?.performKeyEquivalent(with: shiftZ)
                print("after ⌘⇧Z:", self.store.archive.count, "| undo title:", self.store.undoTitle ?? "nil")
                NSApp.terminate(nil)
            }
        }
        if let keys = debug.keys {
            // Keyboard mode without activating the app, then the keys through the same handler.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                self.state.keyboardActive = true
                self.setCursor(self.store.items.first.map { .task($0.id) })
                for name in keys {
                    if let event = Self.debugKeyEvent(name) { _ = self.handlePanelKey(event) }
                }
                print("cursor:", self.describe(self.state.cursor))
                // A forced pointer then arrives afresh, as a real one moving in would.
                if self.debug.pointer != nil {
                    self.state.pointer = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        print("cursor after pointer:", self.describe(self.state.cursor))
                    }
                }
            }
        }
        if let dir = debug.snapshotDir {
            // Render without covering (or taking clicks from) the real panel on screen.
            panel.alphaValue = 0.01
            panel.ignoresMouseEvents = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self else { return }
                Self.snapshot(self.panel, to: dir + "/panel.png", topHeight: ceil(self.contentSize.height))
                if let editor = self.editorWindow { Self.snapshot(editor, to: dir + "/editor.png") }
                if let settings = self.settingsWindow { Self.snapshot(settings, to: dir + "/settings.png") }
                for (name, image) in [("icon", AppIcon.image), ("menubar", AppIcon.menuBarImage)] {
                    if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
                    }
                }
                NSApp.terminate(nil)
            }
        }
    }

    private static func debugKeyEvent(_ name: String) -> NSEvent? {
        let table: [String: (Int, NSEvent.ModifierFlags)] = [
            "tab": (kVK_Tab, []), "shift-tab": (kVK_Tab, .shift), "down": (kVK_DownArrow, []),
            "up": (kVK_UpArrow, []), "return": (kVK_Return, []), "cmd-return": (kVK_Return, .command),
            "cmd-z": (kVK_ANSI_Z, .command), "cmd-shift-z": (kVK_ANSI_Z, [.command, .shift]),
        ]
        guard let (code, flags) = table[name] else { return nil }
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                isARepeat: false, keyCode: UInt16(code))
    }

    private func describe(_ cursor: KeyCursor?) -> String {
        switch cursor {
        case .task(let id)?: return "task " + (store.items.first { $0.id == id }?.title ?? "?")
        case .step(let t, let s)?:
            let item = store.items.first { $0.id == t }
            return "step " + (item?.title ?? "?") + " / " + (item?.steps.first { $0.id == s }?.title ?? "?")
        case nil: return "none"
        }
    }

    /// Renders a window's own views (behind-window blur doesn't appear in the image).
    /// `topHeight` keeps only the top part, for the tall panel window.
    private static func snapshot(_ window: NSWindow, to path: String, topHeight: CGFloat? = nil) {
        guard let view = topHeight == nil ? (window.contentView?.superview ?? window.contentView) : window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        var image = rep.cgImage
        if let topHeight, let full = image {
            let scale = CGFloat(full.height) / view.bounds.height
            image = full.cropping(to: CGRect(x: 0, y: 0, width: CGFloat(full.width), height: topHeight * scale))
        }
        guard let image else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: path))
    }
}

/// TASKPANEL_DEBUG_HOVER=1, TASKPANEL_DEBUG_EXPAND=<row>, TASKPANEL_DEBUG_EDITOR=new|settings|archive|<row>,
/// TASKPANEL_DEBUG_SNAPSHOT=<dir> (write panel.png / editor.png there, then quit).
struct DebugOptions {
    let forceHover: Bool
    let expandIndex: Int?
    let editor: String?
    let snapshotDir: String?
    /// TASKPANEL_DEBUG_POINTER="x,y" in panel points, to render hover states.
    let pointer: CGPoint?
    /// TASKPANEL_DEBUG_KEYS="tab,tab,return,…" runs keys through keyboard mode (no focus taken).
    let keys: [String]?
    /// TASKPANEL_DEBUG_HOVERLOG=1 prints each hover change with seconds since launch.
    let logHover: Bool

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        forceHover = environment["TASKPANEL_DEBUG_HOVER"] == "1"
        expandIndex = environment["TASKPANEL_DEBUG_EXPAND"].flatMap(Int.init)
        editor = environment["TASKPANEL_DEBUG_EDITOR"]
        snapshotDir = environment["TASKPANEL_DEBUG_SNAPSHOT"]
        let xy = (environment["TASKPANEL_DEBUG_POINTER"] ?? "").split(separator: ",").compactMap { Double($0) }
        pointer = xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
        keys = environment["TASKPANEL_DEBUG_KEYS"].map { $0.split(separator: ",").map(String.init) }
        logHover = environment["TASKPANEL_DEBUG_HOVERLOG"] == "1"
    }
}
