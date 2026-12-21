import CoreGraphics
import Foundation

public struct Dictation: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID(), at = Date(), app: String, text: String, raw: String
    public init(app: String, text: String, raw: String, at: Date = Date()) { self.app = app; self.text = text; self.raw = raw; self.at = at }
}

public struct SavedPrompt: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID(), at = Date(), title: String, body: String
    public init(title: String, body: String) { self.title = title; self.body = body }
    public var blanks: [String] { PromptText.blanks(in: body) }
}

public struct History: Codable, Equatable, Sendable {
    public var dictations: [Dictation] = []      // newest first
    public var prompts: [SavedPrompt] = []
    public static let limit = 5000
    public init() {}

    public mutating func add(_ d: Dictation) {
        dictations.insert(d, at: 0)
        if dictations.count > Self.limit { dictations.removeLast(dictations.count - Self.limit) }
    }

    /// Every word must appear somewhere, in any order. Case and accents don't matter.
    static func matches(_ query: String, _ fields: [String]) -> Bool {
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let hay = fold(fields.joined(separator: "\n"))
        return fold(query).split(whereSeparator: \.isWhitespace).allSatisfy { hay.contains($0) }
    }
    public func dictations(matching q: String) -> [Dictation] { dictations.filter { Self.matches(q, [$0.text, $0.raw, $0.app]) } }
    public func prompts(matching q: String) -> [SavedPrompt] { prompts.filter { Self.matches(q, [$0.title, $0.body]) } }
}

/// Reusable prompts mark the parts that change as [file name].
public enum PromptText {
    // Not after a word, so array[index] stays code. Not before "(", so links stay links.
    private static let blank = #"(?<![\w\]])\[([A-Za-z][A-Za-z0-9 '/_-]{1,39})\](?!\()"#

    public static func blanks(in s: String) -> [String] {
        let re = try! NSRegularExpression(pattern: blank)
        var seen = Set<String>()
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range(at: 1), in: s).map { String(s[$0]) } }.filter { seen.insert($0).inserted }
    }

    /// Fills the blanks you gave a value. The rest stay visible, so nothing goes missing silently.
    public static func fill(_ s: String, _ values: [String: String]) -> String {
        blanks(in: s).reduce(s) { t, b in
            let v = (values[b] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return v.isEmpty ? t : t.replacingOccurrences(of: "[\(b)]", with: v)
        }
    }

    /// Small slips the model makes around labels: a stray space, a lost full stop.
    public static func tidy(_ s: String, like source: String) -> String {
        var t = s.replacingOccurrences(of: #"\] +([,.!?;:])"#, with: "]$1", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        if let end = source.trimmingCharacters(in: .whitespacesAndNewlines).last, ".?!".contains(end), let last = t.last, !".?!".contains(last) { t.append(end) }
        return t
    }

    public static func fallbackTitle(_ s: String) -> String {
        let w = s.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
        return w.isEmpty ? "Prompt" : String(w.prefix(48))
    }

    /// The model may blank out details and tidy, not write a different prompt.
    public static func accepts(_ body: String, from source: String) -> Bool {
        let b = blanks(in: body)
        guard b.count <= 4, !body.contains("```") else { return false }
        let plain = b.reduce(body) { $0.replacingOccurrences(of: "[\($1)]", with: " ") }
        let words = PolishGuard.bag(plain), had = PolishGuard.bag(source), known = Set(had)
        guard !words.isEmpty, Double(words.count) >= Double(had.count) * 0.5, Double(words.count) <= Double(had.count) * 1.4 + 3 else { return false }
        return Double(words.filter { PolishGuard.isKnown($0, in: known, joined: had.joined()) }.count) / Double(words.count) >= 0.8
    }
}

/// Where the pill goes, in screen points with the origin at the bottom left.
public enum PillPlacement {
    /// The pill sits above the text cursor, or below it when the live text would not fit above.
    public static func place(caret: CGRect, screen v: CGRect, panel: CGSize, need: CGFloat = 230, gap: CGFloat = 10, inset: CGFloat = 24) -> (origin: CGPoint, below: Bool) {
        let below = v.maxY - caret.maxY < need && caret.minY - v.minY >= need
        let x = min(max(caret.midX - panel.width / 2, v.minX), max(v.minX, v.maxX - panel.width))
        let y = below ? caret.minY - gap + inset - panel.height : caret.maxY + gap - inset
        return (CGPoint(x: x, y: y), below)
    }
}
