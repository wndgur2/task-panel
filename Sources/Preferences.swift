import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

// MARK: Global shortcut

/// The global shortcut, in Carbon terms (what RegisterEventHotKey takes) plus a label
/// for the key, read from the keyboard layout when it was recorded.
struct Shortcut: Codable, Equatable {
    var keyCode: Int
    var modifiers: Int
    var key: String

    static let standard = Shortcut(keyCode: kVK_ANSI_T, modifiers: cmdKey | optionKey, key: "T")

    /// "⌥⌘T": modifiers in the order macOS menus use.
    var display: String { Self.symbols(modifiers) + key }

    static func symbols(_ modifiers: Int) -> String {
        var text = ""
        if modifiers & controlKey != 0 { text += "⌃" }
        if modifiers & optionKey != 0 { text += "⌥" }
        if modifiers & shiftKey != 0 { text += "⇧" }
        if modifiers & cmdKey != 0 { text += "⌘" }
        return text
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> Int {
        var value = 0
        if flags.contains(.command) { value |= cmdKey }
        if flags.contains(.option) { value |= optionKey }
        if flags.contains(.control) { value |= controlKey }
        if flags.contains(.shift) { value |= shiftKey }
        return value
    }

    init(keyCode: Int, modifiers: Int, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    init(event: NSEvent) {
        keyCode = Int(event.keyCode)
        modifiers = Self.carbonModifiers(event.modifierFlags)
        key = Self.specialKeys[keyCode]
            ?? event.characters(byApplyingModifiers: [])?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            ?? "?"
        if key.isEmpty { key = "?" }
    }

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    private static let specialKeys: [Int: String] = functionKeys.merging([
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]) { a, _ in a }

    /// Why this combination can't be the global shortcut, or nil if it can.
    var problem: String? {
        let strong = modifiers & (cmdKey | optionKey | controlKey)
        if strong == 0 && Self.functionKeys[keyCode] == nil {
            return L("⌘, ⌥, ⌃ 중 하나 이상과 함께 눌러 주세요.")
        }
        if strong == cmdKey {
            return L("⌘만 쓰는 조합은 다른 앱의 단축키와 겹쳐요. ⌥나 ⌃를 함께 눌러 주세요.")
        }
        return nil
    }
}

/// The saved global shortcut. Nothing saved means the standard ⌥⌘T; an empty value
/// means the user cleared it.
enum ShortcutStore {
    private static let key = "globalShortcut"

    static func load() -> Shortcut? {
        guard let data = AppPaths.defaults.data(forKey: key) else { return .standard }
        if data.isEmpty { return nil }
        return (try? JSONDecoder().decode(Shortcut.self, from: data)) ?? .standard
    }

    static func save(_ shortcut: Shortcut?) {
        let data = shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        AppPaths.defaults.set(data, forKey: key)
    }
}

// MARK: Preferences

enum AppPrefs {
    /// Backdrop opacity of the idle panel (the text always stays opaque). Read with @AppStorage.
    static let idleOpacityKey = "panelIdleOpacity"
    static let idleOpacityDefault = 0.5
    private static func bool(_ key: String, default value: Bool) -> Bool {
        AppPaths.defaults.object(forKey: key) as? Bool ?? value
    }

    static var showsMenuBarIcon: Bool {
        get { bool("showsMenuBarIcon", default: true) }
        set { AppPaths.defaults.set(newValue, forKey: "showsMenuBarIcon") }
    }

    /// Pushing the pointer into the top-right corner reopens a closed panel.
    static var hotCorner: Bool {
        get { bool("hotCorner", default: true) }
        set { AppPaths.defaults.set(newValue, forKey: "hotCorner") }
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? L("개발 빌드")
    }

    static let website = URL(string: "https://wndgur2.github.io/task-panel/")!
    static let repository = URL(string: "https://github.com/wndgur2/task-panel")!
    static let issues = URL(string: "https://github.com/wndgur2/task-panel/issues")!
}

/// State behind the settings window. General settings and the shortcut apply as soon as
/// they change; the OpenAI key and model are saved as they're edited.
@MainActor
@Observable
final class PreferencesModel {
    enum Tab: String, CaseIterable, Identifiable {
        case general, archive, shortcuts, ai, help
        var id: Self { self }

        var title: String {
            switch self {
            case .general: return L("일반")
            case .shortcuts: return L("단축키")
            case .ai: return L("AI")
            case .archive: return L("완료한 작업")
            case .help: return L("도움말")
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .shortcuts: return "keyboard"
            case .ai: return "sparkles"
            case .archive: return "archivebox"
            case .help: return "questionmark.circle"
            }
        }
    }

    var tab: Tab

    // General
    private(set) var loginStatus: SMAppService.Status = SMAppService.mainApp.status
    var loginError: String?
    var showsMenuBarIcon = AppPrefs.showsMenuBarIcon {
        didSet {
            AppPrefs.showsMenuBarIcon = showsMenuBarIcon
            onMenuBarIconChange(showsMenuBarIcon)
        }
    }
    var hotCorner = AppPrefs.hotCorner {
        didSet {
            AppPrefs.hotCorner = hotCorner
            onHotCornerChange(hotCorner)
        }
    }
    var urgency = UrgencyRule.current {
        didSet {
            urgency.save()
            onUrgencyChange(urgency)
        }
    }
    /// nil follows the system. Applies at once: every window redraws in the new language.
    var language: Language? = L10n.chosen {
        didSet {
            L10n.chosen = language
            L10n.switchTo(language ?? L10n.systemLanguage)
            // AppKit's own strings (text field menus, system dialogs) follow AppleLanguages,
            // which AppKit reads at launch: set it so the next launch matches too.
            if Bundle.main.bundleIdentifier == "local.taskpanel",
               ProcessInfo.processInfo.environment["TASKPANEL_DATA_DIR"] == nil {
                if let language { UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages") }
                else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
            }
        }
    }

    var taskOrder = TaskOrder.current {
        didSet {
            taskOrder.save()
            onTaskOrderChange(taskOrder)
        }
    }

    // Shortcut
    private(set) var shortcut: Shortcut?
    var shortcutError: String?

    // AI
    var apiKey: String { didSet { saveConfig() } }
    var model: String { didSet { saveConfig() } }
    var configError: String?

    @ObservationIgnored private let onMenuBarIconChange: (Bool) -> Void
    @ObservationIgnored private let onHotCornerChange: (Bool) -> Void
    @ObservationIgnored private let onUrgencyChange: (UrgencyRule) -> Void
    @ObservationIgnored private let onTaskOrderChange: (TaskOrder) -> Void
    @ObservationIgnored private let applyShortcut: (Shortcut?) -> String?
    @ObservationIgnored let setRecording: (Bool) -> Void

    init(tab: Tab, shortcut: Shortcut?,
         onMenuBarIconChange: @escaping (Bool) -> Void,
         onHotCornerChange: @escaping (Bool) -> Void,
         onUrgencyChange: @escaping (UrgencyRule) -> Void,
         onTaskOrderChange: @escaping (TaskOrder) -> Void,
         applyShortcut: @escaping (Shortcut?) -> String?,
         setRecording: @escaping (Bool) -> Void) {
        self.tab = tab
        self.shortcut = shortcut
        self.onMenuBarIconChange = onMenuBarIconChange
        self.onHotCornerChange = onHotCornerChange
        self.onUrgencyChange = onUrgencyChange
        self.onTaskOrderChange = onTaskOrderChange
        self.applyShortcut = applyShortcut
        self.setRecording = setRecording
        let config = ConfigStore.load()
        apiKey = config.apiKey
        model = config.model
    }

    var launchAtLogin: Bool { loginStatus == .enabled || loginStatus == .requiresApproval }

    func setLaunchAtLogin(_ on: Bool) {
        loginError = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = L("로그인 항목을 바꾸지 못했어요. ({error})", ["error": error.localizedDescription])
        }
        refreshLoginStatus()
    }

    func refreshLoginStatus() { loginStatus = SMAppService.mainApp.status }

    func record(_ new: Shortcut?) {
        if let error = applyShortcut(new) {
            shortcutError = error
        } else {
            shortcut = new
            shortcutError = nil
        }
    }

    private func saveConfig() {
        do {
            try ConfigStore.save(Config(apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines), model: model))
            configError = nil
        } catch {
            configError = L("설정을 저장하지 못했어요. ({error})", ["error": error.localizedDescription])
        }
    }
}

// MARK: Settings window

struct PreferencesView: View {
    /// The tab area's height: enough for 일반 without scrolling; taller tabs (단축키,
    /// 도움말) scroll inside it. Never taller than the screen leaves room for.
    static var paneHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 900
        return max(280, min(480, screen - 200))
    }

