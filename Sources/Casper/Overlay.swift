import AppKit
import CasperCore
import SwiftUI

/// Floats over every app without taking focus. Only the review card takes keys.
final class OverlayPanel: NSPanel {
    var wantsKeys = false
    override var canBecomeKey: Bool { wantsKeys }
    override var canBecomeMain: Bool { false }

    init(model: Model) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 680, height: 560),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        level = .statusBar; hidesOnDeactivate = false; isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = NSHostingView(rootView: OverlayView(model: model))
    }

    private var auto: NSPoint?      // where Casper last put it. If you drag it away, it stays there.

    /// The review card is much taller than the pill, so pull it back on screen if it would stick out.
    func fitCard() {
        guard let v = (screen ?? .main)?.visibleFrame else { return }
        let y = min(max(frame.minY, v.minY - 20), v.maxY - frame.height)
        guard y != frame.minY else { return }
        let moved = auto.map { hypot(frame.minX - $0.x, frame.minY - $0.y) > 2 } ?? false
        setFrameOrigin(NSPoint(x: frame.minX, y: y))
        if !moved { auto = frame.origin }
    }

    /// Next to the text cursor when the app says where that is, otherwise bottom centre.
    func place(near caret: CGRect?, model: Model) {
        if isVisible, let auto, hypot(frame.minX - auto.x, frame.minY - auto.y) > 2 { return }
        if let caret, let screen = NSScreen.screens.first(where: { $0.frame.intersects(caret) }) {
            let p = PillPlacement.place(caret: caret, screen: screen.visibleFrame, panel: frame.size)
            if isVisible, let auto, hypot(p.origin.x - auto.x, p.origin.y - auto.y) < 6 { return }
            model.pillBelow = p.below
            setFrameOrigin(p.origin)
            auto = frame.origin
            return
        }
        let mouse = NSEvent.mouseLocation
        guard !isVisible, let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? .main else { return }
        let v = screen.visibleFrame
        model.pillBelow = false
        setFrameOrigin(NSPoint(x: v.midX - frame.width / 2, y: v.minY + 4))
        auto = frame.origin
    }
}

struct OverlayView: View {
    @Bindable var model: Model
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(spacing: 12) {
            if !model.pillBelow { Spacer(minLength: 0) } else { pill }
            switch model.phase {
            case .review: ReviewCard(model: model).transition(rise)
            case .listening: Bubble { LiveText(settled: model.settled, live: model.live, changing: model.changing).frame(maxWidth: .infinity, alignment: .leading) }.transition(rise)
            case .done where !model.raw.isEmpty && !model.exactWords:
                Bubble { DiffText(old: model.raw, new: model.polished).lineLimit(5) }.transition(rise)
            default: EmptyView()
            }
            if !model.pillBelow { pill } else { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 24).padding(model.pillBelow ? .top : .bottom, 24).padding(model.pillBelow ? .bottom : .top, 8)
        .frame(width: 680, height: 560, alignment: model.pillBelow ? .top : .bottom)
        .animation(still ? nil : .spring(duration: 0.28, bounce: 0.22), value: model.phase)
        .foregroundStyle(Theme.text)
        .environment(\.colorScheme, .dark)
    }
    @ViewBuilder private var pill: some View { if model.phase != .idle { Pill(model: model).transition(rise) } }
    private var rise: AnyTransition { still ? .opacity : .opacity.combined(with: .offset(y: 10)) }
}

struct Bubble<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.font(.system(size: 17)).lineSpacing(3)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background { RoundedRectangle(cornerRadius: 18).fill(Theme.black).shadow(color: .black.opacity(0.28), radius: 14, y: 8) }
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.line) }
            .frame(maxWidth: 560)
    }
}

struct LiveText: View {
    let settled, live: String
    let changing: Bool
    var body: some View {
        let tail = (settled + live).split(separator: " ")
        if tail.isEmpty { Text(changing ? "Say what to change" : "Listening").opacity(0.55) }
        else if tail.count > 32 { Text("… " + tail.suffix(32).joined(separator: " ")) }
        else { Text("\(Text(settled))\(Text(live).foregroundStyle(Theme.text.opacity(0.55)))") }
    }
}

struct DiffText: View {
    let old, new: String
    var body: some View {
        WordDiff.diff(old, new).reduce(Text("")) { t, p in
            let w: Text = switch p.kind {
            case .same: Text(p.text)
            case .added: Text(p.text).underline(color: Theme.glow)
            case .removed: Text(p.text).strikethrough().foregroundStyle(Theme.soft.opacity(0.8))
            }
            return Text("\(t)\(w) ")
        }
    }
}

struct Pill: View {
    let model: Model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var sheen = false

    private var listening: Bool { model.phase == .listening }

