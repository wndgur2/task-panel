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

/// How much work is left against the weekdays left before the due date.
struct Pace {
    /// False for a task created without steps: it has no hour estimate, so its urgency
    /// comes from the due date alone.
    let hasSteps: Bool
    let remainingHours: Double
    let workdays: Int
    let daysLeft: Int

    /// Hours needed per remaining weekday: up to 2h is relaxed, up to 4h is tight, more is critical.
    static let relaxedPerDay = 2.0
    static let tightPerDay = 4.0

    init(due: Date, steps: [Step], now: Date, calendar: Calendar = .current) {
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
        if perDay > Pace.tightPerDay { return .critical }
        if perDay > Pace.relaxedPerDay { return .tight }
        return .relaxed
    }
}

enum Fmt {
    static func hours(_ h: Double) -> String {
        let r = (h * 10).rounded() / 10
        return r == r.rounded() ? "\(Int(r))h" : String(format: "%.1fh", r)
    }

    static func dday(_ daysLeft: Int) -> String {
        daysLeft == 0 ? "D-day" : daysLeft > 0 ? "D-\(daysLeft)" : "D+\(-daysLeft)"
    }

    static func pace(_ p: Pace) -> String {
        if !p.hasSteps {
            return p.daysLeft < 0 ? "기한 \(-p.daysLeft)일 지남" : "평일 \(p.workdays)일"
        }
        if p.remainingHours <= 0 { return "남은 작업 없음" }
        let left = "남은 \(hours(p.remainingHours))"
        if p.daysLeft < 0 { return "\(left) · 기한 \(-p.daysLeft)일 지남" }
        guard let perDay = p.hoursPerDay else { return "\(left) · 남은 평일 없음" }
        return "\(left) · 평일 \(p.workdays)일 · 하루 \(hours(perDay))"
    }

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
        return .standard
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
    static func load() throws -> [WorkItem] { try file.load() }
    static func save(_ items: [WorkItem]) throws { try file.save(items) }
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
    var now = Date()

    /// Last file versions this store read or wrote; anything newer came from the CLI.
    @ObservationIgnored private var knownVersion: Date?
    @ObservationIgnored private var knownArchiveVersion: Date?

    init() {
        load()
        loadArchive()
    }

    func pace(_ item: WorkItem) -> Pace { Pace(due: item.due, steps: item.steps, now: now) }

    /// Picks up edits made outside the app (the CLI / chat skill).
    func reloadIfChanged() {
        if ItemsFile.modificationDate != knownVersion { load() }
        if ArchiveFile.modificationDate != knownArchiveVersion { loadArchive() }
    }

    func upsert(_ item: WorkItem) {
        reloadIfChanged()
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i] = item
        } else {
            items.insert(item, at: 0)
        }
        save()
    }

    func delete(_ id: UUID) {
        reloadIfChanged()
        items.removeAll { $0.id == id }
        save()
    }

    func setDone(_ itemID: UUID, step stepID: UUID, _ done: Bool) {
        reloadIfChanged()
        guard let i = items.firstIndex(where: { $0.id == itemID }),
              let j = items[i].steps.firstIndex(where: { $0.id == stepID }) else { return }
        items[i].steps[j].done = done
        save()
    }

    /// Moves the item to `index` (clamped), as the row menu's top / up / down do.
    func move(_ id: UUID, toIndex index: Int) {
        reloadIfChanged()
        guard let from = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: from)
        items.insert(item, at: min(max(index, 0), items.count))
        save()
    }

    /// Takes the task off the panel into the archive. Its steps are kept as they were,
    /// so restoring brings it back unchanged.
    func complete(_ id: UUID) {
        reloadIfChanged()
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
        guard let i = archive.firstIndex(where: { $0.id == id }) else { return }
        var item = archive.remove(at: i)
        item.completedAt = nil
        items.insert(item, at: 0)
        save()
        saveArchive()
    }

    private func load() {
        knownVersion = ItemsFile.modificationDate
        if let loaded = Self.read(ItemsFile.file) {
            items = loaded
        } else {
            knownVersion = nil
        }
    }

    private func loadArchive() {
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
