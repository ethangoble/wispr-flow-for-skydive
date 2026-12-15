import Carbon
import CoreGraphics

extension Modifier {
    var info: (CGKeyCode, CGEventFlags, Int) {
        switch self {
        case .control: return (59, .maskControl, controlKey)
        case .option: return (58, .maskAlternate, optionKey)
        case .command: return (55, .maskCommand, cmdKey)
        case .shift: return (56, .maskShift, shiftKey)
        case .fn: return (63, .maskSecondaryFn, 0)
        }
    }
}

func physicalMods() -> Mods {
    let flags = CGEventSource.flagsState(.hidSystemState)
    return Mods(Modifier.allCases.filter { flags.contains($0.info.1) })
}

extension Input {
    var stillHeld: Bool {
        switch self {
        case .chord(let mods, let key):
            return CGEventSource.keyState(.hidSystemState, key: CGKeyCode(key))
                && mods.isSubset(of: physicalMods())
        case .modifiers(let mods): return mods.isSubset(of: physicalMods())
        case .mouse: return true
        }
    }
}

struct Stroke {
    let code: CGKeyCode
    let down: Bool
    let flags: CGEventFlags
    let isModifier: Bool
}

func strokes(_ mods: Mods, enter: Bool = false) -> ([Stroke], [Stroke]) {
    var flags = CGEventFlags()
    var down = [Stroke]()
    var up = [Stroke]()
    for m in Modifier.allCases where mods.contains(m) {
        up.insert(Stroke(code: m.info.0, down: false, flags: flags, isModifier: true), at: 0)
        flags.insert(m.info.1)
        down.append(Stroke(code: m.info.0, down: true, flags: flags, isModifier: true))
    }
    if enter {
        down.append(Stroke(code: 36, down: true, flags: flags, isModifier: false))
        up.insert(Stroke(code: 36, down: false, flags: flags, isModifier: false), at: 0)
    }
    return (down, up)
}
let eventTag: UInt32 = 0x534b_5957
struct Output {
    private let start: [CGEvent], end: [CGEvent], send: [CGEvent]

    func beginHold() { post(start) }
    func endHold() { post(end) }
    func submit(to pid: pid_t) { post(send, to: pid) }

    private func post(_ events: [CGEvent], to pid: pid_t? = nil) {
        for event in events {
            event.timestamp = DispatchTime.now().uptimeNanoseconds
            if let pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) }
        }
    }

    init(_ config: Config) throws {
        guard let source = CGEventSource(stateID: .privateState) else {
            throw Failure("No private event source.")
        }
        func events(_ steps: [Stroke]) throws -> [CGEvent] {
            try steps.map { s in
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: s.code, keyDown: s.down)
                else { throw Failure("Could not prepare all output events.") }
                if s.isModifier { event.type = .flagsChanged }
                event.flags = s.flags
                event.setIntegerValueField(.eventSourceUserData, value: Int64(eventTag))
                return event
            }
        }
        let hold = strokes(config.output)
        start = try events(hold.0)
        end = try events(hold.1)
        if let key = config.sendKey {
            let mods: Mods = key == .enter ? [] : key == .controlEnter ? [.control] : [.command]
            let submission = strokes(mods, enter: true)
            send = try events(submission.0 + submission.1)
        } else {
            send = []
        }
    }
}
