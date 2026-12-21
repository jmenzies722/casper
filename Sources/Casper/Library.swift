import CasperCore
import Foundation
import Observation

/// Your dictations and saved prompts, in one file only you can read. Nothing leaves this Mac.
@MainActor @Observable final class Library {
    private(set) var data = History()
    @ObservationIgnored private let url: URL?

    static var file: URL { URL.applicationSupportDirectory.appending(path: "Casper/history.json") }

    /// Pass nil to keep everything in memory, for tests and snapshots.
    init(url: URL?) {
        self.url = url
        guard let url, let d = try? Data(contentsOf: url) else { return }
        if let h = try? JSONDecoder().decode(History.self, from: d) { data = h }
        else { try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))")) }   // never overwrite it
    }

    func change(_ edit: (inout History) -> Void) {
        edit(&data)
        guard let url, let d = try? JSONEncoder().encode(data) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do { try d.write(to: url, options: .atomic); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }
        catch { NSLog("Casper could not save history: \(error.localizedDescription)") }
    }
}
