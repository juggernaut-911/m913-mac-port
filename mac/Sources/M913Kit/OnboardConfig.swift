// The settings stored inside the mouse, decoded from and encoded to config memory.

import Foundation

public enum PollingRate: UInt8, CaseIterable, Codable, Identifiable, Sendable {
    case hz1000 = 0x01, hz500 = 0x02, hz250 = 0x04, hz125 = 0x08
    public var id: UInt8 { rawValue }
    public var label: String {
        switch self {
        case .hz1000: return "1000 Hz"
        case .hz500: return "500 Hz"
        case .hz250: return "250 Hz"
        case .hz125: return "125 Hz"
        }
    }
}

public struct RGB: Codable, Hashable, Sendable {
    public var r: UInt8, g: UInt8, b: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
    public var bytes: [UInt8] { Field.sealed([r, g, b]) }
}

public struct DPILevel: Codable, Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var color: RGB
    public init(x: Int, y: Int, color: RGB) { self.x = x; self.y = y; self.color = color }

    public var bytes: [UInt8] {
        let cx = DPITable.codes[DPITable.nearest(x)] ?? 0x0B
        let cy = DPITable.codes[DPITable.nearest(y)] ?? 0x0B
        return Field.sealed([cx, cy, 0x00])
    }
}

public enum LightingMode: UInt8, CaseIterable, Codable, Identifiable, Sendable {
    // Confirmed with the Windows app's LOGO Effect list (W).
    case off = 0x00, steady = 0x01, breathing = 0x02, neon = 0x03
    public var id: UInt8 { rawValue }
    public var label: String {
        switch self {
        case .off: return "Off"
        case .steady: return "Steady"
        case .breathing: return "Respiration"
        case .neon: return "Neon (colour cycle)"
        }
    }
}

public struct Lighting: Codable, Hashable, Sendable {
    public var mode: LightingMode = .steady
    public var color = RGB(255, 0, 0)
    public var brightness: UInt8 = 255
    public var speed: UInt8 = 3
    public init() {}
}

public struct OnboardConfig: Codable, Hashable, Sendable {
    public var pollingRate: PollingRate = .hz1000
    public var dpiLevels: [DPILevel] = [
        DPILevel(x: 1000, y: 1000, color: RGB(255, 0, 0)),
        DPILevel(x: 2000, y: 2000, color: RGB(0, 0, 255)),
        DPILevel(x: 4000, y: 4000, color: RGB(0, 255, 0)),
        DPILevel(x: 8000, y: 8000, color: RGB(255, 255, 0)),
        DPILevel(x: 16000, y: 16000, color: RGB(255, 128, 0)),
    ]
    public var enabledDPILevels: Int = 5
    public var activeDPILevel: Int = 0
    public var lighting = Lighting()
    public var buttons: [PhysicalButton: OnboardAction] = [:]
    /// Macros stored in the mouse (read only for now).
    public var macros: [OnboardMacro] = []
    /// Fields that did not decode cleanly (bad checksum or unknown value), for the UI to flag.
    public var warnings: [String] = []

    public init() {
        for b in PhysicalButton.allCases { buttons[b] = OnboardAction.default[b] ?? .keyCombo(modifiers: [], keys: []) }
    }

    // MARK: Decoding

