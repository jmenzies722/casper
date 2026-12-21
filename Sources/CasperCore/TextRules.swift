import Foundation

/// Deterministic cleanup. Runs before the model (so self-corrections are reliable)
/// and stands in for it when the model is unavailable or misbehaves.
public enum TextRules {
    static func norm(_ w: String) -> String {
        w.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }

    static func words(_ s: String) -> [String] { s.split(whereSeparator: \.isWhitespace).map(String.init) }

    /// "ship it Tuesday no wait Wednesday" -> "ship it Wednesday"
    /// "fix the auth file no wait the session file" -> "fix the session file"
    public static func applyCorrections(_ text: String) -> String {
        let markers = [["no", "wait"], ["wait", "no"], ["actually", "no"], ["no", "actually"], ["or", "rather"]]
        // "there is no wait time" is not a correction.
        let notBefore: Set<String> = ["is", "are", "was", "were", "has", "have", "had", "with", "be", "been", "there's", "a", "the"]
        let notAfter: Set<String> = ["time", "times", "list", "lists", "period", "for", "state", "states"]
        var out: [String] = []
        let w = words(text)
        var i = 0
        while i < w.count {
            if i + 2 < w.count, let last = out.last,
               markers.contains([norm(w[i]), norm(w[i + 1])]),
               !notBefore.contains(norm(last)), !notAfter.contains(norm(w[i + 2])) {
                let next = norm(w[i + 2])
                // If the correction restarts a phrase ("the ..."), rewind to where that phrase began.
                let floor = max(0, out.count - 6)
                let resumesSentence = w[i + 1].last.map { ".,!?".contains($0) } ?? false
                let replaced: String
                if let at = out[floor...].lastIndex(where: { norm($0) == next }) {
                    replaced = out[at]
                    out.removeSubrange(at...)
                } else {
                    replaced = out.removeLast()
                }
                i += 2
                // "No, wait. The session..." is capitalised only because it followed a full stop.
                if resumesSentence, replaced.first?.isLowercase == true, let f = w[i].first {
                    out.append(f.lowercased() + w[i].dropFirst()); i += 1
                }
                continue
            }
            out.append(w[i]); i += 1
        }
        return out.joined(separator: " ")
    }

    /// Saying "scratch that" drops the sentence before it.
    public static func applyScratchThat(_ text: String) -> String {
        var s = text
        while let r = s.range(of: #"[,.]?\s*\bscratch that\b[,.!]?\s*"#, options: [.regularExpression, .caseInsensitive]) {
            let before = s[..<r.lowerBound]
            let cut = before.lastIndex(where: { ".!?\n".contains($0) }).map { s.index(after: $0) } ?? s.startIndex
            let rest = s[r.upperBound...]
            s = String(s[..<cut]) + " " + rest.prefix(1).uppercased() + rest.dropFirst()   // it now starts a sentence
            s = s.trimmingCharacters(in: .whitespaces)
        }
        return s
    }