    @Bindable var model: PreferencesModel
    let store: Store
    let onClose: () -> Void

    var body: some View {
        SheetContainer(width: 460) {
            VStack(alignment: .leading, spacing: 0) {
                SheetHeader(title: L("설정"), onClose: onClose)
                TabStrip(selection: $model.tab)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
                // Every tab gets the same height, so switching tabs never resizes the
                // window; a taller tab scrolls inside it.
                ScrollView {
                    Group {
                        switch model.tab {
                        case .general: GeneralPane(model: model)
                        case .shortcuts: ShortcutsPane(model: model)
                        case .ai: AIPane(model: model)
                        case .archive: ArchivePane(store: store, minHeight: Self.paneHeight - 32)
                        case .help: HelpPane(shortcut: model.shortcut, hotCorner: model.hotCorner) { model.tab = $0 }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 18)
                }
                .scrollBounceBehavior(.basedOnSize)
                // A tab taller than the window fades out at the bottom edge instead of
                // being cut off, so it reads as "scroll for more". A tab that fits ends
                // inside its bottom padding, which is all the fade covers.
                .mask {
                    VStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 18)
                    }
                }
                .frame(height: Self.paneHeight)
                .id(model.tab) // each tab starts at the top
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Approval may have been given in System Settings meanwhile.
            model.refreshLoginStatus()
        }
    }
}

