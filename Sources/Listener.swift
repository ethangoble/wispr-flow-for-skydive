import AppKit
import Carbon

final class Listener {
    private let config: Config
    let output: Output?
    private let worker = DispatchQueue(label: "skydive.ax")
    private(set) var gate = Gate()
    private var lockFD: Int32 = -1
    private var tap: CFMachPort?
    private var hotkeys = [EventHotKeyRef]()
    private var signals = [DispatchSourceSignal]()
    private var captured = Set<Int>()
    private var target: Target?
    private var baseline: Int?
    private var monitoring = false
    private var started = 0.0
    private var checking = false
    private(set) var stopped = false
    private var handler: EventHandlerRef?
    private var watchdog: Timer?
    private let allowFocus: Bool
    private var modifierActive: Action?

    init(_ config: Config, dry: Bool, allowFocus: Bool) throws {
        self.allowFocus = allowFocus
        self.config = config
        self.output = dry ? nil : try Output(config)
    }

    func handle(_ action: Action, down: Bool) {
        guard !stopped else { return }
        if down && monitoring {
            print("Waiting for Wispr. Check the draft before using another shortcut.")
            return
        }
        perform(down ? gate.down(action, now: now()) : gate.up(action, now: now()))
    }

    private func cancel(_ reason: String) {
        print(reason)
        perform(gate.cancel(now: now()))
    }

