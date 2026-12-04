import SwiftUI

/// Inline ghost-text suggestions for the editor's title and description fields.
/// A suggestion is kept as the text it was made for (`base`) plus what to append.
/// While what's typed still runs along `base + suggestion` — Hangul jamo mid-syllable
/// included — the rest stays visible; any other edit drops it and asks again after a
/// short pause.
@MainActor
@Observable
final class Autocomplete {
    private struct Suggestion {
        var base = ""
        var text = ""
    }

    private var title = Suggestion()
    private var note = Suggestion()

    /// The user's other tasks, so suggestions use their vocabulary.
    @ObservationIgnored private let context: String
    @ObservationIgnored private var task: Task<Void, Never>?

    init(context: String) {
        self.context = context
    }

    private subscript(field: CompletionField) -> Suggestion {
        get { field == .title ? title : note }
        set { if field == .title { title = newValue } else { note = newValue } }
    }

    /// What to show after `typed`; "" when the suggestion no longer fits.
    func visible(_ field: CompletionField, after typed: String) -> String {
        let suggestion = self[field]
        guard !suggestion.text.isEmpty, typed.count >= suggestion.base.count else { return "" }
        let combined = suggestion.base + suggestion.text
        guard Hangul.isPrefix(typed, of: combined) else { return "" }
        return String(combined.dropFirst(typed.count))
    }

    var isShowingAny: Bool { !title.text.isEmpty || !note.text.isEmpty }

    /// Fetches the model list once so the first suggestion doesn't pay for it, and
    /// opens the connection early.
    func warmUp() {
        Task.detached {
            let config = ConfigStore.load()
            guard !config.apiKey.isEmpty else { return }
            _ = await Completer.shared.model(apiKey: config.apiKey)
        }
    }

    func edited(_ field: CompletionField, title: String, note: String) {
        let typed = field == .title ? title : note
        if !visible(field, after: typed).isEmpty {
            task?.cancel()
            return
        }
        self[field] = Suggestion()
        request(field, title: title, note: note)
    }

    func request(_ field: CompletionField, title: String, note: String) {
        task?.cancel()
        switch field {
        case .title where title.trimmingCharacters(in: .whitespaces).count < 2: return
        case .note where title.trimmingCharacters(in: .whitespaces).isEmpty: return
        default: break
        }
        let context = context
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            let config = ConfigStore.load()
            guard !config.apiKey.isEmpty,
                  let result = try? await Completer.shared.suggest(field, title: title, note: note, context: context, apiKey: config.apiKey),
                  !Task.isCancelled else { return }
            self?[field] = Suggestion(base: result.base, text: result.text)
        }
    }

    func dismiss(_ field: CompletionField) {
        task?.cancel()
        self[field] = Suggestion()
    }

    /// Takes the visible rest of the suggestion for appending; nil when there is none.
    func take(_ field: CompletionField, after typed: String) -> String? {
        let rest = visible(field, after: typed)
        guard !rest.isEmpty else { return nil }
        self[field] = Suggestion()
        return rest
    }

    func debugSet(_ field: CompletionField, base: String, text: String) {
        self[field] = Suggestion(base: base, text: text)
    }
}

/// Prefix matching that treats a syllable still being composed as matching: "대ㅅ" and
/// "대시" both run along "대시보드", and so does "대십" (the ㅂ may move on to 보).
enum Hangul {
    private static let initials: [Character: Unicode.Scalar] = scalars("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ", from: 0x1100)
    private static let medials: [Character: Unicode.Scalar] = scalars("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ", from: 0x1161)
    /// Single final consonants and the initial they become when the next vowel arrives.
    private static let finalToInitial: [UInt32: UInt32] = [
        0x11A8: 0x1100, 0x11A9: 0x1101, 0x11AB: 0x1102, 0x11AE: 0x1103, 0x11AF: 0x1105,
        0x11B7: 0x1106, 0x11B8: 0x1107, 0x11BA: 0x1109, 0x11BB: 0x110A, 0x11BC: 0x110B,
        0x11BD: 0x110C, 0x11BE: 0x110E, 0x11BF: 0x110F, 0x11C0: 0x1110, 0x11C1: 0x1111, 0x11C2: 0x1112,
    ]

