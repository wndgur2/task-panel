import AppKit
import SwiftUI

enum PanelMetrics {
    static let width: CGFloat = 232
    static let margin: CGFloat = 10
    static let corner: CGFloat = 12
    /// The panel lights up this far outside its visible edge.
    static let hoverSlop: CGFloat = 18
    /// Seconds the pointer may be outside before hover ends.
    static let hoverGrace: TimeInterval = 0.4
}

@MainActor
@Observable
final class PanelState {
    var hovering = false
    /// The task whose details are open. Kept (and saved) while the pointer is away, so
    /// hovering again reopens the same details; shown only while hovering.
    var expanded: UUID? = AppPaths.defaults.string(forKey: "expandedTask").flatMap(UUID.init) {
        didSet { AppPaths.defaults.set(expanded?.uuidString, forKey: "expandedTask") }
    }
    /// Pointer in the panel's SwiftUI global space while it's over the panel. Driven by
    /// the app's poller because tracking areas don't fire in a panel that is never key.
    var pointer: CGPoint? {
        didSet {
            // The rows below a completed task slide up under a still pointer; their
            // complete buttons stay hidden until the pointer moves, so a double click
            // can't complete two tasks.
            if let hold = completeHold, pointer.map({ hypot($0.x - hold.x, $0.y - hold.y) > 3 }) ?? true {
                completeHold = nil
            }
            // In keyboard mode a moving pointer takes the focus. Rows sliding under a
            // still pointer don't change `pointer`, so they don't.
            if keyboardActive, let pointer,
               let hit = hoverTargets.first(where: { $0.value.contains(pointer) })?.key, hit != cursor {
                cursor = hit
                cursorByPointer = true
            }
        }
    }
    /// Where each task and step row is, in the same space as `pointer`.
    @ObservationIgnored var hoverTargets: [KeyCursor: CGRect] = [:]
    /// Where the pointer was when a task was completed (see `pointer`).
    var completeHold: CGPoint?

    /// True while the panel holds the keyboard (⌥⌘T). The panel then shows as hovered.
    var keyboardActive = false
    /// The task or step the keyboard is on while `keyboardActive`.
    var cursor: KeyCursor?
    /// The pointer put the cursor there: the row is lit like a hover, without the ring.
    var cursorByPointer = false

    /// The ring shows only for a cursor the keyboard placed.
    func ringed(_ target: KeyCursor) -> Bool { cursor == target && !cursorByPointer }
}

/// What the keyboard is on in the panel: a task row or one of its steps.
enum KeyCursor: Hashable {
    case task(UUID)
    case step(task: UUID, step: UUID)

    var taskID: UUID {
        switch self {
        case .task(let id), .step(let id, _): return id
        }
    }
}

/// Records a row's frame so the pointer can move the keyboard focus onto it.
struct HoverTarget: ViewModifier {
    let state: PanelState
    let cursor: KeyCursor

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { state.hoverTargets[cursor] = $0 }
            .onDisappear { state.hoverTargets[cursor] = nil }
    }
}

/// The ring around the row the keyboard is on.
struct KeyRing: View {
    let visible: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.5)
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(false)
    }
}

struct PanelActions {
    var add: () -> Void
    var edit: (WorkItem) -> Void
    var close: () -> Void
    var settings: () -> Void
    var help: () -> Void
    var archive: () -> Void
    var quit: () -> Void
    var resize: (CGSize) -> Void
    /// ⌘Z / ⌘⇧Z, also offered in the right-click menu: a click on the panel doesn't take
    /// the keyboard from the app in front, so right after a mouse action ⌘Z goes there.
    var undo: () -> Void
    var redo: () -> Void
}

/// "실행 취소: 작업 완료" and its redo, at the top of the panel's right-click menus.
struct HistoryMenuItems: View {
    let store: Store
    let actions: PanelActions

    var body: some View {
        if store.undoTitle != nil || store.redoTitle != nil {
            if let title = store.undoTitle { Button(title, action: actions.undo) }
            if let title = store.redoTitle { Button(title, action: actions.redo) }
            Divider()
        }
    }
}

enum Palette {
    static func color(_ urgency: Urgency) -> Color {
        switch urgency {
        case .relaxed: return Color(red: 0.39, green: 0.66, blue: 0.20)
        case .tight: return Color(red: 0.94, green: 0.64, blue: 0.16)
        case .critical: return Color(red: 0.90, green: 0.30, blue: 0.29)
        case .finished: return Color.secondary.opacity(0.6)
        }
    }
}

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Hover for views inside the panel, read from `PanelState.pointer`.
struct PanelHover<Content: View>: View {
    let state: PanelState
    @ViewBuilder let content: (Bool) -> Content
    @State private var frame: CGRect = .zero

