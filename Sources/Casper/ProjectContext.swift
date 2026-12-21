import AppKit
import CasperCore

/// What Casper looks up about the window you're dictating into: its title (is this an agent?)
/// and its project folder (for names). Never the text on screen.
enum Window {
    static func title(of pid: pid_t) -> String? { attribute("AXTitle", pid) }

    static func folder(of pid: pid_t) -> URL? {
        guard let s = attribute("AXDocument", pid), let u = URL(string: s), u.isFileURL else { return nil }
        return u
    }

    private static func attribute(_ name: String, _ pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)      // a hung app must not hang Casper
        var window: CFTypeRef?, value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success, let window,
              CFGetTypeID(window) == AXUIElementGetTypeID(),
              AXUIElementCopyAttributeValue(window as! AXUIElement, name as CFString, &value) == .success else { return nil }
        return value as? String
    }
}

actor ProjectIndex {
    static let shared = ProjectIndex()
    private var cache: [URL: (at: Date, words: (files: Set<String>, types: Set<String>, members: Set<String>))] = [:]

    /// Folder of the front window if it says, otherwise wherever Claude Code and friends are running.
    func vocabulary(for pid: pid_t) -> (vocabulary: Vocabulary, folders: [String]) {
        var roots = [Window.folder(of: pid)].compactMap { $0 }
        if roots.isEmpty { roots = Self.agentFolders() }
        var seen = Set<URL>()
        roots = roots.map(Self.projectRoot).filter { Self.allowed($0) && seen.insert($0).inserted }.prefix(3).map { $0 }
        var files = Set<String>(), types = Set<String>(), members = Set<String>()
        for r in roots { let w = scan(r); files.formUnion(w.files); types.formUnion(w.types); members.formUnion(w.members) }
        return (Vocabulary(files: files.sorted(), types: types.sorted(), members: members.sorted()), roots.map(\.lastPathComponent))
    }

    /// Skips the home folder itself and the places macOS guards with a permission prompt.
    static func allowed(_ u: URL) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path, p = u.path
        guard p.hasPrefix(home + "/") else { return false }
        return !["Desktop", "Documents", "Downloads", "Library", "Pictures", "Movies", "Music"].contains { p == "\(home)/\($0)" || p.hasPrefix("\(home)/\($0)/") }
    }

    static func projectRoot(_ u: URL) -> URL {
        var d = u.standardizedFileURL
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        while d.path.count > home.count {
            if FileManager.default.fileExists(atPath: d.appendingPathComponent(".git").path) { return d }
            d.deleteLastPathComponent()
        }
        return u.standardizedFileURL
    }

    static func agentFolders() -> [URL] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var found: [URL] = []
        for pid in pids.prefix(max(0, n)) {
            var name = [CChar](repeating: 0, count: 64)
            proc_name(pid, &name, 64)
            guard ["claude", "codex", "gemini", "opencode", "aider"].contains(String(cString: name)) else { continue }
            var info = proc_vnodepathinfo()
            let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { continue }
            let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if !path.isEmpty { found.append(URL(fileURLWithPath: path)) }
        }
        return found
    }

    private func scan(_ root: URL) -> (files: Set<String>, types: Set<String>, members: Set<String>) {
        if let c = cache[root], Date().timeIntervalSince(c.at) < 300 { return c.words }
        let skip: Set<String> = ["node_modules", "build", "dist", "Pods", "DerivedData", "vendor", "target", "venv", "__pycache__", "ThirdParty"]
        let code: Set<String> = ["swift", "ts", "tsx", "js", "jsx", "py", "go", "rs", "java", "kt", "rb", "tf", "c", "h", "cpp", "sh", "sql"]
        let typeRE = try! NSRegularExpression(pattern: #"\b(?:class|struct|enum|protocol|interface|actor|type|trait)\s+([A-Za-z_]\w{3,40})"#)
        let memberRE = try! NSRegularExpression(pattern: #"\b(?:func|function|def|fn|const|let|var|create table)\s+([A-Za-z_]\w{4,40})"#, options: .caseInsensitive)
        var files = Set<String>(), types = Set<String>(), members = Set<String>()
        let deadline = Date().addingTimeInterval(2)      // big repos get a partial index, never a stall
        var read = 0
        let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while let u = walk?.nextObject() as? URL, files.count < 4000, Date() < deadline {
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if v?.isDirectory == true { if skip.contains(u.lastPathComponent) { walk?.skipDescendants() }; continue }
            files.insert(u.lastPathComponent)
            guard code.contains(u.pathExtension), read < 600, (v?.fileSize ?? .max) < 150_000, let s = try? String(contentsOf: u, encoding: .utf8) else { continue }
            read += 1
            let all = NSRange(s.startIndex..., in: s)
            for m in typeRE.matches(in: s, range: all) { if let r = Range(m.range(at: 1), in: s), s[r].first!.isUppercase { types.insert(String(s[r])) } }
            for m in memberRE.matches(in: s, range: all) { if let r = Range(m.range(at: 1), in: s) { members.insert(String(s[r])) } }
        }
        cache[root] = (Date(), (files, types, members))
        return (files, types, members)
    }
}
