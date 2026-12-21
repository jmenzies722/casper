import Foundation

/// The on-device model sometimes answers a dictated prompt instead of tidying it.
/// This rejects any result that is not recognisably the speaker's own words.
public enum PolishGuard {
    /// For "make that shorter" and friends: did the text actually change that way, and is it still yours?
    public static func acceptsRevision(_ output: String, of input: String, request: String) -> Bool {
        let a = bag(input), b = bag(output), r = request.lowercased()
        guard !b.isEmpty, a != b, !output.contains("```") else { return false }
        if r.contains("short") || r.contains("concise") || r.contains("tight") { if Double(b.count) > Double(a.count) * 0.8 { return false } }
        else if Double(b.count) > Double(a.count) * 2 + 6 { return false }
        // Numbers are facts. None may appear from nowhere.
        if b.contains(where: { w in w.contains(where: \.isNumber) && !a.contains(w) }) { return false }
        // The request itself must not end up in the message ("Could you make that warmer?").
        let asked = Set(bag(request)).subtracting(a).subtracting(glue).subtracting(["make", "sound", "this", "more", "less", "bit", "little"])
        if b.contains(where: asked.contains) { return false }
        let source = Set(a.filter { !glue.contains($0) }), out = b.filter { !glue.contains($0) }
        guard !out.isEmpty else { return false }
        return Double(out.filter { isKnown($0, in: source, joined: a.joined()) }.count) / Double(out.count) >= 0.4
    }

    static func bag(_ s: String) -> [String] {
        s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init)
    }

    static let glue: Set<String> = ["a", "an", "the", "and", "to", "of", "in", "on", "for", "it", "is", "that"]

    /// In the source, a form of a source word (fail/fails), two spoken words joined (name space), or a number.
    static func isKnown(_ w: String, in source: Set<String>, joined: String) -> Bool {
        if source.contains(w) || glue.contains(w) || w.allSatisfy(\.isNumber) || (w.count > 4 && joined.contains(w)) { return true }
        return source.contains { let n = min(4, $0.count, w.count); return n >= 3 && $0.prefix(n) == w.prefix(n) }
    }

    public static func accepts(_ output: String, for input: String, tone: Tone, format: Format, hasEditRequest: Bool = false) -> Bool {
        let a = bag(input), b = bag(output)
        guard !b.isEmpty else { return false }
        if output.contains("```") { return false }
        let strict = tone == .natural && !hasEditRequest
        let extra = format == .email ? 8 : 3          // room for a greeting and sign-off
        if Double(b.count) > Double(a.count) * (strict ? 1.25 : 1.8) + Double(extra) { return false }
        let source = Set(a), kept = b.filter(source.contains).count
        let reused = Double(kept + (format == .email ? min(4, b.count - kept) : 0)) / Double(b.count)
        if reused < (strict ? 0.75 : 0.4) { return false }
        // A question must stay a question: "what is the capital of France" may not become its answer.
        let asks = a.first.map { ["what", "why", "how", "when", "where", "who", "which"].contains($0) } ?? false
        if asks && !output.contains("?") && !b.contains(a[0]) { return false }
        // "hotkey class" must not become HOT_CLASS, or code.
        if strict && "_{};=<>".contains(where: { output.contains($0) && !input.contains($0) }) { return false }
        // The natural tone may fix words but not introduce any.
        if strict && format != .email && b.contains(where: { !isKnown($0, in: source, joined: a.joined()) }) { return false }
        // Dropping most of a natural dictation is as bad as inventing text.
        if strict && Double(b.count) < Double(a.count) * 0.5 { return false }
        return true
    }
}
