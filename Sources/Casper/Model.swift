import AppKit
import AVFoundation
import Carbon.HIToolbox
import CasperCore
import FoundationModels
import Observation

@MainActor @Observable final class Model {
    enum Phase: Equatable { case idle, listening, polishing, review, done, notice(String) }

    private(set) var phase: Phase = .idle
    private(set) var settled = ""
    private(set) var live = ""
    private(set) var levels = [Float](repeating: 0, count: 36)
    private(set) var startedAt = Date()
    private(set) var handsFree = false
    private(set) var willReview = false
    private(set) var profile = AppProfile(name: "this app")
    private(set) var raw = ""
    private(set) var polished = ""
    private(set) var usedModel = false
    private(set) var seconds = 0.0
    let library: Library
    var keepHistory: Bool { didSet { defaults.set(keepHistory, forKey: "keepHistory") } }
    var followCursor: Bool { didSet { defaults.set(followCursor, forKey: "followCursor") } }
    var pillBelow = false                  // no room above the cursor, so the pill hangs under it
    @ObservationIgnored var returnTo: NSRunningApplication?      // the app a reused prompt goes into
    @ObservationIgnored var closeHistory: () -> Void = {}
    private(set) var changing = false      // recording a spoken change to the draft
    private(set) var isDemo = false
    var format: Format = .auto
    var showEdits = false
    var exactWords = false
    var tone: Tone { didSet { if !isDemo && recorder.testFile == nil { defaults.set(tone.rawValue, forKey: "tone") } } }
    var alwaysReview: Bool { didSet { defaults.set(alwaysReview, forKey: "alwaysReview") } }
    var autoSend: Bool { didSet { defaults.set(autoSend, forKey: "autoSend") } }
    var learnNames: Bool { didSet { defaults.set(learnNames, forKey: "learnNames"); if !learnNames { names = Vocabulary(); folders = [] } } }
    private(set) var folders: [String] = []     // projects whose names Casper knows right now
    var volume: Double { didSet { defaults.set(volume, forKey: "volume"); sounds.volume = volume } }
    private(set) var edited = false        // the last thing done was a change, not new text
    private(set) var willSend = false      // you ended with "press enter"
    @ObservationIgnored let sounds = Sounds()
    var dictionaryText: String { didSet { defaults.set(dictionaryText, forKey: "dictionary") } }

    @ObservationIgnored var onPhase: (Phase) -> Void = { _ in }
    @ObservationIgnored var needsSetup: () -> Void = {}
    @ObservationIgnored var hotkey: Hotkey?
    @ObservationIgnored private let recorder = Recorder()
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var starting: Task<Void, Error>?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var hide: Task<Void, Never>?
    @ObservationIgnored private var early: (text: String, work: Task<Polished, Never>)?
    @ObservationIgnored private var warmed: LanguageModelSession?
    @ObservationIgnored private var run = 0    // bumped on every start and cancel, so stale work is ignored

    static let starterDictionary = """
    cloud code = Claude Code
    clod code = Claude Code
    clawed code = Claude Code
    cube control = kubectl
    cube cuddle = kubectl
    data dog = Datadog
    super base = Supabase
    cuber needs = Kubernetes
    cuba needs = Kubernetes
    """

    init(library: Library? = nil) {
        self.library = library ?? Library(url: Library.file)
        keepHistory = defaults.object(forKey: "keepHistory") as? Bool ?? true
        followCursor = defaults.object(forKey: "followCursor") as? Bool ?? true
        tone = Tone(rawValue: defaults.string(forKey: "tone") ?? "") ?? .natural
        alwaysReview = defaults.bool(forKey: "alwaysReview")
        autoSend = defaults.object(forKey: "autoSend") as? Bool ?? true
        learnNames = defaults.object(forKey: "learnNames") as? Bool ?? true
        volume = defaults.object(forKey: "volume") as? Double ?? 0.5
        dictionaryText = defaults.string(forKey: "dictionary") ?? Self.starterDictionary
        sounds.volume = volume
        recorder.onText = { [weak self] s, l in self?.show(s, l) }
        recorder.onAccurate = { [weak self] s in self?.polishEarly(s) }
        recorder.onLevel = { [weak self] v in self?.push(v) }
    }