/// Toolbar-style tabs, like a macOS settings window.
private struct TabStrip: View {
    @Binding var selection: PreferencesModel.Tab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PreferencesModel.Tab.allCases) { tab in
                TabButton(tab: tab, selected: tab == selection) { selection = tab }
            }
        }
        .padding(.horizontal, 18)
    }
}

private struct TabButton: View {
    let tab: PreferencesModel.Tab
    let selected: Bool
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 15, weight: .regular))
                    .frame(height: 18)
                Text(tab.title)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? Color.primary : over ? Color.primary.opacity(0.8) : Color.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .fill(Color.primary.opacity(selected ? 0.08 : over ? 0.04 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .animation(Theme.hoverAnimation, value: over)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A grouped list of rows, like System Settings.
private struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.fieldFill))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
    }
}

private struct SettingRow<Control: View>: View {
    let title: String
    var caption: String?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5))
                if let caption {
                    Text(caption)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(minHeight: 40)
    }
}

private struct CardDivider: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 0.5).padding(.leading, 12)
    }
}

private struct GeneralPane: View {
    @Bindable var model: PreferencesModel
    @AppStorage(AppPrefs.idleOpacityKey, store: AppPaths.defaults) private var idleOpacity = AppPrefs.idleOpacityDefault

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                SettingRow(title: L("언어")) {
                    HStack(spacing: 8) {
                        Picker("", selection: $model.language) {
                            Text(L("시스템 설정 ({language})", ["language": L10n.systemLanguage.nativeName]))
                                .tag(Language?.none)
                            Divider()
                            ForEach(Language.allCases) { language in
                                Text(language.nativeName).tag(Language?.some(language))
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .fixedSize()
                    }
                }
                CardDivider()
                SettingRow(title: L("로그인 시 자동 실행"), caption: loginCaption) {
                    Toggle("", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                if model.loginStatus == .requiresApproval {
                    HStack {
                        Spacer()
                        Button(L("로그인 항목 열기")) { SMAppService.openSystemSettingsLoginItems() }
                            .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 9)
                }
                CardDivider()
                SettingRow(title: L("메뉴 막대에 아이콘 보기"), caption: L("꺼도 패널의 톱니바퀴나 우클릭으로 설정을 열 수 있어요.")) {
                    Toggle("", isOn: $model.showsMenuBarIcon)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                CardDivider()
                SettingRow(title: L("화면 모서리로 패널 다시 열기"), caption: L("포인터를 화면 오른쪽 위 모서리로 밀면 닫은 패널이 다시 열려요.")) {
                    Toggle("", isOn: $model.hotCorner)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            if let error = model.loginError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SettingsCard {
                SettingRow(title: L("작업 순서"), caption: model.taskOrder == .dday
                           ? L("기한이 지난 작업과 마감이 가까운 작업이 위로 와요.")
                           : L("작업을 우클릭해서 맨 위로·위로·아래로 옮겨요.")) {
                    Picker("", selection: $model.taskOrder) {
                        Text(L("D-day 순")).tag(TaskOrder.dday)
                        Text(L("직접")).tag(TaskOrder.manual)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                }
                CardDivider()
                SettingRow(title: L("패널 불투명도"), caption: L("포인터가 없을 때 패널 배경의 진하기예요. 포인터를 올리면 항상 불투명해져요.")) {
                    HStack(spacing: 8) {
                        Slider(value: $idleOpacity, in: 0...1)
                            .controlSize(.small)
                            .frame(width: 110)
                        Text("\(Int((idleOpacity * 100).rounded()))%")
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    SectionLabel(L("긴급도 기준"))
                    Spacer()
                    // Always laid out, only shown when it does something: no jump when it appears.
                    Button(L("기본값으로")) { model.urgency = .standard }
                        .buttonStyle(PillButtonStyle(kind: .quiet, size: .small))
                        .reserved(visible: model.urgency != .standard)
                }
                .padding(.horizontal, 4)
                SettingsCard {
                    UrgencyRow(urgency: .relaxed, title: L("여유")) {
                        HoursStepper(value: Binding(
                            get: { model.urgency.relaxed },
                            set: { model.urgency = UrgencyRule(relaxed: $0, tight: max(model.urgency.tight, $0 + UrgencyRule.step)).clamped }),
                            range: UrgencyRule.step...(UrgencyRule.maxHours - UrgencyRule.step))
                    }
                    CardDivider()
                    UrgencyRow(urgency: .tight, title: L("빠듯")) {
                        HoursStepper(value: Binding(
                            get: { model.urgency.tight },
                            set: { model.urgency = UrgencyRule(relaxed: min(model.urgency.relaxed, $0 - UrgencyRule.step), tight: $0).clamped }),
                            range: (UrgencyRule.step * 2)...UrgencyRule.maxHours)
                    }
                    CardDivider()
                    UrgencyRow(urgency: .critical, title: L("급함")) {
                        Text(L("그 이상, 또는 기한 초과"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(L("하루에 필요한 시간(남은 단계 시간 ÷ 마감까지 남은 평일 수)으로 정해요. 단계가 없는 작업은 마감일로만 정해요."))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            SettingsCard {
                SettingRow(title: L("데이터 폴더"), caption: AppPaths.dataDir.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) {
                    Button(L("Finder에서 보기")) {
                        let dir = AppPaths.dataDir
                        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                        NSWorkspace.shared.activateFileViewerSelecting([dir])
                    }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                }
            }
        }
    }

    private var loginCaption: String? {
        model.loginStatus == .requiresApproval ? L("시스템 설정의 로그인 항목에서 허용해 주세요.") : nil
    }
}

/// One urgency level: its color dot and name, then the control that sets its limit.
private struct UrgencyRow<Control: View>: View {
    let urgency: Urgency
    let title: String
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Palette.color(urgency)).frame(width: 8, height: 8)
            Text(title).font(.system(size: 12.5))
            Spacer(minLength: 8)
            control
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(minHeight: 38)
    }
}

/// "하루 2시간 이하" with a stepper in half-hour steps.
private struct HoursStepper: View {
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        HStack(spacing: 6) {
            Text(L("하루 {hours} 이하", ["hours": UrgencyRule.label(value)]))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.secondary)
            Stepper("", value: $value, in: range, step: UrgencyRule.step)
                .labelsHidden()
                .controlSize(.small)
        }
    }
}

private struct ShortcutsPane: View {
    @Bindable var model: PreferencesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                SettingsCard {
                    SettingRow(title: L("패널로 이동"), caption: L("어느 앱에서든 눌러 패널을 키보드로 다루고, 다시 누르면 하던 앱으로 돌아가요.")) {
                        ShortcutRecorder(shortcut: model.shortcut, onRecordingChange: model.setRecording) { model.record($0) }
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let error = model.shortcutError {
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(L("눌러서 새 조합을 입력해요. Esc는 취소, ⌫는 단축키 끄기."))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 4)
                    Button(L("기본값({shortcut})", ["shortcut": Shortcut.standard.display])) { model.record(.standard) }
                        .buttonStyle(PillButtonStyle(kind: .quiet, size: .small))
                        .reserved(visible: model.shortcut != .standard)
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(L("패널 안에서"))
                    .padding(.leading, 4)
                SettingsCard {
                    KeyRow(keys: ["Tab", "↓"], text: L("다음 작업·단계"))
                    CardDivider()
                    KeyRow(keys: ["⇧Tab", "↑"], text: L("이전 작업·단계"))
                    CardDivider()
                    KeyRow(keys: ["↩"], text: L("수정"))
                    CardDivider()
                    KeyRow(keys: ["⌘↩"], text: L("완료"))
                    CardDivider()
                    KeyRow(keys: ["⌘N"], text: L("새 작업"))
                    CardDivider()
                    KeyRow(keys: ["Esc"], text: L("하던 앱으로 돌아가기"))
                    CardDivider()
                    KeyRow(keys: ["⌘W"], text: L("패널 닫기"))
                    CardDivider()
                    KeyRow(keys: ["⌘Z", "⌘⇧Z"], text: L("실행 취소 · 다시 실행"))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(L("작업 창에서"))
                    .padding(.leading, 4)
                SettingsCard {
                    KeyRow(keys: ["Tab"], text: L("이름 → 마감일 → 설명 → 버튼"))
                    CardDivider()
                    KeyRow(keys: ["←", "→"], text: L("마감일 하루씩"))
                    CardDivider()
                    KeyRow(keys: ["↑", "↓"], text: L("마감일 일주일씩"))
                    CardDivider()
                    KeyRow(keys: ["⇧←", "⇧→"], text: L("마감일 한 달씩"))
                    CardDivider()
                    KeyRow(keys: ["T"], text: L("마감일 오늘로"))
                    CardDivider()
                    KeyRow(keys: ["⌘↩"], text: L("저장"))
                }
            }
        }
    }
}

struct KeyRow: View {
    let keys: [String]
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text(text)
                .font(.system(size: 12))
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                ForEach(keys, id: \.self) { KeyCap($0) }
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 28)
    }
}

struct KeyCap: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 19)
            .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Color.primary.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
    }
}

/// Click, then press a combination. While it listens, the global shortcut is switched
/// off (or pressing it would toggle the panel instead of being recorded).
struct ShortcutRecorder: View {
    let shortcut: Shortcut?
    let onRecordingChange: (Bool) -> Void
    let onRecord: (Shortcut?) -> Void

    @State private var recording = false
    @State private var held = ""
    @State private var monitor: Any?
    @State private var over = false

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 12.5, weight: recording || shortcut == nil ? .regular : .medium))
                .foregroundStyle(recording || shortcut == nil ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 2)
            if recording {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 6, height: 6)
            }
        }
        .frame(width: 128)
        .softField(focused: recording)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(Color.primary.opacity(over && !recording ? 0.03 : 0))
                .allowsHitTesting(false)
        )
        .contentShape(Rectangle())
        .onHover { over = $0 }
        .onTapGesture { recording ? stop() : start() }
        .onDisappear { stop() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("전역 단축키"))
        .accessibilityValue(shortcut?.display ?? L("없음"))
        .accessibilityAddTraits(.isButton)
    }

    private var label: String {
        if recording { return held.isEmpty ? L("단축키 입력") : held + "…" }
        return shortcut?.display ?? L("없음")
    }

    private func start() {
        recording = true
        onRecordingChange(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            nonisolated(unsafe) let event = event
            return MainActor.assumeIsolated { handle(event) }
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        held = ""
        if recording {
            recording = false
            onRecordingChange(false)
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        if event.type == .flagsChanged {
            held = Shortcut.symbols(Shortcut.carbonModifiers(event.modifierFlags))
            return event
        }
        let bare = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        switch Int(event.keyCode) {
        case kVK_Escape where bare:
            stop()
        case kVK_Delete where bare, kVK_ForwardDelete where bare:
            onRecord(nil)
            stop()
        default:
            onRecord(Shortcut(event: event))
            stop()
        }
        return nil
    }
}

private struct AIPane: View {
    @Bindable var model: PreferencesModel

    @FocusState private var keyFocused: Bool
    @State private var models: [String] = OpenAI.fallbackModels
    @State private var loadingModels = false
    @State private var modelNote: String?
    @State private var skillCopied = false

    /// Keeps a model saved earlier selectable even when the list doesn't include it.
    private var choices: [String] {
        models.contains(model.model) ? models : [model.model] + models
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("OpenAI API 키가 있으면 작업 이름으로 단계 초안을 만들고, 제목과 설명에 자동완성을 보여 줘요. 없어도 다른 기능은 모두 쓸 수 있어요."))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    SectionLabel(L("API 키"))
                    Spacer()
                    Link(L("키 발급하기"), destination: URL(string: "https://platform.openai.com/api-keys")!)
                        .font(.system(size: 11))
                }
                .padding(.horizontal, 4)
                SecureField("", text: $model.apiKey, prompt: Text("sk-…"))
                    .textFieldStyle(.plain)
                    .focused($keyFocused)
                    .softField(focused: keyFocused)
                Text(L("이 Mac의 설정 파일에만 저장돼요."))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    SectionLabel(L("단계 초안 모델"))
                    ProgressView().controlSize(.mini).reserved(visible: loadingModels)
                    Spacer()
                }
                .padding(.horizontal, 4)
                Menu {
                    ForEach(choices, id: \.self) { name in
                        Button {
                            model.model = name
                        } label: {
                            if name == model.model {
                                Label(name, systemImage: "checkmark")
                            } else {
                                Text(name)
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(model.model)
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
                if let note = model.configError ?? modelNote {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(model.configError == nil ? Color.secondary : Color.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(L("에이전트"))
                    .padding(.horizontal, 4)
                SettingsCard {
                    SettingRow(title: L("TaskPanel 스킬"), caption: L("Claude Code 같은 에이전트가 터미널 명령으로 작업을 조회·추가·완료하게 하는 SKILL.md예요. 이 Mac의 명령 경로와 긴급도 기준이 들어가요.")) {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(AgentSkill.markdown(rule: model.urgency), forType: .string)
                            withAnimation(Theme.hoverAnimation) { skillCopied = true }
                        } label: {
                            Label(skillCopied ? L("복사됨") : L("복사"), systemImage: skillCopied ? "checkmark" : "doc.on.doc")
                                .frame(minWidth: 62)
                        }
                        .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    }
                }
                Text(L("붙여 넣을 곳 예시: {path}", ["path": AgentSkill.suggestedPath]))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 4)
            }
        }
        .task(id: skillCopied) {
            guard skillCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            withAnimation(Theme.hoverAnimation) { skillCopied = false }
        }
        .onAppear { if model.apiKey.isEmpty { keyFocused = true } }
        // Reload the account's models whenever the key changes (debounced while typing).
        .task(id: model.apiKey) { await loadModels() }
    }

    private func loadModels() async {
        let key = model.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 20 else {
            models = OpenAI.fallbackModels
            modelNote = nil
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
                modelNote = L("이 키로 쓸 수 있는 모델을 찾지 못해 기본 목록을 보여줘요.")
            } else {
                models = live
                modelNote = nil
            }
        } catch {
            guard !Task.isCancelled else { return }
            models = OpenAI.fallbackModels
            modelNote = L("모델 목록을 불러오지 못해 기본 목록을 보여줘요. ({error})", ["error": error.localizedDescription])
        }
    }
}

