import AppKit
import ApplicationServices

let configPath = "local.conf"
let files = FileManager.default

func readFile(_ path: String) throws -> String {
    try String(contentsOfFile: path, encoding: .utf8)
}

func prompt(_ question: String) -> String {
    print(question, terminator: " ")
    guard let line = readLine() else { exit(0) }
    return line.trimmingCharacters(in: .whitespaces)
}

func confirm(_ question: String) -> Bool {
    ["y", "yes"].contains(prompt(question + " [y/N]").lowercased())
}

func checkConfigPath() throws {
    guard let attributes = try? files.attributesOfItem(atPath: configPath) else { return }
    guard attributes[.type] as? FileAttributeType == .typeRegular else {
        throw Failure("Expected a regular local.conf file.")
    }
}

func setup() throws {
    try checkConfigPath()
    let exists = files.fileExists(atPath: configPath)
    let original = try readFile(exists ? configPath : "example.conf")
    let config = try Config(original)

    print("Keep your usual Wispr shortcut for normal dictation. Don't press it during setup.")
    print("\n1. Open Wispr Flow → Shortcuts → Push to talk.")
    print("Find a keyboard shortcut such as fn or control+option.")
    print("If you only see a mouse button, use + to add a keyboard shortcut. Keep the mouse button.")
    let output = prompt("Type the Wispr shortcut name, then press Return [\(config.wispr)]:")
        .lowercased()
    guard case .modifiers = try Input.parse(output.isEmpty ? config.wispr : output) else {
        throw Failure("Enter fn or two to three modifiers. Keep your mouse button in Wispr.")
    }

    print("\n2. Choose a spare button or keyboard shortcut for Skydive.")
    print(
        "Type m and press Return to record a mouse button. For a keyboard, type the keys (e.g. command+shift+9)."
    )
    let choice = prompt("Skydive shortcut [\(Config.display(config.trigger))]:").lowercased()
    let trigger: String
    if choice == "m" {
        guard AXIsProcessTrusted(), CGPreflightListenEventAccess() else {
            throw Failure(
                "Enable Accessibility and Input Monitoring for Terminal in System Settings → Privacy & Security. Reopen Terminal and run setup again."
            )
        }
        print("Quit Wispr Flow from its menu bar icon so it won't start recording during setup.")
        repeat {
            _ = prompt("Once Wispr Flow is closed, return to Terminal and press Return.")
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
            if running(flowID).isEmpty { break }
            print("Wispr Flow is still running. Choose Quit Wispr Flow or press Ctrl+C to cancel setup.")
        } while true
        trigger = try ButtonRecorder().record()
        print(
            "Detected \(Config.display(trigger)) for Skydive. Keep this button unassigned in Wispr Flow.")
    } else {
        guard !choice.hasPrefix("mouse") else {
            throw Failure("Run setup again and type m to record the physical button.")
        }
        trigger = choice
    }
    let updated = try Config.edit(original, trigger: trigger, wispr: output)
    let next = try Config(updated)
    print("\n" + next.summary)
    if case .mouse? = next.input(for: .dictate) {
        print("If this is your usual Wispr button, press Ctrl+C and run setup again.")
    }
    if exists && updated == original {
        print("Shortcuts unchanged.")
    } else {
        guard confirm(exists ? "Update local.conf?" : "Save to local.conf?") else { return }
        try checkConfigPath()
        if exists, try readFile(configPath) != original {
            throw Failure("local.conf changed during setup. Run setup again.")
        }
        try Data(updated.utf8).write(
            to: URL(fileURLWithPath: configPath),
            options: exists ? .atomic : .withoutOverwriting)
    }
    print("Open Wispr Flow again, open a Skydive chat, then run bash setup.sh preview.")
}

func doctor() throws {
    print(
        "Accessibility=\(AXIsProcessTrusted()) InputMonitoring=\(CGPreflightListenEventAccess()) PostEvents=\(CGPreflightPostEventAccess())"
    )
    print("Skydive instances=\(running(skyID).count) Wispr running=\(!running(flowID).isEmpty)")
    let target = try Target.discover(deadline: now() + 4, diagnostic: true)
    print("Composer found. Focused=\(target.verified())")
}

func listen(preview: Bool) throws {
    try checkConfigPath()
    guard files.fileExists(atPath: configPath) else { throw Failure("Run bash setup.sh first.") }
    let config = try Config(readFile(configPath))
    guard AXIsProcessTrusted(), CGPreflightListenEventAccess(),
        preview || CGPreflightPostEventAccess()
    else {
        throw Failure("Access unavailable. Run .build/skydive doctor to check permissions.")
    }
    if !preview && running(flowID).isEmpty { throw Failure("Open Wispr Flow first.") }
    _ = try Target.discover(deadline: now() + 3)
    print(config.summary)
    if !preview
        && !confirm("Did preview focus the right chat, and do you want to start live dictation?")
    {
        return
    }
    guard
        confirm("Is the Skydive shortcut unused in Wispr Flow and does the keyboard shortcut match?")
    else {
        return
    }
    let allowFocus = confirm("Allow Skydive to take keyboard focus from other apps?")
    if !allowFocus { print("The Skydive composer must already have focus.") }

    // Only Carbon keyboard shortcuts need an application event loop.
    let app = config.needsHotkeys ? NSApplication.shared : nil
    app?.setActivationPolicy(.prohibited)
    let listener = try Listener(config, dry: preview, allowFocus: allowFocus)
    try listener.install()
    print("Press Ctrl+C in Terminal to stop.")
    withExtendedLifetime(listener) {
        if let app { app.run() } else { RunLoop.main.run() }
    }
}

setbuf(stdout, nil)
let args = Array(CommandLine.arguments.dropFirst())
do {
    switch args {
    case ["setup"]: try setup()
    case ["preview"]: try listen(preview: true)
    case ["run"]: try listen(preview: false)
    case ["doctor"]: try doctor()
    case ["buttons"]: try buttons()
    default:
        guard args.count == 2, args[0] == "validate" else {
            throw Failure("Usage: skydive setup | preview | run | doctor | buttons | validate FILE")
        }
        print(try Config(readFile(args[1])).summary)
    }
} catch {
    fputs("skydive: \(error)\n", stderr)
    exit(1)
}