    // Keep Accessibility calls off the input loop. A release invalidates its pending check.
    private func checkFocus(for action: Action, token: Int) {
        guard let input = config.input(for: action) else { return }
        let origin = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let timeout = action.hold ? 1.6 : 0.55
        let deadline = now() + timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [self] in
            if gate.pending?.id == token { cancel("Focus check timed out.") }
        }
        worker.asyncAfter(deadline: .now() + input.delay(for: action)) { [self] in
            func current() -> Bool {
                DispatchQueue.main.sync {
                    gate.pending?.id == token && !stopped && now() < deadline
                }
            }
            guard current() else { return }
            do {
                if action.hold && output != nil && running(flowID).isEmpty {
                    throw Failure("Open Wispr Flow before dictating.")
                }
                let candidate = try Target.discover(deadline: deadline)
                guard current() else { return }
                if action == .send && candidate.pid != origin {
                    throw Failure("Skydive must be frontmost when you press Send.")
                }
                if action.hold && allowFocus {
                    guard
                        candidate.front
                            || NSWorkspace.shared.frontmostApplication?.processIdentifier == origin
                    else {
                        throw Failure("App switched during discovery.")
                    }
                    try candidate.focus(until: deadline, active: current)
                }
                let initial = action.hold && output != nil ? candidate.length : nil
                guard current(), candidate.verified() else {
                    throw Failure("The Skydive composer does not have focus.")
                }
                DispatchQueue.main.async { [self] in
                    guard gate.pending?.id == token else { return }
                    guard candidate.front, now() < deadline,
                        !action.hold
                            || (input.stillHeld && physicalMods() == input.mods
                                && (output == nil || !running(flowID).isEmpty))
                    else {
                        cancel("Focus, shortcut or app changed before dispatch.")
                        return
                    }
                    baseline = initial
                    target = candidate
                    perform(gate.focused(token))
                }
            } catch {
                DispatchQueue.main.async { [self] in
                    if gate.pending?.id == token { cancel(String(describing: error)) }
                }
            }
        }
    }

    private func perform(_ effect: Effect?) {
        guard let effect else { return }
        switch effect {
        case .check(let token, let action):
            checkFocus(for: action, token: token)
        case .start:
            started = now()
            let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.watch() }
            timer.tolerance = 0.025
            timer.fireDate = Date(timeIntervalSinceNow: timer.timeInterval)
            watchdog = timer
            RunLoop.main.add(timer, forMode: .common)
            print(output == nil ? "Preview: would start Wispr." : "Posting Wispr hold.")
            output?.beginHold()
        case .stop:
            output?.endHold()
            watchdog?.invalidate()
            watchdog = nil
            print(
                output == nil
                    ? "Preview complete. No keys sent." : "Released. Checking the same composer…")
            if output != nil, let t = target, !stopped {
                monitoring = true
                observe(t, before: baseline, until: now() + 6)
            }
            target = nil
        case .submit:
            if let t = target, t.front {
                print(output == nil ? "Preview: would submit." : "Posting to Skydive.")
                output?.submit(to: t.pid)
            }
            target = nil
        }
    }

    private func observe(_ t: Target, before: Int?, until end: Double) {
        worker.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, DispatchQueue.main.sync(execute: { !self.stopped }) else { return }
            let focused = t.stillFocused()
            let result = Delivery.check(
                before: before, after: focused ? t.length : nil,
                focused: focused, expired: now() >= end)
            DispatchQueue.main.async {
                guard !self.stopped else { return }
                if let result {
                    self.monitoring = false
                    print(result.rawValue)
                } else {
                    self.observe(t, before: before, until: end)
                }
            }
        }
    }

    private func watch() {
        guard gate.recording, let t = target else { return }
        if let input = config.input(for: .dictate), !input.stillHeld {
            handle(.dictate, down: false)
            return
        }
        if !t.front || now() - started > 120 || (output != nil && running(flowID).isEmpty) {
            cancel("Focus lost, Wispr exited or hold timed out.")
            return
        }
        if checking { return }
        checking = true
        let stamp = started
        worker.async { [self] in
            let valid = t.stillFocused()
            DispatchQueue.main.async { [self] in
                checking = false
                if gate.recording && stamp == started && !valid { cancel("Composer focus lost.") }
            }
        }
    }

    func shutdown() {
        guard !stopped else { return }
        stopped = true
        cancel("Stopping.")
        if let tap { CFMachPortInvalidate(tap) }
        hotkeys.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
        signals.forEach { $0.cancel() }
        if lockFD >= 0 { close(lockFD) }
    }

    private func event(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            print("Input tap disabled. Restart after checking access.")
            shutdown()
            exit(1)
        }
        guard event.getIntegerValueField(.eventSourceUserData) != Int64(eventTag) else { return false }
        if type == .flagsChanged {
            let mods = physicalMods()
            let next = config.bindings[.modifiers(mods)]
            if next != modifierActive {
                if let old = modifierActive { handle(old, down: false) }
                modifierActive = next
                if let action = next { handle(action, down: true) }
            }
            return false
        }
        let n = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        guard let action = config.bindings[.mouse(n)] else { return false }
        if type == .otherMouseDown {
            if captured.contains(n) { return true }
            guard physicalMods().isEmpty else { return false }
            captured.insert(n)
            handle(action, down: true)
        } else if type == .otherMouseUp {
            guard captured.remove(n) != nil else { return false }
            handle(action, down: false)
        }
        return true
    }

    private func acquireLease() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(
            "skydive-wispr.listener.lock"
        ).path
        lockFD = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else {
            throw Failure("Could not reserve the listener. Stop any other Skydive Wispr instance.")
        }
    }

    func install() throws {
        try acquireLease()
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        try installEventTap(ctx)
        if config.needsHotkeys { try installHotkeys(ctx) }
        installSignalHandlers()
        print(output == nil ? "Preview active. No keys will be sent." : "Listening for shortcuts.")
    }

    private func installEventTap(_ ctx: UnsafeMutableRawPointer) throws {
        var mask: CGEventMask = 0
        for input in config.bindings.keys {
            switch input {
            case .mouse: mask |= mouseMask
            case .modifiers: mask |= 1 << CGEventType.flagsChanged.rawValue
            case .chord: break
            }
        }
        if mask != 0 {
            guard
                let port = CGEvent.tapCreate(
                    tap: .cgSessionEventTap, place: .headInsertEventTap,
                    options: mask & mouseMask == 0 ? .listenOnly : .defaultTap, eventsOfInterest: mask,
                    callback: { _, type, event, ptr in
                        let listener = Unmanaged<Listener>.fromOpaque(ptr!).takeUnretainedValue()
                        return listener.event(type, event) ? nil : Unmanaged.passUnretained(event)
                    }, userInfo: ctx)
            else { throw Failure("Input tap unavailable. Check Accessibility and Input Monitoring.") }
            tap = port
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        }
    }

    private func installHotkeys(_ ctx: UnsafeMutableRawPointer) throws {
        for (index, action) in Action.allCases.enumerated() {
            guard case .chord(let mods, let key)? = config.input(for: action) else { continue }
            let flags = mods.reduce(UInt32(0)) { $0 | UInt32($1.info.2) }
            var ref: EventHotKeyRef?
            guard
                RegisterEventHotKey(
                    key, flags, EventHotKeyID(signature: eventTag, id: UInt32(index)),
                    GetApplicationEventTarget(), 0, &ref) == noErr, let ref
            else {
                throw Failure("Shortcut for \(action.rawValue) unavailable. Choose an unused chord.")
            }
            hotkeys.append(ref)
        }

        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, ev, ptr in
                var id = EventHotKeyID()
                guard
                    GetEventParameter(
                        ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                    id.signature == eventTag, Int(id.id) < Action.allCases.count
                else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<Listener>.fromOpaque(ptr!).takeUnretainedValue()
                owner.handle(Action.allCases[Int(id.id)], down: GetEventKind(ev) == kEventHotKeyPressed)
                return noErr
            }, 2, &specs, ctx, &handler)
        guard status == noErr else { throw Failure("Cannot register hotkey handler.") }
    }

    private func installSignalHandlers() {
        for sig in [SIGINT, SIGTERM, SIGHUP, SIGQUIT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                self?.shutdown()
                exit(0)
            }
            signals.append(source)
            source.resume()
        }
    }
}

let mouseMask: CGEventMask =
    (1 << CGEventType.otherMouseDown.rawValue) | (1 << CGEventType.otherMouseUp.rawValue)
func buttons() throws {
    guard CGPreflightListenEventAccess() else {
        throw Failure("Input Monitoring unavailable. No listener started.")
    }
    guard
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mouseMask,
            callback: { _, type, e, _ in
                if type == .otherMouseDown || type == .otherMouseUp {
                    print(
                        "Mouse \(e.getIntegerValueField(.mouseEventButtonNumber) + 1) \(type == .otherMouseDown ? "down" : "up")"
                    )
                }
                return Unmanaged.passUnretained(e)
            }, userInfo: nil)
    else { throw Failure("Passive mouse tap unavailable.") }
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    print("Listening passively for auxiliary buttons for 15 seconds. Native actions still run.")
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 15))
    CFMachPortInvalidate(tap)
}
