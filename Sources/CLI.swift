import Foundation

/// `taskpanel` — the command-line side of TaskPanel, used directly or by the chat skill.
/// It edits the same items.json the app shows; the running app picks changes up within
/// a second. Tasks are addressed by list number (1 = top), id prefix, or title.
enum CLI {
    static let usage = """
    usage: taskpanel <command> [options]   (add --json for machine-readable output, --lang <code> for the language)

      list                                   all tasks with steps and pace
      show <task>                            one task
      add <title> --due <date> [--note <text>] [--step "<title>=<hours>"]... [--draft] [--bottom]   (steps optional)
      edit <task> [--title <t>] [--due <date>] [--note <text>]
      rm <task>
      move <task> <top|bottom|up|down|N>     only when the order is manual (Settings → General)
      step add <task> <title> [--hours <h>] [--at <n>]
      step edit <task> <n> [--title <t>] [--hours <h>]
      step rm <task> <n>
      done <task> [<n>...]                   complete steps (default: the current one)
      undo <task> <n>...                     reopen steps
      complete <task>                        complete the task: off the panel, into the archive
      archived                               completed tasks, newest first
      restore <archived>                     put a completed task back at the top of the panel
      draft <title> --due <date> [--note <text>]   AI step draft, not saved
      models                                 OpenAI models offered in settings
      suggest title <typed> | suggest note --title <t> [<typed>] [--repeat N]   inline autocomplete (model, latency)
      context                                what autocomplete sends about your other tasks

    <task>: list number, id prefix, or (part of) the title
    <archived>: number in `archived`, id prefix, or (part of) the title
    <date>: YYYY-MM-DD, today, tomorrow, +N (days), or a weekday like fri
    <code>: ko, en, ja, zh-Hans, zh-Hant, es, fr, de (default: the app's language setting)
    """

