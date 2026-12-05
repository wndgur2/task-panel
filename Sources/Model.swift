import Foundation
import Observation

struct Step: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var hours: Double
    var done = false
}

struct WorkItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var due: Date
    var note: String = ""
    var steps: [Step]
    /// Set when the task is completed and moved to the archive.
    var completedAt: Date?

    var currentIndex: Int? { steps.firstIndex { !$0.done } }
    var currentStep: Step? { currentIndex.map { steps[$0] } }
}

enum Urgency {
    case relaxed, tight, critical, finished
}

/// Hours needed per remaining weekday that still count as relaxed (green) and tight
/// (yellow); anything above is critical. Set in Settings → 일반, shared with the CLI.
struct UrgencyRule: Equatable {
    var relaxed: Double
    var tight: Double

    static let standard = UrgencyRule(relaxed: 2, tight: 4)

    /// "2시간", "2.5시간"
    static func label(_ hours: Double) -> String {
        L("{hours}시간", ["hours": Fmt.number(hours)])
    }
    static let step = 0.5
    static let maxHours = 12.0

    private static let relaxedKey = "urgencyRelaxedHours"
    private static let tightKey = "urgencyTightHours"

    static var current: UrgencyRule {
        let defaults = AppPaths.defaults
        let relaxed = defaults.object(forKey: relaxedKey) as? Double ?? standard.relaxed
        let tight = defaults.object(forKey: tightKey) as? Double ?? standard.tight
        return UrgencyRule(relaxed: relaxed, tight: tight).clamped
    }

    func save() {
        AppPaths.defaults.set(relaxed, forKey: Self.relaxedKey)
        AppPaths.defaults.set(tight, forKey: Self.tightKey)
    }

    /// Keeps relaxed below tight, both within a workday's reach.
    var clamped: UrgencyRule {
        let r = min(max(relaxed, Self.step), Self.maxHours - Self.step)
        let t = min(max(tight, r + Self.step), Self.maxHours)
        return UrgencyRule(relaxed: r, tight: t)
    }
}

/// The panel's task order. By D-day (the default) the list keeps itself sorted on every
/// save, in the app and the CLI alike, so list numbers always match the panel. Manual is
/// the order the user sets with the row menu / `taskpanel move`. Shared with the CLI.
enum TaskOrder: String {
    case dday, manual

    private static let key = "taskOrder"

    static var current: TaskOrder {
        AppPaths.defaults.string(forKey: key).flatMap(TaskOrder.init(rawValue:)) ?? .dday
    }

    func save() { AppPaths.defaults.set(rawValue, forKey: Self.key) }

    /// By D-day: overdue first, then the nearest due date; on the same day the more
    /// urgent task first; finished tasks (every step done) last. Ties keep their order.
    func apply(_ items: [WorkItem], now: Date = Date(), rule: UrgencyRule = .current) -> [WorkItem] {
        guard self == .dday else { return items }
        let calendar = Calendar.current
        func rank(_ urgency: Urgency) -> Int {
            switch urgency {
            case .critical: return 0
            case .tight: return 1
            case .relaxed: return 2
            case .finished: return 3
            }
        }
        let keyed = items.enumerated().map { index, item -> (item: WorkItem, finished: Bool, day: Date, rank: Int, index: Int) in
            let urgency = Pace(due: item.due, steps: item.steps, now: now, rule: rule).urgency
            return (item, urgency == .finished, calendar.startOfDay(for: item.due), rank(urgency), index)
        }
        return keyed.sorted { a, b in
            if a.finished != b.finished { return !a.finished }
            if a.day != b.day { return a.day < b.day }
            if a.rank != b.rank { return a.rank < b.rank }
            return a.index < b.index
        }.map(\.item)
    }
}

/// How much work is left against the weekdays left before the due date.
struct Pace {
    /// False for a task created without steps: it has no hour estimate, so its urgency
    /// comes from the due date alone.
    let hasSteps: Bool
    let remainingHours: Double
    let workdays: Int
    let daysLeft: Int
    /// Hours needed per remaining weekday: up to `relaxed` is relaxed, up to `tight` is tight, more is critical.
    let rule: UrgencyRule

