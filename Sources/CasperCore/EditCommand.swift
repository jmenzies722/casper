import Foundation

/// Something said right after a paste that changes it, rather than new text.
/// Matching is strict on purpose: "make it load faster" is dictation, "make it shorter" is an edit.
public enum EditCommand: Equatable, Sendable {
    public enum Unit: String, Sendable { case word, sentence, line }
    case undo, exactWords, bullets
    case deleteLast(Unit)
    case replace(String, String)
    case restyle(String)

    public static func parse(_ spoken: String) -> EditCommand? {
        var s = spoken.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!?,"))
        s = s.replacingOccurrences(of: #"^((actually|no|wait|okay|ok|and|now|please|can you)[, ]+)+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #",? please$"#, with: "", options: .regularExpression)
        func groups(_ p: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: "^" + p + "$"), let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
        }
        if groups("(undo|undo that|scratch that|delete that|remove that|take that back)") != nil { return .undo }
        if groups("(use|keep|put back) my (exact|own|original) words") != nil { return .exactWords }
        if let g = groups("(?:delete|remove|drop) the last (word|sentence|line)") { return .deleteLast(Unit(rawValue: g[0])!) }
        if groups("(make|turn) (that|it|this) (into )?(a |an )?(bullets|bullet points|bulleted list|list|bullet list)") != nil { return .bullets }
        if let g = groups("(?:change|replace) (.{1,60}?) (?:to|with) (.{1,60})") { return .replace(g[0], g[1]) }
        let styles = "shorter|longer|simpler|clearer|warmer|friendlier|nicer|softer|firmer|stronger|punchier|tighter|more \\w+|less \\w+|concise|formal|casual|professional|friendly|polite|direct"
        if groups("make (?:that|it|this) (?:sound )?(?:a (?:bit|little|lot) |much |way )?(?:\(styles))(?: and (?:\(styles)))?") != nil { return .restyle(s) }
        if groups("(shorten|simplify|tighten) (that|it|this)( up)?") != nil { return .restyle(s) }
        return nil
    }

    /// The edits that need no model. Nil when the text does not contain what was asked for.
    public func apply(to text: String) -> String? {
        switch self {
        case .undo: return ""
        case .deleteLast(let unit):
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch unit {
            case .word: return t.split(separator: " ").dropLast().joined(separator: " ")
            case .line: return t.split(separator: "\n").dropLast().joined(separator: "\n")
            case .sentence:
                let body = t.dropLast()
                guard let r = body.range(of: #"[.!?](?=\s)"#, options: [.regularExpression, .backwards]) else { return "" }
                return String(body[..<r.upperBound])
            }
        case .replace(let a, let b):
            let p = #"(?<!\w)"# + NSRegularExpression.escapedPattern(for: a) + #"(?!\w)"#
            guard let r = text.range(of: p, options: [.regularExpression, .caseInsensitive]) else { return nil }
            let upper = text[r].first?.isUppercase == true
            return text.replacingCharacters(in: r, with: upper ? b.prefix(1).uppercased() + b.dropFirst() : b)
        default: return nil
        }
    }
}
