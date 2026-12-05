import Foundation

/// A SKILL.md that lets a coding agent (Claude Code and the like) drive TaskPanel through
/// the `taskpanel` CLI. Generated from this install, so the command path is the real one.
enum AgentSkill {
    /// `taskpanel` when ~/bin/taskpanel exists (build.sh install links it), else the binary's full path.
    static var command: String {
        let link = NSHomeDirectory() + "/bin/taskpanel"
        if FileManager.default.isExecutableFile(atPath: link) { return "taskpanel" }
        let path = Bundle.main.executablePath ?? "/Applications/TaskPanel.app/Contents/MacOS/TaskPanel"
        return path.contains(" ") ? "\"\(path)\"" : path
    }

    static var suggestedPath: String { "~/.claude/skills/task-panel/SKILL.md" }

    /// The skill in the app's language: Resources/Localization/skill/<lang>.md with the
    /// command and the current urgency thresholds filled in.
    static func markdown(rule: UrgencyRule = .current) -> String {
        let template = L10n.document("skill") ?? ""
        return template
            .replacingOccurrences(of: "{cli}", with: command)
            .replacingOccurrences(of: "{relaxed}", with: UrgencyRule.label(rule.relaxed))
            .replacingOccurrences(of: "{tight}", with: UrgencyRule.label(rule.tight))
    }
}
