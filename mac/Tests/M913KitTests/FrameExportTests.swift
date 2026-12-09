// Exports the exact frames the Mac app would send for two real jobs, so they can be
// replayed against the actual mouse from the Windows PC (tools/replay.py):
//
//   1-change.json   edit settings the way the Buttons, Lighting and DPI tabs would
//   2-restore.json  "Restore first backup", using the real dump as the backup
//
// Runs only when M913_EXPORT_DIR is set (the CI workflow sets it).
// The session steps mirror M913Device: beginSession = status + handshake,
// write = write frames then read back, endSession = finish.

import XCTest
@testable import M913Kit

final class FrameExportTests: XCTestCase {
    struct Step: Encodable {
        var what: String
        var send: [String]          // frames to send in order, hex
        var address: Int? = nil     // for writes: where to read back
        var expect: String? = nil   // for writes: bytes the read-back must equal, hex
    }

    private func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }

    private func session(_ writes: [(UInt16, [UInt8], String)]) -> [Step] {
        var steps = [
            Step(what: "status", send: [hex(M913Protocol.frame(.status))]),
            Step(what: "handshake", send: [hex(M913Protocol.frame(.handshake, data: M913Protocol.handshakeMagic))]),
        ]
        for (address, bytes, what) in writes {
            steps.append(Step(what: what, send: M913Protocol.writeFrames(address: address, bytes: bytes).map(hex),
                              address: Int(address), expect: hex(bytes)))
        }
        steps.append(Step(what: "finish", send: [hex(M913Protocol.frame(.finish))]))
        return steps
    }

    /// The edits a user would make on the Mac. Mirrors AppState.assignOnboardMacro for the macro.
    static func editedConfig() -> OnboardConfig {
        var c = OnboardConfig.decode(memory: RealDumpTests.image)
        c.pollingRate = .hz1000
        c.lighting.mode = .neon
        c.lighting.speed = 5
        c.lighting.color = RGB(0, 255, 0)
        c.buttons[.side3] = .keyCombo(modifiers: .leftGUI, keys: [0x06])     // Command + C
        c.buttons[.side12] = .media(0x0192)                                    // Calculator
        var heal = c.macros.first { $0.name == "ValheimHeal" }!
        heal.slot = PhysicalButton.fire.rawValue
        c.macros.removeAll { $0.slot == heal.slot }
        c.macros.append(heal)
        c.buttons[.fire] = .macro(slot: UInt8(heal.slot), repeat: .untilReleased)
        return c
    }

    func testExportReplayPlans() throws {
        guard let dir = ProcessInfo.processInfo.environment["M913_EXPORT_DIR"] else {
            throw XCTSkip("set M913_EXPORT_DIR to export replay plans")
        }
        let url = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]

        let change = Self.editedConfig().writes().map { ($0.address, $0.bytes, $0.what) }
        try enc.encode(session(change)).write(to: url.appendingPathComponent("1-change.json"))

        // AppState.restoreBackup: every backup region, gaps as 0xFF.
        let image = RealDumpTests.image
        let restore = MemoryMap.backupRegions.map { r in
            (r.start, (0..<r.length).map { image[r.start + UInt16($0)] ?? 0xFF },
             String(format: "backup 0x%04x", r.start))
        }
        try enc.encode(session(restore)).write(to: url.appendingPathComponent("2-restore.json"))
    }

    /// The edited config must decode back to itself, so a read after the write shows the edits.
    func testEditedConfigRoundTrips() {
        let c = Self.editedConfig()
        var mem = RealDumpTests.image
        for w in c.writes() { for (i, b) in w.bytes.enumerated() { mem[w.address + UInt16(i)] = b } }
        let d = OnboardConfig.decode(memory: mem)
        XCTAssertEqual(d.pollingRate, .hz1000)
        XCTAssertEqual(d.lighting.mode, .neon)
        XCTAssertEqual(d.lighting.color, RGB(0, 255, 0))
        XCTAssertEqual(d.buttons[.side3], .keyCombo(modifiers: .leftGUI, keys: [0x06]))
        XCTAssertEqual(d.buttons[.side12], .media(0x0192))
        XCTAssertEqual(d.buttons[.fire], .macro(slot: 11, repeat: .untilReleased))
        XCTAssertEqual(d.macros.first { $0.slot == 11 }?.name, "ValheimHeal")
    }
}
