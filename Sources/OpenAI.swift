import Foundation

struct Config: Codable {
    var apiKey = ""
    var model = OpenAI.defaultModel
}

/// The key lives in a 0600 file next to the data. Keychain would re-prompt on every
/// ad-hoc-signed rebuild, which is worse for a personal tool.
enum ConfigStore {
    static var url: URL { AppPaths.dataDir.appendingPathComponent("config.json") }

    static func load() -> Config {
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return config
    }

    static func save(_ config: Config) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(config).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

struct DraftStep: Codable {
    let title: String
    let hours: Double
}

enum DraftError: LocalizedError {
    case missingKey
    case http(Int, String)
    case refused(String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .missingKey: return L("설정에서 OpenAI API 키를 입력하세요.")
        case .http(let code, let message): return L("OpenAI 오류 ({code}): {message}", ["code": code, "message": message])
        case .refused(let message): return L("초안을 만들지 못했어요: {message}", ["message": message])
        case .badResponse: return L("OpenAI 응답을 읽지 못했어요. 다시 시도하세요.")
        }
    }
}

enum OpenAI {
    static let defaultModel = "gpt-5.4-mini"

    /// Shown until the live list from /v1/models arrives, or when it can't be fetched.
    /// Featured models on developers.openai.com as of 2026-11, plus a small, cheap default.
    static let fallbackModels = ["gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna", "gpt-5.5", defaultModel]

    // TASKPANEL_OPENAI_BASE points requests at a local mock in tests.
    private static var base: String {
        ProcessInfo.processInfo.environment["TASKPANEL_OPENAI_BASE"] ?? "https://api.openai.com/v1"
    }

    private static func request(_ path: String, key: String) -> URLRequest {
        var request = URLRequest(url: URL(string: base + path)!)
        request.timeoutInterval = 90
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func send(_ request: URLRequest) async throws -> [String: Any] {
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let message = ((json?["error"] as? [String: Any])?["message"] as? String)
                ?? HTTPURLResponse.localizedString(forStatusCode: status)
            throw DraftError.http(status, message)
        }
        guard let json else { throw DraftError.badResponse }
        return json
    }

    // MARK: Models

    /// Text models the account can call, newest first. Specialised, restricted, Pro
    /// (slow and costly) and dated snapshot ids are left out to keep the menu short.
    static func listModels(apiKey: String) async throws -> [String] {
        guard !apiKey.isEmpty else { throw DraftError.missingKey }
        let json = try await send(request("/models", key: apiKey))
        let entries = (json["data"] as? [[String: Any]]) ?? []
        let excluded = ["audio", "realtime", "transcribe", "tts", "image", "embedding", "moderation",
                        "search", "live", "codex", "deep-research", "computer-use", "instruct",
                        "cyber", "rosalind", "oss", "-pro", "preview", "healthcare"]
        let ids = entries.compactMap { entry -> (String, Double)? in
            guard let id = entry["id"] as? String else { return nil }
            let lower = id.lowercased()
            let isText = lower.hasPrefix("gpt-") || lower == "chat-latest" || lower.range(of: #"^o\d"#, options: .regularExpression) != nil
            guard isText,
                  !excluded.contains(where: lower.contains),
                  lower.range(of: #"-\d{4}(-\d{2}-\d{2})?$"#, options: .regularExpression) == nil,
                  !lower.hasPrefix("gpt-3"), !lower.hasPrefix("gpt-4-"), lower != "gpt-4" else { return nil }
            return (id, (entry["created"] as? Double) ?? 0)
        }
        return ids.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.map(\.0)
    }

    /// output: [reasoning?, message{content: [output_text | refusal]}]
    private static func outputText(_ json: [String: Any]) throws -> String? {
        let contents = ((json["output"] as? [[String: Any]]) ?? [])
            .filter { $0["type"] as? String == "message" }
            .flatMap { ($0["content"] as? [[String: Any]]) ?? [] }
        if let refusal = contents.first(where: { $0["type"] as? String == "refusal" })?["refusal"] as? String {
            throw DraftError.refused(refusal)
        }
        return contents.first(where: { $0["type"] as? String == "output_text" })?["text"] as? String
    }

    /// A short plain-text response, tuned for latency: small output cap, not stored,
    /// and the given reasoning effort (nil leaves the parameter out).
    static func quickText(model: String, instructions: String, input: String, effort: String?,
                          maxTokens: Int, apiKey: String) async throws -> String {
        var body: [String: Any] = [
            "model": model,
            "instructions": instructions,
            "input": input,
            "max_output_tokens": maxTokens,
            "store": false,
        ]
        if let effort { body["reasoning"] = ["effort": effort] }
        var request = request("/responses", key: apiKey)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try outputText(try await send(request)) ?? ""
    }

    // MARK: Draft

    /// Uses the Responses API, which every current model supports (newer ones are not
    /// all on Chat Completions), with a strict JSON schema for the steps.
    static func draftSteps(title: String, note: String, due: Date, now: Date, config: Config) async throws -> [DraftStep] {
        guard !config.apiKey.isEmpty else { throw DraftError.missingKey }

        let instructions = """
        개발자의 업무 계획을 돕는다. 주어진 업무를 마감일까지 순서대로 진행할 3~7개의 단계로 나눈다.
        각 단계 제목은 무엇을 끝내는 단계인지 드러나는 짧은 명사구(20자 이내)로, 업무 제목과 같은 언어로 쓴다.
        hours는 그 단계에 실제로 집중해서 쓸 예상 작업 시간이며 0.5 단위다. 회의나 대기 시간은 넣지 않는다.
        """
        let input = """
        업무: \(title)
        설명: \(note.isEmpty ? "없음" : note)
        오늘: \(Fmt.isoDay.string(from: now))
        마감일: \(Fmt.isoDay.string(from: due))
        """
        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "steps": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "title": ["type": "string"],
                            "hours": ["type": "number"],
                        ],
                        "required": ["title", "hours"],
                        "additionalProperties": false,
                    ],
                ],
            ],
            "required": ["steps"],
            "additionalProperties": false,
        ]
        let body: [String: Any] = [
            "model": config.model,
            "instructions": instructions,
            "input": input,
            "text": ["format": ["type": "json_schema", "name": "task_steps", "strict": true, "schema": schema]],
        ]

        var request = request("/responses", key: config.apiKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let json = try await send(request)
        guard let text = try outputText(json),
              let decoded = try? JSONDecoder().decode([String: [DraftStep]].self, from: Data(text.utf8)),
              let steps = decoded["steps"], !steps.isEmpty else {
            throw DraftError.badResponse
        }
        return steps.map {
            DraftStep(title: $0.title.trimmingCharacters(in: .whitespacesAndNewlines),
                      hours: max(0.5, ($0.hours * 2).rounded() / 2))
        }
    }
}

