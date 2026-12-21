/// Turns raw key events into dictation actions. Pure, so timing is testable.
///
/// Hold Fn to talk. Tap Fn twice to go hands-free, then tap once to stop.
/// Fn plus another key (Fn+Delete, Fn+Up) is a normal shortcut, so it cancels.
public struct FnMachine: Sendable {
    public enum Action: Equatable, Sendable { case none, start, lock, stop, cancel }
    public enum State: Equatable, Sendable {
        case idle, holding(since: Double), tapped(at: Double), locked, swallowUp
    }
    public private(set) var state: State = .idle
    public static let tapLimit = 0.28     // shorter than this is a tap, not a hold
    public static let doubleTapGap = 0.35

    public init() {}

    public var isActive: Bool {
        switch state { case .holding, .tapped, .locked: true; default: false }
    }

    public mutating func fnDown(_ t: Double) -> Action {
        switch state {
        case .idle, .swallowUp: state = .holding(since: t); return .start
        case .tapped: state = .locked; return .lock
        case .locked: state = .swallowUp; return .stop
        case .holding: return .none
        }
    }

    public mutating func fnUp(_ t: Double) -> Action {
        switch state {
        case .holding(let since):
            if t - since < Self.tapLimit { state = .tapped(at: t); return .none }
            state = .idle; return .stop
        case .swallowUp: state = .idle; return .none
        default: return .none
        }
    }

    /// Call after `doubleTapGap`: a lone tap means nothing, so drop it.
    public mutating func tick(_ t: Double) -> Action {
        if case .tapped(let at) = state, t - at >= Self.doubleTapGap { state = .idle; return .cancel }
        return .none
    }

    public mutating func otherKey() -> Action {
        switch state {
        case .holding, .tapped: state = .idle; return .cancel
        default: return .none
        }
    }

    /// Escape, the pill's close button, or an error.
    public mutating func reset() { state = .idle }

    /// Hands-free session started from the pill or menu instead of the keyboard.
    public mutating func forceLock() { state = .locked }
}