// MARK: Help

/// The help tab, built from the same cards as the other tabs: the app, how the panel
/// works, what the colors mean, and where the keys and the CLI are. Points to the tab
/// that holds each setting instead of repeating it.
struct HelpPane: View {
    let shortcut: Shortcut?
    let hotCorner: Bool
    let openTab: (PreferencesModel.Tab) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            hero

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(L("패널 다루기")).padding(.horizontal, 4)
                SettingsCard {
                    HelpRow(symbol: "cursorarrow", title: L("포인터 올리기"),
                            caption: L("패널이 선명해지고 아래에 +·설정·닫기 버튼이 나와요."))
                    CardDivider()
                    HelpRow(symbol: "checkmark.circle", title: L("완료하기"),
                            caption: L("단계나 작업 위에서 ‘완료’를 눌러요. 끝낸 작업은 ‘완료한 작업’ 탭으로 가요."))
                    CardDivider()
                    HelpRow(symbol: "hand.draw", title: L("옮기기"),
                            caption: L("패널 어디든 끌어서 옮겨요. 위치는 기억해요."))
                    CardDivider()
                    HelpRow(symbol: "contextualmenu.and.cursorarrow", title: L("우클릭"),
                            caption: L("작업을 수정하거나 방금 한 일을 실행 취소해요. 순서가 ‘직접’이면 옮길 수도 있어요."))
                    if hotCorner {
                        CardDivider()
                        HelpRow(symbol: "arrow.up.right.square", title: L("다시 열기"),
                                caption: L("닫은 패널은 포인터를 화면 오른쪽 위 모서리로 밀면 열려요."))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(L("키보드와 터미널")).padding(.horizontal, 4)
                SettingsCard {
                    HelpRow(symbol: "command", title: L("전역 단축키"),
                            caption: shortcut == nil ? L("꺼져 있어요. ‘단축키’ 탭에서 정할 수 있어요.")
                                                     : L("어느 앱에서든 눌러 패널을 키보드로 다뤄요.")) {
                        if let shortcut { KeyCap(shortcut.display) } else { Text(L("꺼짐")).font(.system(size: 11.5)).foregroundStyle(.secondary) }
                    }
                    CardDivider()
                    HelpRow(symbol: "keyboard", title: L("패널·작업 창의 키"),
                            caption: L("Tab으로 이동하고 ⌘↩로 완료·저장해요.")) {
                        Button(L("모두 보기")) { openTab(.shortcuts) }
                            .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    }
                    CardDivider()
                    HelpRow(symbol: "terminal", title: L("터미널"),
                            caption: L("앱이 곧 CLI예요. 바꾼 내용은 바로 패널에 보여요.")) {
                        Text("taskpanel help")
                            .font(.system(size: 11, design: .monospaced))
                            .padding(.horizontal, 6)
                            .frame(minHeight: 19)
                            .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Color.primary.opacity(0.07)))
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    /// The app, its version, and where to read more or report a problem.
    private var hero: some View {
        HStack(spacing: 14) {
            Image(nsImage: AppIcon.image)
                .resizable()
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("TaskPanel")
                        .font(.system(size: 15, weight: .semibold))
                    Text(versionLabel)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Text(L("진행 중인 작업의 현재 단계·D-day·긴급도를 늘 보이게"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    LinkPill(title: L("웹페이지"), url: AppPrefs.website)
                    LinkPill(title: "GitHub", url: AppPrefs.repository)
                    LinkPill(title: L("문제 알리기"), url: AppPrefs.issues)
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.fieldFill))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
    }

    private var versionLabel: String {
        let version = AppPrefs.version
        return version.first?.isNumber == true ? "v\(version)" : version
    }
}

/// A help row: a symbol in a small tile, a title with one line of explanation, and
/// optionally a control on the right (like SettingRow).
private struct HelpRow<Accessory: View>: View {
    let symbol: String
    let title: String
    let caption: String
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5))
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            accessory
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: 40)
    }
}