    public static func stripFillers(_ text: String) -> String {
        text.replacingOccurrences(of: #",?\s*\b(um+|uh+|uhm+|erm+)\b[,.]?"#, with: "",
                                  options: [.regularExpression, .caseInsensitive])
            // These are only fillers when set off by commas. "I like it" and "you know him" stay.
            .replacingOccurrences(of: #",\s*(like|you know|i mean),"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #",?\s*\bbasically\b,?"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// `heard = written` lines, applied to whole words, longest first.
    public static func applyDictionary(_ text: String, _ entries: [(String, String)]) -> String {
        var s = text
        for (heard, written) in entries.sorted(by: { $0.0.count > $1.0.count }) where !heard.isEmpty {
            let p = #"(?<![\w])"# + NSRegularExpression.escapedPattern(for: heard) + #"(?![\w])"#
            s = s.replacingOccurrences(of: p, with: NSRegularExpression.escapedTemplate(for: written),
                                       options: [.regularExpression, .caseInsensitive])
        }
        return s
    }

    public static func parseDictionary(_ source: String) -> [(String, String)] {
        source.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty, !parts[0].hasPrefix("#") else { return nil }
            return (parts[0], parts[1])
        }
    }

    public static func prepare(_ raw: String, dictionary: [(String, String)] = []) -> String {
        applyDictionary(applyCorrections(applyScratchThat(stripFillers(raw))), dictionary)
    }

    /// Ending with "press enter" as its own phrase sends the message. Anywhere else it is just words.
    public static func splitSend(_ s: String) -> (text: String, send: Bool) {
        guard let r = s.range(of: #"(^|[.!?,])\s*(and )?(press|hit) (enter|return)[.!]?\s*$"#, options: [.regularExpression, .caseInsensitive]) else { return (s, false) }
        var text = String(s[..<r.lowerBound])
        if let mark = s[r].first, ".!?".contains(mark), !text.isEmpty { text.append(mark) }
        return (text.trimmingCharacters(in: .whitespaces), true)
    }

    static let slashCommands = ["security review", "code review", "clear", "compact", "review", "model", "init", "help", "resume", "config",
                                "cost", "context", "memory", "mcp", "agents", "plan", "loop", "status", "permissions", "hooks", "usage", "rewind"]

    /// "Slash compact keep the test plan" -> ("/compact", "keep the test plan"). Known commands only,
    /// so "slash commands are broken" stays a sentence.
    public static func splitCommand(_ s: String) -> (command: String, rest: String)? {
        for c in slashCommands {
            if let r = s.range(of: #"^slash "# + c + #"(?![\w'-])[.,!?:]?\s*"#, options: [.regularExpression, .caseInsensitive]) {
                return ("/" + c.replacingOccurrences(of: " ", with: "-"), String(s[r.upperBound...]))
            }
        }
        return nil
    }

    /// True when the recogniser already produced clean prose, so the model would add nothing but a wait.
    public static func isClean(_ prepared: String) -> Bool {
        let w = words(prepared).map(norm)
        if zip(w, w.dropFirst()).contains(where: { $0 == $1 && $0 != "that" && $0 != "had" }) { return false }
        let hedge = #"\b(like|you know|i mean|sort of|kind of|actually|literally|okay so|wait|sorry|scratch)\b"#
        if prepared.range(of: hedge, options: [.regularExpression, .caseInsensitive]) != nil { return false }
        // A long run with no punctuation needs the model to find its sentences.
        return prepared.split(whereSeparator: { ".,!?;:".contains($0) }).allSatisfy { words(String($0)).count <= 28 }
    }

    /// The part of a growing transcript that is safe to polish early: whole sentences only.
    public static func wholeSentences(_ s: String) -> String {
        guard let end = s.lastIndex(where: { ".!?".contains($0) }) else { return "" }
        return String(s[...end])
    }

    /// What is left once `early` has been handled, or nil if later words changed it ("no wait", "scratch that").
    public static func remainder(of full: String, after early: String) -> String? {
        guard !early.isEmpty, full.hasPrefix(early) else { return nil }
        return full.dropFirst(early.count).trimmingCharacters(in: .whitespaces)
    }

    /// Polish with no model: capital first letter, closing punctuation, bullets if asked.
    public static func fallback(_ prepared: String, format: Format) -> String {
        var s = prepared.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let f = s.first else { return "" }
        s = f.uppercased() + s.dropFirst()
        if let l = s.last, l.isLetter || l.isNumber { s += "." }
        if format == .bullets {
            s = s.replacingOccurrences(of: #"(?<=[.!?])\s+"#, with: "\n", options: .regularExpression)
                .split(separator: "\n").map { "• " + $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
                .joined(separator: "\n")
        }
        return s
    }

    /// Last step before typing. Terminals get no control characters, and prompts stay on one
    /// line so a newline can never submit or run something half-finished.
    public static func finish(_ text: String, format: Format, isTerminal: Bool) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        s = String(String.UnicodeScalarView(s.unicodeScalars.filter { $0 == "\n" || !CharacterSet.controlCharacters.contains($0) }))
        // In a bare shell, backticks run whatever is between them.
        if isTerminal { s = s.replacingOccurrences(of: "`", with: "") }
        if format == .bullets && !isTerminal {
            // The model sometimes writes a list on one line.
            s = s.replacingOccurrences(of: #"\s+• "#, with: "\n• ", options: .regularExpression)
        }
        if isTerminal && format == .prompt {
            s = s.replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression)
        }
        return s
    }
}
