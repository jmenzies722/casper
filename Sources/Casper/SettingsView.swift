import AVFoundation
import CasperCore
import Combine
import ServiceManagement
import SwiftUI

@MainActor @Observable final class Permissions {
    var mic = AVCaptureDevice.authorizationStatus(for: .audio)
    var accessibility = AXIsProcessTrusted()
    var hotkeyLive = false
    var rival: String?      // another dictation app that also answers to Fn
    @ObservationIgnored var tryHotkey: () -> Bool = { false }

    var ready: Bool { mic == .authorized && accessibility && hotkeyLive }

    func refresh() {
        mic = AVCaptureDevice.authorizationStatus(for: .audio)
        accessibility = AXIsProcessTrusted()
        hotkeyLive = accessibility && tryHotkey()
        let muse = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.meta.endo" }
        rival = muse == nil ? nil : muse?.localizedName ?? "Muse"
    }
    func askMic() {
        if mic == .notDetermined { AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in self.refresh() } } }
        else { open("Privacy_Microphone") }
    }
    func askAccessibility() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        open("Privacy_Accessibility")
    }
    func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

struct SettingsView: View {
    @Bindable var model: Model
    @Bindable var permissions: Permissions
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    Ghost().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Casper").font(.system(size: 32, weight: .bold))
                        Text(permissions.ready ? "Ready. Hold Fn in any app and talk." : "Two permissions, then hold Fn in any app and talk.")
                            .foregroundStyle(Theme.soft)
                    }
                }
                box("Permissions") {
                    permission("Microphone", "To hear you. Audio stays on this Mac.", ok: permissions.mic == .authorized) { permissions.askMic() }
                    permission("Accessibility", "To notice the Fn key and paste into the app you're in.", ok: permissions.accessibility) { permissions.askAccessibility() }
                    if permissions.accessibility && !permissions.hotkeyLive {
                        permission("Input Monitoring", "macOS is still holding back the Fn key. Turn Casper on here too.", ok: false) {
                            CGRequestListenEventAccess(); permissions.open("Privacy_ListenEvent")
                        }
                    }
                }
                if let rival = permissions.rival {
                    Text("\(rival) is open and may use Fn for dictation too, so you could get your text twice. Turn off dictation or change its key in \(rival).")
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.glow) }
                }
                box("Keys") {
                    key("Hold Fn", "Talk. Let go and the polished text goes in.")
                    key("Fn Fn", "Hands-free. Tap Fn once to finish.")
                    key("Fn, then Shift", "Check and adjust the text before it goes in.")
                    key("Esc", "Cancel. The app you're in doesn't see it.")
                }
                box("Say it") {
                    key("make that shorter", "Right after a paste, changes it in place. Also: more formal, a list.")
                    key("delete the last", "Then sentence, line or word. Or: change Tuesday to Friday, undo that, use my exact words.")
                    key("press enter", "At the end, sends in apps where Casper doesn't already.")
                    key("slash compact", "Types /compact. Works with Claude Code's commands.")
                    key("no wait", "Swaps what you just said for what comes next.")
                    key("scratch that", "Drops the last sentence.")
                }
                box("Options") {
                    HStack(spacing: 10) {
                        Text("Sounds")
                        Slider(value: $model.volume, in: 0...1) { Text("Sounds") } minimumValueLabel: { Image(systemName: "speaker.slash") } maximumValueLabel: { Image(systemName: "speaker.wave.2") }
                        onEditingChanged: { if !$0 { model.sounds.play(.done) } }.labelsHidden().frame(width: 220)
                    }
                    Picker("Tone", selection: $model.tone) { ForEach(Tone.allCases, id: \.self) { Text($0.rawValue) } }.fixedSize()
                    Text("Natural keeps your words and is the fastest. The others reword you.").font(.system(size: 13)).foregroundStyle(Theme.soft)
                    Toggle("Press Return for me in Claude Code and other agents", isOn: $model.autoSend)
                    Toggle("Learn names from the project I'm in", isOn: $model.learnNames)
                    if !model.folders.isEmpty { Text("Knows names from \(model.folders.joined(separator: ", "))").font(.system(size: 13)).foregroundStyle(Theme.soft) }
                    Toggle("Show the pill next to the text cursor", isOn: $model.followCursor)
                    Toggle("Keep a history of what I dictate, on this Mac only", isOn: $model.keepHistory)
                    Toggle("Always review before inserting", isOn: $model.alwaysReview)
                    Toggle("Open Casper at login", isOn: $atLogin).onChange(of: atLogin) { _, on in
                        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
                        catch { atLogin = SMAppService.mainApp.status == .enabled }
                    }
                }
                box("Words Casper should get right") {
                    Text("One per line: what it hears = what to write").font(.system(size: 13)).foregroundStyle(Theme.soft)
                    TextEditor(text: $model.dictionaryText).font(.system(size: 13, design: .monospaced))
                        .scrollContentBackground(.hidden).padding(8).frame(height: 120)
                        .background(Theme.well, in: .rect(cornerRadius: 10))
                }
                Button("Play the demo") { model.demo() }.buttonStyle(Quiet())
            }
            .padding(28)
        }
        .frame(width: 520, height: 720)
        .background(Theme.black).foregroundStyle(Theme.text).tint(Theme.blue).environment(\.colorScheme, .dark)
        .onReceive(clock) { _ in permissions.refresh() }
    }

    private func box<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { Text(title).font(.system(size: 17, weight: .bold)); c() }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: .rect(cornerRadius: 18))
    }
    private func permission(_ name: String, _ why: String, ok: Bool, _ ask: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle").font(.system(size: 20)).foregroundStyle(ok ? Theme.glow : Theme.soft)
            VStack(alignment: .leading, spacing: 1) { Text(name).fontWeight(.semibold); Text(why).font(.system(size: 13)).foregroundStyle(Theme.soft) }
            Spacer()
            if !ok { Button("Allow", action: ask).buttonStyle(Quiet()) }
        }
        .accessibilityElement(children: .contain).accessibilityValue(ok ? "Allowed" : "Not allowed")
    }
    private func key(_ k: String, _ what: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(k).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 3)
                .overlay { RoundedRectangle(cornerRadius: 6).stroke(Theme.line) }.frame(width: 136, alignment: .leading)
            Text(what).font(.system(size: 14))
        }
    }
}
