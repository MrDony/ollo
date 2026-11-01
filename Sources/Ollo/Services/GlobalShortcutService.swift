// Sources/Ollo/Services/GlobalShortcutService.swift

import AppKit
import Carbon.HIToolbox

@MainActor
final class GlobalShortcutService {
    private var hotKeysByID: [UInt32: EventHotKeyRef] = [:]
    private var eventHandler: EventHandlerRef?

    private var callbacks: [UInt32: () -> Void] = [:]
    private var nextHotKeyID: UInt32 = 1

    func register(
        key: String,
        modifiers: [String],
        action: @escaping () -> Void
    ) -> UInt32? {
        guard let keyCode = Self.keyCode(for: key) else {
            print("Ollo (GlobalShortcutService.swift): Unsupported shortcut key: \(key)")
            return nil
        }
        print("Ollo (GlobalShortcutService.swift): Registering global shortcut \(modifiers) + \(key) with keyCode \(keyCode)")
        installEventHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(
            signature: Self.signature,
            id: nextHotKeyID
        )
        nextHotKeyID += 1

        var hotKeyRef: EventHotKeyRef?

        let status = RegisterEventHotKey(
            keyCode,
            Self.carbonModifiers(from: modifiers),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        print("Ollo (GlobalShortcutService.swift): Registering global shortcut \(modifiers) + \(key) with ID \(hotKeyID.id)")
        guard status == noErr, let hotKeyRef else {
            print("Ollo (GlobalShortcutService.swift): Could not register global shortcut (\(status)).")
            return nil
        }

        hotKeysByID[hotKeyID.id] = hotKeyRef
        callbacks[hotKeyID.id] = action

        print("Ollo (GlobalShortcutService.swift): Registered global shortcut \(modifiers) + \(key) with ID \(hotKeyID.id)")
        return hotKeyID.id
    }

    func unregister(id: UInt32) {
        guard let hotKeyRef = hotKeysByID.removeValue(forKey: id) else {
            return
        }

        UnregisterEventHotKey(hotKeyRef)
        callbacks[id] = nil
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandler == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard
                    let event,
                    let userData
                else {
                    return noErr
                }

                let service = Unmanaged<GlobalShortcutService>
                    .fromOpaque(userData)
                    .takeUnretainedValue()

                var hotKeyID = EventHotKeyID()

                let result = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )

                guard result == noErr else { return result }

                Task { @MainActor in
                    print("Ollo (GlobalShortcutService.swift): Hotkey event received for ID \(hotKeyID.id)")
                    service.callbacks[hotKeyID.id]?()
                }

                return noErr
            },
            1,
            &eventType,
            userData,
            &eventHandler
        )

        if status != noErr {
            print("Ollo (GlobalShortcutService.swift): Could not install shortcut event handler (\(status)).")
        }
    }

    private static let signature: OSType = {
        fourCharCode("OLLO")
    }()

    private static func fourCharCode(_ string: String) -> OSType {
        string.utf8.reduce(0) { ($0 << 8) | OSType($1) }
    }

    private static func carbonModifiers(from modifiers: [String]) -> UInt32 {
        modifiers.reduce(UInt32(0)) { result, modifier in
            switch modifier.lowercased() {
            case "command": result | UInt32(cmdKey)
            case "shift": result | UInt32(shiftKey)
            case "option": result | UInt32(optionKey)
            case "control": result | UInt32(controlKey)
            default: result
            }
        }
    }

    private static func keyCode(for key: String) -> UInt32? {
        let codes: [String: UInt32] = [
            "space": 49,
            "escape": 53,
            "a": 0, "s": 1, "d": 2, "f": 3,
            "h": 4, "g": 5, "z": 6, "x": 7,
            "c": 8, "v": 9, "b": 11, "q": 12,
            "w": 13, "e": 14, "r": 15, "y": 16,
            "t": 17, "1": 18, "2": 19, "3": 20,
            "4": 21, "6": 22, "5": 23, "=": 24,
            "9": 25, "7": 26, "-": 27, "8": 28,
            "0": 29, "o": 31, "u": 32, "i": 34,
            "p": 35, "l": 37, "j": 38, "k": 40,
            "n": 45, "m": 46,
        ]

        return codes[key.lowercased()]
    }

    private static func keyCodeForKey(_ key: String) -> Int {
        switch key {
        case "a": 0
        case "s": 1
        case "d": 2
        case "f": 3
        case "h": 4
        case "g": 5
        case "z": 6
        case "x": 7
        case "c": 8
        case "v": 9
        case "b": 11
        case "q": 12
        case "w": 13
        case "e": 14
        case "r": 15
        case "y": 16
        case "t": 17
        case "1": 18
        case "2": 19
        case "3": 20
        case "4": 21
        case "6": 22
        case "5": 23
        case "=": 24
        case "9": 25
        case "7": 26
        case "-": 27
        case "8": 28
        case "0": 29
        case "o": 31
        case "u": 32
        case "i": 34
        case "p": 35
        case "l": 37
        case "j": 38
        case "k": 40
        case "n": 45
        case "m": 46
        default: -1
        }
    }
}
