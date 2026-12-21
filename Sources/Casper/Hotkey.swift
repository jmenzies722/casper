import AppKit
import CasperCore

/// Watches Fn, Shift and Escape through one event tap on its own thread,
/// so a busy UI can never delay the keyboard.
final class Hotkey: @unchecked Sendable {
    enum Event: Sendable { case start, lock, stop, cancel, review, escape }

    private let lock = NSLock()
    private var machine = FnMachine()
    private var swallowEscape = false
    private var touched = true
    private var tap: CFMachPort?
    private let emit: @Sendable (Event) -> Void

    init(emit: @escaping @Sendable (Event) -> Void) { self.emit = emit }

    var isRunning: Bool { lock.withLock { tap != nil } }

    /// Needs Accessibility. Returns false until it is granted.
    func start() -> Bool {
        if isRunning { return true }
        let mask: CGEventMask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.leftMouseDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, info in
            let me = Unmanaged<Hotkey>.fromOpaque(info!).takeUnretainedValue()
            return me.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        lock.withLock { tap = port }
        let thread = Thread {
            let source = CFMachPortCreateRunLoopSource(nil, port, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "casper.hotkey"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func setSwallowEscape(_ on: Bool) { lock.withLock { swallowEscape = on } }
    /// Whether you typed or clicked since the last paste. If so, the cursor may have moved and edits are unsafe.
    var isUntouched: Bool { lock.withLock { !touched } }
    func markPasted() { lock.withLock { touched = false } }
    func reset() { lock.withLock { machine.reset() } }
    func forceLock() { lock.withLock { machine.forceLock() } }

    /// True means the event is ours and the focused app must not see it.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = lock.withLock({ tap }) { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == Inserter.marker { return false }
        if type == .leftMouseDown { lock.withLock { touched = true }; return false }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        let now = ProcessInfo.processInfo.systemUptime
        if type == .flagsChanged {
            if key == 63 {
                let down = event.flags.contains(.maskSecondaryFn)
                let action = lock.withLock { down ? machine.fnDown(now) : machine.fnUp(now) }
                send(action)
                if !down {
                    DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + FnMachine.doubleTapGap + 0.01) { [weak self] in
                        guard let self else { return }
                        send(lock.withLock { self.machine.tick(ProcessInfo.processInfo.systemUptime) })
                    }
                }
            } else if (key == 56 || key == 60), event.flags.contains(.maskShift), lock.withLock({ machine.isActive }) {
                emit(.review)
            }
            return false
        }
        // Escape must not reach the terminal: in Claude Code it would interrupt the agent.
        if key == 53, lock.withLock({ swallowEscape }) {
            lock.withLock { machine.reset() }
            emit(.escape)
            return true
        }
        send(lock.withLock { touched = true; return machine.otherKey() })
        return false
    }

    private func send(_ a: FnMachine.Action) {
        switch a {
        case .none: break
        case .start: emit(.start)
        case .lock: emit(.lock)
        case .stop: emit(.stop)
        case .cancel: emit(.cancel)
        }
    }
}
