import AppKit
import Carbon.HIToolbox

@MainActor enum Inserter {
    /// Tags our own key events so Casper can tell them from yours.
    nonisolated static let marker: Int64 = 0xCA59E7

    /// Test hook: keys go to this process only.
    static var testTarget: pid_t?
    enum Outcome { case pasted, copiedOnly }

    /// Pastes, because terminals and Claude Code treat a paste as one block. Simulated typing
    /// is slower and can drop characters. The clipboard you had is put back afterwards.
    /// Return is pressed only when you end with "press enter".
    static func insert(_ text: String, send: Bool = false) async -> Outcome {
        let board = NSPasteboard.general
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else {
            copy(text)
            return .copiedOnly
        }
        let saved = (board.pasteboardItems ?? []).map { item in
            item.types.reduce(into: [NSPasteboard.PasteboardType: Data]()) { $0[$1] = item.data(forType: $1) }
        }
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to keep this.
        item.setString("", forType: .init("org.nspasteboard.TransientType"))
        item.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        board.prepareForNewContents(with: .currentHostOnly)
        board.writeObjects([item])
        let ours = board.changeCount

        press(kVK_ANSI_V, .maskCommand)
        if send {
            // Give the app time to take the paste first, or it would send without the text.
            try? await Task.sleep(for: .milliseconds(250))
            press(kVK_Return, [])
        }
        try? await Task.sleep(for: .milliseconds(send ? 350 : 600))
        if board.changeCount == ours {
            board.clearContents()
            board.writeObjects(saved.map { types in
                let i = NSPasteboardItem()
                types.forEach { i.setData($1, forType: $0) }
                return i
            })
        }
        return .pasted
    }

    /// Copies for this Mac only, so Universal Clipboard never sends dictated text to your other devices.
    static func copy(_ text: String) {
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func pressReturn() {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return }
        press(kVK_Return, [])
    }

    /// Takes back the last `count` characters. Works in terminals too, where undo does not.
    static func erase(_ count: Int) async {
        for i in 0..<count {
            press(kVK_Delete, [])
            if i % 20 == 19 { try? await Task.sleep(for: .milliseconds(8)) }   // don't flood the app
        }
        try? await Task.sleep(for: .milliseconds(60))
    }

    private static func press(_ key: Int, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down)
            e?.flags = flags
            e?.setIntegerValueField(.eventSourceUserData, value: marker)
            if let testTarget { e?.postToPid(testTarget) } else { e?.post(tap: .cgSessionEventTap) }
        }
    }
}
