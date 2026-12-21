import AVFoundation

/// Short cues so you can dictate without watching the pill. Loaded up front so they play at once.
@MainActor final class Sounds {
    enum Cue: String, CaseIterable { case start, lock, stop, done, cancel, error }
    private var players: [Cue: AVAudioPlayer] = [:]
    var volume: Double = 0.5

    init() {
        for cue in Cue.allCases {
            guard let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav", subdirectory: "Sounds") else { continue }
            let p = try? AVAudioPlayer(contentsOf: url)
            p?.prepareToPlay()
            players[cue] = p
        }
    }

    var isLoaded: Bool { players.count == Cue.allCases.count }

    func play(_ cue: Cue) {
        guard volume > 0, let p = players[cue] else { return }
        p.volume = Float(volume); p.currentTime = 0; p.play()
    }
}
