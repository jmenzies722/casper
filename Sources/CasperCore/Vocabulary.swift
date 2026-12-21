import Foundation

/// Names from the project you're in, matched against how they sound.
/// "polish guard" -> PolishGuard, "session middleware dot ts" -> session_middleware.ts
public struct Vocabulary: Sendable, Equatable {
    var direct: [String: String] = [:]     // spoken -> written, replaced wherever it is said
    var cued: [String: String] = [:]       // replaced only beside a word like "function" or "file"
    var squashed: [String: String] = [:]   // "splitsend" -> "split send", for names heard as one word
    public private(set) var spoken: [String] = []   // hints for the recogniser

    static let memberCues: Set<String> = ["function", "func", "method", "variable", "hook", "property", "parameter", "field", "table", "column", "constant", "flag", "prop", "file", "script"]

    public init() {}

    public init(files: [String], types: [String], members: [String]) {
        for t in types {
            let s = Self.spokenForm(t)
            // One-word names (Model, User) are ordinary English, so they are left alone.
            guard s.contains(" "), direct[s] == nil else { continue }
            direct[s] = t; spoken.append(s)
        }
        for f in files {
            let ext = (f as NSString).pathExtension, stem = (f as NSString).deletingPathExtension
            guard !ext.isEmpty, !stem.isEmpty else { continue }
            let s = Self.spokenForm(stem)
            direct[s + " dot " + ext.lowercased()] = direct[s + " dot " + ext.lowercased()] ?? f
            if s.contains(" "), cued[s] == nil { cued[s] = f; spoken.append(s) }
        }
        for m in members {
            let s = Self.spokenForm(m)
            guard s.contains(" "), cued[s] == nil else { continue }
            cued[s] = m; spoken.append(s)
        }
        for s in spoken where s.count > 7 { squashed[s.replacingOccurrences(of: " ", with: "")] = s }
    }

    public var isEmpty: Bool { direct.isEmpty && cued.isEmpty }
    public var count: Int { direct.count + cued.count }

    static func spokenForm(_ name: String) -> String {
        name.replacingOccurrences(of: #"([a-z0-9])([A-Z])"#, with: "$1 $2", options: .regularExpression)
            .replacingOccurrences(of: #"([A-Z]+)([A-Z][a-z])"#, with: "$1 $2", options: .regularExpression)
            .replacingOccurrences(of: #"[_\-.+\s]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).lowercased()
    }

    public func apply(_ text: String) -> String {
        guard !isEmpty else { return text }
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { applyLine(String($0)) }.joined(separator: "\n")
    }

    private func applyLine(_ line: String) -> String {
        let w = TextRules.words(line)
        // "middleware.ts" and "middleware dot ts" are the same thing said aloud.
        let n = w.map { TextRules.norm($0).replacingOccurrences(of: ".", with: " dot ") }
        var out: [String] = [], i = 0
        outer: while i < w.count {
            for len in stride(from: min(6, w.count - i), through: 1, by: -1) {
                var key = n[i..<(i + len)].joined(separator: " ")
                if len == 1, let s = squashed[key] { key = s }
                var hit = direct[key]
                if hit == nil, let c = cued[key] {
                    let before = i > 0 ? n[i - 1] : "", after = i + len < w.count ? n[i + len] : ""
                    if Self.memberCues.contains(before) || Self.memberCues.contains(after) { hit = c }
                }
                // Punctuation inside the phrase means it was not one name.
                if len > 1, w[i..<(i + len - 1)].contains(where: { ",!?;:".contains($0.last!) }) { hit = nil }
                if let hit {
                    let lead = w[i].prefix { $0.isPunctuation }, tail = String(w[i + len - 1].reversed().prefix { $0.isPunctuation }.reversed())
                    out.append(lead + hit + tail); i += len
                    continue outer
                }
            }
            out.append(w[i]); i += 1
        }
        return out.joined(separator: " ")
    }

    /// Two recognisers hear every dictation. The accurate one ignores vocabulary; the live one uses it.
    /// Where they disagree and the live one heard a known term, take that term.
    public static func rescue(accurate: String, live: String, terms: [String]) -> String {
        let known = Dictionary(terms.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        guard !known.isEmpty, !live.isEmpty else { return accurate }
        var out: [String] = [], removed: [String] = [], added: [String] = []
        func flush() {
            defer { removed = []; added = [] }
            let heard = added.map(TextRules.norm).joined(separator: " ")
            guard (1...4).contains(removed.count), let term = known[heard] else { out += removed; return }
            let tail = String(removed.last!.reversed().prefix { $0.isPunctuation }.reversed())
            out.append(term + tail)
        }
        for p in WordDiff.diff(accurate, live, keepOld: true) {
            switch p.kind {
            case .same: flush(); out.append(p.text)
            case .removed: removed.append(p.text)
            case .added: added.append(p.text)
            }
        }
        flush()
        return out.joined(separator: " ")
    }
}
