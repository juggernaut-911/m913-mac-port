// What a button does when the mouse handles it by itself (stored in the mouse).
//
// Key matrix entries are 4 bytes [type, a, b, checksum].                            [R]

import Foundation

public struct MouseButtonMask: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let left = MouseButtonMask(rawValue: 0x01)
    public static let right = MouseButtonMask(rawValue: 0x02)
    public static let middle = MouseButtonMask(rawValue: 0x04)
    public static let back = MouseButtonMask(rawValue: 0x08)
    public static let forward = MouseButtonMask(rawValue: 0x10)
}

/// HID keyboard modifier bits (usage page 0x07, 0xE0...0xE7).
public struct HIDModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let leftControl = HIDModifiers(rawValue: 0x01)
    public static let leftShift = HIDModifiers(rawValue: 0x02)
    public static let leftAlt = HIDModifiers(rawValue: 0x04)     // Option on a Mac
    public static let leftGUI = HIDModifiers(rawValue: 0x08)     // Command on a Mac
    public static let rightControl = HIDModifiers(rawValue: 0x10)
    public static let rightShift = HIDModifiers(rawValue: 0x20)
    public static let rightAlt = HIDModifiers(rawValue: 0x40)
    public static let rightGUI = HIDModifiers(rawValue: 0x80)
}

public enum OnboardAction: Codable, Hashable, Sendable {
    case disabled
    case mouse(MouseButtonMask)
    case dpiCycle, dpiUp, dpiDown
    /// Rapid fire. Reference values: interval 0x14, count 3.
    case fire(interval: UInt8, count: UInt8)
    /// Keyboard key or combo, stored in the button's combo block at 0x100 + 0x20 * index.
    case keyCombo(modifiers: HIDModifiers, keys: [UInt8])
    case pollingRateCycle
    case lightingToggle
    case profileSwitch
    /// Anything we cannot name yet, kept byte for byte so reads and writes round trip.
    case raw([UInt8])

    public static let `default`: [PhysicalButton: OnboardAction] = [
        .left: .mouse(.left), .right: .mouse(.right), .middle: .mouse(.middle),
        .fire: .fire(interval: 0x14, count: 3),
    ]

    /// Four byte key matrix entry.                                                    [R]
    public var matrixBytes: [UInt8] {
        switch self {
        case .disabled: return Field.sealed([0x00, 0x00, 0x00])
        case .mouse(let m): return Field.sealed([0x01, m.rawValue, 0x00])
        case .dpiCycle: return Field.sealed([0x02, 0x01, 0x00])
        case .dpiUp: return Field.sealed([0x02, 0x02, 0x00])
        case .dpiDown: return Field.sealed([0x02, 0x03, 0x00])
        case .fire(let i, let c): return Field.sealed([0x04, i, c])
        case .keyCombo: return Field.sealed([0x05, 0x00, 0x00])
        case .pollingRateCycle: return Field.sealed([0x07, 0x00, 0x00])
        case .lightingToggle: return Field.sealed([0x08, 0x00, 0x00])
        case .profileSwitch: return Field.sealed([0x09, 0x00, 0x00])
        case .raw(let b): return b.count == 4 ? b : Field.sealed(Array((b + [0, 0, 0]).prefix(3)))
        }
    }

    /// Decodes a key matrix entry. Combos decode with empty keys; fill them from the combo block.
    public static func decode(matrix b: [UInt8]) -> OnboardAction {
        guard b.count == 4 else { return .raw(b) }
        switch (b[0], b[1], b[2]) {
        case (0x00, 0x00, 0x00): return .disabled
        case (0x01, let m, 0x00): return .mouse(MouseButtonMask(rawValue: m))
        case (0x02, 0x01, 0x00): return .dpiCycle
        case (0x02, 0x02, 0x00): return .dpiUp
        case (0x02, 0x03, 0x00): return .dpiDown
        case (0x04, let i, let c): return .fire(interval: i, count: c)
        case (0x05, _, _): return .keyCombo(modifiers: [], keys: [])
        case (0x07, 0x00, 0x00): return .pollingRateCycle
        case (0x08, 0x00, 0x00): return .lightingToggle
        case (0x09, 0x00, 0x00): return .profileSwitch
        default: return .raw(b)
        }
    }

    public var label: String {
        switch self {
        case .disabled: return "Disabled"
        case .mouse(let m):
            var parts: [String] = []
            if m.contains(.left) { parts.append("Left click") }
            if m.contains(.right) { parts.append("Right click") }
            if m.contains(.middle) { parts.append("Middle click") }
            if m.contains(.back) { parts.append("Back") }
            if m.contains(.forward) { parts.append("Forward") }
            return parts.isEmpty ? "Mouse (none)" : parts.joined(separator: " + ")
        case .dpiCycle: return "DPI cycle"
        case .dpiUp: return "DPI up"
        case .dpiDown: return "DPI down"
        case .fire(let i, let c): return "Rapid fire (\(c)x, interval \(i))"
        case .keyCombo(let mods, let keys): return HIDKeyNames.describe(modifiers: mods, keys: keys)
        case .pollingRateCycle: return "Polling rate cycle"
        case .lightingToggle: return "Lighting on/off"
        case .profileSwitch: return "Profile switch"
        case .raw(let b): return "Unknown " + b.map { String(format: "%02x", $0) }.joined(separator: " ")
        }
    }
}

/// Encodes and decodes the 0x20 byte per-button keyboard combo blocks.                 [R]
///
/// Block = [eventCount, (flags, code, 0x00) x eventCount, checksum]
///   flags 0x80 = press, 0x40 = release; low bit 1 = ordinary key (code = HID usage),
///   low bit 0 = modifier (code = modifier bit mask).
/// Captured examples from the reference project:
///   "a"       -> 02 81 04 00 41 04 00 89
///   "Shift+a" -> 04 80 02 00 81 04 00 40 02 00 ...   (the tail spills into the next frame)
public enum ComboBlock {
    public static let maxEvents = 10   // (0x20 - 2) / 3

    public static func encode(modifiers: HIDModifiers, keys: [UInt8]) -> [UInt8] {
        var events: [[UInt8]] = []
        if modifiers.rawValue != 0 { events.append([0x80, modifiers.rawValue, 0x00]) }
        for k in keys { events.append([0x81, k, 0x00]) }
        if modifiers.rawValue != 0 { events.append([0x40, modifiers.rawValue, 0x00]) }
        for k in keys.reversed() { events.append([0x41, k, 0x00]) }
        precondition(events.count <= maxEvents, "Too many keys for one onboard combo")
        return Field.sealed([UInt8(events.count)] + events.flatMap { $0 })
    }

    public static func decode(_ block: [UInt8]) -> (modifiers: HIDModifiers, keys: [UInt8])? {
        guard let n = block.first, n > 0, Int(n) <= maxEvents, block.count >= 1 + Int(n) * 3 + 1 else { return nil }
        guard Field.isSealed(Array(block.prefix(1 + Int(n) * 3 + 1))) else { return nil }
        var mods: UInt8 = 0
        var keys: [UInt8] = []
        for e in 0..<Int(n) {
            let flags = block[1 + e * 3], code = block[2 + e * 3]
            guard flags & 0x80 != 0 else { continue }       // only presses define the combo
            if flags & 0x01 == 0 { mods |= code } else { keys.append(code) }
        }
        return (HIDModifiers(rawValue: mods), keys)
    }
}