    var body: some View {
        HStack(spacing: 10) {
            Button { listening ? model.stop() : model.start(handsFree: true) } label: {
                Ghost(color: listening ? .white : Theme.glow).frame(width: 24, height: 24)
                    .frame(width: 40, height: 40)
                    .background(listening ? Theme.blue : Theme.card, in: .circle)
                    .background { Circle().fill(Theme.blue.opacity(0.35)).scaleEffect(listening && !still ? 1 + CGFloat(model.levels.last ?? 0) * 0.45 : 1) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(listening ? "Stop and polish" : "Start dictation")

            switch model.phase {
            case .listening:
                Wave(levels: model.levels).frame(width: 170, height: 34)
                TimelineView(.periodic(from: model.startedAt, by: 1)) { c in
                    let s = max(0, Int(c.date.timeIntervalSince(model.startedAt)))
                    Text(String(format: "%d:%02d", s / 60, s % 60)).monospacedDigit().font(.system(size: 13)).opacity(0.7)
                }
                Text(model.willReview ? "Review" : model.profile.name)
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).frame(maxWidth: 92)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(model.willReview ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(Theme.text.opacity(0.14)), in: .capsule)
                    .foregroundStyle(model.willReview ? .white : Theme.text)
                    .fixedSize()
                Button { model.cancel() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 36).contentShape(.rect) }
                    .buttonStyle(.plain).opacity(0.7).accessibilityLabel("Cancel")
            case .polishing:
                label("Polishing").opacity(sheen && !still ? 0.45 : 1)
                    .onAppear { withAnimation(.easeInOut(duration: 0.6).repeatForever()) { sheen = true } }
                    .onDisappear { sheen = false }
            case .review: label("Hold Fn to say a change")
            case .done: label(model.edited ? "Changed in \(model.profile.name)" : model.willSend ? "Sent to \(model.profile.name)" : "Added to \(model.profile.name)")
            case .notice(let s): label(s)
            case .idle: EmptyView()
            }
        }
        .padding(.leading, 8).padding(.trailing, 10).frame(height: 56)
        .foregroundStyle(Theme.text)
        .background { Capsule(style: .circular).fill(Theme.black).shadow(color: .black.opacity(0.28), radius: 14, y: 8) }
        .overlay { Capsule(style: .circular).strokeBorder(Theme.line) }
    }

    private func label(_ s: String) -> some View { Text(s).font(.system(size: 14, weight: .medium)).lineLimit(1).padding(.trailing, 10) }
}

struct Wave: View {
    let levels: [Float]
    var body: some View {
        Canvas { g, size in
            let w = size.width / CGFloat(levels.count)
            for (i, v) in levels.enumerated() {
                let h = max(3, CGFloat(v) * size.height)
                let r = CGRect(x: CGFloat(i) * w + 1, y: (size.height - h) / 2, width: max(2, w - 2), height: h)
                g.opacity = 0.35 + 0.65 * Double(i) / Double(levels.count)
                g.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(Theme.glow))
            }
        }
        .accessibilityHidden(true)
    }
}

struct ReviewCard: View {
    @Bindable var model: Model
    @State private var request = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("Tone") { ForEach(Tone.allCases, id: \.self) { t in Chip(t.rawValue, on: model.tone == t) { model.tone = t; model.repolish() } } }
            row("Format") {
                ForEach(Format.allCases, id: \.self) { f in
                    Chip(f == .auto ? "Auto: \(model.profile.format.rawValue)" : f.rawValue, on: model.format == f) { model.format = f; model.repolish() }
                }
            }
            ScrollView {
                Group {
                    if model.showEdits && !model.exactWords { DiffText(old: model.raw, new: model.polished) } else { Text(model.output) }
                }
                .font(.system(size: 17)).lineSpacing(4).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            .frame(minHeight: 64, maxHeight: 190).fixedSize(horizontal: false, vertical: true)
            .background(Theme.well, in: .rect(cornerRadius: 12))

            HStack(spacing: 6) {
                Text("\(String(format: "%.1f", model.seconds))s, on this Mac\(model.usedModel ? "" : ", basic cleanup")")
                    .font(.system(size: 13)).foregroundStyle(Theme.soft)
                Spacer()
                Chip("Show edits", on: model.showEdits) { model.showEdits.toggle() }
                Chip("Use my exact words", on: model.exactWords) { model.exactWords.toggle() }
            }
            HStack(spacing: 8) {
                Button { Task { await model.insert() } } label: { Text("Insert  ↵").fontWeight(.semibold).padding(.horizontal, 16).frame(height: 42) }
                    .buttonStyle(.plain).foregroundStyle(.white).background(Theme.blue, in: .rect(cornerRadius: 12))
                    .keyboardShortcut(.defaultAction)
                Button("Copy") { model.copy() }.buttonStyle(Quiet())
                TextField("Type a change, e.g. shorter", text: $request)
                    .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 42)
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line) }
                    .onSubmit { let r = request; request = ""; if r.isEmpty { Task { await model.insert() } } else { model.change(r) } }
                Button("Discard") { model.cancel() }.buttonStyle(Quiet()).keyboardShortcut(.cancelAction)
            }
            .font(.system(size: 14))
        }
        .padding(18)
        .background { RoundedRectangle(cornerRadius: 20).fill(Theme.card).shadow(color: .black.opacity(0.28), radius: 18, y: 10) }
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line) }
        .frame(maxWidth: 632)
    }

    private func row<C: View>(_ title: String, @ViewBuilder _ chips: () -> C) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.soft).frame(width: 50, alignment: .leading)
            chips()
        }
    }
}

struct Chip: View {
    let title: String, on: Bool, action: () -> Void
    init(_ title: String, on: Bool, action: @escaping () -> Void) { self.title = title; self.on = on; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13)).lineLimit(1).fixedSize().padding(.horizontal, 11).frame(height: 30)
                .foregroundStyle(on ? .white : Theme.text)
                .background(on ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(.clear), in: .capsule)
                .overlay { Capsule(style: .circular).strokeBorder(on ? .clear : Theme.line) }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Quiet: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.fontWeight(.semibold).padding(.horizontal, 14).frame(height: 42)
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line) }
            .contentShape(.rect).opacity(configuration.isPressed ? 0.6 : 1)
    }
}