    private static func scalars(_ letters: String, from start: UInt32) -> [Character: Unicode.Scalar] {
        Dictionary(uniqueKeysWithValues: letters.enumerated().map { ($1, Unicode.Scalar(start + UInt32($0))!) })
    }

    private static func decompose(_ text: String) -> [Unicode.Scalar] {
        text.flatMap { ch -> [Unicode.Scalar] in
            if let initial = initials[ch] { return [initial] }
            if let medial = medials[ch] { return [medial] }
            return Array(String(ch).decomposedStringWithCanonicalMapping.unicodeScalars)
        }
    }

    static func isPrefix(_ typed: String, of target: String) -> Bool {
        let whole = decompose(target)
        var part = decompose(typed)
        if whole.starts(with: part) { return true }
        if let last = part.last, let initial = finalToInitial[last.value] {
            part[part.count - 1] = Unicode.Scalar(initial)!
            return whole.starts(with: part)
        }
        return false
    }
}

@MainActor
@Observable
final class EditorModel {
    let id: UUID?
    var title: String
    var due: Date
    var note: String
    var steps: [Step]
    var generating = false
    var error: String?
    var needsKey = false
    let autocomplete: Autocomplete
    /// Opened from the panel's keyboard mode on a step: that step's name gets focus.
    var initialFocusStep: UUID?

    var isEditing: Bool { id != nil }

    init(item: WorkItem?, now: Date, context: String = "") {
        autocomplete = Autocomplete(context: context)
        id = item?.id
        title = item?.title ?? ""
        due = item?.due ?? Calendar.current.date(byAdding: .day, value: 14, to: Calendar.current.startOfDay(for: now))!
        note = item?.note ?? ""
        steps = item?.steps ?? []
    }

    func binding(for stepID: UUID) -> Binding<Step> {
        Binding(
            get: { self.steps.first { $0.id == stepID } ?? Step(title: "", hours: 1) },
            set: { value in
                if let i = self.steps.firstIndex(where: { $0.id == stepID }) { self.steps[i] = value }
            }
        )
    }

    /// Inserts an empty step after `stepID` (or at the end) and returns its id.
    @discardableResult
    func addStep(after stepID: UUID? = nil) -> UUID {
        let step = Step(title: "", hours: 1)
        if let stepID, let i = steps.firstIndex(where: { $0.id == stepID }) {
            steps.insert(step, at: i + 1)
        } else {
            steps.append(step)
        }
        return step.id
    }
}

struct EditorView: View {
    @Bindable var model: EditorModel
    let now: Date
    let onSave: (WorkItem) -> Void
    let onDelete: () -> Void
    let onCancel: () -> Void
    let onGenerate: () -> Void
    let onOpenSettings: () -> Void

    private enum Field: Hashable {
        case title, due, note, generate, step(UUID), hours(UUID), addStep, cancel, save
    }

