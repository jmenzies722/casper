import AppKit

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--check"), args.count > i + 1 {
    // Runs an audio file through the real transcribe and polish path. No mic, no permissions.
    Task { await SelfCheck.run(files: Array(args[(i + 1)...])); exit(0) }
    dispatchMain()
} else if args.contains("--edit-check") {
    Task { @MainActor in await EditCheck.run(); exit(0) }
    RunLoop.main.run()
} else if args.contains("--paste-check") {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in await PasteCheck.run(); exit(0) }
        app.run()
    }
} else if let i = args.firstIndex(of: "--rehearse"), args.count > i + 1 {
    // Speaks the files through the whole app flow at real speed and times it. Pastes nothing.
    Task { @MainActor in await Rehearsal.run(files: Array(args[(i + 1)...])); exit(0) }
    RunLoop.main.run()
} else if let i = args.firstIndex(of: "--snapshot"), args.count > i + 1 {
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        Snapshot.run(into: args[i + 1])
    }
    exit(0)
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