    private static let commands: Set<String> = [
        "list", "show", "add", "edit", "rm", "move", "step", "done", "undo", "complete", "archived", "restore", "draft", "models", "suggest", "context", "help",
        "--help", "-h",
    ]

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ message: String) { description = message }
    }

    /// Returns false when the arguments aren't a CLI command, so the app starts instead.
    static func run() -> Bool {
        var args = Array(CommandLine.arguments.dropFirst())
        // --lang before anything is looked up: the language is fixed once read.
        if let i = args.firstIndex(of: "--lang"), i + 1 < args.count {
            L10n.commandLineOverride = Language(tag: args[i + 1])
            args.removeSubrange(i...(i + 1))
        }
        guard let command = args.first, commands.contains(command) else { return false }
        args.removeFirst()
        let json = args.contains("--json")
        args.removeAll { $0 == "--json" }
        do {
            let output = try execute(command, &args, json: json)
            if !output.isEmpty { print(output) }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("taskpanel: \(error)\n".utf8))
            exit(1)
        }
    }

    // MARK: Commands

    private static func execute(_ command: String, _ args: inout [String], json: Bool) throws -> String {
        switch command {
        case "help", "--help", "-h":
            return L(usage)
        case "list":
            let items = try ItemsFile.load()
            return json ? encode(items.enumerated().map { describe($1, index: $0) }) : listText(items)
        case "show":
            let items = try ItemsFile.load()
            let i = try resolve(try positional(&args, "task"), in: items)
            return render(items[i], index: i, json: json)
        case "add":
            return try add(&args, json: json)
        case "edit":
            return try mutate(&args, json: json) { item, args in
                if let title = try option(&args, "--title") { item.title = title }
                if let due = try option(&args, "--due") { item.due = try parseDate(due) }
                if let note = try option(&args, "--note") { item.note = note }
            }
        case "rm":
            var items = try ItemsFile.load()
            let i = try resolve(try positional(&args, "task"), in: items)
            let removed = items.remove(at: i)
            try ItemsFile.save(items)
            return json ? encode(["removed": removed.title]) : L("삭제함: {title}", ["title": removed.title])
        case "move":
            if TaskOrder.current == .dday {
                throw Failure(L("작업이 D-day 순으로 자동 정렬되고 있어요. 순서를 직접 정하려면 설정 → 일반 → 작업 순서를 '직접'으로 바꾸세요."))
            }
            var items = try ItemsFile.load()
            let i = try resolve(try positional(&args, "task"), in: items)
            let target = try positional(&args, "position")
            let to: Int
            switch target {
            case "top": to = 0
            case "bottom": to = items.count - 1
            case "up": to = max(i - 1, 0)
            case "down": to = min(i + 1, items.count - 1)
            default:
                guard let n = Int(target), n >= 1 else { throw Failure(L("position must be top, bottom, up, down or a number")) }
                to = min(n - 1, items.count - 1)
            }
            let item = items.remove(at: i)
            items.insert(item, at: to)
            try ItemsFile.save(items)
            return json ? encode(items.enumerated().map { describe($1, index: $0) }) : listText(items)
        case "step":
            return try step(&args, json: json)
        case "done", "undo":
            let done = command == "done"
            return try mutate(&args, json: json) { item, args in
                var numbers = try args.map { arg -> Int in
                    guard let n = Int(arg) else { throw Failure(L("step numbers must be integers: {arg}", ["arg": arg])) }
                    return n
                }
                args.removeAll()
                if item.steps.isEmpty { throw Failure(L("this task has no steps")) }
                if numbers.isEmpty {
                    guard done, let current = item.currentIndex else {
                        throw Failure(done ? L("all steps are already done") : L("say which step numbers to reopen"))
                    }
                    numbers = [current + 1]
                }
                for n in numbers {
                    guard item.steps.indices.contains(n - 1) else { throw Failure(L("no step {n} (has {count})", ["n": n, "count": item.steps.count])) }
                    item.steps[n - 1].done = done
                }
            }
        case "complete":
            var items = try ItemsFile.load()
            let i = try resolve(try positional(&args, "task"), in: items)
            try rejectLeftovers(args)
            var item = items.remove(at: i)
            item.completedAt = Date()
            var archive = try ArchiveFile.load()
            archive.insert(item, at: 0)
            // Archive first: a failure in between leaves a duplicate, never a lost task.
            try ArchiveFile.save(archive)
            try ItemsFile.save(items)
            return json ? encode(describe(item, index: 0)) : L("완료함: {title}", ["title": item.title])
        case "archived":
            let archive = try ArchiveFile.load()
            return json ? encode(archive.enumerated().map { describe($1, index: $0) }) : archivedText(archive)
        case "restore":
            var archive = try ArchiveFile.load()
            guard !archive.isEmpty else { throw Failure(L("there are no completed tasks")) }
            let i = try resolve(try positional(&args, "completed task"), in: archive)
            try rejectLeftovers(args)
            var item = archive.remove(at: i)
            item.completedAt = nil
            var items = try ItemsFile.load()
            items.insert(item, at: 0)
            try ItemsFile.save(items)
            try ArchiveFile.save(archive)
            return render(item, index: 0, json: json)
        case "draft":
            let title = try positional(&args, "title")
            let due = try parseDate(try require(&args, "--due"))
            let note = try option(&args, "--note") ?? ""
            let steps = try draft(title: title, note: note, due: due)
            return json ? encode(steps) : steps.enumerated().map { "\($0 + 1). \($1.title) (\(Fmt.hours($1.hours)))" }.joined(separator: "\n")
        case "context":
            return CompletionContext.make(from: try ItemsFile.load())
        case "suggest":
            let kind = try positional(&args, "title or note")
            let repeats = max(1, Int(try option(&args, "--repeat") ?? "1") ?? 1)
            let config = ConfigStore.load()
            let context = CompletionContext.make(from: (try? ItemsFile.load()) ?? [])
            let field: CompletionField
            let title: String, note: String
            switch kind {
            case "title":
                field = .title
                title = args.first ?? ""
                note = ""
            case "note":
                field = .note
                title = try require(&args, "--title")
                note = args.first ?? ""
            default:
                throw Failure(L("suggest takes 'title' or 'note'"))
            }
            // The first call also fetches the model list and opens the connection, as the
            // app does when the editor opens; later calls show the warm, in-app latency.
            var timings: [Int] = []
            var model = "", text = ""
            for _ in 0..<repeats {
                let started = Date()
                (model, text) = try blocking {
                    let model = await Completer.shared.model(apiKey: config.apiKey)
                    let result = try await Completer.shared.suggest(field, title: title, note: note, context: context, apiKey: config.apiKey)
                    // What the editor would show after the typed text.
                    let typed = field == .title ? title : note
                    let combined = result.base + result.text
                    let visible = Hangul.isPrefix(typed, of: combined) && combined.count > typed.count
                        ? String(combined.dropFirst(typed.count)) : ""
                    return (model, visible)
                }
                timings.append(Int(Date().timeIntervalSince(started) * 1000))
            }
            let ms = timings.map(String.init).joined(separator: "/")
            return json ? encode(["model": model, "suggestion": text, "ms": "\(ms)"]) : "[\(model), \(ms)ms] «\(field == .title ? title : note)» + «\(text)»"
        case "models":
            let config = ConfigStore.load()
            let models = try blocking { try await OpenAI.listModels(apiKey: config.apiKey) }
            return json ? encode(models) : models.joined(separator: "\n")
        default:
            throw Failure(L(usage))
        }
    }

    private static func add(_ args: inout [String], json: Bool) throws -> String {
        let title = try positional(&args, "title")
        let due = try parseDate(try require(&args, "--due"))
        let note = try option(&args, "--note") ?? ""
        let useDraft = flag(&args, "--draft")
        let atBottom = flag(&args, "--bottom")
        var steps: [Step] = []
        while let spec = try option(&args, "--step") {
            steps.append(try parseStep(spec))
        }
        if steps.isEmpty && useDraft {
            steps = try draft(title: title, note: note, due: due).map { Step(title: $0.title, hours: $0.hours) }
        }
        try rejectLeftovers(args)
        var items = try ItemsFile.load()
        let item = WorkItem(title: title, due: due, note: note, steps: steps)
        if atBottom { items.append(item) } else { items.insert(item, at: 0) }
        try ItemsFile.save(items)
        let index = items.firstIndex { $0.id == item.id }!
        return render(item, index: index, json: json)
    }

    private static func step(_ args: inout [String], json: Bool) throws -> String {
        let action = try positional(&args, "step action (add, edit, rm)")
        switch action {
        case "add":
            return try mutate(&args, json: json) { item, args in
                let title = try positional(&args, "step title")
                let hours = try option(&args, "--hours").map(parseHours) ?? 1
                let step = Step(title: title, hours: hours)
                if let at = try option(&args, "--at") {
                    guard let n = Int(at), n >= 1 else { throw Failure(L("--at must be a step number")) }
                    item.steps.insert(step, at: min(n - 1, item.steps.count))
                } else {
                    item.steps.append(step)
                }
            }
        case "edit":
            return try mutate(&args, json: json) { item, args in
                let n = try stepNumber(&args, in: item)
                if let title = try option(&args, "--title") { item.steps[n].title = title }
                if let hours = try option(&args, "--hours") { item.steps[n].hours = try parseHours(hours) }
            }
        case "rm":
            return try mutate(&args, json: json) { item, args in
                let n = try stepNumber(&args, in: item)
                item.steps.remove(at: n)
            }
        default:
            throw Failure(L("unknown step action '{action}' (add, edit, rm)", ["action": action]))
        }
    }

    /// Loads, resolves the task in the first positional argument, applies `change`, saves.
    private static func mutate(_ args: inout [String], json: Bool,
                               _ change: (inout WorkItem, inout [String]) throws -> Void) throws -> String {
        var items = try ItemsFile.load()
        let i = try resolve(try positional(&args, "task"), in: items)
        try change(&items[i], &args)
        try rejectLeftovers(args)
        try ItemsFile.save(items)
        return render(items[i], index: i, json: json)
    }

    // MARK: Resolving

    static func resolve(_ query: String, in items: [WorkItem]) throws -> Int {
        guard !items.isEmpty else { throw Failure(L("there are no tasks")) }
        if let n = Int(query) {
            guard items.indices.contains(n - 1) else { throw Failure(L("no task {n} (there are {count})", ["n": n, "count": items.count])) }
            return n - 1
        }
        let lower = query.lowercased()
        if lower.count >= 4, case let byID = items.indices.filter({ items[$0].id.uuidString.lowercased().hasPrefix(lower) }), byID.count == 1 {
            return byID[0]
        }
        if let exact = items.firstIndex(where: { $0.title.lowercased() == lower }) { return exact }
        let matches = items.indices.filter { items[$0].title.lowercased().contains(lower) }
        switch matches.count {
        case 1: return matches[0]
        case 0: throw Failure(L("no task matches '{query}'", ["query": query]))
        default:
            let names = matches.map { "\($0 + 1). \(items[$0].title)" }.joined(separator: ", ")
            throw Failure(L("'{query}' matches several tasks: {names}", ["query": query, "names": names]))
        }
    }

    private static func stepNumber(_ args: inout [String], in item: WorkItem) throws -> Int {
        let raw = try positional(&args, "step number")
        guard let n = Int(raw), item.steps.indices.contains(n - 1) else {
            throw Failure(L("no step {raw} (has {count})", ["raw": raw, "count": item.steps.count]))
        }
        return n - 1
    }

    // MARK: Parsing

    private static func positional(_ args: inout [String], _ name: String) throws -> String {
        guard let i = args.firstIndex(where: { !$0.hasPrefix("--") }) else { throw Failure(L("missing {name}", ["name": name])) }
        return args.remove(at: i)
    }

    private static func option(_ args: inout [String], _ name: String) throws -> String? {
        guard let i = args.firstIndex(of: name) else { return nil }
        guard i + 1 < args.count else { throw Failure(L("{name} needs a value", ["name": name])) }
        let value = args[i + 1]
        args.removeSubrange(i...(i + 1))
        return value
    }

    private static func require(_ args: inout [String], _ name: String) throws -> String {
        guard let value = try option(&args, name) else { throw Failure(L("missing {name}", ["name": name])) }
        return value
    }

    private static func flag(_ args: inout [String], _ name: String) -> Bool {
        guard let i = args.firstIndex(of: name) else { return false }
        args.remove(at: i)
        return true
    }

    private static func rejectLeftovers(_ args: [String]) throws {
        if !args.isEmpty { throw Failure(L("unexpected arguments: {args}", ["args": args.joined(separator: " ")])) }
    }

    private static func parseHours(_ raw: String) throws -> Double {
        guard let h = Double(raw.replacingOccurrences(of: "h", with: "")), h > 0 else {
            throw Failure(L("hours must be a positive number: {raw}", ["raw": raw]))
        }
        return max(0.5, (h * 2).rounded() / 2)
    }

    /// "Title=3", "Title=1.5h"; without "=hours" the step gets 1h.
    private static func parseStep(_ spec: String) throws -> Step {
        guard let eq = spec.lastIndex(of: "=") else { return Step(title: spec, hours: 1) }
        let title = spec[..<eq].trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { throw Failure(L("step needs a title: {spec}", ["spec": spec])) }
        return Step(title: title, hours: try parseHours(String(spec[spec.index(after: eq)...])))
    }

    static func parseDate(_ raw: String, now: Date = Date()) throws -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let lower = raw.lowercased()
        switch lower {
        case "today", L("오늘"): return today
        case "tomorrow", L("내일"): return calendar.date(byAdding: .day, value: 1, to: today)!
        default: break
        }
        if lower.hasPrefix("+"), let n = Int(lower.dropFirst()) {
            return calendar.date(byAdding: .day, value: n, to: today)!
        }
        let weekdays = ["sun": 1, "mon": 2, "tue": 3, "wed": 4, "thu": 5, "fri": 6, "sat": 7]
        if let target = weekdays[String(lower.prefix(3))] {
            let current = calendar.component(.weekday, from: today)
            let ahead = (target - current + 7) % 7
            return calendar.date(byAdding: .day, value: ahead == 0 ? 7 : ahead, to: today)!
        }
        guard let date = Fmt.isoDay.date(from: raw) else {
            throw Failure(L("can't read date '{raw}' (use YYYY-MM-DD, today, tomorrow, +N, or a weekday)", ["raw": raw]))
        }
        return calendar.startOfDay(for: date)
    }

    // MARK: AI

    private static func draft(title: String, note: String, due: Date) throws -> [DraftStep] {
        let config = ConfigStore.load()
        return try blocking { try await OpenAI.draftSteps(title: title, note: note, due: due, now: Date(), config: config) }
    }

    private static func blocking<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) throws -> T {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Result<T, Error>!
        Task.detached {
            do { result = .success(try await work()) } catch { result = .failure(error) }
            done.signal()
        }
        done.wait()
        return try result.get()
    }

    // MARK: Output

    struct StepInfo: Encodable {
        let n: Int
        let title: String
        let hours: Double
        let done: Bool
    }

    struct TaskInfo: Encodable {
        let n: Int
        let id: String
        let title: String
        let due: String
        let daysLeft: Int
        let note: String
        let urgency: String
        let remainingHours: Double
        let hoursPerDay: Double?
        let currentStep: Int?
        let completedAt: String?
        let steps: [StepInfo]
    }

    private static func describe(_ item: WorkItem, index: Int) -> TaskInfo {
        let pace = Pace(due: item.due, steps: item.steps, now: Date())
        let urgency: String
        switch pace.urgency {
        case .relaxed: urgency = "relaxed"
        case .tight: urgency = "tight"
        case .critical: urgency = "critical"
        case .finished: urgency = "finished"
        }
        return TaskInfo(
            n: index + 1, id: String(item.id.uuidString.prefix(8)).lowercased(), title: item.title,
            due: Fmt.isoDay.string(from: item.due), daysLeft: pace.daysLeft, note: item.note,
            urgency: urgency, remainingHours: pace.remainingHours,
            hoursPerDay: pace.hoursPerDay.map { ($0 * 10).rounded() / 10 },
            currentStep: item.currentIndex.map { $0 + 1 },
            completedAt: item.completedAt.map { Fmt.isoDay.string(from: $0) },
            steps: item.steps.enumerated().map { StepInfo(n: $0 + 1, title: $1.title, hours: $1.hours, done: $1.done) })
    }

    private static func render(_ item: WorkItem, index: Int, json: Bool) -> String {
        json ? encode(describe(item, index: index)) : taskText(item, index: index)
    }

    private static func listText(_ items: [WorkItem]) -> String {
        items.isEmpty ? L("작업 없음") : items.enumerated().map { taskText($1, index: $0) }.joined(separator: "\n\n")
    }

    private static func archivedText(_ archive: [WorkItem]) -> String {
        guard !archive.isEmpty else { return L("완료한 작업 없음") }
        return archive.enumerated().map { index, item in
            let done = item.completedAt.map { Fmt.isoDay.string(from: $0) } ?? "?"
            return "\(index + 1). \(item.title)  " + L("완료 {date}  (마감 {due})", ["date": done, "due": Fmt.isoDay.string(from: item.due)])
        }.joined(separator: "\n")
    }

    private static func taskText(_ item: WorkItem, index: Int) -> String {
        let pace = Pace(due: item.due, steps: item.steps, now: Date())
        let mark: String
        switch pace.urgency {
        case .relaxed: mark = "🟢"
        case .tight: mark = "🟡"
        case .critical: mark = "🔴"
        case .finished: mark = "⚪️"
        }
        let paceText = Fmt.pace(pace)
        var lines = ["\(index + 1). \(mark) \(item.title)  \(Fmt.dday(pace.daysLeft)) (\(Fmt.isoDay.string(from: item.due)))" + (paceText.isEmpty ? "" : "  \(paceText)")]
        if !item.note.isEmpty { lines.append("   \(item.note)") }
        for (n, step) in item.steps.enumerated() {
            let marker = step.done ? "✓" : n == item.currentIndex ? "→" : " "
            lines.append("   \(marker) \(n + 1). \(step.title) (\(Fmt.hours(step.hours)))")
        }
        return lines.joined(separator: "\n")
    }

    private static func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