    var body: some View {
        content(state.pointer.map { frame.contains($0) } ?? false)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    }
}

struct PanelView: View {
    let store: Store
    let state: PanelState
    let actions: PanelActions
    @AppStorage(AppPrefs.idleOpacityKey, store: AppPaths.defaults) private var idleOpacity = AppPrefs.idleOpacityDefault

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: PanelMetrics.corner, style: .continuous) }

    var body: some View {
        VStack(spacing: 0) {
            if store.items.isEmpty {
                Text(L("작업 없음"))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            } else {
                ForEach(store.items) { item in
                    ItemRow(item: item, store: store, state: state, actions: actions)
                }
            }
            if state.hovering {
                footer.transition(.opacity)
            }
        }
        .padding(4)
        .frame(width: PanelMetrics.width)
        // Only the backdrop fades when idle; text keeps full contrast.
        // Dragging anywhere moves the panel (FloatingPanel.sendEvent).
        .background(VisualEffect().opacity(state.hovering ? 1 : idleOpacity))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(state.hovering ? 0.14 : 0.05), lineWidth: 0.5))
        .contextMenu {
            HistoryMenuItems(store: store, actions: actions)
            Button(L("새 작업…"), action: actions.add)
            Button(L("완료한 작업…"), action: actions.archive)
            Divider()
            Button(L("설정…"), action: actions.settings)
            Button(L("도움말"), action: actions.help)
            Divider()
            Button(L("TaskPanel 종료"), action: actions.quit)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            actions.resize(size)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var footer: some View {
        HStack(spacing: 2) {
            PanelHover(state: state) { over in
                IconButton(symbol: "plus", help: L("새 작업"), hovering: over, action: actions.add)
            }
            PanelHover(state: state) { over in
                IconButton(symbol: "gearshape", help: L("설정"), hovering: over, action: actions.settings)
            }
            Spacer()
            PanelHover(state: state) { over in
                IconButton(symbol: "xmark", help: L("패널 닫기"), hovering: over, action: actions.close)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }
}

struct ItemRow: View {
    let item: WorkItem
    let store: Store
    let state: PanelState
    let actions: PanelActions

    private var expanded: Bool { state.hovering && state.expanded == item.id }

    var body: some View {
        let pace = store.pace(item)
        VStack(alignment: .leading, spacing: 0) {
            PanelHover(state: state) { over in
                let showComplete = over && state.completeHold == nil
                HStack(spacing: 9) {
                    Circle()
                        .fill(Palette.color(pace.urgency))
                        .frame(width: 6, height: 6)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary)
                        // A task without steps shows only its title.
                        if !item.steps.isEmpty {
                            Text(item.currentStep?.title ?? L("모든 단계 완료"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 6)
                    // On hover the complete button takes the D-day's place.
                    ZStack(alignment: .trailing) {
                        Text(Fmt.dday(pace.daysLeft))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .opacity(showComplete ? 0 : 1)
                        // Always laid out (only shown on hover), so a one-line row
                        // doesn't grow and push the rows below when the button appears.
                        Button(L("완료"), action: complete)
                            .buttonStyle(PillButtonStyle(kind: .primary, size: .small))
                            .scaleEffect(showComplete ? 1 : 0.9, anchor: .trailing)
                            .reserved(visible: showComplete)
                    }
                    .animation(Theme.hoverAnimation, value: showComplete)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        // One lit row: the keyboard's in keyboard mode (the pointer moves
                        // it), else the one under the pointer. An open task isn't lit.
                        .fill(lit(over: over) ? Theme.rowHover : .clear)
                )
                .overlay(KeyRing(visible: state.ringed(.task(item.id))))
                .modifier(HoverTarget(state: state, cursor: .task(item.id)))
                .animation(Theme.hoverAnimation, value: over)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.snappy(duration: 0.22)) {
                        state.expanded = state.expanded == item.id ? nil : item.id
                    }
                }
            }
            .contextMenu { rowMenu }

            if expanded {
                StepList(item: item, pace: pace, store: store, state: state, actions: actions)
                    .transition(.opacity)
            }
        }
    }

    private func lit(over: Bool) -> Bool {
        state.keyboardActive ? state.cursor == .task(item.id) : over
    }

    private func complete() {
        state.completeHold = state.pointer ?? .zero
        withAnimation(.snappy(duration: 0.22)) {
            if state.expanded == item.id { state.expanded = nil }
            store.complete(item.id)
        }
    }

    /// Reordering lives here (and in the CLI) because dragging a row moves the panel.
    @ViewBuilder private var rowMenu: some View {
        let index = store.items.firstIndex { $0.id == item.id } ?? 0
        HistoryMenuItems(store: store, actions: actions)
        Button(L("수정…")) { actions.edit(item) }
        Divider()
        // By D-day the list sorts itself; moving a row would be undone on the next save.
        if store.order == .manual {
            Button(L("맨 위로")) { withAnimation(.snappy) { store.move(item.id, toIndex: 0) } }
                .disabled(index == 0)
            Button(L("위로")) { withAnimation(.snappy) { store.move(item.id, toIndex: index - 1) } }
                .disabled(index == 0)
            Button(L("아래로")) { withAnimation(.snappy) { store.move(item.id, toIndex: index + 1) } }
                .disabled(index >= store.items.count - 1)
            Divider()
        }
        Button(L("완료")) { complete() }
        Divider()
        Button(L("새 작업…"), action: actions.add)
        Button(L("완료한 작업…"), action: actions.archive)
        Divider()
        Button(L("설정…"), action: actions.settings)
        Button(L("도움말"), action: actions.help)
        Divider()
        Button(L("TaskPanel 종료"), action: actions.quit)
    }
}

struct StepList: View {
    let item: WorkItem
    let pace: Pace
    let store: Store
    let state: PanelState
    let actions: PanelActions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(Fmt.pace(pace))
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                PanelHover(state: state) { over in
                    IconButton(symbol: "pencil", help: L("작업 수정"), hovering: over) { actions.edit(item) }
                }
            }
            .padding(.leading, 23)
            .padding(.trailing, 2)
            .frame(height: 24)

            ForEach(Array(item.steps.enumerated()), id: \.element.id) { index, step in
                // No animation: the current-step highlight moving to the next row is a
                // style swap, and cross-fading it read as a flicker.
                StepRow(step: step, isCurrent: index == item.currentIndex, state: state,
                        cursor: .step(task: item.id, step: step.id)) { done in
                    store.setDone(item.id, step: step.id, done)
                }
            }
        }
        .padding(.bottom, 6)
    }
}

