import Foundation

struct Failure: Error, CustomStringConvertible {
    let description: String

    init(_ why: String) { description = why }
}

enum Action: String, CaseIterable {
    case dictate, send
    var hold: Bool { self == .dictate }
}

enum Modifier: String, CaseIterable, Hashable {
    case control, option, command, shift, fn
}

typealias Mods = Set<Modifier>
enum Input: Hashable {
    case mouse(Int)
    case modifiers(Mods)
    case chord(Mods, UInt32)

    static let codes: [String: UInt32] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
        "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31,
        "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "space": 49,
    ]
    var mods: Mods {
        switch self {
        case .mouse: return []
        case .modifiers(let m), .chord(let m, _): return m
        }
    }

    func delay(for action: Action) -> Double {
        if case .modifiers = self { return 0.28 }
        return action.hold ? 0.10 : 0
    }

    static func parse(_ value: String) throws -> Input {
        if let button = (2...9).first(where: { value == "mouse\($0)" }) {
            return .mouse(button)
        }
        var tokens = value.components(separatedBy: "+")
        let functionKeys: [String: UInt32] = [
            "f13": 105, "f14": 107, "f15": 113, "f16": 106, "f17": 64, "f18": 79, "f19": 80,
        ]
        if let code = functionKeys[value] { return .chord([], code) }
        let key = codes[tokens.last ?? ""]
        if key != nil { tokens.removeLast() }
        let mods = Mods(tokens.compactMap(Modifier.init(rawValue:)))
        guard mods.count == tokens.count, !mods.isEmpty, mods.count <= 3 else {
            throw Failure("Expected mouse2…mouse9, modifiers or a modified key.")
        }
        if let key {
            guard !mods.contains(.fn), mods != [.shift] else {
                throw Failure("Chords need Control, Option or Command and cannot include Fn.")
            }
            return .chord(mods, key)
        }
        guard mods == [.fn] || (mods.count >= 2 && !mods.contains(.fn)) else {
            throw Failure("Use Fn alone or two to three modifiers.")
        }
        return .modifiers(mods)
    }
}

enum SendKey: String {
    case enter
    case commandEnter = "command+enter"
    case controlEnter = "control+enter"
}

struct Config {
    let bindings: [Input: Action]
    let output: Mods
    let sendKey: SendKey?
    let trigger: String
    let wispr: String
    let send: String
    func input(for action: Action) -> Input? {
        bindings.first { $0.value == action }?.key
    }

    var needsHotkeys: Bool {
        bindings.keys.contains {
            if case .chord = $0 { return true }
            return false
        }
    }

    static func display(_ shortcut: String) -> String {
        guard case .mouse(let code)? = try? Input.parse(shortcut) else { return shortcut }
        return "Mouse \(code + 1)"
    }

    var summary: String {
        "Skydive: \(Self.display(trigger))   Wispr keyboard shortcut: \(wispr)   Send: \(Self.display(send))"
    }

    static func edit(_ original: String, trigger: String, wispr: String) throws -> String {
        let replacements = ["dictate": trigger, "wispr": wispr]
        guard replacements.values.allSatisfy({ !$0.contains(where: \.isNewline) }) else {
            throw Failure("Enter one shortcut per line.")
        }
        return original.components(separatedBy: "\n").map { line in
            let key = line.prefix(while: { $0 != "=" }).trimmingCharacters(in: .whitespaces)
            guard let value = replacements[key], !value.isEmpty else { return line }
            return "\(key) = \(value)"
        }.joined(separator: "\n")
    }