// MARK: - Autocomplete

enum CompletionField: Sendable {
    case title, note
}

/// Inline suggestions for the editor. Responsiveness first: the smallest model the
/// account has, the lowest reasoning effort that model accepts, tiny outputs.
actor Completer {
    static let shared = Completer()

    /// gpt-5.4-nano by the user's choice (2026-11); the rest are fallbacks for accounts
    /// without it. Reasoning effort starts at "none", which 5.4-nano accepts.
    static let preferredModels = ["gpt-5.4-nano", "gpt-4.1-mini", "gpt-4o-mini", "gpt-4.1-nano", "gpt-5-nano", "gpt-5.4-mini", "gpt-5-mini"]
    /// Tried in order until the model accepts one; nil omits `reasoning` (non-reasoning models).
    private static let efforts: [String?] = ["none", "minimal", "low", nil]

    private var model: String?
    private var effortIndex: [String: Int] = [:]

    func model(apiKey: String) async -> String {
        if let model { return model }
        if let forced = ProcessInfo.processInfo.environment["TASKPANEL_COMPLETE_MODEL"], !forced.isEmpty {
            model = forced
            return forced
        }
        guard let available = try? await OpenAI.listModels(apiKey: apiKey), !available.isEmpty else {
            return OpenAI.defaultModel
        }
        let choice = Self.preferredModels.first(where: available.contains)
            ?? available.first { $0.contains("nano") }
            ?? available.first { $0.contains("mini") }
            ?? OpenAI.defaultModel
        model = choice
        return choice
    }

    /// A predicted full text as `base + text`: the editor shows whatever of it runs past
    /// what's typed. Titles come back whole (small models space mid-word continuations
    /// badly when asked for just the tail); descriptions come back as a continuation so
    /// long ones don't slow down.
    func suggest(_ field: CompletionField, title: String, note: String, context: String,
                 apiKey: String) async throws -> (base: String, text: String) {
        let model = await model(apiKey: apiKey)
        let (instructions, input) = Self.prompt(field, title: title, note: note, context: context)
        // gpt-4.x has no reasoning parameter; start without it to save a rejected round trip.
        var index = effortIndex[model] ?? (model.hasPrefix("gpt-4") ? Self.efforts.count - 1 : 0)
        while true {
            do {
                let raw = try await OpenAI.quickText(
                    model: model, instructions: instructions, input: input,
                    effort: Self.efforts[index], maxTokens: field == .title ? 200 : 320, apiKey: apiKey)
                effortIndex[model] = index
                switch field {
                case .title:
                    let full = Self.clean(raw, typed: "", field: .title)
                    // Drop rewrites: the prediction must start with what was typed.
                    guard full.count > title.count, Hangul.isPrefix(title, of: full) else { return ("", "") }
                    return ("", full)
                case .note:
                    return (note, Self.clean(raw, typed: note, field: .note))
                }
            } catch DraftError.http(400, _) where index + 1 < Self.efforts.count {
                index += 1
            }
        }
    }

    private static func prompt(_ field: CompletionField, title: String, note: String,
                               context: String) -> (String, String) {
        let reference = context.isEmpty ? "" : "\n\n[사용자의 다른 작업 — 이 사람이 쓰는 도메인 용어와 표현을 따른다]\n\(context)"
        switch field {
        case .title:
            let instructions = """
            작업 관리 앱 '작업 이름' 입력란의 자동완성. «» 안은 사용자가 지금까지 입력한 글자다.
            그 글자로 시작하는 완성된 작업 이름 전체를 한 줄로 출력한다. 입력한 글자는 한 글자도 바꾸지 않고 그대로 앞에 둔다.
            마지막 단어는 쓰다 만 단어일 수 있으니 그 단어를 띄어쓰기 없이 마저 완성하고, 필요하면 짧게 덧붙인다.
            전체 25자 이내의 짧은 명사구로, 입력한 글자와 같은 언어로 쓴다. 따옴표·설명·마침표 없이 이름만. 이미 완결된 이름이면 입력을 그대로 출력한다.
            예시)
            «API 사용량 대» → API 사용량 대시보드 개선
            «온보딩» → 온보딩 문서 정리
            «예약 작업 이» → 예약 작업 이관
            «결제 모듈 리팩» → 결제 모듈 리팩터링
            «로그인 오류» → 로그인 오류 수정
            """
            return (instructions, "«\(title)»" + reference)
        case .note:
            let instructions = """
            작업 관리 앱 '설명' 입력란의 자동완성. 작업 이름과 «» 안의 지금까지 쓴 설명을 보고, 그 바로 뒤에 이어 붙일 텍스트만 출력한다.
            마지막 단어를 쓰다 말았으면 공백 없이 그 단어부터 마저 쓴다. 단어가 끝났으면 공백 하나로 시작한다.
            쓰던 문장이 끝나지 않았으면 문법에 맞게 마저 끝내고, 끝났으면 다음 한 문장을 쓴다. 설명이 비어 있으면 목표가 드러나는 첫 문장을 쓴다.
            작업 이름·설명과 같은 언어로 쓰고, 쓴 내용을 반복하지 않고, 따옴표나 머리말 없이 한 문장 이내로 짧게.
            예시)
            작업: 사용량 대시보드 개선 / «쿼리가 느려서» →  대시보드 로딩이 오래 걸린다.
            작업: 사용량 대시보드 개선 / «쿼리가 느려서 대» → 시보드 로딩이 오래 걸린다.
            작업: 예약 작업 이관 / «» → 웹 서버의 예약 작업을 별도 워커로 옮긴다.
            작업: 온보딩 문서 정리 / «신규 입사자가 첫 주에» →  필요한 설정과 절차를 한 문서에서 찾게 한다.
            작업: 결제 모듈 리팩터링 / «중복 로직을 정리하고 테스트를 추가한다.» →  배포 전 결제 실패율이 늘지 않는지 확인한다.
            """
            return (instructions, "작업: \(title) / «\(note)»" + reference)
        }
    }

    static func clean(_ raw: String, typed: String, field: CompletionField) -> String {
        var text = raw
        for mark in ["«", "»", "\"", "“", "”"] { text = text.replacingOccurrences(of: mark, with: "") }
        if field == .title { text = text.components(separatedBy: .newlines).first ?? "" }
        text = text.replacingOccurrences(of: "\n", with: " ")
        // Models sometimes echo the typed text; keep only what comes after it.
        let trimmedTyped = typed.trimmingCharacters(in: .whitespaces)
        if !trimmedTyped.isEmpty, text.trimmingCharacters(in: .whitespaces).hasPrefix(trimmedTyped) {
            text = String(text.trimmingCharacters(in: .whitespaces).dropFirst(trimmedTyped.count))
        }
        if typed.isEmpty || typed.hasSuffix(" ") || typed.hasSuffix("\n") {
            text = String(text.drop { $0 == " " })
        }
        if field == .title { text = text.trimmingCharacters(in: CharacterSet(charactersIn: ".。")) }
        return text.trimmingCharacters(in: .newlines).replacingOccurrences(of: "  ", with: " ").trimmingTrailingSpaces()
    }
}

private extension String {
    func trimmingTrailingSpaces() -> String {
        var s = self
        while s.hasSuffix(" ") { s.removeLast() }
        return s
    }
}