    init(due: Date, steps: [Step], now: Date, rule: UrgencyRule = .current, calendar: Calendar = .current) {
        self.rule = rule
        hasSteps = !steps.isEmpty
        remainingHours = steps.filter { !$0.done }.reduce(0) { $0 + max(0, $1.hours) }
        let start = calendar.startOfDay(for: now)
        let end = calendar.startOfDay(for: due)
        daysLeft = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        var count = 0
        var day = start
        while day <= end {
            if !calendar.isDateInWeekend(day) { count += 1 }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        workdays = count
    }

    var hoursPerDay: Double? { workdays > 0 ? remainingHours / Double(workdays) : nil }

    var urgency: Urgency {
        if !hasSteps {
            // Overdue is critical, due today is tight, anything later is relaxed.
            return daysLeft < 0 ? .critical : daysLeft == 0 ? .tight : .relaxed
        }
        if remainingHours <= 0 { return .finished }
        guard daysLeft >= 0, let perDay = hoursPerDay else { return .critical }
        if perDay > rule.tight { return .critical }
        if perDay > rule.relaxed { return .tight }
        return .relaxed
    }
}

enum Fmt {
    /// "6", "1.5" (or "1,5" where the language writes it so), at most one decimal.
    static func number(_ x: Double) -> String {
        x.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(L10n.locale))
    }

    static func hours(_ h: Double) -> String { number(h) + "h" }

    /// "6시간", "1.5시간": for sentences (the compact "6h" stays in lists).
    static func longHours(_ h: Double) -> String {
        L("{hours}시간", ["hours": number(h)])
    }

    static func dday(_ daysLeft: Int) -> String {
        daysLeft == 0 ? L("D-day") : daysLeft > 0 ? L("D-{days}", ["days": daysLeft]) : L("D+{days}", ["days": -daysLeft])
    }

    /// One figure: the hours left (or, for a task without steps, the weekdays left).
    /// Hours per day still decides the urgency color, but isn't shown.
    static func pace(_ p: Pace) -> String {
        if !p.hasSteps {
            if p.daysLeft < 0 { return L("기한 {days}일 지남", ["days": -p.daysLeft]) }
            // No weekday left (due on a weekend day today/tomorrow): nothing worth saying.
            return p.workdays > 0 ? L("평일 {days}일", ["days": p.workdays]) : ""
        }
        if p.remainingHours <= 0 { return L("남은 작업 없음") }
        return L("남은 {hours}", ["hours": longHours(p.remainingHours)])
    }

    /// A date formatter for `template` in the current language, made once per language.
    static func localDate(_ template: String) -> DateFormatter {
        let key = "\(L10n.language.rawValue) \(template)"
        if let cached = localDates[key] { return cached }
        let f = DateFormatter()
        f.locale = L10n.locale
        f.setLocalizedDateFormatFromTemplate(template)
        localDates[key] = f
        return f
    }
    nonisolated(unsafe) private static var localDates: [String: DateFormatter] = [:]

    static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

enum AppPaths {
    /// Test runs (TASKPANEL_DATA_DIR set) keep panel position and open details apart
    /// from the installed app's.
    static let defaults: UserDefaults = {
        if let custom = ProcessInfo.processInfo.environment["TASKPANEL_DATA_DIR"], !custom.isEmpty {
            return UserDefaults(suiteName: "local.taskpanel.test") ?? .standard
        }
        // The CLI runs through a ~/bin symlink, outside the bundle, so its own .standard
        // would be a different domain; point it at the app's settings explicitly.
        if Bundle.main.bundleIdentifier == "local.taskpanel" { return .standard }
        return UserDefaults(suiteName: "local.taskpanel") ?? .standard
    }()

    /// TASKPANEL_DATA_DIR overrides the location, so a test run never touches real data.
    static var dataDir: URL {
        if let custom = ProcessInfo.processInfo.environment["TASKPANEL_DATA_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TaskPanel", isDirectory: true)
    }
}

/// A JSON list of tasks in the data folder. Writes are atomic.
struct TaskFile {
    let name: String

    var url: URL { AppPaths.dataDir.appendingPathComponent(name) }

    func load() throws -> [WorkItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([WorkItem].self, from: data)
    }

    func save(_ items: [WorkItem]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(items).write(to: url, options: .atomic)
    }

