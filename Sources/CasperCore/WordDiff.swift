public struct DiffPiece: Equatable, Sendable {
    public enum Kind: Sendable { case same, added, removed }
    public let kind: Kind, text: String
    public init(_ kind: Kind, _ text: String) { self.kind = kind; self.text = text }
}

public enum WordDiff {
    public static func diff(_ old: String, _ new: String, keepOld: Bool = false) -> [DiffPiece] {
        let a = TextRules.words(old), b = TextRules.words(new)
        let an = a.map(TextRules.norm), bn = b.map(TextRules.norm)
        var l = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in a.indices.reversed() { for j in b.indices.reversed() {
            l[i][j] = an[i] == bn[j] ? l[i+1][j+1] + 1 : max(l[i+1][j], l[i][j+1])
        } }
        var i = 0, j = 0, out: [DiffPiece] = []
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, an[i] == bn[j] { out.append(.init(.same, keepOld ? a[i] : b[j])); i += 1; j += 1 }
            else if j == b.count || (i < a.count && l[i+1][j] >= l[i][j+1]) { out.append(.init(.removed, a[i])); i += 1 }
            else { out.append(.init(.added, b[j])); j += 1 }
        }
        return out
    }
}
