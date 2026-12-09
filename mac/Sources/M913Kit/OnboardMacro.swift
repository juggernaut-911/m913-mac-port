// Onboard macro slots, decoded from a real dump of Rameel's mouse (9 December 2026).
//
// Slot n lives at 0x300 + n * 0x180. The dump held one macro, "ValheimHeal", at 0x480.
//   +0x00        name length in bytes
//   +0x01..0x1E  name, UTF-16LE (15 characters max)
//   +0x1F        event count
//   +0x20        events, 5 bytes each: [flags, code, d0, d1, d2]
//                flags/code as in the combo blocks (0x81 key down, 0x41 key up,
//                0x80/0x40 modifier down/up). Every event in the dump ended 00 00 03;
//                read here as a 24-bit big-endian delay after the event (unit unconfirmed).
//   after events checksum = 0x55 - sum(count byte + event bytes)
// A button runs a macro through key matrix entry [06, slot, repeat] (see
// OnboardAction.macro). Confirmed with the Windows app on 9 December 2026: assigning
// ValheimHeal to button 16 wrote [06 0b 01] and copied the macro into slot 11 (0x1380),
// the button's own index. So there is one slot per button, 16 in all.

import Foundation

public struct OnboardMacroEvent: Codable, Hashable, Sendable {
    public var pressed: Bool
    public var isModifier: Bool
    public var code: UInt8
    public var delay: Int

    public init(pressed: Bool, isModifier: Bool, code: UInt8, delay: Int) {
        self.pressed = pressed; self.isModifier = isModifier; self.code = code; self.delay = delay
    }

    public var bytes: [UInt8] {
        let flags: UInt8 = (pressed ? 0x80 : 0x40) | (isModifier ? 0x00 : 0x01)
        let d = UInt32(max(0, min(delay, 0xFFFFFF)))
        return [flags, code, UInt8((d >> 16) & 0xFF), UInt8((d >> 8) & 0xFF), UInt8(d & 0xFF)]
    }

    public var label: String {
        let name = isModifier ? HIDKeyNames.describe(modifiers: HIDModifiers(rawValue: code), keys: []) : HIDKeyNames.name(code)
        return (pressed ? "Press " : "Release ") + name
    }
}

public struct OnboardMacro: Codable, Hashable, Sendable, Identifiable {
    public var slot: Int
    public var name: String
    public var events: [OnboardMacroEvent]
    public var id: Int { slot }

    public static let slotCount = 16
    public static let nameBytes = 30
    /// Events that fit in one 0x180 slot after the 0x20 byte header and the checksum.
    public static let maxEvents = (0x180 - 0x20 - 1) / 5
    public static func address(slot: Int) -> UInt16 { MemoryMap.macros + UInt16(slot) * MemoryMap.macroStride }

    public init(slot: Int, name: String, events: [OnboardMacroEvent]) {
        self.slot = slot; self.name = name; self.events = events
    }

    /// Decodes one slot from raw bytes starting at the slot address. Nil for empty or invalid slots.
    public static func decode(slot: Int, bytes b: [UInt8]) -> OnboardMacro? {
        guard b.count > 0x20, b[0] != 0xFF, Int(b[0]) <= nameBytes, b[0] % 2 == 0 else { return nil }
        let nameData = Data(b[1..<(1 + Int(b[0]))])
        let name = String(data: nameData, encoding: .utf16LittleEndian) ?? "Macro \(slot + 1)"
        let n = Int(b[0x1F])
        guard n > 0, b.count >= 0x20 + n * 5 + 1 else { return nil }
        let body = Array(b[0x1F..<(0x20 + n * 5)])
        guard M913Protocol.checksum(body) == b[0x20 + n * 5] else { return nil }
        var events: [OnboardMacroEvent] = []
        for i in 0..<n {
            let e = Array(b[(0x20 + i * 5)..<(0x25 + i * 5)])
            events.append(OnboardMacroEvent(pressed: e[0] & 0x80 != 0, isModifier: e[0] & 0x01 == 0, code: e[1],
                                            delay: Int(e[2]) << 16 | Int(e[3]) << 8 | Int(e[4])))
        }
        return OnboardMacro(slot: slot, name: name, events: events)
    }

    /// Encodes the slot.
    public var bytes: [UInt8] {
        var nameUTF16 = Array(name.prefix(15).utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
        let nameLength = UInt8(nameUTF16.count)
        nameUTF16 += Array(repeating: 0, count: Self.nameBytes - nameUTF16.count)
        let body = [UInt8(events.count)] + events.flatMap { $0.bytes }
        return [nameLength] + nameUTF16 + body + [M913Protocol.checksum(body)]
    }
}