    var modificationDate: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}

/// items.json: the tasks on the panel, shared by the app and the `taskpanel` CLI.
enum ItemsFile {
    static let file = TaskFile(name: "items.json")
    static var url: URL { file.url }
    /// Read in the panel's order too, so list numbers match the panel even for a file
    /// saved while the order was manual.
    static func load() throws -> [WorkItem] { TaskOrder.current.apply(try file.load()) }
    /// Saved in the panel's order (sorted, unless the order is manual).
    static func save(_ items: [WorkItem]) throws { try file.save(TaskOrder.current.apply(items)) }
    static var modificationDate: Date? { file.modificationDate }
}

/// archive.json: completed tasks, newest first. Seen only in the archive sheet (and the CLI).
enum ArchiveFile {
    static let file = TaskFile(name: "archive.json")
    static func load() throws -> [WorkItem] { try file.load() }
    static func save(_ items: [WorkItem]) throws { try file.save(items) }
    static var modificationDate: Date? { file.modificationDate }
}

@MainActor
@Observable
final class Store {
    var items: [WorkItem] = []
    /// Completed tasks, newest first.
    var archive: [WorkItem] = []
    /// Refreshed when the day changes, so D-day and pace roll over at midnight.
    var now = Date() {
        didSet { if order == .dday { resort() } } // same-day urgency ties can flip overnight
    }
    /// Mirrors Settings so rows recolor as soon as the thresholds change.
    var urgencyRule = UrgencyRule.current {
        didSet { if order == .dday { resort() } }
    }
    /// Mirrors Settings; by D-day the rows' reorder items are hidden.
    var order = TaskOrder.current {
        didSet { resort() }
    }

    /// Last file versions this store read or wrote; anything newer came from the CLI.
    @ObservationIgnored private var knownVersion: Date?
    @ObservationIgnored private var knownArchiveVersion: Date?

    /// ⌘Z / ⌘⇧Z for every change made in the app (complete, delete, reorder, edit,
    /// archive…). The panel and settings windows hand this to AppKit, so the standard
    /// undo:/redo: actions reach it. A change from the CLI clears it: undoing past an
    /// outside edit would silently throw that edit away.
    @ObservationIgnored let undoManager: UndoManager = {
        let manager = UndoManager()
        manager.levelsOfUndo = 50
        return manager
    }()

    private struct Snapshot {
        var items: [WorkItem]
        var archive: [WorkItem]
    }

    /// "실행 취소: 작업 완료" for menus; nil when there's nothing to undo (or redo).
    private(set) var undoTitle: String?
    private(set) var redoTitle: String?

    private func refreshHistoryTitles() {
        undoTitle = undoManager.canUndo ? L("실행 취소: {action}", ["action": undoManager.undoActionName]) : nil
        redoTitle = undoManager.canRedo ? L("다시 실행: {action}", ["action": undoManager.redoActionName]) : nil
    }

    init() {
        load()
        loadArchive()
    }

    func pace(_ item: WorkItem) -> Pace { Pace(due: item.due, steps: item.steps, now: now, rule: urgencyRule) }

    /// Picks up edits made outside the app (the CLI / chat skill).
    func reloadIfChanged() {
        if ItemsFile.modificationDate != knownVersion { load() }
        if ArchiveFile.modificationDate != knownArchiveVersion { loadArchive() }
    }

