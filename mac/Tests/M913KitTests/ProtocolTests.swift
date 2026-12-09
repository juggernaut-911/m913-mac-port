import XCTest
@testable import M913Kit

/// Vectors are real frames: the first block was exchanged with the dongle on Windows,
/// the rest are captured packets published by dokutan/mouse_m908.
final class ProtocolTests: XCTestCase {
    private func hex(_ s: String) -> [UInt8] { s.split(separator: " ").map { UInt8($0, radix: 16)! } }

    func testFramesSeenOnTheRealDongle() {
        XCTAssertEqual(M913Protocol.frame(.status), hex("08 03 00 00 00 00 00 00 00 00 00 00 00 00 00 00 4a"))
        XCTAssertEqual(M913Protocol.frame(.handshake, data: M913Protocol.handshakeMagic),
                       hex("08 01 00 00 00 04 34 2e 4c 57 00 00 00 00 00 00 43"))
        XCTAssertEqual(M913Protocol.frame(.readMemory, address: 0, length: 10),
                       hex("08 08 00 00 00 0a 00 00 00 00 00 00 00 00 00 00 3b"))
        // Replies the dongle sent back, December 2026.
        XCTAssertTrue(M913Protocol.isValidReply(hex("09 03 00 00 00 01 00 00 00 00 00 00 00 00 00 00 48")))
        XCTAssertTrue(M913Protocol.isValidReply(hex("09 01 00 00 00 04 67 a8 3b 90 00 00 00 00 00 00 6d")))
        XCTAssertTrue(M913Protocol.isValidReply(hex("09 02 00 00 00 01 01 00 00 00 00 00 00 00 00 00 48")))
    }

    func testButtonMatrixMatchesCapture() {
        // 08 07 00 00 78 08 | 01 02 00 52 | 01 01 00 53 : right click then left click
        let f = M913Protocol.writeFrames(address: 0x0078, bytes: OnboardAction.mouse(.right).matrixBytes + OnboardAction.mouse(.left).matrixBytes)
        XCTAssertEqual(f.first, hex("08 07 00 00 78 08 01 02 00 52 01 01 00 53 00 00 1c"))
        XCTAssertEqual(OnboardAction.fire(interval: 0x14, count: 3).matrixBytes, hex("04 14 03 3a"))
        XCTAssertEqual(OnboardAction.keyCombo(modifiers: [], keys: []).matrixBytes, hex("05 00 00 50"))
        XCTAssertEqual(OnboardAction.decode(matrix: hex("01 08 00 4c")), .mouse(.back))
    }

    func testComboBlockMatchesCapture() {
        // Button 6 -> "a". The reference notes print the last byte as 0x47, but their code
        // (and the frame checksum rule) give 0x48; the "b" capture below confirms the rule.
        let block = ComboBlock.encode(modifiers: [], keys: [0x04])
        XCTAssertEqual(M913Protocol.writeFrames(address: MemoryMap.combo(PhysicalButton.side6.rawValue), bytes: block).first,
                       hex("08 07 00 01 a0 08 02 81 04 00 41 04 00 89 00 00 48"))
        XCTAssertEqual(M913Protocol.writeFrames(address: 0x01A0, bytes: ComboBlock.encode(modifiers: [], keys: [0x05])).first,
                       hex("08 07 00 01 a0 08 02 81 05 00 41 05 00 87 00 00 48"))
        // Button 6 -> Shift+a: first frame of the capture.
        let shifted = ComboBlock.encode(modifiers: .leftShift, keys: [0x04])
        XCTAssertEqual(Array(shifted.prefix(10)), hex("04 80 02 00 81 04 00 40 02 00"))
        let decoded = ComboBlock.decode(shifted)
        XCTAssertEqual(decoded?.modifiers, .leftShift)
        XCTAssertEqual(decoded?.keys, [0x04])
    }

    func testDPIMatchesCapture() {
        // 08 07 00 00 0c 08 | 00 00 00 55 | 02 02 00 51 : 100 and 200 DPI
        let a = DPILevel(x: 100, y: 100, color: RGB(0, 0, 0)).bytes
        let b = DPILevel(x: 200, y: 200, color: RGB(0, 0, 0)).bytes
        XCTAssertEqual(M913Protocol.writeFrames(address: MemoryMap.dpiLevels, bytes: a + b).first,
                       hex("08 07 00 00 0c 08 00 00 00 55 02 02 00 51 00 00 88"))
        XCTAssertEqual(DPITable.codes[16000], 0xbd)
        XCTAssertEqual(DPITable.nearest(1234), 1200)
    }

    func testDecodeRoundTrip() {
        var c = OnboardConfig()
        c.pollingRate = .hz500
        c.buttons[.side3] = .keyCombo(modifiers: .leftGUI, keys: [0x06])
        c.buttons[.side4] = .dpiUp
        var image: [UInt16: UInt8] = [:]
        for w in c.writes() { for (i, b) in w.bytes.enumerated() { image[w.address + UInt16(i)] = b } }
        let d = OnboardConfig.decode(memory: image)
        XCTAssertEqual(d.pollingRate, .hz500)
        XCTAssertEqual(d.buttons[.side3], .keyCombo(modifiers: .leftGUI, keys: [0x06]))
        XCTAssertEqual(d.buttons[.side4], .dpiUp)
        XCTAssertEqual(d.dpiLevels.map(\.x), c.dpiLevels.map(\.x))
        XCTAssertTrue(d.warnings.isEmpty)
    }
}
