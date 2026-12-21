import AppKit
import CasperCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = Model()
    private let permissions = Permissions()
    private var hotkey: Hotkey!
    private var panel: OverlayPanel!
    private var settings: NSWindow?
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
                guard let app, AppProfile.detect(bundleID: app.bundleIdentifier, name: nil).format == .prompt else { return }
                self?.model.learn(from: app.processIdentifier)
            }
        }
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
            panel.wantsKeys = false
            // Let the exit animation play, unless something new has started.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in if model.phase == .idle { panel.orderOut(nil) } }
            return
        }
        panel.place()
        if p == .review {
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
        if !model.recent.isEmpty {
            menu.addItem(.sectionHeader(title: "Recent, click to copy"))
            for r in model.recent.prefix(6) { add(String(r.text.replacingOccurrences(of: "\n", with: " ").prefix(48)), #selector(copyRecent), r.text) }
            menu.addItem(.separator())
        }
        add("Always review before inserting", #selector(toggleReview), on: model.alwaysReview)
        add("Play the demo", #selector(demo))
        add("Settings…", #selector(showSettings))
        menu.addItem(.separator())
        let q = NSMenuItem(title: "Quit Casper", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); menu.addItem(q)
    }
    @objc private func handsFree() { hotkey.forceLock(); model.start(handsFree: true) }
    @objc private func copyRecent(_ i: NSMenuItem) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(i.representedObject as? String ?? "", forType: .string)
    }
    @objc private func toggleReview() { model.alwaysReview.toggle() }
    @objc private func demo() { model.demo() }
}