/// Any step can be completed (or reopened) from the button that appears on hover.
/// All steps share one font size so finishing a step only changes weight and color.
struct StepRow: View {
    let step: Step
    let isCurrent: Bool
    let state: PanelState
    /// This row's place for the keyboard.
    let cursor: KeyCursor
    let setDone: (Bool) -> Void

    private var keyFocused: Bool { state.cursor == cursor }

    /// Hides the button right after a press until the pointer leaves the row, so the
    /// opposite action doesn't appear under the cursor (and a double click can't undo).
    @State private var justToggled = false

    var body: some View {
        PanelHover(state: state) { over in
            let showButton = over && !justToggled
            HStack(spacing: 6) {
                Text(step.title)
                    .font(.system(size: 11.5, weight: isCurrent ? .medium : .regular))
                    .foregroundStyle(isCurrent ? .primary : .secondary)
                    .lineLimit(1)
                    .opacity(step.done ? 0.4 : 1)
                Spacer(minLength: 4)
                ZStack(alignment: .trailing) {
                    Text(Fmt.hours(step.hours))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .opacity(showButton ? 0 : (step.done ? 0.4 : 1))
                    Button(step.done ? L("되돌리기") : L("완료")) {
                        justToggled = true
                        setDone(!step.done)
                    }
                    .buttonStyle(PillButtonStyle(kind: step.done ? .secondary : .primary, size: .small))
                    .scaleEffect(showButton ? 1 : 0.9, anchor: .trailing)
                    .reserved(visible: showButton)
                }
                .frame(minWidth: 40, alignment: .trailing)
                .animation(Theme.hoverAnimation, value: showButton)
            }
            .frame(minHeight: 24)
            .padding(.leading, 23)
            .padding(.trailing, 6)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .fill((state.keyboardActive ? keyFocused : over) ? Theme.rowHover.opacity(0.7) : .clear)
                    .animation(Theme.hoverAnimation, value: over)
            )
            .overlay(KeyRing(visible: state.ringed(cursor)))
            .modifier(HoverTarget(state: state, cursor: cursor))
            .onChange(of: over) { if !over { justToggled = false } }
        }
    }
}
