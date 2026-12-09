// M913 configuration protocol: framing, checksums and field codecs.
//
// Transport (verified on Windows against the real dongle, 25A7:FA07):
//   * Requests go out as HID FEATURE report ID 0x08 (16 payload bytes, 17 with the ID)
//     on the dongle's interface 1 (vendor usage page 0xFF02).
//   * Replies come back as INPUT report ID 0x09 on the same interface
//     (vendor usage page 0xFF01).
//
// Frame layout (17 bytes, including the report ID):
//   [0]  report ID (0x08 out, 0x09 in)
//   [1]  command
//   [2]  0x00
//   [3]  address high byte
//   [4]  address low byte
//   [5]  data length (max 10)
//   [6..15] data
//   [16] checksum = 0x55 - sum(bytes 0...15)   (mod 256)

import Foundation

public enum M913Command: UInt8, CaseIterable, Sendable {
    /// Dongle handshake. Request data "4.LW" style magic; dongle replies with 4 bytes. Verified.
    case handshake = 0x01
    /// Unknown mode switch, sent with data [0x01] before reads by the reference tool. Verified to be answered.
    case mode = 0x02
    /// Status query. Reply byte 5 = 0x01 on this PC (believed: receiver online). Verified to be answered.
    case status = 0x03
    /// End of transaction / commit. Reply byte 6 carries the battery level in tens of percent.
    case finish = 0x04
    /// Write config memory.
    case writeMemory = 0x07
    /// Read config memory (the mouse must be awake; the dongle forwards it over 2.4 GHz).
    case readMemory = 0x08
}

public enum M913Protocol {
    public static let vendorID: Int = 0x25A7
    public static let productIDWireless: Int = 0xFA07
    public static let productIDWired: Int = 0xFA08
    public static let requestReportID: UInt8 = 0x08
    public static let replyReportID: UInt8 = 0x09
    public static let frameLength = 17
    public static let maxChunk = 10

    /// 0x55 minus the byte sum, wrapping. Used for frames and for stored fields.
    public static func checksum<S: Sequence>(_ bytes: S) -> UInt8 where S.Element == UInt8 {
        var sum: UInt8 = 0
        for b in bytes { sum = sum &+ b }
        return 0x55 &- sum
    }

    /// Builds a 17 byte request frame (report ID included).
    public static func frame(_ command: M913Command, address: UInt16 = 0, length: UInt8? = nil, data: [UInt8] = []) -> [UInt8] {
        precondition(data.count <= maxChunk, "M913 frames carry at most 10 data bytes")
        var f = [UInt8](repeating: 0, count: frameLength)
        f[0] = requestReportID
        f[1] = command.rawValue
        f[3] = UInt8(address >> 8)
        f[4] = UInt8(address & 0xFF)
        f[5] = length ?? UInt8(data.count)
        for (i, b) in data.enumerated() { f[6 + i] = b }
        f[16] = checksum(f[0..<16])
        return f
    }

    /// True if a reply frame has the expected ID and a valid checksum.
    public static func isValidReply(_ r: [UInt8]) -> Bool {
        r.count >= frameLength && r[0] == replyReportID && checksum(r[0..<16]) == r[16]
    }

    /// Splits a contiguous write into 10 byte frames.
    public static func writeFrames(address: UInt16, bytes: [UInt8]) -> [[UInt8]] {
        var frames: [[UInt8]] = []
        var offset = 0
        while offset < bytes.count {
            let n = min(maxChunk, bytes.count - offset)
            frames.append(frame(.writeMemory, address: address &+ UInt16(offset), data: Array(bytes[offset..<offset + n])))
            offset += n
        }
        return frames
    }

    /// The handshake magic the reference tool sends (`08 01 00 00 00 04 34 2e 4c 57`).
    public static let handshakeMagic: [UInt8] = [0x34, 0x2E, 0x4C, 0x57]
}

/// Stored fields carry their own checksum: the last byte is 0x55 minus the sum of the others.
public enum Field {
    /// [value, 0x55 - value]
    public static func pair(_ v: UInt8) -> [UInt8] { [v, 0x55 &- v] }

    /// Appends the field checksum.
    public static func sealed(_ bytes: [UInt8]) -> [UInt8] { bytes + [M913Protocol.checksum(bytes)] }

    /// True if the last byte is the checksum of the rest.
    public static func isSealed(_ bytes: [UInt8]) -> Bool {
        guard let last = bytes.last else { return false }
        return M913Protocol.checksum(bytes.dropLast()) == last
    }
}
