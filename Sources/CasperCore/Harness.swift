import Foundation

/// Decides whether Return would send a prompt to an agent. Unsure means no:
/// in a bare shell, Return would run your sentence as a command.
public enum Harness {
    static let apps = ["com.anthropic.claude", "com.openai."]
    static let clis = #"^(claude[\w-]*|codex|gemini|opencode|aider|amp|goose|cursor-agent|copilot|crush)(\s|$)"#

    public static func accepts(bundleID: String?, isTerminal: Bool, windowTitle: String?) -> Bool {
        if apps.contains(where: { (bundleID ?? "").hasPrefix($0) }) { return true }
        guard isTerminal, let title = windowTitle?.trimmingCharacters(in: .whitespaces), let first = title.unicodeScalars.first else { return false }
        // Claude Code titles its tab with a star when idle and a braille spinner when working.
        if "✳✻✶✢✽".unicodeScalars.contains(first) || (0x2800...0x28FF).contains(first.value) { return true }
        return title.range(of: clis, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
