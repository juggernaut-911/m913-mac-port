import XCTest
@testable import M913Kit

/// Real memory read from Rameel's M913 on 9 December 2026 (dumps/mem-20261209-120703.txt).
/// Rows that were all 0xFF are left out; empty memory decodes the same either way.
final class RealDumpTests: XCTestCase {
    static let rows: [(String, String)] = [
        ("0000", "084d0550005500550055"),
        ("000a", "00550b0b003f17170027"),
        ("0014", "2f2f00f75f5f0097bdbd"),
        ("001e", "00dbbdbd00dbbdbd00db"),
        ("0028", "bdbd00dbff0000560000"),
        ("0032", "ff5600ff0056ffff0057"),
        ("003c", "ff557d849200ffc4ff7d"),
        ("0046", "7d5c7d7dff5c005580d5"),
        ("0050", "035200550000ff560253"),
        ("005a", "80d50352005505000050"),
        ("0064", "05000050050000500500"),
        ("006e", "00500500005005000050"),
        ("0078", "01020052010100530500"),
        ("0082", "00500500005001040050"),
        ("008c", "0414033a050000500500"),
        ("0096", "00500500005005000050"),
        ("00a0", "04ff000013ff400055ff"),
        ("0100", "02812c00412c00390100"),
        ("010a", "4119009bffffffffffff"),
        ("011e", "ffff02815000415000f1"),
        ("0128", "080041140095ffffffff"),
        ("013c", "ffffffff028152004152"),
        ("0146", "00ed080041140095ffff"),
        ("015a", "ffffffffffff04800400"),
        ("0164", "812b00400400412b0071"),
        ("0178", "ffffffffffffffff0281"),
        ("0182", "4f00414f00f30100411a"),
        ("018c", "0099ffffffffffffffff"),
        ("01a0", "02815100415100ef0400"),
        ("01aa", "411f0089ffffffffffff"),
        ("01fa", "ffffffffffff04800100"),
        ("0204", "8150004001004150002d"),
        ("020e", "0200411000e7ffffffff"),
        ("0218", "ffffffffffffffff0480"),
        ("0222", "02008150004002004150"),
        ("022c", "002bffffffffffffffff"),
        ("027c", "ffffffff028113004113"),
        ("0286", "006b040041200087ffff"),
        ("029a", "ffffffffffff04800100"),
        ("02a4", "814f00400100414f002f"),
        ("02ae", "0200412b00b1ffffffff"),
        ("02b8", "ffffffffffffffff0480"),
        ("02c2", "0200814f00400200414f"),
        ("02cc", "002dffffffffffffffff"),
        ("02e0", "028111004111006f0400"),
        ("02ea", "41210085ffffffffffff"),
        ("047c", "ffffffff16560061006c"),
        ("0486", "006800650069006d0048"),
        ("0490", "00650061006c00000000"),
        ("049a", "00000000000e813e0000"),
        ("04a4", "03413e000003810b0000"),
        ("04ae", "03410b00000381080000"),
        ("04b8", "03810400000341080000"),
        ("04c2", "034104000003810f0000"),
        ("04cc", "03410f00000381280000"),
        ("04d6", "034128000003813e0000"),
        ("04e0", "03413e0000033b000000")
    ]

    static var image: [UInt16: UInt8] {
        var m: [UInt16: UInt8] = [:]
        for (addr, hex) in rows {
            let base = UInt16(addr, radix: 16)!
            var i = hex.startIndex
            var offset: UInt16 = 0
            while i < hex.endIndex {
                let j = hex.index(i, offsetBy: 2)
                m[base + offset] = UInt8(hex[i..<j], radix: 16)!
                i = j; offset += 1
            }
        }
        // Fill the gaps the fixture skipped with 0xFF, as the mouse returned them.
        for region in MemoryMap.backupRegions {
            for k in 0..<region.length where m[region.start + UInt16(k)] == nil { m[region.start + UInt16(k)] = 0xFF }
        }
        return m
    }

    func testDecodesRealSettings() {
        let c = OnboardConfig.decode(memory: Self.image)
        XCTAssertEqual(c.warnings, [])
        XCTAssertEqual(c.enabledDPILevels, 5)
        XCTAssertEqual(c.dpiLevels.map(\.x), [1000, 2000, 4000, 8000, 16000])
        XCTAssertEqual(c.dpiLevels[0].color, RGB(255, 0, 0))
        XCTAssertEqual(c.lighting.color, RGB(0, 0, 255))
        XCTAssertEqual(c.buttons[.left], .mouse(.left))
        XCTAssertEqual(c.buttons[.right], .mouse(.right))
        XCTAssertEqual(c.buttons[.middle], .mouse(.middle))
        XCTAssertEqual(c.buttons[.fire], .fire(interval: 0x14, count: 3))
        XCTAssertEqual(c.buttons[.side1], .keyCombo(modifiers: [], keys: [0x2C]))              // Space
        XCTAssertEqual(c.buttons[.side4], .keyCombo(modifiers: .leftAlt, keys: [0x2B]))        // Alt+Tab
        XCTAssertEqual(c.buttons[.side7], .keyCombo(modifiers: .leftControl, keys: [0x50]))    // Ctrl+Left
        XCTAssertEqual(c.buttons[.side11], .keyCombo(modifiers: .leftShift, keys: [0x4F]))     // Shift+Right
        XCTAssertEqual(c.buttons[.side12], .keyCombo(modifiers: [], keys: [0x11]))             // N
        XCTAssertEqual(c.macros.count, 1)
        XCTAssertEqual(c.macros.first?.name, "ValheimHeal")
        XCTAssertEqual(c.macros.first?.slot, 1)
        XCTAssertEqual(c.macros.first?.events.count, 14)
    }

    func testReEncodingMatchesTheMouseByteForByte() {
        let image = Self.image
        let c = OnboardConfig.decode(memory: image)
        // Button table and every combo block the app would write must equal what the mouse holds.
        for w in c.writes(sections: [.buttons]) {
            for (i, b) in w.bytes.enumerated() {
                XCTAssertEqual(image[w.address + UInt16(i)], b, "\(w.what) byte \(i)")
            }
        }
        // DPI values and colours for the five used levels.
        for w in c.writes(sections: [.performance]) where w.what.hasPrefix("DPI levels") || w.what == "DPI colours" {
            for (i, b) in w.bytes.enumerated() { XCTAssertEqual(image[w.address + UInt16(i)], b, "\(w.what) byte \(i)") }
        }
        // The macro slot.
        let macro = c.macros[0]
        let base = OnboardMacro.address(slot: macro.slot)
        for (i, b) in macro.bytes.enumerated() { XCTAssertEqual(image[base + UInt16(i)], b, "macro byte \(i)") }
    }
}
