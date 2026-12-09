// HID keyboard usages (page 0x07): names and macOS virtual key codes.

import Foundation

public struct HIDKey: Hashable, Sendable {
    public let usage: UInt8
    public let name: String
    /// macOS virtual key code (kVK_*), nil if there is no direct equivalent.
    public let macKeyCode: UInt16?
}

public enum HIDKeyNames {
    public static let all: [HIDKey] = {
        var k: [HIDKey] = []
        // Letters a...z: usages 0x04...0x1D
        let letters: [(String, UInt16)] = [
            ("A", 0x00), ("B", 0x0B), ("C", 0x08), ("D", 0x02), ("E", 0x0E), ("F", 0x03), ("G", 0x05),
            ("H", 0x04), ("I", 0x22), ("J", 0x26), ("K", 0x28), ("L", 0x25), ("M", 0x2E), ("N", 0x2D),
            ("O", 0x1F), ("P", 0x23), ("Q", 0x0C), ("R", 0x0F), ("S", 0x01), ("T", 0x11), ("U", 0x20),
            ("V", 0x09), ("W", 0x0D), ("X", 0x07), ("Y", 0x10), ("Z", 0x06),
        ]
        for (i, l) in letters.enumerated() { k.append(HIDKey(usage: UInt8(0x04 + i), name: l.0, macKeyCode: l.1)) }
        // Digits 1...9, 0: usages 0x1E...0x27
        let digits: [(String, UInt16)] = [
            ("1", 0x12), ("2", 0x13), ("3", 0x14), ("4", 0x15), ("5", 0x17),
            ("6", 0x16), ("7", 0x1A), ("8", 0x1C), ("9", 0x19), ("0", 0x1D),
        ]
        for (i, d) in digits.enumerated() { k.append(HIDKey(usage: UInt8(0x1E + i), name: d.0, macKeyCode: d.1)) }
        let rest: [(UInt8, String, UInt16?)] = [
            (0x28, "Return", 0x24), (0x29, "Escape", 0x35), (0x2A, "Delete", 0x33), (0x2B, "Tab", 0x30),
            (0x2C, "Space", 0x31), (0x2D, "-", 0x1B), (0x2E, "=", 0x18), (0x2F, "[", 0x21), (0x30, "]", 0x1E),
            (0x31, "\\", 0x2A), (0x33, ";", 0x29), (0x34, "'", 0x27), (0x35, "`", 0x32), (0x36, ",", 0x2B),
            (0x37, ".", 0x2F), (0x38, "/", 0x2C), (0x39, "Caps Lock", 0x39),
            (0x3A, "F1", 0x7A), (0x3B, "F2", 0x78), (0x3C, "F3", 0x63), (0x3D, "F4", 0x76),
            (0x3E, "F5", 0x60), (0x3F, "F6", 0x61), (0x40, "F7", 0x62), (0x41, "F8", 0x64),
            (0x42, "F9", 0x65), (0x43, "F10", 0x6D), (0x44, "F11", 0x67), (0x45, "F12", 0x6F),
            (0x46, "Print Screen", nil), (0x47, "Scroll Lock", nil), (0x48, "Pause", nil),
            (0x49, "Insert", 0x72), (0x4A, "Home", 0x73), (0x4B, "Page Up", 0x74), (0x4C, "Forward Delete", 0x75),
            (0x4D, "End", 0x77), (0x4E, "Page Down", 0x79), (0x4F, "Right Arrow", 0x7C), (0x50, "Left Arrow", 0x7B),
            (0x51, "Down Arrow", 0x7D), (0x52, "Up Arrow", 0x7E), (0x53, "Num Lock", 0x47),
            (0x54, "Keypad /", 0x4B), (0x55, "Keypad *", 0x43), (0x56, "Keypad -", 0x4E), (0x57, "Keypad +", 0x45),
            (0x58, "Keypad Enter", 0x4C), (0x59, "Keypad 1", 0x53), (0x5A, "Keypad 2", 0x54), (0x5B, "Keypad 3", 0x55),
            (0x5C, "Keypad 4", 0x56), (0x5D, "Keypad 5", 0x57), (0x5E, "Keypad 6", 0x58), (0x5F, "Keypad 7", 0x59),
            (0x60, "Keypad 8", 0x5B), (0x61, "Keypad 9", 0x5C), (0x62, "Keypad 0", 0x52), (0x63, "Keypad .", 0x41),
            (0x68, "F13", 0x69), (0x69, "F14", 0x6B), (0x6A, "F15", 0x71), (0x6B, "F16", 0x6A),
            (0x6C, "F17", 0x40), (0x6D, "F18", 0x4F), (0x6E, "F19", 0x50), (0x6F, "F20", 0x5A),
            (0x70, "F21", nil), (0x71, "F22", nil), (0x72, "F23", nil), (0x73, "F24", nil),
        ]
        for r in rest { k.append(HIDKey(usage: r.0, name: r.1, macKeyCode: r.2)) }
        return k
    }()

    public static let byUsage: [UInt8: HIDKey] = Dictionary(uniqueKeysWithValues: all.map { ($0.usage, $0) })
    public static let byMacKeyCode: [UInt16: HIDKey] = {
        var m: [UInt16: HIDKey] = [:]
        for k in all { if let c = k.macKeyCode, m[c] == nil { m[c] = k } }
        return m
    }()

    public static func name(_ usage: UInt8) -> String {
        byUsage[usage]?.name ?? String(format: "Key 0x%02X", usage)
    }

    public static func describe(modifiers: HIDModifiers, keys: [UInt8]) -> String {
        var parts: [String] = []
        if !modifiers.isDisjoint(with: [.leftControl, .rightControl]) { parts.append("Control") }
        if !modifiers.isDisjoint(with: [.leftAlt, .rightAlt]) { parts.append("Option") }
        if !modifiers.isDisjoint(with: [.leftShift, .rightShift]) { parts.append("Shift") }
        if !modifiers.isDisjoint(with: [.leftGUI, .rightGUI]) { parts.append("Command") }
        parts += keys.map { name($0) }
        return parts.isEmpty ? "Keyboard (empty)" : parts.joined(separator: " + ")
    }

    /// Modifier usages 0xE0...0xE7 to modifier bits.
    public static func modifierBit(forUsage u: UInt32) -> HIDModifiers? {
        guard (0xE0...0xE7).contains(u) else { return nil }
        return HIDModifiers(rawValue: 1 << UInt8(u - 0xE0))
    }
}