    func upsert(_ item: WorkItem) {
        reloadIfChanged()
        checkpoint(items.contains { $0.id == item.id } ? L("작업 변경") : L("작업 추가"))
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i] = item
        } else {
            items.insert(item, at: 0)
        }
        save()
    }

    func delete(_ id: UUID) {
        reloadIfChanged()
        checkpoint(L("작업 삭제"))
        items.removeAll { $0.id == id }
        save()
    }

    func setDone(_ itemID: UUID, step stepID: UUID, _ done: Bool) {
        reloadIfChanged()
        checkpoint(done ? L("단계 완료") : L("단계 되돌리기"))
        guard let i = items.firstIndex(where: { $0.id == itemID }),
              let j = items[i].steps.firstIndex(where: { $0.id == stepID }) else { return }
        items[i].steps[j].done = done
        save()
    }

    /// Moves the item to `index` (clamped), as the row menu's top / up / down do.
    func move(_ id: UUID, toIndex index: Int) {
        reloadIfChanged()
        checkpoint(L("순서 바꾸기"))
        guard let from = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: from)
        items.insert(item, at: min(max(index, 0), items.count))
        save()
    }

    /// Takes the task off the panel into the archive. Its steps are kept as they were,
    /// so restoring brings it back unchanged.
    func complete(_ id: UUID) {
        reloadIfChanged()
        checkpoint(L("작업 완료"))
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: i)
        item.completedAt = Date()
        archive.insert(item, at: 0)
        // Archive first: a failure in between leaves a duplicate, never a lost task.
        saveArchive()
        save()
    }

    /// Puts an archived task back at the top of the panel.
    func restore(_ id: UUID) {
        reloadIfChanged()
        checkpoint(L("완료한 작업 되돌리기"))
        guard let i = archive.firstIndex(where: { $0.id == id }) else { return }
        var item = archive.remove(at: i)
        item.completedAt = nil
        items.insert(item, at: 0)
        save()
        saveArchive()
    }

    /// Removes one completed task for good.
    func deleteArchived(_ id: UUID) {
        reloadIfChanged()
        checkpoint(L("완료한 작업 삭제"))
        archive.removeAll { $0.id == id }
        saveArchive()
    }

    /// Empties the archive for good.
    func clearArchive() {
        reloadIfChanged()
        checkpoint(L("완료한 작업 전체 삭제"))
        archive.removeAll()
        saveArchive()
    }

    /// Records the state about to change, so ⌘Z can bring it back. Call after
    /// reloadIfChanged(), before the change.
    private func checkpoint(_ name: String) {
        let before = Snapshot(items: items, archive: archive)
        undoManager.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { store.revert(to: before, name: name) }
        }
        undoManager.setActionName(name)
        refreshHistoryTitles()
    }

    /// Puts a recorded state back, and records the current one so the step can be redone
    /// (UndoManager files a registration made while undoing as a redo).
    private func revert(to snapshot: Snapshot, name: String) {
        let current = Snapshot(items: items, archive: archive)
        undoManager.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { store.revert(to: current, name: name) }
        }
        undoManager.setActionName(name)
        let itemsChanged = items != snapshot.items
        let archiveChanged = archive != snapshot.archive
        items = snapshot.items
        archive = snapshot.archive
        if archiveChanged { saveArchive() }
        if itemsChanged { save() }
    }

    /// Undo/redo, first picking up CLI edits (which clear the history).
    func undo() -> Bool {
        reloadIfChanged()
        guard undoManager.canUndo else { return false }
        undoManager.undo()
        refreshHistoryTitles()
        return true
    }

    func redo() -> Bool {
        reloadIfChanged()
        guard undoManager.canRedo else { return false }
        undoManager.redo()
        refreshHistoryTitles()
        return true
    }

    /// Puts the list in the panel's order after a settings change. Not undoable: it
    /// follows the setting, and undo wouldn't keep a sorted list unsorted anyway.
    private func resort() {
        let sorted = order.apply(items, now: now, rule: urgencyRule)
        guard sorted != items else { return }
        items = sorted
        save()
    }

    private func load() {
        undoManager.removeAllActions()
        refreshHistoryTitles()
        knownVersion = ItemsFile.modificationDate
        if let loaded = Self.read(ItemsFile.file) {
            items = order.apply(loaded, now: now, rule: urgencyRule)
        } else {
            knownVersion = nil
        }
    }

    private func loadArchive() {
        undoManager.removeAllActions()
        refreshHistoryTitles()
        knownArchiveVersion = ArchiveFile.modificationDate
        if let loaded = Self.read(ArchiveFile.file) {
            archive = loaded
        } else {
            knownArchiveVersion = nil
        }
    }

    /// nil when the file can't be decoded; it is moved aside instead of being
    /// overwritten on the next save.
    private static func read(_ file: TaskFile) -> [WorkItem]? {
        do {
            return try file.load()
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            try? FileManager.default.moveItem(at: file.url, to: file.url.appendingPathExtension("broken-\(stamp)"))
            return nil
        }
    }

    private func save() {
        // Every change lands in the panel's order (a new task, a changed due date, a step
        // done that changes the urgency…), in the same animation as the change itself.
        items = order.apply(items, now: now, rule: urgencyRule)
        do {
            try ItemsFile.save(items)
            knownVersion = ItemsFile.modificationDate
        } catch {
            NSLog("TaskPanel: save failed: \(error)")
        }
    }

    private func saveArchive() {
        do {
            try ArchiveFile.save(archive)
            knownArchiveVersion = ArchiveFile.modificationDate
        } catch {
            NSLog("TaskPanel: archive save failed: \(error)")
        }
    }
}

/// A compact digest of the user's tasks for autocomplete prompts, so suggestions pick up
/// their own vocabulary (product names, systems, jargon). Highest-priority tasks first,
/// capped so the prompt stays small and fast.
enum CompletionContext {
    static func make(from items: [WorkItem], excluding id: UUID? = nil, limit: Int = 1500) -> String {
        var lines: [String] = []
        var length = 0
        for item in items where item.id != id {
            var line = "- \(item.title)"
            let note = item.note.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            if !note.isEmpty { line += ": " + String(note.prefix(80)) }
            if !item.steps.isEmpty { line += " (단계: " + item.steps.map(\.title).joined(separator: ", ") + ")" }
            guard length + line.count <= limit else { break }
            lines.append(line)
            length += line.count + 1
        }
        return lines.joined(separator: "\n")
    }
}