    var effectiveFormat: Format { format == .auto ? profile.format : format }
    var output: String { exactWords ? raw : polished }
    private var dictionary: [(String, String)] { TextRules.parseDictionary(dictionaryText) }
    @ObservationIgnored private var names = Vocabulary()
    @ObservationIgnored private var naming: Task<Void, Never>?
    @ObservationIgnored private var target: (pid: pid_t, bundleID: String?)?
    static let techTerms = ["Claude Code", "Claude", "Anthropic", "Supabase", "Vercel", "Ghostty", "Postgres", "TypeScript", "Kubernetes", "kubectl",
                            "Terraform", "Datadog", "SwiftUI", "Xcode", "Tailwind", "Docker", "GitHub", "MCP", "middleware", "async"]
    private var terms: [String] { Array(Set(dictionary.map(\.1) + Self.techTerms)) + names.spoken }
    /// The recogniser gets less accurate with a huge hint list, so it is capped.
    private var vocabulary: [String] { Array(terms.prefix(120)) }

    /// Reads names from the front window's project, in the background. Cached for five minutes.
    func learn(from pid: pid_t) {
        guard learnNames else { return }
        naming = Task {
            let found = await ProjectIndex.shared.vocabulary(for: pid)
            guard learnNames, !Task.isCancelled else { return }
            names = found.vocabulary; folders = found.folders
        }
    }

    /// The last paste, kept so you can talk to edit it.
    private struct Pasted { var text, raw: String; let pid: pid_t; let at: Date; let profile: AppProfile }
    @ObservationIgnored private var pasted: Pasted?
    private var editable: Pasted? {
        guard let p = pasted, p.pid == target?.pid, Date().timeIntervalSince(p.at) < 90, p.text.count <= 600, !p.text.contains("\n") || !p.profile.isTerminal,
              hotkey?.isUntouched == true else { return nil }
        return p
    }

    func warmUp() { recorder.prepare(vocabulary: vocabulary) }

    /// Live words, minus the ums, with your dictionary already applied.
    private func show(_ s: String, _ l: String) {
        settled = TextRules.applyDictionary(TextRules.stripFillers(s), dictionary)
        if !settled.isEmpty { settled += " " }
        live = TextRules.applyDictionary(TextRules.stripFillers(l), dictionary)
        updates += 1
    }

    /// Test hook: runs a file through the real flow and reports instead of pasting.
    @ObservationIgnored private(set) var updates = 0
    @ObservationIgnored private var dryRun: ((String) -> Void)?
    func rehearse(_ file: URL, tone: Tone) async -> (text: String, wait: Double, updates: Int, early: Bool) {
        recorder.testFile = file; updates = 0
        isDemo = true; self.tone = tone; isDemo = false
        start()
        await naming?.value
        profile = .init(name: "Ghostty", isTerminal: true, format: .prompt)
        _ = try? await starting?.value     // returns when the file has been spoken
        let released = Date(), hadEarly = early != nil
        return await withCheckedContinuation { c in
            dryRun = { text in self.dryRun = nil; c.resume(returning: (text + (self.willSend ? "  [then Return]" : ""), Date().timeIntervalSince(released), self.updates, hadEarly)) }
            stop()
        }
    }

    private func push(_ v: Float) { levels.removeFirst(); levels.append(v) }

    private func set(_ p: Phase) {
        hide?.cancel()
        phase = p
        hotkey?.setSwallowEscape(p == .listening || p == .polishing)
        onPhase(p)
        let linger: Double? = switch p { case .done: 2.6; case .notice: 2.4; default: nil }
        if let linger {
            hide = Task { try? await Task.sleep(for: .seconds(linger)); if !Task.isCancelled { set(.idle) } }
        }
    }

