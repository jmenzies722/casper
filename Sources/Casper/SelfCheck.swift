import AppKit
import AVFoundation
import CasperCore
import SwiftUI

enum SelfCheck {
    static func run(files: [String]) async {
        for f in files {
            do {
                let kit = try await SpeechKit(vocabulary: ["Claude Code", "kubectl", "Datadog"])
                let file = try AVAudioFile(forReading: URL(fileURLWithPath: f))
                let screen = Task { () -> Int in var n = 0; for try await _ in kit.live.results { n += 1 }; return n }
                let results = Task { () -> (String, Int) in
                    var s = "", live = 0
                    for try await r in kit.transcriber.results { if r.isFinal { s += String(r.text.characters) } else { live += 1 } }
                    return (s, live)
                }
                try await kit.analyzer.start(inputSequence: kit.input)
                // Same buffer path as the microphone.
                while file.framePosition < file.length, let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) {
                    try file.read(into: b)
                    try kit.converter.convert(b, at: nil).forEach { kit.feed.yield($0) }
                }
                try kit.converter.flush().forEach { kit.feed.yield($0) }
                kit.feed.finish()
                let t = Date()
                try await kit.analyzer.finalizeAndFinishThroughEndOfInput()
                let raw = try await results.value.0, live = try await screen.value
                let heard = Date().timeIntervalSince(t)
                let dict = TextRules.parseDictionary(await Model.starterDictionary)
                let p = AppProfile(name: "Ghostty", isTerminal: true, format: .prompt)
                print("FILE \(f)\n  heard (\(live) live updates, \(String(format: "%.2f", heard))s): \(raw)")
                for tone in [Tone.natural, .professional] {
                    let warmed = Polisher.warm(tone: tone, format: .prompt, app: p.name)
                    try await Task.sleep(for: .seconds(1.5))   // stands in for the time you spend talking
                    let t2 = Date()
                    let out = await Polisher.polish(TextRules.prepare(raw, dictionary: dict), tone: tone, format: .prompt, profile: p, warmed: warmed)
                    print("  \(tone.rawValue) (model: \(out.usedModel), \(String(format: "%.2f", Date().timeIntervalSince(t2)))s): \(out.text)")
                }
            } catch { print("FAILED \(f): \(error)") }
        }
    }
}

/// Runs spoken edits through the same parser and model as the app, on fixed text.
@MainActor enum EditCheck {
    static func run() async {
        for text in ["Can you look at why the login test keeps failing on CI and maybe add some logging so we can see what is going on, and also what is the retry limit?", "Hey Sam, I wanted to let you know that the upload fix is ready and I think we should probably ship it on Tuesday. Can you take a look at the pull request before then? It adds a retry and two tests."] {
        let p = AppProfile.detect(bundleID: "com.apple.mail", name: "Mail")
        for said in ["Actually, make that shorter.", "Make it more formal", "Make that warmer", "Turn that into a list", "Change Tuesday to Friday", "Delete the last sentence"] {
            let t0 = Date()
            var out: String?
            switch EditCommand.parse(said) {
            case .restyle(let how): out = await Polisher.revise(text, request: how, format: p.format, profile: p)
            case .bullets: out = await Polisher.polish(text, tone: .natural, format: .bullets, profile: p, change: "Turn it into a bulleted list").text
            case let e?: out = e.apply(to: text)
            case nil: out = "NOT AN EDIT"
            }
            print(said, String(format: "%.2fs", Date().timeIntervalSince(t0)), "\n  ", out ?? "REFUSED")
        }
        }
    }
}

