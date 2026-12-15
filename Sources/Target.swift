import AppKit
import ApplicationServices

let skyID = "com.openai.sky.dive"
let flowID = "com.electron.wispr-flow"
func now() -> Double { ProcessInfo.processInfo.systemUptime }
func running(_ id: String) -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
}

func attr(_ node: AXUIElement, _ key: String) -> AnyObject? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
    return value
}

func element(_ node: AXUIElement, _ key: String) -> AXUIElement? {
    guard let value = attr(node, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

func string(_ node: AXUIElement, _ key: String) -> String {
    attr(node, key) as? String ?? ""
}

func settable(_ node: AXUIElement, _ key: String) -> Bool {
    var result: DarwinBoolean = false
    return AXUIElementIsAttributeSettable(node, key as CFString, &result) == .success && result.boolValue
}

func field(_ node: AXUIElement) -> Field {
    Field(
        role: string(node, "AXRole"), identifier: string(node, "AXIdentifier"),
        label: string(node, "AXDescription"), placeholder: string(node, "AXPlaceholderValue"),
        enabled: attr(node, "AXEnabled") as? Bool == true && string(node, "AXSubrole") != "AXSecureTextField",
        writable: settable(node, "AXValue") || settable(node, "AXSelectedText"),
        focusable: settable(node, "AXFocused"))
}

func validWindow(_ w: AXUIElement) -> Bool {
    let subrole = string(w, "AXSubrole")
    return string(w, "AXRole") == "AXWindow"
        && ["AXStandardWindow", "AXFloatingWindow", "AXSystemDialog", "AXDialog", ""].contains(subrole)
        && attr(w, "AXModal") as? Bool != true && attr(w, "AXMinimized") as? Bool != true
        && (attr(w, "AXSheets") as? [AXUIElement] ?? []).isEmpty && !unsafeContext(string(w, "AXIdentifier"))
        && !unsafeContext(string(w, "AXTitle"))
}

struct Target {
    let app: NSRunningApplication, root: AXUIElement, window: AXUIElement, editor: AXUIElement
    var length: Int? { (attr(editor, "AXNumberOfCharacters") as? NSNumber)?.intValue }
    var pid: pid_t { app.processIdentifier }
    var front: Bool {
        !app.isTerminated && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    func verified() -> Bool {
        guard validWindow(window), field(editor).trusted,
            let parent = element(editor, "AXWindow"), CFEqual(parent, window)
        else { return false }
        return stillFocused()
    }

    // Recheck identity during a hold without rescanning the window or its labels.
    func stillFocused() -> Bool {
        guard front,
            let w = element(root, "AXFocusedWindow"), CFEqual(w, window),
            let focused = element(root, "AXFocusedUIElement"), CFEqual(focused, editor),
            attr(editor, "AXFocused") as? Bool == true,
            let global = element(AXUIElementCreateSystemWide(), "AXFocusedUIElement"),
            CFEqual(global, editor)
        else { return false }
        return front
    }

    static func discover(deadline: Double, diagnostic: Bool = false) throws -> Target {
        guard AXIsProcessTrusted() else {
            throw Failure("Accessibility unavailable. No AX inspection or input.")
        }
        let apps = running(skyID)
        guard apps.count == 1 else { throw Failure("Expected one running Skydive instance.") }
        let app = apps[0]
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)
        let windows = attr(root, "AXWindows") as? [AXUIElement] ?? []
        if diagnostic { print("AX windows: \(windows.count)") }
        let current = element(root, "AXFocusedWindow") ?? element(root, "AXMainWindow")
        guard let window = current ?? (windows.count == 1 ? windows.first : nil),
            windows.contains(where: { CFEqual($0, window) }), validWindow(window)
        else {
            throw Failure("No safe current Skydive window. Open a chat and close sheets or setup.")
        }
        var queue = [window]
        var seen = 0
        var matches = [AXUIElement]()
        while let node = queue.popLast() {
            seen += 1
            guard seen <= 600, now() < deadline else { throw Failure("AX scan exceeded its limit.") }
            let role = string(node, "AXRole")
            guard !role.isEmpty else { throw Failure("Incomplete AX tree.") }
            if ["AXSheet", "AXDialog", "AXPopover"].contains(role) {
                throw Failure("Dismiss the open sheet, dialog or popover.")
            }
            if ["AXTextArea", "AXTextField"].contains(role) {
                let f = field(node)
                if diagnostic {
                    print(
                        "\(role) enabled=\(f.enabled) editable=\(f.writable) focusable=\(f.focusable) recognized=\(f.trusted)"
                    )
                }
                var owner: pid_t = 0
                if f.trusted, AXUIElementGetPid(node, &owner) == .success, owner == app.processIdentifier,
                    let parent = element(node, "AXWindow"), CFEqual(parent, window)
                {
                    matches.append(node)
                }
                continue
            }
            if ["AXWebArea", "AXStaticText", "AXButton", "AXMenu", "AXToolbar", "AXSecureTextField"].contains(
                role)
            {
                continue
            }
            if unsafeContext(string(node, "AXIdentifier")) { continue }
            var children: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(node, "AXChildren" as CFString, &children)
            guard [.success, .noValue, .attributeUnsupported].contains(result) else {
                throw Failure("AX children unavailable.")
            }
            queue.append(contentsOf: children as? [AXUIElement] ?? [])
        }
        guard matches.count == 1 else {
            throw Failure("Recognized \(matches.count) composer candidates. Refusing to guess.")
        }
        return Target(app: app, root: root, window: window, editor: matches[0])
    }

    func focus(until deadline: Double, active: () -> Bool) throws {
        if verified() { return }
        guard active(), now() < deadline, validWindow(window), field(editor).trusted else {
            throw Failure("Focus cancelled or editor changed.")
        }
        if !front { _ = app.activate(options: []) }
        while active(), now() < deadline {
            if front, let current = element(root, "AXFocusedWindow") {
                guard CFEqual(current, window), validWindow(window), field(editor).trusted else {
                    throw Failure("Current window or editor changed.")
                }
                if active(), front, now() < deadline {
                    guard
                        AXUIElementSetAttributeValue(editor, "AXFocused" as CFString, kCFBooleanTrue)
                            == .success
                    else { throw Failure("Skydive refused AX focus.") }
                }
                break
            }
            Thread.sleep(forTimeInterval: 0.025)
        }
        while active(), now() < deadline {
            if verified() { return }
            Thread.sleep(forTimeInterval: 0.025)
        }
        throw Failure("Could not confirm system and app composer focus.")
    }
}