    /// Tone picked while playing with the demo must not stick to real dictation.
    private func endDemo() {
        guard isDemo, dryRun == nil else { return }
        isDemo = false
        tone = Tone(rawValue: defaults.string(forKey: "tone") ?? "") ?? .natural
    }

    func notice(_ s: String, problem: Bool = true) { if problem { sounds.play(.error) }; set(.notice(s)) }

    // MARK: Dictation

    func start(handsFree: Bool = false) {
        guard phase != .listening, phase != .polishing else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            hotkey?.reset(); needsSetup(); return
        }
        run += 1
        endDemo()
        changing = phase == .review
        if !changing {
            let app = NSWorkspace.shared.frontmostApplication
            profile = .detect(bundleID: app?.bundleIdentifier, name: app?.localizedName)
            target = app.map { ($0.processIdentifier, $0.bundleIdentifier) }
            if let app { learn(from: app.processIdentifier) }
            format = .auto; exactWords = false; showEdits = false; raw = ""; polished = ""; willSend = false; edited = false
        }
        settled = ""; live = ""; levels = levels.map { _ in 0 }
        startedAt = Date(); self.handsFree = handsFree
        willReview = alwaysReview || changing
        early?.work.cancel(); early = nil
        warmed = changing ? nil : Polisher.warm(tone: tone, format: effectiveFormat, app: profile.name)
        sounds.play(.start)
        set(.listening)
        let id = run
        starting = Task {
            do { try await recorder.start(vocabulary: vocabulary) } catch {
                if id == run { hotkey?.reset(); recorder.cancel(); notice(error.localizedDescription) }
                throw error
            }
        }
    }

    func lock() { if phase == .listening { handsFree = true; sounds.play(.lock) } }
    func requestReview() { if phase == .listening { willReview = true } }

    func stop() {
        guard phase == .listening else { return }
        hotkey?.reset()
        if isDemo { return }
        sounds.play(.stop)
        set(.polishing)
        let id = run
        job = Task {
            guard (try? await starting?.value) != nil else { return }
            let heard = await recorder.stop()
            warmUp()
            guard id == run else { return }
            if changing { await applyChange(heard.accurate); return }
            if let last = editable, let edit = EditCommand.parse(TextRules.stripFillers(heard.accurate)) { await perform(edit, on: last); return }
            raw = Vocabulary.rescue(accurate: heard.accurate, live: heard.live, terms: terms)
            guard !TextRules.prepare(raw, dictionary: dictionary).isEmpty else { notice("Didn't catch that"); return }
            await polish()
        }
    }

    /// Silent when Fn turned out to be part of another shortcut.
    func cancel(silent: Bool = false) {
        guard phase == .listening || phase == .polishing || phase == .review else { return }
        run += 1
        hotkey?.reset()
        if !silent { sounds.play(.cancel) }
        let wasListening = phase == .listening, backToDraft = changing && !polished.isEmpty
        job?.cancel()
        changing = false
        early?.work.cancel(); early = nil; warmed = nil
        if wasListening && !isDemo {
            Task { _ = try? await starting?.value; recorder.cancel(); warmUp() }
        }
        set(backToDraft ? .review : .idle)
        if phase == .idle { endDemo() }
    }

    // MARK: Polish

    /// At each pause, polish the finished sentences in the background.
    private func polishEarly(_ heard: String) {
        guard phase == .listening, !changing, early == nil, Polisher.splits(effectiveFormat) else { return }
        let text = TextRules.wholeSentences(TextRules.prepare(heard, dictionary: dictionary))
        guard text.split(separator: " ").count >= 8 else { return }
        let tone = tone, format = effectiveFormat, profile = profile
        early = (text, Task { await Polisher.polish(text, tone: tone, format: format, profile: profile) })
    }

    private func polish(change: String? = nil) async {
        let id = run, t = Date()
        var source = change != nil ? polished : TextRules.prepare(raw, dictionary: dictionary)
        var command = ""
        if change == nil {
            (source, willSend) = TextRules.splitSend(source)
            if effectiveFormat == .prompt, let c = TextRules.splitCommand(source) { command = c.command; source = c.rest }
            if source.isEmpty {
                early?.work.cancel(); early = nil; warmed = nil
                polished = command
                if command.isEmpty { if dryRun == nil { Inserter.pressReturn() }; sounds.play(.done); set(.idle) }
                else if willReview { set(.review) } else { await insert() }
                return
            }
        }
        let head = early, session = warmed
        early = nil; warmed = nil
        let r: Polished
        if change == nil, let head, let rest = TextRules.remainder(of: source, after: head.text) {
            // Most of it was polished while you were talking. Only the tail is left.
            async let tail = rest.isEmpty ? Polished(text: "", usedModel: false)
                : Polisher.polish(rest, tone: tone, format: effectiveFormat, profile: profile, warmed: session)
            let (a, b) = await (head.work.value, tail)
            r = Polished(text: b.text.isEmpty ? a.text : a.text + " " + b.text, usedModel: a.usedModel || b.usedModel)
        } else {
            head?.work.cancel()
            r = await Polisher.polish(source, tone: tone, format: effectiveFormat, profile: profile, change: change, warmed: change == nil ? session : nil)
        }
        guard id == run else { return }
        if change != nil && !r.usedModel { set(.review); return }   // keep the draft we had
        polished = (command.isEmpty ? "" : command + " ") + named(TextRules.applyDictionary(r.text, dictionary)); usedModel = r.usedModel
        seconds = Date().timeIntervalSince(t)
        if willReview { set(.review) } else { await insert() }
    }

    /// Tone or format chip tapped in the review card.
    func repolish() {
        guard phase == .review else { return }
        exactWords = false
        begin { await self.polish() }
    }

    func change(_ request: String) {
        guard phase == .review, !request.isEmpty else { return }
        exactWords = false
        begin { await self.polish(change: request) }
    }

    private func applyChange(_ heard: String) async {
        changing = false
        guard !heard.isEmpty else { set(.review); return }
        await polish(change: heard)
    }

    private func begin(_ work: @escaping () async -> Void) {
        run += 1; job?.cancel(); set(.polishing)
        job = Task { await work() }
    }

    /// Real names from your project, only where text goes to a coding tool.
    private func named(_ s: String) -> String { effectiveFormat == .prompt ? names.apply(s) : s }

    // MARK: Talk to edit

    private func perform(_ edit: EditCommand, on last: Pasted) async {
        let id = run
        var text: String?
        switch edit {
        case .exactWords: text = TextRules.finish(last.raw, format: last.profile.format, isTerminal: last.profile.isTerminal)
        case .bullets where last.profile.isTerminal: text = nil
        case .bullets: text = await Polisher.polish(last.text, tone: tone, format: .bullets, profile: last.profile, change: "Turn it into a bulleted list").text
        case .restyle(let how):
            text = await Polisher.revise(last.text, request: how, format: last.profile.format, profile: last.profile)
        default: text = edit.apply(to: last.text)
        }
        guard id == run else { return }
        guard let text, text != last.text else { notice("Couldn't make that change"); return }
        // Check again: you may have typed or switched apps while the model was thinking.
        guard hotkey?.isUntouched == true, NSWorkspace.shared.frontmostApplication?.processIdentifier == last.pid else { notice("Text has moved on, so I left it alone"); return }
        raw = last.text; polished = text; exactWords = false; willSend = false; edited = true
        run += 1
        if keepHistory, !text.isEmpty { library.change { h in if h.dictations.first?.text == last.text { h.dictations[0].text = text } } }
        sounds.play(.done)
        set(.done)
        await Inserter.erase(last.text.count)
        if !text.isEmpty { _ = await Inserter.insert(text) }
        pasted = text.isEmpty ? nil : Pasted(text: text, raw: last.raw, pid: last.pid, at: Date(), profile: last.profile)
        hotkey?.markPasted()
    }

    // MARK: Insert

    func insert() async {
        let text = output
        guard !text.isEmpty else { set(.idle); return }
        if let dryRun { set(.idle); dryRun(text); return }
        if isDemo { set(.idle); endDemo(); return }
        let fromCard = phase == .review
        // Nothing said while a password field is active gets saved.
        if keepHistory && !IsSecureEventInputEnabled() { library.change { $0.add(Dictation(app: profile.name, text: text, raw: raw)) } }
        run += 1
        let front = NSWorkspace.shared.frontmostApplication
        if !willSend, autoSend, let front {
            willSend = Harness.accepts(bundleID: front.bundleIdentifier, isTerminal: AppProfile.detect(bundleID: front.bundleIdentifier, name: nil).isTerminal,
                                       windowTitle: Window.title(of: front.processIdentifier))
        }
        sounds.play(.done)
        set(.done)      // closes the card, so keyboard focus returns to the app
        if fromCard { try? await Task.sleep(for: .milliseconds(120)) }
        if await Inserter.insert(text, send: willSend) == .copiedOnly { pasted = nil; notice("Copied. Press Command V to paste"); return }
        // Once sent, the text is gone from the box, so there is nothing to edit.
        pasted = willSend ? nil : front.map { Pasted(text: text, raw: raw, pid: $0.processIdentifier, at: Date(), profile: profile) }
        hotkey?.markPasted()
    }

    func copy() { copy(output) }
    func copy(_ text: String) {
        Inserter.copy(text)
        notice("Copied", problem: false)
    }

    /// Puts an old dictation or saved prompt into the app you came from. Never presses Return, so you can check it.
    func reuse(_ text: String) {
        guard phase != .listening, phase != .polishing else { return }
        closeHistory()
        Task {
            guard let app = returnTo, !app.isTerminated else { copy(text); return }
            app.activate()
            for _ in 0..<25 where NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier { try? await Task.sleep(for: .milliseconds(40)) }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { copy(text); return }
            try? await Task.sleep(for: .milliseconds(120))
            profile = .detect(bundleID: app.bundleIdentifier, name: app.localizedName)
            let out = TextRules.finish(text, format: profile.format, isTerminal: profile.isTerminal)
            guard await Inserter.insert(out) == .pasted else { notice("Copied. Press Command V to paste"); return }
            raw = ""; edited = false; willSend = false
            sounds.play(.done); set(.done)
        }
    }

    // MARK: Demo

    /// Plays a sample through the whole interface without the microphone.
    func demo() {
        guard phase == .idle else { return }
        run += 1
        let id = run
        isDemo = true; changing = false; willReview = true; handsFree = true
        willSend = false; edited = false
        profile = .init(name: "Ghostty", isTerminal: true, format: .prompt)
        format = .auto; exactWords = false; showEdits = true; settled = ""; live = ""; startedAt = Date()
        set(.listening)
        job = Task {
            let words = "um can you uh refactor the auth middleware no wait the session middleware and like add tests for the expired token case".split(separator: " ")
            for (i, w) in words.enumerated() {
                live += (live.isEmpty ? "" : " ") + w
                if i % 7 == 6 { settled += live + " "; live = "" }
                for _ in 0..<4 { push(.random(in: 0.25...0.95)); try? await Task.sleep(for: .milliseconds(45)) }
                guard id == run else { return }
            }
            raw = (settled + live).trimmingCharacters(in: .whitespaces)
            set(.polishing)
            await polish()
        }
    }

    /// Fixed state for snapshots.
    func stage(_ p: Phase, settled: String = "", live: String = "", raw: String = "", polished: String = "", levels: [Float]? = nil, edits: Bool = false) {
        phase = p; self.settled = settled; self.live = live; self.raw = raw; self.polished = polished
        if let levels { self.levels = levels }
        profile = .init(name: "Ghostty", isTerminal: true, format: .prompt)
        showEdits = edits; seconds = 1.1; usedModel = true; startedAt = Date().addingTimeInterval(-7)
    }
}
