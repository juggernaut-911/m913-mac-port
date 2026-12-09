// IOKit transport for the M913 on macOS.
//
// macOS exposes one IOHIDDevice per USB interface (Windows splits each top-level
// collection into its own device). The dongle's interface 1 carries the keyboard
// collection the side buttons type through AND the vendor collections the config
// protocol uses, so a single IOHIDDevice handles both jobs here.
//
// UNTESTED ON macOS: written against the transport verified on Windows.

#if canImport(IOKit)
import Foundation
import IOKit
import IOKit.hid

public enum M913Error: Error, LocalizedError {
    case notConnected
    case openFailed(IOReturn)
    case sendFailed(IOReturn)
    case timeout(command: UInt8, address: UInt16)
    case badReply([UInt8])
    case verifyFailed(address: UInt16)
    case permissionDenied

    public var errorDescription: String? {
        switch self {
        case .notConnected: return "The M913 receiver is not connected."
        case .openFailed(let r): return String(format: "Could not open the receiver (IOReturn 0x%08x). Check Input Monitoring permission.", r)
        case .sendFailed(let r): return String(format: "Sending to the receiver failed (IOReturn 0x%08x).", r)
        case .timeout(let c, let a): return String(format: "No reply to command 0x%02x at 0x%04x. Wake the mouse (move it) and try again.", c, a)
        case .badReply(let r): return "Malformed reply: " + r.map { String(format: "%02x", $0) }.joined(separator: " ")
        case .verifyFailed(let a): return String(format: "Read-back did not match what was written at 0x%04x.", a)
        case .permissionDenied: return "Input Monitoring permission is needed to talk to the mouse."
        }
    }
}

/// Raw HID input from the mouse's keyboard and consumer collections, used by the remapper.
public struct M913InputEvent: Sendable {
    public let usagePage: UInt32
    public let usage: UInt32
    public let pressed: Bool
}

public final class M913Device: @unchecked Sendable {
    public static let shared = M913Device()

    /// Called on the HID thread when the receiver appears or disappears.
    public var onConnectionChange: ((Bool) -> Void)?
    /// Called on the HID thread for every key or consumer-control change from the mouse.
    public var onInput: ((M913InputEvent) -> Void)?
    /// Called on the HID thread for every raw frame sent or received (for the Lab tab).
    public var onTraffic: ((_ outgoing: Bool, _ bytes: [UInt8]) -> Void)?

    public private(set) var isConnected = false
    public private(set) var isSeized = false
    public private(set) var productID: Int = 0

    private var manager: IOHIDManager?
    private var configDevice: IOHIDDevice?
    private var hidThread: Thread?
    private var runLoop: CFRunLoop?
    private let reportBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    private let replyLock = NSCondition()
    private var pendingReplies: [[UInt8]] = []
    private let transactionQueue = DispatchQueue(label: "m913.transactions")
    private var wantSeize = false

    private init() {}

    // MARK: Permissions

    public static var hasInputMonitoringAccess: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    public static func requestInputMonitoringAccess() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    // MARK: Lifecycle

    /// Starts watching for the receiver on a dedicated run loop thread.
    /// - Parameter seize: open the receiver exclusively so its key presses reach only this app
    ///   (needed by the remapper so side buttons do not also type "1", "2", ...).
    public func start(seize: Bool) {
        wantSeize = seize
        guard hidThread == nil else { reopen(); return }
        let ready = DispatchSemaphore(value: 0)
        let t = Thread { [weak self] in
            guard let self else { return }
            self.runLoop = CFRunLoopGetCurrent()
            self.setUpManager()
            ready.signal()
            CFRunLoopRun()
        }
        t.name = "M913 HID"
        t.qualityOfService = .userInteractive
        hidThread = t
        t.start()
        ready.wait()
    }

    /// Switches between shared and exclusive access.
    public func setSeize(_ seize: Bool) {
        guard seize != wantSeize else { return }
        wantSeize = seize
        reopen()
    }