    /// Decodes from a memory image keyed by address. Missing bytes leave defaults in place.
    public static func decode(memory m: [UInt16: UInt8]) -> OnboardConfig {
        var c = OnboardConfig()
        func bytes(_ a: UInt16, _ n: Int) -> [UInt8]? {
            var out: [UInt8] = []
            for i in 0..<n { guard let b = m[a + UInt16(i)] else { return nil }; out.append(b) }
            return out
        }
        func pair(_ a: UInt16, _ name: String) -> UInt8? {
            guard let p = bytes(a, 2) else { return nil }
            if !Field.isSealed(p) { c.warnings.append("\(name): checksum mismatch at 0x\(String(a, radix: 16))") }
            return p[0]
        }

        if let v = pair(MemoryMap.reportRate, "polling rate") {
            if let r = PollingRate(rawValue: v) { c.pollingRate = r } else { c.warnings.append("polling rate: unknown value \(v)") }
        }
        if let v = pair(MemoryMap.dpiLevelCount, "DPI level count") { c.enabledDPILevels = max(1, min(5, Int(v))) }
        if let v = pair(MemoryMap.activeDPILevel, "active DPI level") { c.activeDPILevel = Int(v) }
        for i in 0..<5 {
            if let b = bytes(MemoryMap.dpiLevel(i), 4) {
                if !Field.isSealed(b) { c.warnings.append("DPI level \(i + 1): checksum mismatch") }
                c.dpiLevels[i].x = DPITable.dpiForCode[b[0]] ?? c.dpiLevels[i].x
                c.dpiLevels[i].y = DPITable.dpiForCode[b[1]] ?? c.dpiLevels[i].y
            }
            if let b = bytes(MemoryMap.dpiColor(i), 4) {
                c.dpiLevels[i].color = RGB(b[0], b[1], b[2])
            }
        }
        if let b = bytes(MemoryMap.ledColor, 4) { c.lighting.color = RGB(b[0], b[1], b[2]) }
        if let v = pair(MemoryMap.ledMode, "lighting mode") { c.lighting.mode = LightingMode(rawValue: v) ?? .steady }
        if let v = pair(MemoryMap.ledBrightness, "brightness") { c.lighting.brightness = v }
        if let v = pair(MemoryMap.ledSpeed, "lighting speed") { c.lighting.speed = v }

        for btn in PhysicalButton.allCases {
            guard let b = bytes(MemoryMap.button(btn.rawValue), 4) else { continue }
            var action = OnboardAction.decode(matrix: b)
            if case .keyCombo = action,
               let count = m[MemoryMap.combo(btn.rawValue)], count > 0, Int(count) <= ComboBlock.maxEvents,
               let block = bytes(MemoryMap.combo(btn.rawValue), 1 + Int(count) * 3 + 1),
               let decoded = ComboBlock.decodeAction(block) {
                action = decoded
            }
            c.buttons[btn] = action
        }
        for slot in 0..<OnboardMacro.slotCount {
            let base = OnboardMacro.address(slot: slot)
            // Read only as much as the slot uses, so a partial dump still shows its macros.
            guard let head = bytes(base, 0x20) else { continue }
            let used = min(Int(MemoryMap.macroStride), 0x20 + Int(head[0x1F]) * 5 + 1)
            guard let raw = bytes(base, used) else { continue }
            if let macro = OnboardMacro.decode(slot: slot, bytes: raw) { c.macros.append(macro) }
        }
        return c
    }

    // MARK: Encoding

    /// A contiguous write.
    public struct Write: Hashable, Sendable {
        public let address: UInt16
        public let bytes: [UInt8]
        public let what: String
    }

    public func writes(sections: Set<Section> = Set(Section.allCases)) -> [Write] {
        var w: [Write] = []
        if sections.contains(.performance) {
            w.append(Write(address: MemoryMap.reportRate, bytes: Field.pair(pollingRate.rawValue), what: "polling rate"))
            w.append(Write(address: MemoryMap.dpiLevelCount, bytes: Field.pair(UInt8(enabledDPILevels)), what: "DPI level count"))
            w.append(Write(address: MemoryMap.dpiLevels, bytes: dpiLevels.prefix(5).flatMap { $0.bytes }, what: "DPI levels"))
            w.append(Write(address: MemoryMap.dpiColors, bytes: dpiLevels.prefix(5).flatMap { $0.color.bytes }, what: "DPI colours"))
        }
        if sections.contains(.lighting) {
            var led = lighting.color.bytes
            led += Field.pair(lighting.mode.rawValue)
            led += Field.pair(lighting.brightness)
            led += Field.pair(lighting.speed)
            w.append(Write(address: MemoryMap.ledColor, bytes: led, what: "lighting"))
        }
        if sections.contains(.buttons) {
            for btn in PhysicalButton.allCases {
                switch buttons[btn] {
                case .keyCombo(let mods, let keys)? where !(keys.isEmpty && mods.rawValue == 0):
                    w.append(Write(address: MemoryMap.combo(btn.rawValue), bytes: ComboBlock.encode(modifiers: mods, keys: keys),
                                   what: "\(btn.name) combo"))
                case .media(let u)?:
                    w.append(Write(address: MemoryMap.combo(btn.rawValue), bytes: ComboBlock.encode(media: u),
                                   what: "\(btn.name) media key"))
                case .macro(let slot, _)?:
                    if let macro = macros.first(where: { $0.slot == Int(slot) }) {
                        w.append(Write(address: OnboardMacro.address(slot: Int(slot)), bytes: macro.bytes,
                                       what: "macro \(macro.name)"))
                    }
                default: break
                }
            }
            let matrix = PhysicalButton.allCases.flatMap { (buttons[$0] ?? .disabled).matrixBytes }
            w.append(Write(address: MemoryMap.keyMatrix, bytes: matrix, what: "button table"))
        }
        return w
    }

    public enum Section: String, CaseIterable, Hashable, Sendable {
        case performance, lighting, buttons
    }
}
