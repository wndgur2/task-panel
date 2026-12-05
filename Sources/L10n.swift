import Foundation
import Observation

/// The languages TaskPanel speaks. Raw values are the file names under
/// Resources/Localization (and the codes `taskpanel --lang` takes).
enum Language: String, CaseIterable, Identifiable {
    case ko, en, ja, zhHans = "zh-Hans", zhHant = "zh-Hant", es, fr, de

    var id: Self { self }

    /// Each language's name for itself, as the language menu lists them.
    var nativeName: String {
        switch self {
        case .ko: return "한국어"
        case .en: return "English"
        case .ja: return "日本語"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .es: return "Español"
        case .fr: return "Français"
        case .de: return "Deutsch"
        }
    }

    /// For dates and numbers in this language.
    var locale: Locale { Locale(identifier: self == .zhHans ? "zh-Hans-CN" : self == .zhHant ? "zh-Hant-TW" : rawValue) }

    /// Matches a BCP 47 tag ("zh-Hant-TW", "zh-HK", "pt-BR"…) to one of ours, or nil.
    init?(tag: String) {
        let parts = tag.replacingOccurrences(of: "_", with: "-").split(separator: "-").map { $0.lowercased() }
        guard let base = parts.first else { return nil }
        if base == "zh" {
            let traditional = parts.contains("hant") || parts.contains("tw") || parts.contains("hk") || parts.contains("mo")
            self = traditional ? .zhHant : .zhHans
            return
        }
        if let exact = Language(rawValue: base) { self = exact } else { return nil }
    }
}

/// Looks up translations. Every user-facing string goes through `L(_:)`: the source text
/// is the key, and Resources/Localization/<lang>.json maps it to that language. A key a
/// file doesn't have shows as written, so nothing ever comes out blank.
///
/// The starting language: TASKPANEL_LANG (snapshots) > `--lang` (CLI) > the Settings choice
/// > the system's preferred languages > English. Settings can switch it while the app runs:
/// `L(_:)` reads `Live.shared.language`, which is observable, so every SwiftUI view that
/// shows text redraws in the new language on its own.
enum L10n {
    /// The Settings choice, shared with the CLI; absent means "follow the system".
    static let preferenceKey = "appLanguage"

    /// Set by the CLI's `--lang` before anything is looked up.
    nonisolated(unsafe) static var commandLineOverride: Language?

    static var chosen: Language? {
        get { AppPaths.defaults.string(forKey: preferenceKey).flatMap(Language.init(rawValue:)) }
        set {
            if let newValue { AppPaths.defaults.set(newValue.rawValue, forKey: preferenceKey) }
            else { AppPaths.defaults.removeObject(forKey: preferenceKey) }
        }
    }

    /// What the system would pick among ours. Read from the user's global setting, not
    /// `Locale.preferredLanguages`: that one also sees the AppleLanguages this app writes
    /// into its own domain, so it would keep reporting the last choice.
    static var systemLanguage: Language {
        let global = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication,
                                            kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        for tag in global ?? Locale.preferredLanguages {
            if let language = Language(tag: tag) { return language }
        }
        return .en
    }

    /// The language a fresh start would use.
    static var startingLanguage: Language {
        if let tag = ProcessInfo.processInfo.environment["TASKPANEL_LANG"], let language = Language(tag: tag) { return language }
        if let commandLineOverride { return commandLineOverride }
        return chosen ?? systemLanguage
    }

    /// The language strings come out in now. Views reading it redraw when it changes.
    static var language: Language { Live.shared.language }

    /// Switches every string, date and number to `language` at once.
    static func switchTo(_ language: Language) {
        guard language != Live.shared.language else { return }
        Live.shared.table = loadTable(language)
        Live.shared.language = language
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// Posted after `switchTo`, for AppKit parts SwiftUI doesn't redraw (menus, window titles).
    static let didChange = Notification.Name("TaskPanelLanguageDidChange")

    static var locale: Locale { language.locale }

    /// Resources/Localization inside the app. Found from the executable's real path, so the
    /// CLI (run through the ~/bin symlink) finds the same files.
    static var resources: URL? {
        let executable = Bundle.main.executableURL?.resolvingSymlinksInPath()
            ?? URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let url = executable.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Localization", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    fileprivate static func loadTable(_ language: Language) -> [String: String] {
        guard let url = resources?.appendingPathComponent("\(language.rawValue).json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return table
    }

    static func lookup(_ key: String, singular: Bool = false) -> String {
        let table = Live.shared.table
        if singular, let value = table[key + "|one"], !value.isEmpty { return value }
        if let value = table[key], !value.isEmpty { return value }
        return key
    }

    /// A whole localized document (Resources/Localization/<folder>/<lang>.md), falling
    /// back to Korean, then English.
    static func document(_ folder: String) -> String? {
        guard let base = resources?.appendingPathComponent(folder, isDirectory: true) else { return nil }
        for language in [language, .ko, .en] {
            if let text = try? String(contentsOf: base.appendingPathComponent("\(language.rawValue).md"), encoding: .utf8) {
                return text
            }
        }
        return nil
    }

    /// The current language and its table. Created on first use, after the CLI has read
    /// `--lang`.
    @Observable
    final class Live: @unchecked Sendable {
        nonisolated(unsafe) static let shared = Live()
        var language: Language
        /// Observed too: `L(_:)` reads only this, so a view showing text redraws when it changes.
        var table: [String: String]

        private init() {
            let language = L10n.startingLanguage
            self.language = language
            table = L10n.loadTable(language)
        }
    }
}

/// The text for `key` in the current language, with `{name}` placeholders filled in.
/// When a `count` or `days` argument is 1, a "<key>|one" entry (the singular form, for
/// languages that need one) wins over the plain entry.
func L(_ key: String, _ arguments: KeyValuePairs<String, Any> = [:]) -> String {
    let singular = arguments.contains { ($0.key == "count" || $0.key == "days") && ($0.value as? Int) == 1 }
    var text = L10n.lookup(key, singular: singular)
    for (name, value) in arguments {
        text = text.replacingOccurrences(of: "{\(name)}", with: "\(value)")
    }
    return text
}
