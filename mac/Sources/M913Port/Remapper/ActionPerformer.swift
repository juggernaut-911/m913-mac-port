// Turns SoftwareActions into synthetic macOS input. Needs Accessibility permission.

import AppKit
import ApplicationServices
import CoreGraphics
import M913Kit

/// Marks events we post so our own event tap ignores them.
let syntheticEventMarker: Int64 = 0x4D393133   // "M913"

enum ActionPerformer {
    static let source = CGEventSource(stateID: .hidSystemState)

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    // MARK: Keyboard

    static func flags(for s: Shortcut) -> CGEventFlags {
        var f: CGEventFlags = []
        if s.command { f.insert(.maskCommand) }
        if s.option { f.insert(.maskAlternate) }
        if s.control { f.insert(.maskControl) }
        if s.shift { f.insert(.maskShift) }
        return f
    }

    static func key(_ code: UInt16, down: Bool, flags: CGEventFlags = []) {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        e.flags = flags
        e.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        e.post(tap: .cghidEventTap)
    }

    /// Presses or releases a shortcut with real modifier key events around the key, so
    /// switchers such as Command + Tab stay open while the button is held.
    static func shortcut(_ s: Shortcut, down: Bool) {
        let f = flags(for: s)
        var mods: [(UInt16, CGEventFlags)] = []
        if s.control { mods.append((0x3B, .maskControl)) }
        if s.option { mods.append((0x3A, .maskAlternate)) }
        if s.shift { mods.append((0x38, .maskShift)) }
        if s.command { mods.append((0x37, .maskCommand)) }
        if down {
            var held: CGEventFlags = []
            for (code, bit) in mods { held.insert(bit); key(code, down: true, flags: held) }
            key(s.keyCode, down: true, flags: f)
        } else {
            key(s.keyCode, down: false, flags: f)
            var held = f
            for (code, bit) in mods.reversed() { held.remove(bit); key(code, down: false, flags: held) }
        }
    }

    static func tap(_ s: Shortcut) {
        let f = flags(for: s)
        key(s.keyCode, down: true, flags: f)
        key(s.keyCode, down: false, flags: f)
    }

    static func type(_ text: String) {
        for scalar in text.unicodeScalars {
            var utf16 = Array(String(scalar).utf16)
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                e.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
                e.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
                e.post(tap: .cghidEventTap)
            }
            usleep(2000)
        }
    }

    // MARK: Mouse

    static var cursor: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    static func mouse(_ button: Int, down: Bool) {
        let type: CGEventType
        let cgButton: CGMouseButton
        switch button {
        case 0: type = down ? .leftMouseDown : .leftMouseUp; cgButton = .left
        case 1: type = down ? .rightMouseDown : .rightMouseUp; cgButton = .right
        default: type = down ? .otherMouseDown : .otherMouseUp; cgButton = CGMouseButton(rawValue: UInt32(button)) ?? .center
        }
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: cursor, mouseButton: cgButton) else { return }
        if button > 1 { e.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button)) }
        e.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        e.post(tap: .cghidEventTap)
    }

    static func scroll(dx: Int, dy: Int) {
        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 2,
                              wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0) else { return }
        e.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        e.post(tap: .cghidEventTap)
    }

    // MARK: Media keys (NX system-defined events)

    static func media(_ key: MediaKey) {
        for down in [true, false] {
            let data1 = (key.rawValue << 16) | ((down ? 0xA : 0xB) << 8)
            let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                        modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00),
                                        timestamp: 0, windowNumber: 0, context: nil,
                                        subtype: 8, data1: data1, data2: -1)
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// HID consumer usages the mouse may send, for pass-through.
    static func mediaKey(forConsumerUsage u: UInt32) -> MediaKey? {
        switch u {
        case 0xE9: return .volumeUp
        case 0xEA: return .volumeDown
        case 0xE2: return .mute
        case 0xCD: return .playPause
        case 0xB5: return .next
        case 0xB6: return .previous
        case 0xB3: return .fast
        case 0xB4: return .rewind
        case 0x6F: return .brightnessUp
        case 0x70: return .brightnessDown
        default: return nil
        }
    }

    // MARK: Apps and system

    static func open(appPath: String) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: appPath), configuration: .init())
    }

    static func open(url: String) {
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }

    static func runShortcut(_ name: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = ["run", name]
        try? p.run()
    }

    static func openSystemApp(_ bundleID: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    // Mission Control style actions use their default keyboard shortcuts.
    static func missionControl() { openSystemApp("com.apple.exposelauncher") }
    static func appExpose() { tap(Shortcut(keyCode: 0x7D, control: true)) }                    // Control + Down
    static func showDesktop() { key(0x67, down: true); key(0x67, down: false) }                 // F11
    static func launchpad() { openSystemApp("com.apple.launchpad.launcher") }
}
