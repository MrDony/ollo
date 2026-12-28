// A small tool to drive Ollo's real interface for testing: key presses, typing, mouse
// drags and screenshots.
//
//   swiftc -O scripts/uidrive.swift -o /tmp/uidrive
//   /tmp/uidrive open  wait 0.6  shot /tmp/launcher.png  key escape
//
// Commands run in order:
//   open                      press the launcher shortcut (Option+Space)
//   key NAME [cmd|opt|shift|ctrl ...]   press a key, for example: key s cmd
//   type TEXT                 type text
//   click X Y                 left click at a point (top-left origin, in points)
//   drag X1 Y1 X2 Y2          press at 1, move to 2, release
//   wait SECONDS
//   shot PATH                 save a screenshot of the main display
//   front                     print the frontmost app
//
// Safety: keys and typing are only sent while Ollo is the frontmost app, so a missed shortcut
// cannot send keystrokes into the editor or a chat. Mouse actions are only sent to a point
// inside a window that Ollo owns.
// Needs Accessibility permission for the app that runs it.
import AppKit
import CoreGraphics

let ollo = "dev.ollo.Ollo"

let keyCodes: [String: CGKeyCode] = [
    "space": 49, "-": 27, "=": 24, "escape": 53, "esc": 53, "return": 36, "enter": 36, "tab": 48,
    "left": 123, "right": 124, "down": 125, "up": 126, "delete": 51, "backspace": 51,
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
    "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35,
    "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, ",": 43,
    "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
]

let commands: Set<String> = ["open", "hotkey", "key", "type", "click", "drag", "wait", "shot", "front"]

func frontApp() -> String {
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
}

func requireOllo(_ action: String) {
    guard frontApp() == ollo else {
        FileHandle.standardError.write(
            Data("refusing to \(action): the frontmost app is \(frontApp()), not Ollo\n".utf8))
        exit(3)
    }
}

/// True if `point` (top-left origin, in points) lies inside a window that Ollo owns. Mouse
/// actions are refused otherwise, so a missed overlay cannot send a click to another app.
func olloWindowContains(_ point: CGPoint) -> Bool {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []

    return windows.contains { window in
        guard
            (window[kCGWindowOwnerName as String] as? String) == "Ollo",
            let bounds = window[kCGWindowBounds as String] as? [String: CGFloat]
        else {
            return false
        }

        let frame = CGRect(
            x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0,
            width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0
        )

        return frame.contains(point)
    }
}

func requireOlloWindow(at point: CGPoint, _ action: String) {
    guard olloWindowContains(point) else {
        FileHandle.standardError.write(
            Data("refusing to \(action) at \(Int(point.x)),\(Int(point.y)): no Ollo window is there\n".utf8))
        exit(4)
    }
}

func pause(_ seconds: Double) {
    Thread.sleep(forTimeInterval: seconds)
}

func press(_ code: CGKeyCode, flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        pause(0.03)
    }
}

func mouse(_ type: CGEventType, _ point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
        .post(tap: .cghidEventTap)
}

var tokens = Array(CommandLine.arguments.dropFirst())
var index = 0

func next() -> String {
    guard index < tokens.count else { fputs("missing argument\n", stderr); exit(2) }
    index += 1
    return tokens[index - 1]
}

func number() -> Double {
    guard let value = Double(next()) else { fputs("expected a number\n", stderr); exit(2) }
    return value
}

while index < tokens.count {
    let command = next()

    switch command {
    case "open":
        press(keyCodes["space"]!, flags: .maskAlternate)
        pause(0.6)

    // A global shortcut under test, sent while another app is frontmost. Only ⌃⌥ letters,
    // which are harmless if Ollo does not catch them.
    case "hotkey":
        guard let code = keyCodes[next().lowercased()] else { fputs("unknown key\n", stderr); exit(2) }
        press(code, flags: [.maskControl, .maskAlternate])
        pause(0.6)

    case "key":
        let name = next().lowercased()
        var flags: CGEventFlags = []

        while index < tokens.count, !commands.contains(tokens[index]) {
            switch next().lowercased() {
            case "cmd": flags.insert(.maskCommand)
            case "opt": flags.insert(.maskAlternate)
            case "shift": flags.insert(.maskShift)
            case "ctrl": flags.insert(.maskControl)
            default: fputs("unknown modifier\n", stderr); exit(2)
            }
        }

        guard let code = keyCodes[name] else { fputs("unknown key \(name)\n", stderr); exit(2) }
        requireOllo("press \(name)")
        press(code, flags: flags)
        pause(0.25)

    case "type":
        let text = next()
        requireOllo("type")

        for character in text.lowercased() {
            let name = character == " " ? "space" : String(character)
            guard let code = keyCodes[name] else { fputs("cannot type \(character)\n", stderr); exit(2) }
            press(code)
        }

        pause(0.2)

    case "click":
        let point = CGPoint(x: number(), y: number())
        // A click is only ever sent into a window that Ollo owns, so it does not matter which
        // app is frontmost (the permission prompt does not take focus).
        requireOlloWindow(at: point, "click")
        mouse(.mouseMoved, point)
        pause(0.1)
        mouse(.leftMouseDown, point)
        pause(0.05)
        mouse(.leftMouseUp, point)
        pause(0.3)

    case "drag":
        let start = CGPoint(x: number(), y: number())
        let end = CGPoint(x: number(), y: number())
        requireOlloWindow(at: start, "drag")
        mouse(.mouseMoved, start)
        pause(0.1)
        mouse(.leftMouseDown, start)

        let steps = 12
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            mouse(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
            pause(0.02)
        }

        mouse(.leftMouseUp, end)
        pause(0.3)

    case "wait":
        pause(number())

    case "shot":
        let path = next()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", path]
        try? task.run()
        task.waitUntilExit()

    case "front":
        print(frontApp())

    default:
        fputs("unknown command \(command)\n", stderr)
        exit(2)
    }
}
