import AppKit
import CoreGraphics

// Record only a complete press and release. A button already down at startup
// belongs to the previous application and its release must pass through.
struct ButtonPress {
    private var held: Int?
    private(set) var result: Int?

    mutating func consume(_ button: Int, down: Bool) -> Bool {
        guard result == nil, (2...9).contains(button) else { return false }
        if down && held == nil { held = button }
        guard button == held else { return false }
        if !down { result = button }
        return true
    }
}

final class ButtonRecorder {
    private var press = ButtonPress()
    private var interrupted = false

    func record() throws -> String {
        guard running(flowID).isEmpty else {
            throw Failure("Quit Wispr Flow from its menu bar icon first.")
        }
        guard let terminal = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            throw Failure("Keep Terminal in front while recording the button.")
        }
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mouseMask,
                callback: { _, type, event, context in
                    let recorder = Unmanaged<ButtonRecorder>.fromOpaque(context!).takeUnretainedValue()
                    guard type == .otherMouseDown || type == .otherMouseUp else {
                        recorder.interrupted = true
                        return Unmanaged.passUnretained(event)
                    }
                    let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
                    let consumed = recorder.press.consume(button, down: type == .otherMouseDown)
                    return consumed ? nil : Unmanaged.passUnretained(event)
                }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        else {
            throw Failure(
                "Can't read side buttons. Check Terminal's Accessibility and Input Monitoring permissions.")
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
        defer {
            CFMachPortInvalidate(tap)
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .defaultMode)
        }

        print("Now press and release the spare mouse button you want for Skydive.")
        print("Leave your usual Wispr button alone. No need to press Return.")
        let deadline = now() + 30
        while now() < deadline && !interrupted {
            CFRunLoopRunInMode(.defaultMode, 0.15, true)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == terminal,
                running(flowID).isEmpty
            else {
                throw Failure("Recording cancelled. Keep Terminal in front and Wispr Flow closed.")
            }
            if let button = press.result { return "mouse\(button)" }
        }
        throw Failure("No complete button press detected. Run setup again with a free side button.")
    }
}
