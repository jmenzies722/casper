import AppKit
import CasperCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = Model()
    private let permissions = Permissions()
    private var hotkey: Hotkey!
    private var panel: OverlayPanel!
    private var settings: NSWindow?
    private var history: NSWindow?
    private var follow: Task<Void, Never>?
    private var item: NSStatusItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        panel = OverlayPanel(model: model)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuIcon.image(active: false)
        item.button?.setAccessibilityLabel("Casper")
        let menu = NSMenu(); menu.delegate = self; item.menu = menu

        hotkey = Hotkey { [weak self] e in DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(e) } } }
        model.hotkey = hotkey
        model.onPhase = { [weak self] in self?.phaseChanged($0) }
        model.needsSetup = { [weak self] in self?.showSettings() }
        permissions.tryHotkey = { [weak self] in self?.hotkey.start() ?? false }
        permissions.refresh()
        model.warmUp()
        // Learn a project's names when you switch to it, so they are ready before you talk.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app, app.processIdentifier != getpid(), app.activationPolicy == .regular { self?.model.returnTo = app }
                guard let app, AppProfile.detect(bundleID: app.bundleIdentifier, name: nil).format == .prompt else { return }
                self?.model.learn(from: app.processIdentifier)
            }
        }
        model.returnTo = NSWorkspace.shared.frontmostApplication
        model.closeHistory = { [weak self] in self?.history?.orderOut(nil) }
        NSApp.mainMenu = Self.editMenu()
        if !permissions.ready { showSettings() }
        if CommandLine.arguments.contains("--demo") { model.demo() }
    }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showSettings(); return false }

    private func handle(_ e: Hotkey.Event) {
        switch e {
        case .start: model.start()
        case .lock: model.lock()
        case .stop: model.stop()
        case .review: model.requestReview()
        case .cancel: model.cancel(silent: true)
        case .escape: model.cancel()
        }
    }

    private func phaseChanged(_ p: Model.Phase) {
        item.button?.image = MenuIcon.image(active: p == .listening)
        if p == .idle {
            follow?.cancel(); follow = nil
            panel.wantsKeys = false
            // Let the exit animation play, unless something new has started.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in if model.phase == .idle { panel.orderOut(nil) } }
            return
        }
        // Work out where the cursor is before showing, so the pill doesn't jump. Capped by Caret's own timeouts.
        if !panel.isVisible || (p == .listening && !model.changing), model.followCursor, follow == nil, let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            follow = Task {
                let caret = await Caret.find(in: pid)
                guard !Task.isCancelled, model.phase != .idle else { return }
                panel.place(near: caret, model: model)
                present(model.phase)
                // Keep up if you move to another box while talking.
                while !Task.isCancelled, model.phase == .listening {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled, let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, let c = await Caret.find(in: pid), model.phase == .listening else { continue }
                    panel.place(near: c, model: model)
                }
            }
            return
        }
        if !panel.isVisible && follow != nil && model.phase != .review { return }      // about to appear
        panel.place(near: nil, model: model)
        present(p)
    }

    private func present(_ p: Model.Phase) {
        if p == .review {
            panel.fitCard()
            panel.wantsKeys = true
            panel.makeKeyAndOrderFront(nil)
        } else {
            let hadKeys = panel.isKeyWindow
            panel.wantsKeys = false
            if hadKeys { panel.orderOut(nil) }   // hands the keyboard back to the app underneath
            panel.orderFrontRegardless()
        }
    }

    @objc func showSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, permissions: permissions)))
            w.title = "Casper"; w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.appearance = NSAppearance(named: .darkAqua)
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false
            w.center(); settings = w
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    @objc func showHistory() {
        if history == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: HistoryView(model: model)))
            w.title = "Casper history"; w.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
            w.appearance = NSAppearance(named: .darkAqua)
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 860, height: 560)); w.center(); history = w
        }
        NSApp.activate()
        history?.makeKeyAndOrderFront(nil)
    }

    /// Never seen, but without it Command C, V and Z do nothing in Casper's own windows.
    private static func editMenu() -> NSMenu {
        let bar = NSMenu(), item = NSMenuItem(), m = NSMenu(title: "Edit")
        for (t, a, k) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"), ("Close", "performClose:", "w")] {
            m.addItem(withTitle: t, action: Selector(a), keyEquivalent: k)
        }
        item.submenu = m; bar.addItem(NSMenuItem()); bar.addItem(item)
        return bar
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, _ rep: Any? = nil, on: Bool = false) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self
            i.representedObject = rep; i.state = on ? .on : .off; menu.addItem(i)
        }
        add(permissions.ready ? "Hold Fn to talk" : "Finish setup…", permissions.ready ? nil : #selector(showSettings))
        add("Start hands-free", #selector(handsFree))
        menu.addItem(.separator())
        let saved = model.library.data
        if !saved.prompts.isEmpty {
            menu.addItem(.sectionHeader(title: "Prompts, click to insert"))
            for p in saved.prompts.prefix(8) { add(p.blanks.isEmpty ? p.title : p.title + "…", #selector(usePrompt), p.id) }
            menu.addItem(.separator())
        }
        if !saved.dictations.isEmpty {
            menu.addItem(.sectionHeader(title: "Recent, click to copy"))
            for r in saved.dictations.prefix(6) { add(String(r.text.replacingOccurrences(of: "\n", with: " ").prefix(48)), #selector(copyRecent), r.text) }
            menu.addItem(.separator())
        }
        add("History and prompts…", #selector(showHistory))
        add("Always review before inserting", #selector(toggleReview), on: model.alwaysReview)
        add("Play the demo", #selector(demo))
        add("Settings…", #selector(showSettings))
        menu.addItem(.separator())
        let q = NSMenuItem(title: "Quit Casper", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); menu.addItem(q)
    }
    @objc private func handsFree() { hotkey.forceLock(); model.start(handsFree: true) }
    @objc private func copyRecent(_ i: NSMenuItem) {
        Inserter.copy(i.representedObject as? String ?? "")
    }
    /// Blanks need filling in first, so those open in the window.
    @objc private func usePrompt(_ i: NSMenuItem) {
        guard let id = i.representedObject as? UUID, let p = model.library.data.prompts.first(where: { $0.id == id }) else { return }
        guard p.blanks.isEmpty else {
            showHistory()
            history?.contentViewController = NSHostingController(rootView: HistoryView(model: model, showPrompts: true, selected: id))
            return
        }
        model.reuse(p.body)
    }
    @objc private func toggleReview() { model.alwaysReview.toggle() }
    @objc private func demo() { model.demo() }
}
