import Foundation

var checks = 0
func check(_ value: Bool, _ name: String) {
    if !value { fatalError(name) }
    checks += 1
}
func parse(
    _ trigger: String, _ send: String = "off", _ output: String = "control+option", _ submit: String = "enter"
) -> Config? {
    try? Config("dictate=\(trigger)\nsend=\(send)\nwispr=\(output)\nsubmit=\(submit)")
}

var button = ButtonPress()
check(!button.consume(3, down: false), "ignore an unmatched release")
check(!button.consume(0, down: true) && !button.consume(1, down: true), "leave primary clicks alone")
check(button.consume(3, down: true) && button.result == nil, "wait for release")
check(!button.consume(4, down: false), "unrelated release")
check(button.consume(3, down: false) && button.result == 3, "complete Mouse 4 press")
check(!button.consume(4, down: true), "stop after one button")
check(Config.display("mouse3") == "Mouse 4" && Config.display("mouse4") == "Mouse 5", "display numbering")
let side = parse("mouse3", "off", "fn")!
check(side.bindings[.mouse(4)] == nil && side.bindings[.mouse(3)] == .dictate, "Mouse 5 stays free")
check(!side.needsHotkeys && parse("f18")!.needsHotkeys, "only use AppKit for registered chords")

let example = try Config(String(contentsOfFile: "example.conf", encoding: .utf8))
check(
    example.bindings == [.chord([.command, .shift], 25): .dictate], "only the dedicated shortcut by default")
check(example.output == [.control, .option], "PTT output")
check(example.sendKey == nil, "no send events by default")
check(parse("mouse4", "mouse3")?.bindings[.mouse(4)] == .dictate, "mouse")
check(parse("mouse3", "mouse4", "fn", "command+enter")?.bindings[.mouse(4)] == .send, "swap")
check(parse("fn")?.bindings[.modifiers([.fn])] == .dictate, "Fn")
check(parse("option+control", "off", "fn")?.output == [.fn], "modifier hold")
check(parse("f18", "command+j")?.bindings[.chord([], 79)] == .dictate, "function key")
check(parse("control+option+d", "command+shift+a", "fn", "control+enter")?.sendKey == .controlEnter, "chords")
for bad in [
    "mouse0", "mouse1", "mouse10", "fn+q", "control", "control+control", "command+foo", "shift+a", "a",
    "control+option", "off", "", "mouse4\nexec=sh", "command++shift+a", "fn+command",
] {
    check(parse(bad) == nil, "reject \(bad)")
}
check(parse("mouse3", "mouse3") == nil, "duplicate")
check(parse("command+shift", "shift+command+9") == nil, "modifier prefix")
check(parse("mouse4", "fn") == nil, "no modifier send")
check(parse("mouse4", "off", "mouse3") == nil, "no pointer output")
check(parse("mouse4", "off", "fn", "command+w") == nil, "unsafe send")
check(parse("mouse4\ndictate=mouse3") == nil, "duplicate key")
check((try? Config("dictate=mouse3")) == nil, "missing bindings")
func trusted(
    _ id: String, _ label: String = "", _ role: String = "AXTextArea", _ enabled: Bool = true,
    _ writable: Bool = true, _ focusable: Bool = true
) -> Bool {
    Field(
        role: role, identifier: id, label: label, placeholder: "", enabled: enabled, writable: writable,
        focusable: focusable
    ).trusted
}
check(trusted("chat.composer"), "semantic id")
check(trusted("", "Ask anything…"), "placeholder label")
check(!trusted("", ""), "unlabelled")
check(!trusted("composer", "", "AXButton"), "wrong role")
check(!trusted("composer", "", "AXTextArea", false), "disabled")
check(!trusted("composer", "", "AXTextArea", true, false), "readonly")
check(!trusted("composer", "", "AXTextArea", true, true, false), "focus refused")
for bad in ["settings", "Onboarding", "Practice", "welcome", "search", "password", "Setup", "Preferences"] {
    check(!trusted(bad, "Message ChatGPT"), "exclude \(bad)")
}
var gate = Gate()
check(gate.down(.dictate, now: 1) == .check(1, .dictate), "down only checks")
check(gate.up(.dictate, now: 1.01) == nil, "tap")
check(gate.down(.dictate, now: 2) == .check(2, .dictate), "next")
check(gate.focused(1) == nil, "stale focus")
check(gate.focused(2) == .start, "start")
check(gate.down(.dictate, now: 2.4) == nil, "repeat")
check(gate.down(.send, now: 2.5) == nil, "no Enter while held")
check(gate.up(.send, now: 2.6) == nil && gate.recording, "unrelated up")
check(gate.up(.dictate, now: 3) == .stop, "release")
check(gate.up(.dictate, now: 3.1) == nil, "duplicate up")
check(gate.down(.send, now: 3.3) == nil, "paste grace")
_ = gate.up(.send, now: 3.4)
check(gate.down(.send, now: 4) == .check(3, .send), "submit needs verification")
_ = gate.up(.send, now: 4.01)
check(gate.cancel(now: 4.02) == nil && gate.focused(3) == nil, "wrong composer")
_ = gate.down(.send, now: 5)
_ = gate.up(.send, now: 5.1)
check(gate.focused(4) == .submit, "click submit once")
check(gate.focused(4) == nil, "duplicate result")
_ = gate.down(.dictate, now: 6)
_ = gate.cancel(now: 6.1)
check(gate.focused(5) == nil, "timeout before focus")
_ = gate.up(.dictate, now: 6.2)
_ = gate.down(.dictate, now: 7)
_ = gate.focused(6)
check(gate.cancel(now: 7.1) == .stop, "timeout or shutdown")
check(gate.cancel(now: 7.2) == nil && gate.up(.dictate, now: 7.3) == nil, "no second release")
for mods: Mods in [[.control, .option], [.fn], [.command, .shift, .control], []] {
    for enter in [true, false] {
        let (down, up) = strokes(mods, enter: enter)
        check(down.map(\.code) == up.reversed().map(\.code), "reverse release")
        check(down.allSatisfy(\.down) && up.allSatisfy { !$0.down }, "balanced edges")
        check(up.last?.flags.isEmpty ?? true, "clear synthetic flags")
        check(down.filter { $0.code == 36 }.count == (enter ? 1 : 0), "Enter only on send")
    }
}
check(Delivery.check(before: 4, after: 6, focused: true, expired: false) == .changed, "same field length")
check(Delivery.check(before: 4, after: 6, focused: false, expired: false) == .lost, "lost focus")
check(Delivery.check(before: 4, after: 4, focused: true, expired: false) == nil, "wait")
check(Delivery.check(before: 4, after: 4, focused: true, expired: true) == .unknown, "same length")
check(Delivery.check(before: nil, after: 6, focused: true, expired: false) == .unknown, "no count")
let mock = try Listener(example, dry: true, allowFocus: false)
mock.handle(.dictate, down: true)
mock.handle(.dictate, down: false)
mock.shutdown()
check(
    mock.stopped && !mock.gate.recording && mock.gate.pending == nil && mock.output == nil, "preview teardown"
)
print("\(checks) checks passed. No system input sent.")