    private func reopen() {
        guard let rl = runLoop else { return }
        CFRunLoopPerformBlock(rl, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            guard let self, let dev = self.configDevice else { return }
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
            self.open(dev)
        }
        CFRunLoopWakeUp(rl)
    }

    private func setUpManager() {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [M913Protocol.productIDWireless, M913Protocol.productIDWired].map {
            [kIOHIDVendorIDKey as String: M913Protocol.vendorID, kIOHIDProductIDKey as String: $0]
        }
        IOHIDManagerSetDeviceMatchingMultiple(m, matches as CFArray)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(m, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<M913Device>.fromOpaque(ctx).takeUnretainedValue().deviceAppeared(device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<M913Device>.fromOpaque(ctx).takeUnretainedValue().deviceRemoved(device)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = m
    }

    /// The config interface is the one with a feature report (vendor page 0xFF02 report 8).
    private func isConfigInterface(_ d: IOHIDDevice) -> Bool {
        if let n = IOHIDDeviceGetProperty(d, kIOHIDMaxFeatureReportSizeKey as CFString) as? Int, n >= 17 { return true }
        if let pairs = IOHIDDeviceGetProperty(d, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Int]] {
            return pairs.contains { $0[kIOHIDDeviceUsagePageKey as String] == 0xFF02 }
        }
        return false
    }

    private func deviceAppeared(_ d: IOHIDDevice) {
        guard isConfigInterface(d) else { return }
        productID = (IOHIDDeviceGetProperty(d, kIOHIDProductIDKey as CFString) as? Int) ?? 0
        configDevice = d
        open(d)
    }

    private func open(_ d: IOHIDDevice) {
        let opts = wantSeize ? IOOptionBits(kIOHIDOptionsTypeSeizeDevice) : IOOptionBits(kIOHIDOptionsTypeNone)
        let r = IOHIDDeviceOpen(d, opts)
        isSeized = (r == kIOReturnSuccess) && wantSeize
        guard r == kIOReturnSuccess else {
            NSLog("M913: IOHIDDeviceOpen failed 0x%08x", r)
            isConnected = false
            onConnectionChange?(false)
            return
        }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(d, reportBuffer, 64, { ctx, _, _, _, reportID, report, length in
            guard let ctx else { return }
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            Unmanaged<M913Device>.fromOpaque(ctx).takeUnretainedValue().gotReport(id: reportID, bytes: bytes)
        }, ctx)
        IOHIDDeviceRegisterInputValueCallback(d, { ctx, _, _, value in
            guard let ctx else { return }
            Unmanaged<M913Device>.fromOpaque(ctx).takeUnretainedValue().gotValue(value)
        }, ctx)
        IOHIDDeviceScheduleWithRunLoop(d, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        isConnected = true
        onConnectionChange?(true)
    }

    private func deviceRemoved(_ d: IOHIDDevice) {
        guard let current = configDevice, d === current else { return }
        configDevice = nil
        isConnected = false
        isSeized = false
        onConnectionChange?(false)
    }

    private func gotReport(id: UInt32, bytes: [UInt8]) {
        // macOS may or may not include the report ID as byte 0. Normalise to "ID first".
        var frame = bytes
        if frame.first != UInt8(truncatingIfNeeded: id) { frame.insert(UInt8(truncatingIfNeeded: id), at: 0) }
        guard frame.first == M913Protocol.replyReportID else { return }
        onTraffic?(false, frame)
        replyLock.lock()
        pendingReplies.append(frame)
        replyLock.signal()
        replyLock.unlock()
    }

    private func gotValue(_ value: IOHIDValue) {
        let el = IOHIDValueGetElement(value)
        let page = IOHIDElementGetUsagePage(el)
        let usage = IOHIDElementGetUsage(el)
        guard page == 0x07 || page == 0x0C else { return }
        // Keyboard array slots report usage 0xFFFFFFFF / 0x00 / 0x01 for "nothing"; skip them.
        guard usage >= 0x04, usage != 0xFFFFFFFF else { return }
        let pressed = IOHIDValueGetIntegerValue(value) != 0
        onInput?(M913InputEvent(usagePage: page, usage: usage, pressed: pressed))
    }

    // MARK: Transactions

    /// Sends one frame and waits for the matching reply.
    public func transact(_ frame: [UInt8], timeout: TimeInterval = 0.8) throws -> [UInt8] {
        try transactionQueue.sync {
            guard let d = configDevice, isConnected else { throw M913Error.notConnected }
            replyLock.lock(); pendingReplies.removeAll(); replyLock.unlock()
            onTraffic?(true, frame)
            let r = frame.withUnsafeBufferPointer { p in
                IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, CFIndex(frame[0]), p.baseAddress!, frame.count)
            }
            guard r == kIOReturnSuccess else { throw M913Error.sendFailed(r) }
            let deadline = Date().addingTimeInterval(timeout)
            replyLock.lock(); defer { replyLock.unlock() }
            while true {
                if let i = pendingReplies.firstIndex(where: { $0.count >= 6 && $0[1] == frame[1] && $0[3] == frame[3] && $0[4] == frame[4] }) {
                    let reply = pendingReplies.remove(at: i)
                    guard M913Protocol.isValidReply(reply) else { throw M913Error.badReply(reply) }
                    return reply
                }
                if !replyLock.wait(until: deadline) {
                    throw M913Error.timeout(command: frame[1], address: UInt16(frame[3]) << 8 | UInt16(frame[4]))
                }
            }
        }
    }

    /// Sends a frame, trying again up to `attempts` times if the reply is lost.
    /// Replaying the Mac app's restore on the real mouse from Windows (9 Dec 2026) lost
    /// one reply in about 1,400 frames, so a single timeout must not fail a whole save.
    /// Every request is safe to repeat: reads and writes carry their own address.
    public func send(_ frame: [UInt8], attempts: Int = 4) throws -> [UInt8] {
        var lastError: Error = M913Error.notConnected
        for _ in 0..<attempts {
            do { return try transact(frame) } catch let e as M913Error {
                guard case .timeout = e else { throw e }
                lastError = e
            }
        }
        throw lastError
    }

    public func command(_ c: M913Command, data: [UInt8] = []) throws -> [UInt8] {
        try send(M913Protocol.frame(c, data: data))
    }

    /// Reads `length` bytes of config memory starting at `address`.
    public func read(address: UInt16, length: Int) throws -> [UInt8] {
        var out: [UInt8] = []
        var a = address
        var left = length
        while left > 0 {
            let n = min(M913Protocol.maxChunk, left)
            let reply = try send(M913Protocol.frame(.readMemory, address: a, length: UInt8(n)))
            out += reply[6..<(6 + n)]
            a &+= UInt16(n); left -= n
        }
        return out
    }

    /// Writes bytes, then reads them back to confirm.
    public func write(address: UInt16, bytes: [UInt8], verify: Bool = true) throws {
        for f in M913Protocol.writeFrames(address: address, bytes: bytes) { _ = try send(f) }
        if verify {
            let back = try read(address: address, length: bytes.count)
            if back != bytes { throw M913Error.verifyFailed(address: address) }
        }
    }

    /// Opening sequence used by the reference tool before reads.
    public func beginSession() throws {
        _ = try command(.status)
        _ = try command(.handshake, data: M913Protocol.handshakeMagic)
    }

    /// Closes a session. Returns battery percent if the reply carries it.
    @discardableResult
    public func endSession() throws -> Int? {
        let r = try command(.finish)
        let level = Int(r[6])
        return level <= 10 ? level * 10 : nil
    }

    /// Reads every known region into an address-keyed image.
    public func readImage(regions: [(start: UInt16, length: Int)] = MemoryMap.backupRegions) throws -> [UInt16: UInt8] {
        var image: [UInt16: UInt8] = [:]
        for region in regions {
            let bytes = try read(address: region.start, length: region.length)
            for (i, b) in bytes.enumerated() { image[region.start + UInt16(i)] = b }
        }
        return image
    }
}
#endif
