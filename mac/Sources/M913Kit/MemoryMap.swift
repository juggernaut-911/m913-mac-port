// Config memory map of the M913, as far as it is known.
//
// Sources, in order of trust:
//   [W] seen on this PC's dongle (Windows, December 2026)
//   [R] dokutan/mouse_m908 reverse engineering (read decoder and captured write packets)
//   [O] debug strings inside the official Redragon OemDrv.exe 1.0.x
//   [?] inferred, needs checking with the Lab tab before you rely on it
//
// The official driver's own log strings describe the layout as
//   "GetProfile (0x00~0x5F)", "GetProfile (0x60~0x9F) (KeyMatrix)" and
//   "GetComboKeyData (0x100~...)"                                        [O]

import Foundation

public enum MemoryMap {
    /// Polling rate as a pair. 1 = 1000 Hz, 2 = 500 Hz, 4 = 250 Hz, 8 = 125 Hz.        [W]
    public static let reportRate: UInt16 = 0x0000
    /// Number of enabled DPI levels (1...5) as a pair. The Windows app only turns
    /// levels off from the top, so levels 1...count are the enabled ones.             [W]
    public static let dpiLevelCount: UInt16 = 0x0002
    /// Currently active DPI level index (0 based) as a pair.                           [R]
    public static let activeDPILevel: UInt16 = 0x0004
    /// DPI levels: 4 bytes each [x code, y code, 0x00, checksum]. 8 slots, 5 used.       [R][W dump]
    public static let dpiLevels: UInt16 = 0x000C
    /// DPI indicator colours: 4 bytes each [r, g, b, checksum], 8 slots.                [R][W dump]
    public static let dpiColors: UInt16 = 0x002C
    /// Lighting colour [r, g, b, checksum]. Dump: 00 00 ff 56 (blue).                   [W]
    public static let ledColor: UInt16 = 0x0054
    /// Lighting mode pair. 0 off, 1 steady, 2 respiration, 3 neon.                     [W]
    public static let ledMode: UInt16 = 0x0058
    /// Lighting brightness pair, 1...255 (the Windows slider; used by Steady).           [W]
    public static let ledBrightness: UInt16 = 0x005A
    /// Lighting speed pair, 1 (slow) ... 5 (fast); used by Respiration and Neon.        [W]
    public static let ledSpeed: UInt16 = 0x005C
    /// Button mapping table: 16 buttons x 4 bytes.                                      [R][O]
    public static let keyMatrix: UInt16 = 0x0060
    /// Per-button keyboard combo blocks: 0x20 bytes each, 16 blocks.                    [R][O]
    public static let comboKeys: UInt16 = 0x0100
    public static let comboKeyStride: UInt16 = 0x0020
    /// Macro area: 0x180 bytes per slot; format in OnboardMacro.swift.                  [W dump]
    public static let macros: UInt16 = 0x0300
    public static let macroStride: UInt16 = 0x0180

    public static func dpiLevel(_ i: Int) -> UInt16 { dpiLevels + UInt16(i * 4) }
    public static func dpiColor(_ i: Int) -> UInt16 { dpiColors + UInt16(i * 4) }
    public static func button(_ i: Int) -> UInt16 { keyMatrix + UInt16(i * 4) }
    public static func combo(_ i: Int) -> UInt16 { comboKeys + UInt16(i) * comboKeyStride }

    /// Regions the app backs up before its first write, and that the Lab tab dumps.
    public static let backupRegions: [(start: UInt16, length: Int)] = [
        (0x0000, 0x00A0),   // settings + key matrix
        (0x00A0, 0x0060),   // whatever lives above the key matrix ("MainRGB" at 0xA0 per [O])
        (0x0100, 0x0200),   // keyboard combo blocks
        (0x0300, 0x0180 * 16),   // onboard macro slots, one per button
    ]
}

/// The 16 programmable inputs in the order the key matrix stores them.               [R]
public enum PhysicalButton: Int, CaseIterable, Identifiable, Codable, Sendable {
    case side1 = 0, side2, side3, side4, side5, side6
    case right, left
    case side7, side8
    case middle, fire
    case side9, side10, side11, side12

    public var id: Int { rawValue }

    public var name: String {
        switch self {
        case .left: return "Left click"
        case .right: return "Right click"
        case .middle: return "Wheel click"
        case .fire: return "Fire button"
        default: return "Side \(sideNumber!)"
        }
    }

    /// 1...12 for the side grid, nil for the others.
    public var sideNumber: Int? {
        switch self {
        case .side1: return 1
        case .side2: return 2
        case .side3: return 3
        case .side4: return 4
        case .side5: return 5
        case .side6: return 6
        case .side7: return 7
        case .side8: return 8
        case .side9: return 9
        case .side10: return 10
        case .side11: return 11
        case .side12: return 12
        default: return nil
        }
    }

    /// Display order: the side grid first, then the top buttons.
    public static let displayOrder: [PhysicalButton] = [
        .side1, .side2, .side3, .side4, .side5, .side6,
        .side7, .side8, .side9, .side10, .side11, .side12,
        .left, .right, .middle, .fire,
    ]
}
