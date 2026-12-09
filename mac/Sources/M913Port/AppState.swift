// Shared state for the UI: device status, onboard config, software settings.

import AppKit
import Foundation
import M913Kit
import ServiceManagement
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    // Device
    @Published var connected = false
    @Published var battery: Int?
    @Published var onboard = OnboardConfig()
    @Published var onboardLoaded = false
    @Published var busy = false
    @Published var status = "Looking for the M913 receiver…"
    @Published var lastError: String?

    // Permissions
    @Published var inputMonitoring = M913Device.hasInputMonitoringAccess
    @Published var accessibility = ActionPerformer.hasAccessibility

    // Software side
    @Published var software = SoftwareSettings.load() {
        didSet {
            software.save()
            RemapEngine.shared.apply(software)
        }
    }
    @Published var learningButton: Int?          // side button number being learned
    @Published var lastTrigger: Trigger?

    // Live view: buttons currently held, and a counter that ticks when the wheel turns.
    @Published var livePressed: Set<PhysicalButton> = []
    @Published var liveScroll = 0
    private var mouseMonitors: [Any] = []

    // Lab
    @Published var traffic: [String] = []
    @Published var memoryDump: [UInt16: UInt8] = [:]
    @Published var previousDump: [UInt16: UInt8] = [:]

    private let device = M913Device.shared

    func start() {
        // Test hook: M913_DEMO_IMAGE=<dump file> shows a saved memory dump as if it had
        // just been read from the mouse. Used by CI to screenshot every tab with real data.
        if let path = ProcessInfo.processInfo.environment["M913_DEMO_IMAGE"],
           let text = try? String(contentsOfFile: path, encoding: .utf8) {
            var image: [UInt16: UInt8] = [:]
            for line in text.split(whereSeparator: \.isNewline) {
                let parts = line.split(separator: " ")
                guard parts.count == 2, let base = UInt16(parts[0], radix: 16) else { continue }
                let hex = Array(parts[1])
                for i in stride(from: 0, to: hex.count - 1, by: 2) {
                    if let b = UInt8(String(hex[i...i + 1]), radix: 16) { image[base + UInt16(i / 2)] = b }
                }
            }
            onboard = OnboardConfig.decode(memory: image)
            onboardLoaded = true
            memoryDump = image
        }
        device.onConnectionChange = { [weak self] up in
            Task { @MainActor in
                self?.connected = up
                self?.status = up ? "Receiver connected" : "Receiver not found. Plug in the dongle or the cable."
                if up { self?.readFromMouse() }
            }
        }
        device.onTraffic = { [weak self] outgoing, bytes in
            let line = (outgoing ? "→ " : "← ") + bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
            Task { @MainActor in
                guard let self else { return }
                self.traffic.append(line)
                if self.traffic.count > 500 { self.traffic.removeFirst(self.traffic.count - 500) }
            }
        }
        RemapEngine.shared.onTriggerSeen = { [weak self] t in
            guard let self else { return }
            self.lastTrigger = t
            // Light up every side button that sends this key.
            for (n, trig) in self.software.buttonTriggers where trig == t { self.flash(.side(n)) }
        }
        startMouseMonitors()
        if !inputMonitoring { M913Device.requestInputMonitoringAccess() }
        device.start(seize: software.remapperEnabled)
        RemapEngine.shared.apply(software)
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshPermissions() }
        }
    }

    func refreshPermissions() {
        inputMonitoring = M913Device.hasInputMonitoringAccess
        accessibility = ActionPerformer.hasAccessibility
    }

    // MARK: Device work (runs off the main thread)

    private func run(_ label: String, _ work: @escaping @Sendable () throws -> Void) {
        busy = true
        status = label
        lastError = nil
        Task.detached {
            do {
                try work()
                await MainActor.run { self.busy = false; self.status = "Done: " + label }
            } catch {
                let message = error.localizedDescription
                await MainActor.run { self.busy = false; self.lastError = message; self.status = "Failed: " + label }
            }
        }
    }

    func readFromMouse() {
        let dev = device
        run("Reading settings from the mouse") {
            try dev.beginSession()
            let image = try dev.readImage()
            let battery = try? dev.endSession()
            let config = OnboardConfig.decode(memory: image)
            Task { @MainActor in
                self.onboard = config
                self.onboardLoaded = true
                self.battery = battery ?? nil
                self.memoryDump = image
                Backup.saveIfFirst(image)
                self.syncTriggersFromOnboard()
            }
        }
    }

    // MARK: Side button triggers

    /// Side buttons that type a single plain key are recognised by that key.
    func syncTriggersFromOnboard() {
        var s = software
        for b in PhysicalButton.allCases {
            guard let n = b.sideNumber, case .keyCombo(_, let keys)? = onboard.buttons[b], keys.count == 1 else { continue }
            s.buttonTriggers[n] = .hid(page: 0x07, usage: UInt32(keys[0]))
        }
        if s.buttonTriggers != software.buttonTriggers { software = s }
    }

    /// Side buttons the remapper cannot tell apart, because another side button sends the
    /// same key (for example Left, Control+Left and Shift+Left all arrive as Left).
    var ambiguousSideButtons: [Int] {
        var byUsage: [UInt8: [Int]] = [:]
        for b in PhysicalButton.allCases {
            guard let n = b.sideNumber, case .keyCombo(_, let keys)? = onboard.buttons[b], let k = keys.first else { continue }
            byUsage[k, default: []].append(n)
        }
        return byUsage.values.filter { $0.count > 1 }.flatMap { $0 }.sorted()
    }

    static let uniqueSideKeys: [UInt8] = Array(0x68...0x73)   // F13 ... F24

    /// Gives every side button its own key (F13 to F24) onboard, and moves what each button
    /// did before into the Default profile, so nothing changes on this Mac while the app runs.
    /// Note: the mouse keeps this setting, so on another computer the side buttons send F13 to F24.
    func makeSideButtonsRemappable() {
        var s = software
        let defaultIndex = s.profiles.firstIndex { $0.bundleIDs.isEmpty } ?? 0
        let shared = Set(ambiguousSideButtons)
        for b in PhysicalButton.allCases {
            guard let n = b.sideNumber else { continue }
            let newKey = Self.uniqueSideKeys[n - 1]
            let trigger = Trigger.hid(page: 0x07, usage: UInt32(newKey))
            // Carry over bindings made against the old key, when that key was not shared.
            if let old = s.buttonTriggers[n], old != trigger, !shared.contains(n) {
                for i in s.profiles.indices {
                    if let a = s.profiles[i].bindings[old], s.profiles[i].bindings[trigger] == nil {
                        s.profiles[i].bindings[trigger] = a
                    }
                }
            }
            // Recreate the old onboard combo as a software shortcut in the Default profile.
            if s.profiles[defaultIndex].bindings[trigger] == nil,
               case .keyCombo(let mods, let keys)? = onboard.buttons[b], let k = keys.first,
               let code = HIDKeyNames.byUsage[k]?.macKeyCode {
                s.profiles[defaultIndex].bindings[trigger] = .shortcut(Shortcut(
                    keyCode: code,
                    command: !mods.isDisjoint(with: [.leftGUI, .rightGUI]),
                    option: !mods.isDisjoint(with: [.leftAlt, .rightAlt]),
                    control: !mods.isDisjoint(with: [.leftControl, .rightControl]),
                    shift: !mods.isDisjoint(with: [.leftShift, .rightShift])))
            }
            s.buttonTriggers[n] = trigger
            onboard.buttons[b] = .keyCombo(modifiers: [], keys: [newKey])
        }
        s.remapperEnabled = true
        software = s
        writeToMouse([.buttons])
    }

    /// Copies an onboard macro into a software macro, keeping its timing.
    func importOnboardMacro(_ m: OnboardMacro) {
        var steps: [MacroStep] = []
        for e in m.events {
            if e.isModifier {
                // Expand a modifier mask into individual modifier keys.
                let codes: [(HIDModifiers, UInt16)] = [(.leftControl, 0x3B), (.leftShift, 0x38), (.leftAlt, 0x3A), (.leftGUI, 0x37),
                                                       (.rightControl, 0x3E), (.rightShift, 0x3C), (.rightAlt, 0x3D), (.rightGUI, 0x36)]
                for (bit, code) in codes where HIDModifiers(rawValue: e.code).contains(bit) {
                    steps.append(e.pressed ? .keyDown(code) : .keyUp(code))
                }
            } else if let code = HIDKeyNames.byUsage[e.code]?.macKeyCode {
                steps.append(e.pressed ? .keyDown(code) : .keyUp(code))
            }
            if e.delay > 0 { steps.append(.delay(ms: e.delay)) }
        }
        software.macros.append(Macro(name: m.name, steps: steps, repeatMode: .once))
    }

    /// Briefly lights a button in the live view (side buttons only report presses).
    func flash(_ b: PhysicalButton) {
        withAnimation(Theme.quick) { _ = livePressed.insert(b) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
            withAnimation(Theme.quick) { _ = self?.livePressed.remove(b) }
        }
    }

    /// Watches clicks and scrolling for the live view. Mouse events need no permission
    /// for this, and macOS cannot say which mouse they came from, so any mouse shows.
    private func startMouseMonitors() {
        guard mouseMonitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                           .otherMouseDown, .otherMouseUp, .scrollWheel]
        let handle: (NSEvent) -> Void = { [weak self] e in
            let type = e.type, number = e.buttonNumber
            let dy = type == .scrollWheel ? e.scrollingDeltaY : 0
            Task { @MainActor in self?.handleMouse(type: type, number: number, dy: dy) }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handle) { mouseMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { e in handle(e); return e }) { mouseMonitors.append(l) }
    }

    private func handleMouse(type: NSEvent.EventType, number: Int, dy: CGFloat) {
        let button: PhysicalButton?
        switch type {
        case .leftMouseDown, .leftMouseUp: button = .left
        case .rightMouseDown, .rightMouseUp: button = .right
        case .otherMouseDown, .otherMouseUp: button = number == 2 ? .middle : nil
        case .scrollWheel:
            if dy != 0 { liveScroll += dy > 0 ? 1 : -1 }
            return
        default: return
        }
        guard let b = button else { return }
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: livePressed.insert(b)
        default: livePressed.remove(b)
        }
    }

    /// Converts a remapper macro into one the mouse can store. Only key presses,
    /// releases, taps and waits carry over; returns nil when nothing usable is left.
    func onboardMacro(from m: Macro) -> OnboardMacro? {
        let modifierKeys: [UInt16: HIDModifiers] = [0x3B: .leftControl, 0x38: .leftShift, 0x3A: .leftAlt, 0x37: .leftGUI,
                                                    0x3E: .rightControl, 0x3C: .rightShift, 0x3D: .rightAlt, 0x36: .rightGUI]
        var events: [OnboardMacroEvent] = []
        func key(_ code: UInt16, _ down: Bool) {
            if let bit = modifierKeys[code] {
                events.append(OnboardMacroEvent(pressed: down, isModifier: true, code: bit.rawValue, delay: 3))
            } else if let k = HIDKeyNames.byMacKeyCode[code] {
                events.append(OnboardMacroEvent(pressed: down, isModifier: false, code: k.usage, delay: 3))
            }
        }
        for step in m.steps {
            switch step {
            case .keyDown(let c): key(c, true)
            case .keyUp(let c): key(c, false)
            case .tap(let sc):
                var mods: HIDModifiers = []
                if sc.control { mods.insert(.leftControl) }
                if sc.shift { mods.insert(.leftShift) }
                if sc.option { mods.insert(.leftAlt) }
                if sc.command { mods.insert(.leftGUI) }
                if !mods.isEmpty { events.append(OnboardMacroEvent(pressed: true, isModifier: true, code: mods.rawValue, delay: 3)) }
                key(sc.keyCode, true); key(sc.keyCode, false)
                if !mods.isEmpty { events.append(OnboardMacroEvent(pressed: false, isModifier: true, code: mods.rawValue, delay: 3)) }
            case .delay(let ms):
                if !events.isEmpty { events[events.count - 1].delay += ms }
            default: break
            }
        }
        guard !events.isEmpty else { return nil }
        return OnboardMacro(slot: 0, name: m.name, events: Array(events.prefix(OnboardMacro.maxEvents)))
    }

    /// Points a button at a macro the way the Windows app does: the macro is copied
    /// into the button's own slot and the button gets entry [06, slot, repeat].
    func assignOnboardMacro(_ macro: OnboardMacro, to button: PhysicalButton, repeat r: OnboardMacroRepeat) {
        var copy = macro
        copy.slot = button.rawValue
        onboard.macros.removeAll { $0.slot == copy.slot }
        onboard.macros.append(copy)
        onboard.buttons[button] = .macro(slot: UInt8(copy.slot), repeat: r)
    }

    func writeToMouse(_ sections: Set<OnboardConfig.Section>) {
        let dev = device
        let writes = onboard.writes(sections: sections)
        let hasBackup = Backup.exists
        run("Saving to the mouse") {
            try dev.beginSession()
            if !hasBackup {
                let image = try dev.readImage()
                Backup.saveIfFirst(image)
            }
            for w in writes { try dev.write(address: w.address, bytes: w.bytes) }
            _ = try? dev.endSession()
        }
    }

    func restoreBackup() {
        guard let image = Backup.load() else { lastError = "No backup found."; return }
        let dev = device
        run("Restoring the factory backup") {
            try dev.beginSession()
            for region in MemoryMap.backupRegions {
                let bytes = (0..<region.length).map { image[region.start + UInt16($0)] ?? 0xFF }
                try dev.write(address: region.start, bytes: bytes)
            }
            _ = try? dev.endSession()
        }
    }

    func dumpMemory(start: UInt16, length: Int) {
        let dev = device
        run("Dumping 0x\(String(start, radix: 16))…") {
            try dev.beginSession()
            let bytes = try dev.read(address: start, length: length)
            Task { @MainActor in
                self.previousDump = self.memoryDump
                var image = self.memoryDump
                for (i, b) in bytes.enumerated() { image[start + UInt16(i)] = b }
                self.memoryDump = image
            }
        }
    }

    func sendRaw(hex: String) {
        let bytes = hex.split(whereSeparator: { $0 == " " || $0 == "," })
            .compactMap { UInt8($0.replacingOccurrences(of: "0x", with: ""), radix: 16) }
        guard bytes.count >= 2, let cmd = M913Command(rawValue: bytes[0]) else {
            lastError = "Type: command addrHi addrLo len data… (hex). Example: 08 00 00 0a"
            return
        }
        let addr = bytes.count > 2 ? UInt16(bytes[1]) << 8 | UInt16(bytes[2]) : 0
        let len = bytes.count > 3 ? bytes[3] : 0
        let data = Array(bytes.dropFirst(4).prefix(10))
        let frame = M913Protocol.frame(cmd, address: addr, length: len, data: data)
        let dev = device
        run("Raw command") { _ = try dev.transact(frame) }
    }

    // MARK: Learning which key a side button sends

    func learn(sideButton n: Int) {
        learningButton = n
        device.setSeize(true)          // so the learn press does not also type into a window
        RemapEngine.shared.learnHandler = { [weak self] trigger in
            guard let self else { return }
            var s = self.software
            s.buttonTriggers[n] = trigger
            self.software = s
            self.learningButton = nil
            RemapEngine.shared.learnHandler = nil
            M913Device.shared.setSeize(s.remapperEnabled)
        }
    }

    func cancelLearn() {
        learningButton = nil
        RemapEngine.shared.learnHandler = nil
        device.setSeize(software.remapperEnabled)
    }

    // MARK: Launch at login

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            software.launchAtLogin = on
        } catch {
            lastError = "Launch at login: " + error.localizedDescription
        }
    }
}

/// One-time backup of the mouse's memory, taken before the first write.
enum Backup {
    static var url: URL { SoftwareSettings.fileURL.deletingLastPathComponent().appendingPathComponent("factory-backup.json") }
    static var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    static func saveIfFirst(_ image: [UInt16: UInt8]) {
        guard !exists, !image.isEmpty else { return }
        let dict = Dictionary(uniqueKeysWithValues: image.map { (String(format: "%04x", $0.key), $0.value) })
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: url)
        }
    }

    static func load() -> [UInt16: UInt8]? {
        guard let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Int] else { return nil }
        var image: [UInt16: UInt8] = [:]
        for (k, v) in dict { if let a = UInt16(k, radix: 16) { image[a] = UInt8(truncatingIfNeeded: v) } }
        return image
    }
}