    init(_ text: String) throws {
        var values = [String: String]()
        let expected = Set(Action.allCases.map(\.rawValue) + ["wispr", "submit"])
        for (n, line) in text.components(separatedBy: .newlines).enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let pair = trimmed.components(separatedBy: "=").map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, expected.contains(pair[0]), values[pair[0]] == nil else {
                throw Failure("Unknown, duplicate or malformed setting on line \(n+1).")
            }
            values[pair[0]] = pair[1]
        }
        guard let trigger = values["dictate"], let wispr = values["wispr"],
            let send = values["send"], let key = values["submit"]
        else {
            throw Failure("Include dictate, send, wispr and submit exactly once.")
        }
        guard case .modifiers(let out) = try Input.parse(wispr) else {
            throw Failure("Use a modifier-only Wispr shortcut.")
        }
        guard let submit = SendKey(rawValue: key) else {
            throw Failure("Use enter, command+enter or control+enter for submit.")
        }
        let hold = try Input.parse(trigger)
        var map: [Input: Action] = [hold: .dictate]
        if send != "off" {
            let input = try Input.parse(send)
            guard input != hold else { throw Failure("Use separate shortcuts for dictation and send.") }
            if case .modifiers = input { throw Failure("Send requires a button or a key combination.") }
            if case .modifiers(let mods) = hold, mods.isSubset(of: input.mods) {
                throw Failure("The send shortcut includes the dictation trigger.")
            }
            map[input] = .send
        }
        guard map.keys.allSatisfy({ $0.mods.isDisjoint(with: out) }) else {
            throw Failure("Choose different modifiers for the trigger and Wispr shortcut.")
        }
        self.trigger = trigger
        self.wispr = wispr
        self.send = send
        bindings = map
        output = out
        sendKey = send == "off" ? nil : submit
    }
}

struct Field {
    let role: String, identifier: String, label: String, placeholder: String
    let enabled: Bool, writable: Bool, focusable: Bool
    // Exact accessibility metadata only. Never use field contents, bounds or position.
    var trusted: Bool {
        guard ["AXTextArea", "AXTextField"].contains(role), enabled, writable, focusable else { return false }
        let ids = [
            "composer", "chatcomposer", "messagecomposer", "promptcomposer", "composerinput",
            "composertextfield", "composertextview", "skydivecomposer", "chatinput", "chatinputtextfield",
        ]
        let labels = [
            "message chatgpt", "ask chatgpt", "ask anything", "message skydive",
            "ask skydive", "chat composer", "message composer", "chat input", "prompt composer",
        ]
        let name = identifier.lowercased().filter { !"._- ".contains($0) }
        let metadata = [identifier, label, placeholder].joined(separator: " ")
        guard !unsafeContext(metadata) else { return false }
        return ids.contains(name)
            || [label, placeholder].contains {
                labels.contains($0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .…")))
            }
    }
}

func unsafeContext(_ value: String) -> Bool {
    let text = value.lowercased()
    return [
        "settings", "preferences", "onboarding", "practice", "welcome", "search", "password", "sign in",
        "login", "tutorial", "setup",
    ].contains { text.contains($0) }
}

// Serialized on the main run loop. Each async result is tied to one physical press.
enum Effect: Equatable {
    case check(Int, Action)
    case start, stop, submit
}

struct Gate {
    private var held = Set<Action>()
    private(set) var pending: (id: Int, action: Action)?
    private(set) var recording = false
    private var sequence = 0
    private var cooldownUntil = 0.0

    mutating func down(_ action: Action, now: Double) -> Effect? {
        guard held.insert(action).inserted, held.count == 1, pending == nil, now >= cooldownUntil
        else { return nil }
        sequence += 1
        pending = (sequence, action)
        return .check(sequence, action)
    }

    mutating func up(_ action: Action, now: Double) -> Effect? {
        held.remove(action)
        guard action.hold else { return nil }
        if pending?.action == action { pending = nil }
        return release(now)
    }

    mutating func focused(_ id: Int) -> Effect? {
        guard let job = pending, job.id == id else { return nil }
        pending = nil
        switch job.action {
        case .dictate:
            guard held.contains(job.action) else { return nil }
            recording = true
            return .start
        case .send: return .submit
        }
    }

    mutating func cancel(now: Double) -> Effect? {
        pending = nil
        return release(now)
    }

    private mutating func release(_ now: Double) -> Effect? {
        guard recording else { return nil }
        recording = false
        cooldownUntil = now + 0.8
        return .stop
    }
}

enum Delivery: String {
    case lost = "Focus changed. Wispr may paste elsewhere. Delivery unknown."
    case changed = "The same composer changed length after release. Check the draft."
    case unknown = "No confirmed composer change. Check the draft or Wispr History."
    static func check(before: Int?, after: Int?, focused: Bool, expired: Bool) -> Delivery? {
        guard focused else { return .lost }
        guard let a = before, let b = after else { return .unknown }
        if a != b { return .changed }
        return expired ? .unknown : nil
    }
}
