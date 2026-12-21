public enum Tone: String, CaseIterable, Sendable, Codable {
    case natural = "Natural", professional = "Professional", friendly = "Friendly", concise = "Concise"
}

public enum Format: String, CaseIterable, Sendable, Codable {
    case auto = "Auto", prompt = "Prompt", paragraph = "Paragraph", email = "Email", chat = "Chat", bullets = "Bullets"
}

/// What Casper knows about the app you are typing into: its name and kind. Nothing else is read.
public struct AppProfile: Equatable, Sendable {
    public var name: String
    public var isTerminal: Bool
    public var format: Format

    public init(name: String, isTerminal: Bool = false, format: Format = .paragraph) {
        self.name = name; self.isTerminal = isTerminal; self.format = format
    }

    static let terminals: Set<String> = [
        "com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "com.shualabs.sable",
    ]
    static let agents = [
        "com.anthropic.claude", "com.microsoft.VSCode", "com.todesktop.", "com.exafunction.windsurf",
        "dev.zed.", "com.jetbrains.", "com.apple.dt.Xcode", "com.openai.", "dev.kiro.",
    ]
    static let mail: Set<String> = ["com.apple.mail", "com.microsoft.Outlook", "com.superhuman.electron", "com.readdle.SparkDesktop"]
    static let chat: Set<String> = [
        "com.tinyspeck.slackmacgap", "com.apple.MobileSMS", "com.hnc.Discord", "com.microsoft.teams2",
        "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram",
    ]

    public static func detect(bundleID: String?, name: String?) -> AppProfile {
        let id = bundleID ?? "", n = name ?? "this app"
        if terminals.contains(id) { return .init(name: n, isTerminal: true, format: .prompt) }
        if agents.contains(where: { id.hasPrefix($0) }) { return .init(name: n, format: .prompt) }
        if mail.contains(id) { return .init(name: n, format: .email) }
        if chat.contains(id) { return .init(name: n, format: .chat) }
        return .init(name: n)
    }
}
