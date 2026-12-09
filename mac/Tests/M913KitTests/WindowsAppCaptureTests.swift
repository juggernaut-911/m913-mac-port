// Values the official Redragon app wrote to this mouse on 9 December 2026, one setting
// changed at a time and read back with tools/m913cli.py (dumps/ holds the snapshots).
// Each test checks that the Mac app writes the same bytes and reads them back the same.

import XCTest
@testable import M913Kit

final class WindowsAppCaptureTests: XCTestCase {
    private func hex(_ s: String) -> [UInt8] { s.split(separator: " ").map { UInt8($0, radix: 16)! } }

    func testButtonEntries() {
        let cases: [(OnboardAction, String)] = [
            (.disabled, "00 00 00 55"),
            (.dpiCycle, "02 01 00 52"),
            (.fire(interval: 0x14, count: 3), "04 14 03 3a"),       // Fire key, speed 20, times 3
            (.fire(interval: 0x32, count: 3), "04 32 03 1c"),       // Three click
            (.fire(interval: 0xFF, count: 3), "04 ff 03 4f"),       // Fire key, speed 255
            (.pollingRateCycle, "07 00 00 4e"),
            (.lightingToggle, "08 00 00 4d"),
            (.media(0xCD), "05 00 00 50"),
            (.macro(slot: 0x0B, repeat: .times(1)), "06 0b 01 43"),
            (.macro(slot: 0x0B, repeat: .untilReleased), "06 0b fe 46"),
            (.macro(slot: 0x0B, repeat: .untilAnyKey), "06 0b ff 45"),
        ]
        for (action, bytes) in cases {
            XCTAssertEqual(action.matrixBytes, hex(bytes), "\(action)")
            if case .media = action { continue }   // media reads back as a combo until its block is read
            XCTAssertEqual(OnboardAction.decode(matrix: hex(bytes)), action, bytes)
        }
    }

    func testMediaBlocks() {
        XCTAssertEqual(ComboBlock.encode(media: 0x00CD), hex("02 82 cd 00 42 cd 00 f5"))   // Play/Pause
        XCTAssertEqual(ComboBlock.encode(media: 0x0192), hex("02 82 92 01 42 92 01 69"))   // Calculator
        XCTAssertEqual(ComboBlock.decodeAction(hex("02 82 92 01 42 92 01 69")), .media(0x0192))
        XCTAssertEqual(ComboBlock.decodeAction(hex("02 81 11 00 41 11 00 6f")), .keyCombo(modifiers: [], keys: [0x11]))
    }

    func testMediaRoundTripThroughMemory() {
        var c = OnboardConfig()
        c.buttons[.fire] = .media(0x0192)
        var mem: [UInt16: UInt8] = [:]
        for w in c.writes(sections: [.buttons]) {
            for (i, b) in w.bytes.enumerated() { mem[w.address + UInt16(i)] = b }
        }
        XCTAssertEqual(OnboardConfig.decode(memory: mem).buttons[.fire], .media(0x0192))
    }

    func testMacroAssignmentWritesSlotAndEntry() {
        let heal = OnboardMacro(slot: 1, name: "ValheimHeal", events: [
            OnboardMacroEvent(pressed: true, isModifier: false, code: 0x3E, delay: 3),
            OnboardMacroEvent(pressed: false, isModifier: false, code: 0x3E, delay: 3),
        ])
        var c = OnboardConfig()
        var copy = heal; copy.slot = PhysicalButton.fire.rawValue
        c.macros = [copy]
        c.buttons[.fire] = .macro(slot: UInt8(copy.slot), repeat: .times(1))
        let writes = c.writes(sections: [.buttons])
        let slotWrite = writes.first { $0.address == 0x1380 }
        XCTAssertNotNil(slotWrite, "macro should land in slot 11 at 0x1380, as the Windows app put it")
        XCTAssertEqual(Array(slotWrite!.bytes.prefix(1)), [0x16])                 // 11 characters of UTF-16
        XCTAssertEqual(OnboardMacro.decode(slot: 11, bytes: slotWrite!.bytes + [UInt8](repeating: 0xFF, count: 0x100))?.name,
                       "ValheimHeal")
    }

    func testLightingAndPerformanceValues() {
        XCTAssertEqual(LightingMode.off.rawValue, 0)
        XCTAssertEqual(LightingMode.steady.rawValue, 1)
        XCTAssertEqual(LightingMode.breathing.rawValue, 2)
        XCTAssertEqual(LightingMode.neon.rawValue, 3)
        XCTAssertEqual(Field.pair(1), hex("01 54"))      // Steady, as written by the Windows app
        XCTAssertEqual(Field.pair(0xFF), hex("ff 56"))   // brightness max
        XCTAssertEqual(Field.pair(5), hex("05 50"))      // speed max
        XCTAssertEqual(Field.pair(PollingRate.hz1000.rawValue), hex("01 54"))
        XCTAssertEqual(Field.pair(PollingRate.hz500.rawValue), hex("02 53"))
        XCTAssertEqual(Field.pair(PollingRate.hz125.rawValue), hex("08 4d"))
    }
}