extension HelpRow where Accessory == EmptyView {
    init(symbol: String, title: String, caption: String) {
        self.init(symbol: symbol, title: title, caption: caption) { EmptyView() }
    }
}

/// A small secondary pill that opens a web page.
private struct LinkPill: View {
    let title: String
    let url: URL

    var body: some View {
        Button { NSWorkspace.shared.open(url) } label: {
            HStack(spacing: 3) {
                Text(title)
                Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .semibold))
            }
        }
        .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
        .help(url.absoluteString)
    }
}

// MARK: Icons

/// Drawn in code (the app ships no asset catalog): the panel itself, three rows with an
/// urgency dot each. Used for About, Help and the app's runtime icon.
enum AppIcon {
    /// The app's icon at the sizes AppKit picks from. Drawn into real pixel bitmaps:
    /// NSShadow sizes are in device pixels, so drawing at one size and scaling the result
    /// would let the shadow spill past the image and get cut off square.
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 512, height: 512))
        for pixels in [1024, 512, 256, 128, 64, 32] {
            let rep = bitmap(pixels: pixels)
            rep.size = image.size
            image.addRepresentation(rep)
        }
        return image
    }()

    /// One square bitmap of the icon, `pixels` wide.
    static func bitmap(pixels: Int) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// Writes an .iconset folder for iconutil (build.sh turns it into AppIcon.icns).
    static func writeIconset(to dir: String) throws {
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
                guard let png = bitmap(pixels: points * scale).representation(using: .png, properties: [:]) else { continue }
                try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
        }
    }

    /// Bottom-left origin, in pixels. Follows the macOS icon grid: the tile fills ~80%
    /// of the canvas, leaving room for its shadow.
    private static func draw(in rect: NSRect) {
        let tile = rect.insetBy(dx: rect.width * 0.098, dy: rect.height * 0.098)
        let radius = tile.width * 0.225
        let shape = NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = rect.width * 0.024
        shadow.shadowOffset = NSSize(width: 0, height: -rect.width * 0.01)
        shadow.set()
        NSColor(white: 0.14, alpha: 1).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGradient(starting: NSColor(white: 0.12, alpha: 1), ending: NSColor(white: 0.27, alpha: 1))?
            .draw(in: shape, angle: 90)
        NSColor.white.withAlphaComponent(0.1).setStroke()
        shape.lineWidth = max(1, rect.width * 0.004)
        shape.stroke()

        let rows: [(NSColor, CGFloat, CGFloat)] = [
            (NSColor(red: 0.39, green: 0.66, blue: 0.20, alpha: 1), 0.44, 0.95),
            (NSColor(red: 0.94, green: 0.64, blue: 0.16, alpha: 1), 0.34, 0.72),
            (NSColor(red: 0.90, green: 0.30, blue: 0.29, alpha: 1), 0.25, 0.5),
        ]
        let side = tile.width
        for (i, (color, length, alpha)) in rows.enumerated() {
            let y = tile.maxY - side * (0.31 + 0.19 * CGFloat(i))
            let dot = side * 0.058
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: tile.minX + side * 0.22 - dot, y: y - dot, width: dot * 2, height: dot * 2)).fill()
            let bar = NSRect(x: tile.minX + side * 0.34, y: y - side * 0.034, width: side * length, height: side * 0.068)
            NSColor.white.withAlphaComponent(alpha).setFill()
            NSBezierPath(roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2).fill()
        }
    }

    /// The same three rows as a template image for the menu bar.
    static let menuBarImage: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            for (i, length) in [8.5, 6.5, 4.5].enumerated() {
                let y = 4.5 + 4.5 * CGFloat(i)
                NSBezierPath(ovalIn: NSRect(x: 2.2, y: y - 1.6, width: 3.2, height: 3.2)).fill()
                let bar = NSRect(x: 7, y: y - 1.05, width: length, height: 2.1)
                NSBezierPath(roundedRect: bar, xRadius: 1.05, yRadius: 1.05).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "TaskPanel"
        return image
    }()
}