/// Turns sample dictations into reusable prompts with the real model.
@MainActor enum PromptCheck {
    static func run() async {
        let dir = FileManager.default.temporaryDirectory.appending(path: "casper-\(UUID())"), url = dir.appending(path: "history.json")
        Library(url: url).change { $0.add(Dictation(app: "Mail", text: "Saved 👻", raw: "")) }
        let mode = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0
        print("history reloads:", Library(url: url).data.dictations.first?.text ?? "NO", "file mode:", String(mode, radix: 8))
        try? Data("broken".utf8).write(to: url)
        _ = Library(url: url)
        print("damaged file kept aside:", (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
        try? FileManager.default.removeItem(at: dir)
        for t in ["Can you refactor the session middleware and add tests for the expired token case?", "Look at PolishGuard.swift, find anything that could crash, and fix it without changing the public API.",
                  "Review my changes like a senior engineer, list the risks, and don't edit any files.", "Hey Sam, the upload fix is ready. Can we ship it on Friday?"] {
            let t0 = Date(), p = await Polisher.reusable(t)
            print(String(format: "%.1fs", Date().timeIntervalSince(t0)), p.title, "|", p.body, "|", p.blanks)
        }
    }
}

/// Pastes, erases, pastes again and presses Return in a text box of its own, with keys sent only to itself.
@MainActor enum PasteCheck {
    final class Box: NSPanel { override var canBecomeKey: Bool { true } }
    static func run() async {
        let board = NSPasteboard.general, before = board.string(forType: .string)
        let menu = NSMenu(), item = NSMenuItem(), edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"); item.submenu = edit; menu.addItem(item); NSApp.mainMenu = menu
        let box = Box(contentRect: NSRect(x: 80, y: 80, width: 420, height: 90), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        box.title = "Casper paste check"
        let view = NSTextView(frame: box.contentView!.bounds); view.isRichText = false; box.contentView = view
        view.string = "Before: "; view.setSelectedRange(NSRange(location: 8, length: 0))
        box.makeKeyAndOrderFront(nil); box.makeFirstResponder(view)
        Inserter.testTarget = getpid()
        try? await Task.sleep(for: .milliseconds(200))
        let caret = await Caret.find(in: getpid())
        print("cursor found:", caret.map { "\($0), inside the box: \(box.frame.contains($0.origin))" } ?? "no")
        let first = "Fix the café login 👻 test."
        _ = await Inserter.insert(first)
        print("pasted:  ", view.string.debugDescription)
        await Inserter.erase(first.count)
        print("erased:  ", view.string.debugDescription)
        _ = await Inserter.insert("Fix it.", send: true)
        print("returned:", view.string.debugDescription)
        print("clipboard put back:", board.string(forType: .string) == before)
        box.close()
    }
}

@MainActor enum Rehearsal {
    static func run(files: [String]) async {
        for f in files { for tone in CommandLine.arguments.contains("--all-tones") ? [Tone.natural, .professional] : [.natural] {
            let m = Model(); m.warmUp(); try? await Task.sleep(for: .seconds(1))
            let r = await m.rehearse(URL(fileURLWithPath: f), tone: tone)
            print("knows names from: \(m.folders)")
            print("\(URL(fileURLWithPath: f).lastPathComponent) \(tone.rawValue): release to paste \(String(format: "%.2f", r.wait))s, \(r.updates) screen updates, polished early: \(r.early)\n   \(r.text)")
        } }
    }
}

@MainActor enum Snapshot {
    static func run(into dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let raw = "um can you uh refactor the auth middleware no wait the session middleware and like add tests for the expired token case"
        let clean = "Can you refactor the session middleware and add tests for the expired token case?"
        let wave = (0..<36).map { i in Float(0.25 + 0.65 * abs(sin(Double(i) * 0.9) * cos(Double(i) * 0.37))) }
        for dark in [true] {
            let look = NSAppearance(named: dark ? .darkAqua : .aqua)!
            func shot<V: View>(_ name: String, _ v: V, _ size: NSSize) {
                let host = NSHostingView(rootView: v)
                let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
                w.appearance = look; w.isOpaque = false; w.backgroundColor = .clear; w.contentView = host
                host.frame = NSRect(origin: .zero, size: size)
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
                rep.size = size
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
            }
            let o = NSSize(width: 680, height: 560)
            let m = Model(library: Library(url: nil))
            m.stage(.listening, settled: "um can you uh refactor the auth middleware no wait ", live: "the session middleware and like", levels: wave)
            shot("1-listening", OverlayView(model: m), o)
            let r = Model(library: Library(url: nil)); r.stage(.review, raw: raw, polished: clean, edits: true); shot("2-review", OverlayView(model: r), o)
            let d = Model(library: Library(url: nil)); d.stage(.done, raw: raw, polished: clean); shot("3-done", OverlayView(model: d), o)
            let b = Model(library: Library(url: nil)); b.stage(.listening, settled: "um can you uh refactor the auth middleware no wait ", live: "the session middleware and like", levels: wave)
            b.pillBelow = true; shot("5-below", OverlayView(model: b), o)
            let lib = Library(url: nil)
            for (n, t) in [("Claude", clean), ("Ghostty", "Fix the login test and run it again."), ("Mail", "Hey Sam, the upload fix is ready. Can we ship it on Friday?")].enumerated() {
                lib.change { $0.dictations.append(Dictation(app: t.0, text: t.1, raw: t.1, at: Date().addingTimeInterval(-Double(n * 5400 + 60)))) }
            }
            let sp = SavedPrompt(title: "Refactor and test a module", body: "Can you refactor the [module] and add tests for the [edge case]?")
            lib.change { $0.prompts = [sp] }
            let h = Model(library: lib), hs = NSSize(width: 860, height: 560)
            shot("6-history", HistoryView(model: h, selected: lib.data.dictations[0].id), hs)
            shot("7-prompt", HistoryView(model: h, showPrompts: true, selected: sp.id), hs)
            let ok = Permissions(); ok.tryHotkey = { true }; ok.refresh()
            shot("4-settings", SettingsView(model: Model(library: Library(url: nil)), permissions: ok), NSSize(width: 520, height: 720))
        }
    }
}