    @FocusState private var focus: Field?
    @State private var showDatePicker = false
    @State private var dueHover = false
    /// Set when closing the calendar hands focus back to the due date, so that focus
    /// change doesn't open it again.
    @State private var skipCalendarOpen = false
    /// Height of the due date pill, for the calendar's fixed anchor.
    @State private var dueHeight: CGFloat = 27
    @State private var confirmDelete = false
    @State private var hoveredStep: UUID?

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 (E)"
        return f
    }()

    var body: some View {
        SheetContainer(width: 460) {
            VStack(alignment: .leading, spacing: 0) {
                SheetHeader(title: model.isEditing ? "작업 수정" : "새 작업", onClose: onCancel)
                details
                stepsSection
                footer
            }
        }
        .onAppear {
            if let step = model.initialFocusStep, model.steps.contains(where: { $0.id == step }) {
                focus = .step(step)
            } else if !model.isEditing {
                focus = .title
            }
            auto.warmUp()
        }
        .onChange(of: focus) { old, new in
            if old == .title { auto.dismiss(.title) }
            if old == .note { auto.dismiss(.note) }
            // Entering the description suggests a start (or a continuation) right away.
            if new == .note { auto.request(.note, title: model.title, note: model.note) }
            // The calendar follows the due date's focus. Focus going to nil (e.g. into the
            // popover itself) keeps it open.
            if new == .due {
                if skipCalendarOpen { skipCalendarOpen = false } else { showDatePicker = true }
            } else if old == .due, new != nil {
                showDatePicker = false
            }
        }
    }

    // MARK: Autocomplete

    private var auto: Autocomplete { model.autocomplete }

    /// TASKPANEL_DEBUG_GHOST shows suggestions without focus, for snapshots.
    private static let ghostAlways = ProcessInfo.processInfo.environment["TASKPANEL_DEBUG_GHOST"] != nil

    private func showGhost(_ field: CompletionField) -> Bool {
        guard !auto.visible(field, after: field == .title ? model.title : model.note).isEmpty else { return false }
        return Self.ghostAlways || focus == (field == .title ? .title : .note)
    }

    /// The typed text, invisible, followed by the suggestion — so the suggestion lands
    /// exactly where the caret is.
    private func ghostText(_ typed: String, _ ghost: String) -> Text {
        Text(typed).foregroundStyle(.clear) + Text(ghost).foregroundStyle(.tertiary)
    }

    private func accept(_ field: CompletionField) -> KeyPress.Result {
        guard let ghost = auto.take(field, after: field == .title ? model.title : model.note) else { return .ignored }
        if field == .title { model.title += ghost } else { model.note += ghost }
        return .handled
    }

    // MARK: Details

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .leading) {
                if showGhost(.title) {
                    ghostText(model.title, auto.visible(.title, after: model.title))
                        .font(.system(size: 16, weight: .medium))
                        .lineLimit(1)
                }
                TextField("", text: $model.title, prompt: Text("작업 이름"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .medium))
                    .focused($focus, equals: .title)
                    .onKeyPress(keys: Self.tabKeys) { press in
                        // Tab first takes a showing suggestion, then moves on.
                        if !isBack(press), accept(.title) == .handled { return .handled }
                        return tab(press, from: .title)
                    }
                    .onKeyPress(.escape) { auto.take(.title, after: model.title) == nil ? .ignored : .handled }
            }
            .softField(focused: focus == .title)
            .onChange(of: model.title) {
                if model.error != nil, !model.needsKey { model.error = nil }
                auto.edited(.title, title: model.title, note: model.note)
            }

            dueField

            ZStack(alignment: .topLeading) {
                // TextEditor lays text out 5pt in from each side; the overlay matches it.
                Group {
                    if showGhost(.note) {
                        ghostText(model.note, auto.visible(.note, after: model.note))
                    } else if model.note.isEmpty {
                        Text("설명").foregroundStyle(.tertiary)
                    }
                }
                .font(.system(size: 12.5))
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
                TextEditor(text: $model.note)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .focused($focus, equals: .note)
                    // Tab never types a tab character here: it takes a showing
                    // suggestion, otherwise moves to the next control.
                    .onKeyPress(keys: Self.tabKeys) { press in
                        if !isBack(press), accept(.note) == .handled { return .handled }
                        return tab(press, from: .note)
                    }
                    .onKeyPress(.escape) { auto.take(.note, after: model.note) == nil ? .ignored : .handled }
            }
            .onChange(of: model.note) {
                auto.edited(.note, title: model.title, note: model.note)
            }
            .frame(height: 50)
            .softField(focused: focus == .note)

            if let error = model.error {
                HStack(spacing: 6) {
                    Text(error)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.needsKey {
                        Button("설정 열기", action: onOpenSettings)
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    /// Shift-Tab arrives as the back-tab character, not as Tab with a modifier.
    private static let backTab = KeyEquivalent("\u{19}")

    /// Reachable by Tab from the title; focusing it opens the calendar. ←/→ move a day,
    /// ↑/↓ a week, Shift-←/→ a month, T jumps to today, Return or Space toggles the calendar.
    private var dueField: some View {
        let daysLeft = Pace(due: model.due, steps: [], now: now).daysLeft
        let focused = focus == .due
        return HStack(spacing: 6) {
            Image(systemName: "calendar")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(Self.dateFormatter.string(from: model.due))
            Text(Fmt.dday(daysLeft))
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .font(.system(size: 12))
        .padding(.horizontal, 13)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(Color.primary.opacity(dueHover ? 0.09 : 0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(focused ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { dueHover = $0 }
        .animation(Theme.hoverAnimation, value: dueHover)
        .animation(Theme.hoverAnimation, value: focused)
        .focusable()
        .focusEffectDisabled()
        .focused($focus, equals: .due)
        .onTapGesture {
            // Focusing opens the calendar; a click on the focused field toggles it.
            if focus == .due { showDatePicker.toggle() } else { focus = .due }
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return, .space, .tab, Self.backTab, "t", "T"]) { press in
            dueKey(press)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dueHeight = $0 }
        // Anchored on the calendar icon, not the whole pill: the pill's width follows the
        // date text, and centring on it made the calendar shift as the date changed.
        .popover(isPresented: $showDatePicker,
                 attachmentAnchor: .rect(.rect(CGRect(x: 0, y: 0, width: 36, height: dueHeight))),
                 arrowEdge: .bottom) {
            DatePicker("", selection: $model.due, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(12)
                // The open popover holds the keyboard, so the due field's own keys don't
                // reach it. These key equivalents run before the calendar's own handling:
                // the arrows set the due date directly (the calendar's keyboard selection
                // never reached the binding), Space / Return / Esc close, Tab moves on.
                .background { calendarKeys }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("마감일")
        .accessibilityAddTraits(.isButton)
    }

    private var calendarKeys: some View {
        ZStack {
            Button("") { shiftDue(.day, by: -1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { shiftDue(.day, by: 1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { shiftDue(.day, by: -7) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("") { shiftDue(.day, by: 7) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("") { shiftDue(.month, by: -1) }.keyboardShortcut(.leftArrow, modifiers: .shift)
            Button("") { shiftDue(.month, by: 1) }.keyboardShortcut(.rightArrow, modifiers: .shift)
            Button("") { model.due = Calendar.current.startOfDay(for: now) }.keyboardShortcut("t", modifiers: [])
            Button("") { closeCalendar() }.keyboardShortcut(.return, modifiers: [])
            Button("") { closeCalendar() }.keyboardShortcut(.space, modifiers: [])
            Button("") { closeCalendar() }.keyboardShortcut(.escape, modifiers: [])
            Button("") { showDatePicker = false; moveFocus(from: .due, back: false) }.keyboardShortcut(.tab, modifiers: [])
            Button("") { showDatePicker = false; moveFocus(from: .due, back: true) }.keyboardShortcut(.tab, modifiers: .shift)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    /// Closes the calendar and keeps the keyboard on the due date.
    private func closeCalendar() {
        showDatePicker = false
        if focus != .due {
            skipCalendarOpen = true
            focus = .due
        }
    }

    // MARK: Keyboard focus

    private static let tabKeys: Set<KeyEquivalent> = [.tab, backTab]

    private func isBack(_ press: KeyPress) -> Bool {
        press.key == Self.backTab || press.modifiers.contains(.shift)
    }

    /// Tab order: title → due date → description → AI draft → each step (name, hours)
    /// → add step → cancel → add/save, wrapping around. Delete is left out on purpose.
    private var focusOrder: [Field] {
        var order: [Field] = [.title, .due, .note]
        if showsGenerate { order.append(.generate) }
        for step in model.steps { order += [.step(step.id), .hours(step.id)] }
        order += [.addStep, .cancel, .save]
        return order
    }

    private func moveFocus(from field: Field, back: Bool) {
        let order = focusOrder
        guard let i = order.firstIndex(of: field) else { focus = .title; return }
        focus = order[(i + (back ? order.count - 1 : 1)) % order.count]
    }

    private func tab(_ press: KeyPress, from field: Field) -> KeyPress.Result {
        moveFocus(from: field, back: isBack(press))
        return .handled
    }

    /// Makes a button a Tab stop: an accent ring while focused, Return / Space press it.
    private func focusStop(_ field: Field, radius: CGFloat = Theme.radius, action: @escaping () -> Void) -> FocusStop {
        FocusStop(field: field, focus: $focus, radius: radius, action: action) { tab($0, from: field) }
    }

    private struct FocusStop: ViewModifier {
        let field: Field
        var focus: FocusState<Field?>.Binding
        let radius: CGFloat
        let action: () -> Void
        let onTab: (KeyPress) -> KeyPress.Result

        func body(content: Content) -> some View {
            content
                // Drawn just outside the button, so it shows on the dark primary fill too.
                .overlay(
                    RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 2)
                        .padding(-3)
                        .opacity(focus.wrappedValue == field ? 1 : 0)
                        .allowsHitTesting(false)
                )
                .focusable()
                .focusEffectDisabled()
                .focused(focus, equals: field)
                .onKeyPress(keys: [.return, .space]) { _ in
                    action()
                    return .handled
                }
                .onKeyPress(keys: EditorView.tabKeys, action: onTab)
        }
    }

    private func dueKey(_ press: KeyPress) -> KeyPress.Result {
        let shift = press.modifiers.contains(.shift)
        switch press.key {
        case .leftArrow: shiftDue(shift ? .month : .day, by: -1)
        case .rightArrow: shiftDue(shift ? .month : .day, by: 1)
        case .upArrow: shiftDue(.day, by: -7)
        case .downArrow: shiftDue(.day, by: 7)
        case .return, .space:
            if showDatePicker { closeCalendar() } else { showDatePicker = true }
        case .tab, Self.backTab: return tab(press, from: .due)
        case "t", "T": model.due = Calendar.current.startOfDay(for: now)
        default: return .ignored
        }
        return .handled
    }

    private func shiftDue(_ unit: Calendar.Component, by value: Int) {
        let calendar = Calendar.current
        if let next = calendar.date(byAdding: unit, value: value, to: model.due) {
            model.due = calendar.startOfDay(for: next)
        }
    }

    // MARK: Steps

    private var showsGenerate: Bool { !model.isEditing || model.steps.isEmpty }

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                SectionLabel("단계")
                Spacer()
                // Optional: steps can be typed in by hand, or drafted by AI here.
                if showsGenerate {
                    Button(action: onGenerate) {
                        HStack(spacing: 5) {
                            if model.generating {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(model.generating ? "초안 만드는 중…" : model.steps.isEmpty ? "AI 초안" : "AI 초안 다시")
                        }
                    }
                    .buttonStyle(PillButtonStyle(kind: .quiet, size: .small))
                    .disabled(model.generating)
                    .modifier(focusStop(.generate, radius: Theme.smallRadius) {
                        if !model.generating { onGenerate() }
                    })
                }
            }
            .padding(.leading, 4)
            .frame(minHeight: 24)

            ForEach(Array(model.steps.enumerated()), id: \.element.id) { index, step in
                stepRow(index: index, stepID: step.id, done: step.done)
            }

            Button {
                focus = .step(model.addStep())
            } label: {
                Label("단계 추가", systemImage: "plus")
                    .font(.system(size: 12))
            }
            .buttonStyle(PillButtonStyle(kind: .quiet))
            .modifier(focusStop(.addStep) { focus = .step(model.addStep()) })
            .padding(.leading, -9)

            if !model.steps.isEmpty {
                paceSummary
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 4)
    }

    private var paceSummary: some View {
        let pace = Pace(due: model.due, steps: model.steps, now: now)
        return HStack(spacing: 8) {
            Circle()
                .fill(Palette.color(pace.urgency))
                .frame(width: 7, height: 7)
            Text(Fmt.pace(pace))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Color.primary.opacity(0.04)))
        .padding(.top, 4)
    }

    private func stepRow(index: Int, stepID: UUID, done: Bool) -> some View {
        let step = model.binding(for: stepID)
        let active = hoveredStep == stepID || focus == .step(stepID) || focus == .hours(stepID)
        return HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 14, alignment: .trailing)
            TextField("", text: step.title, prompt: Text("단계 이름"))
                .textFieldStyle(.plain)
                .focused($focus, equals: .step(stepID))
                .onSubmit { focus = .step(model.addStep(after: stepID)) }
                .onKeyPress(keys: Self.tabKeys) { tab($0, from: .step(stepID)) }
            TextField("", value: step.hours, format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.plain)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(width: 34)
                .focused($focus, equals: .hours(stepID))
                .onKeyPress(keys: Self.tabKeys) { tab($0, from: .hours(stepID)) }
            Text("h")
                .foregroundStyle(.secondary)
            Button {
                model.steps.removeAll { $0.id == stepID }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hoveredStep == stepID ? 1 : 0)
            .allowsHitTesting(hoveredStep == stepID)
            .help("단계 삭제")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(active ? Theme.fieldHover : Color.primary.opacity(0.03))
        )
        .opacity(done ? 0.45 : 1)
        .animation(Theme.hoverAnimation, value: active)
        .onHover { inside in
            if inside { hoveredStep = stepID } else if hoveredStep == stepID { hoveredStep = nil }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 6) {
            if model.isEditing {
                Button("삭제", role: .destructive) { confirmDelete = true }
                    .buttonStyle(PillButtonStyle(kind: .destructive))
                    .padding(.leading, -13)
                    .confirmationDialog("이 작업을 삭제할까요?", isPresented: $confirmDelete) {
                        Button("삭제", role: .destructive, action: onDelete)
                    } message: {
                        Text("단계와 진행 상황이 모두 사라져요.")
                    }
            }
            Spacer()
            Button("취소", action: onCancel)
                .buttonStyle(PillButtonStyle(kind: .secondary))
                .modifier(focusStop(.cancel, action: onCancel))
                // Esc first dismisses a suggestion; with none showing it cancels.
                .keyboardShortcut(auto.isShowingAny ? nil : .cancelAction)
            Button(model.isEditing ? "저장" : "추가", action: save)
                .buttonStyle(PillButtonStyle(kind: .primary))
                .modifier(focusStop(.save, action: save))
                .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    private func save() {
        let title = model.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            model.needsKey = false
            model.error = "작업 이름을 입력하세요."
            focus = .title
            return
        }
        let steps = model.steps
            .map { step -> Step in
                var s = step
                s.title = s.title.trimmingCharacters(in: .whitespacesAndNewlines)
                s.hours = max(0.5, s.hours)
                return s
            }
            .filter { !$0.title.isEmpty }
        // Steps are optional: a task without them is tracked by its due date alone.
        onSave(WorkItem(id: model.id ?? UUID(), title: title, due: model.due, note: model.note, steps: steps))
    }
}

struct SettingsView: View {
    @State var apiKey: String
    @State var modelName: String
    let onSave: (Config) -> Void
    let onCancel: () -> Void

    @FocusState private var keyFocused: Bool
    @State private var models: [String] = OpenAI.fallbackModels
    @State private var loadingModels = false
    @State private var modelError: String?

    /// Keeps a model saved earlier selectable even when the list doesn't include it.
    private var choices: [String] {
        models.contains(modelName) ? models : [modelName] + models
    }

    var body: some View {
        SheetContainer(width: 360) {
            VStack(alignment: .leading, spacing: 0) {
                SheetHeader(title: "설정", onClose: onCancel)
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        SectionLabel("OpenAI API 키")
                        SecureField("", text: $apiKey, prompt: Text("sk-…"))
                            .textFieldStyle(.plain)
                            .focused($keyFocused)
                            .softField(focused: keyFocused)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            SectionLabel("모델")
                            if loadingModels {
                                ProgressView().controlSize(.mini)
                            }
                            Spacer()
                        }
                        Menu {
                            ForEach(choices, id: \.self) { name in
                                Button {
                                    modelName = name
                                } label: {
                                    if name == modelName {
                                        Label(name, systemImage: "checkmark")
                                    } else {
                                        Text(name)
                                    }
                                }
                            }
                        } label: {
                            HStack {
                                Text(modelName)
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .softField()
                        if let modelError {
                            Text(modelError)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                HStack(spacing: 6) {
                    Spacer()
                    Button("취소", action: onCancel)
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                        .keyboardShortcut(.cancelAction)
                    Button("저장") {
                        onSave(Config(apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines), model: modelName))
                    }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 16)
            }
        }
        .onAppear { if apiKey.isEmpty { keyFocused = true } }
        // Reload the account's models whenever the key changes (debounced while typing).
        .task(id: apiKey) { await loadModels() }
    }

    private func loadModels() async {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 20 else {
            models = OpenAI.fallbackModels
            modelError = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        loadingModels = true
        defer { loadingModels = false }
        do {
            let live = try await OpenAI.listModels(apiKey: key)
            guard !Task.isCancelled else { return }
            if live.isEmpty {
                modelError = "이 키로 쓸 수 있는 모델을 찾지 못해 기본 목록을 보여줘요."
            } else {
                models = live
                modelError = nil
            }
        } catch {
            guard !Task.isCancelled else { return }
            models = OpenAI.fallbackModels
            modelError = "모델 목록을 불러오지 못해 기본 목록을 보여줘요. (\(error.localizedDescription))"
        }
    }
}
