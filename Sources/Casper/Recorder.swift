import AVFoundation
import CasperCore
import Speech

/// Everything one dictation needs, built ahead of time so Fn feels instant.
final class SpeechKit: @unchecked Sendable {
    /// Word by word, about every quarter second. Drives the screen.
    let live: DictationTranscriber
    /// Slower and better punctuated. Writes the text that gets pasted.
    let transcriber: SpeechTranscriber
    let analyzer: SpeechAnalyzer
    let converter: AnalyzerInputConverter
    let input: AsyncStream<AnalyzerInput>
    let feed: AsyncStream<AnalyzerInput>.Continuation

    init(vocabulary: [String]) async throws {
        let wanted = Locale(identifier: "en-US")
        let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) ?? wanted
        transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                        reportingOptions: [.volatileResults], attributeOptions: [])
        let liveLocale = await DictationTranscriber.supportedLocale(equivalentTo: wanted) ?? wanted
        live = DictationTranscriber(locale: liveLocale, contentHints: [], transcriptionOptions: [.punctuation],
                                    reportingOptions: [.volatileResults], attributeOptions: [])
        let modules: [any SpeechModule] = [live, transcriber]
        // Apple's speech model. Already on this Mac; a new Mac fetches it once.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
        analyzer = SpeechAnalyzer(modules: modules,
                                  options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        converter = try await AnalyzerInputConverter.converter(compatibleWith: modules)
        (input, feed) = AsyncStream.makeStream()
        let context = AnalysisContext()
        context.contextualStrings[.general] = vocabulary
        try await analyzer.setContext(context)
        try await analyzer.prepareToAnalyze(in: SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules))
    }
}

enum RecorderError: LocalizedError {
    case noMicrophone
    var errorDescription: String? { "No microphone found" }
}

@MainActor final class Recorder {
    var onText: (_ settled: String, _ live: String) -> Void = { _, _ in }
    /// Accurate text so far, sent at each pause while you are still talking.
    var onAccurate: (String) -> Void = { _ in }
    var onLevel: (Float) -> Void = { _ in }

    /// Test hook: plays this file at speaking speed in place of the microphone.
    var testFile: URL?

    private var spare: Task<SpeechKit, Error>?
    private var kit: SpeechKit?
    private var engine: AVAudioEngine?
    private var results: Task<Void, Never>?
    private var liveResults: Task<Void, Never>?
    private var accurate = ""
    private var settled = "", live = ""

    func prepare(vocabulary: [String]) {
        spare = Task.detached(priority: .userInitiated) { try await SpeechKit(vocabulary: vocabulary) }
    }

    func start(vocabulary: [String]) async throws {
        settled = ""; live = ""; accurate = ""
        if spare == nil { prepare(vocabulary: vocabulary) }
        let kit = try await { do { return try await spare!.value } catch { spare = nil; throw error } }()
        spare = nil
        self.kit = kit

        results = Task { [weak self] in
            do {
                for try await r in kit.transcriber.results where r.isFinal {
                    guard let self, !Task.isCancelled else { return }
                    accurate += String(r.text.characters)
                    onAccurate(accurate)
                }
            } catch { NSLog("Casper: transcription ended: \(error)") }
        }
        liveResults = Task { [weak self] in
            do {
                for try await r in kit.live.results {
                    guard let self, !Task.isCancelled else { return }
                    let text = String(r.text.characters)
                    if r.isFinal { settled += text; live = "" } else { live = text }
                    onText(settled, live)
                }
            } catch { NSLog("Casper: live text ended: \(error)") }
        }

        // The kit was built ahead of time, maybe for another project. Refresh its hints.
        let context = AnalysisContext()
        context.contextualStrings[.general] = vocabulary
        try? await kit.analyzer.setContext(context)

        if let testFile {
            try await kit.analyzer.start(inputSequence: kit.input)
            try await Self.play(testFile, into: kit)
            return
        }
        let engine = AVAudioEngine()
        let mic = engine.inputNode
        let format = mic.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noMicrophone }
        Self.tap(mic, format, kit) { [weak self] l in DispatchQueue.main.async { MainActor.assumeIsolated { self?.onLevel(l) } } }
        engine.prepare()
        try engine.start()
        self.engine = engine
        try await kit.analyzer.start(inputSequence: kit.input)
    }

    /// Stops the mic, waits for the last words, returns the full transcript.
    func stop() async -> (accurate: String, live: String) {
        closeMic()
        guard let kit else { return ("", "") }
        if let rest = try? kit.converter.flush() { rest.forEach { kit.feed.yield($0) } }
        kit.feed.finish()
        let results = results, liveResults = liveResults
        let finished = Task {
            try? await kit.analyzer.finalizeAndFinishThroughEndOfInput()
            await results?.value
            await liveResults?.value
        }
        // Never hang on the speech engine: after 4s, use what is on screen.
        let timeout = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { await kit.analyzer.cancelAndFinishNow(); results?.cancel(); liveResults?.cancel() } }
        await finished.value
        timeout.cancel()
        self.kit = nil; self.results = nil; self.liveResults = nil
        let heard = (settled + live).trimmingCharacters(in: .whitespacesAndNewlines)
        let best = accurate.trimmingCharacters(in: .whitespacesAndNewlines)
        return (best.isEmpty ? heard : best, heard)
    }

    func cancel() {
        closeMic()
        results?.cancel(); results = nil
        liveResults?.cancel(); liveResults = nil
        if let kit { kit.feed.finish(); Task { await kit.analyzer.cancelAndFinishNow() } }
        kit = nil
    }

    nonisolated private static func play(_ url: URL, into kit: SpeechKit) async throws {
        let file = try AVAudioFile(forReading: url), start = Date()
        var fed = 0.0
        while file.framePosition < file.length, let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024) {
            try file.read(into: b)
            try kit.converter.convert(b, at: nil).forEach { kit.feed.yield($0) }
            fed += Double(b.frameLength) / file.processingFormat.sampleRate
            let wait = fed - Date().timeIntervalSince(start)
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        }
    }

    /// Nonisolated on purpose: the block runs on the audio thread, not the main one.
    nonisolated private static func tap(_ mic: AVAudioInputNode, _ format: AVAudioFormat, _ kit: SpeechKit, level: @escaping @Sendable (Float) -> Void) {
        mic.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
            if let inputs = try? kit.converter.convert(buffer, at: nil) { inputs.forEach { kit.feed.yield($0) } }
            level(Recorder.level(buffer))
        }
    }

    private func closeMic() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    nonisolated static func level(_ b: AVAudioPCMBuffer) -> Float {
        guard let d = b.floatChannelData?[0], b.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(b.frameLength) { sum += d[i] * d[i] }
        let db = 20 * log10(max(sqrt(sum / Float(b.frameLength)), 1e-6))
        return max(0, min(1, (db + 52) / 40))
    }
}
