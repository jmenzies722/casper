import AppKit
import ServiceManagement

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--check"), args.count > i + 1 {
    // Runs an audio file through the real transcribe and polish path. No mic, no permissions.
    Task { await SelfCheck.run(files: Array(args[(i + 1)...])); exit(0) }
    dispatchMain()
} else if let i = args.firstIndex(of: "--login") {
    // Same switch as Settings: --login on, --login off, or --login to see it.
    do {
        if args.last == "on" { try SMAppService.mainApp.register() }
        if args.last == "off", args.count > i + 1 { try SMAppService.mainApp.unregister() }
    } catch { print("failed:", error.localizedDescription) }
    let state = switch SMAppService.mainApp.status { case .enabled: "on"; case .requiresApproval: "needs approval in System Settings"; case .notRegistered: "off"; default: "not found" }
    print("open at login:", state)
    exit(0)
} else if args.contains("--prompt-check") {
    Task { @MainActor in await PromptCheck.run(); exit(0) }
    RunLoop.main.run()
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
