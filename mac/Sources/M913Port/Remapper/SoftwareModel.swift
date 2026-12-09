// Software-side settings: what the remapper does with each button, per app.
// Saved as JSON in ~/Library/Application Support/M913Port/settings.json.

import Foundation
import M913Kit

/// Something the mouse sends that the remapper can react to.
enum Trigger: Codable, Hashable, Identifiable {
    /// A HID usage arriving on the mouse's keyboard (0x07) or consumer (0x0C) collection.
    case hid(page: UInt32, usage: UInt32)
    /// A system mouse button number (2 = middle, 3 = back, 4 = forward). Seen for every mouse.
    case mouseButton(Int)

    var id: String {
        switch self {
        case .hid(let p, let u): return "hid-\(p)-\(u)"
        case .mouseButton(let n): return "mouse-\(n)"
        }
    }

    var label: String {
        switch self {
        case .hid(0x07, let u): return "Key " + HIDKeyNames.name(UInt8(truncatingIfNeeded: u))
        case .hid(0x0C, let u): return String(format: "Media 0x%03X", u)
        case .hid(let p, let u): return String(format: "HID %02X:%02X", p, u)
        case .mouseButton(2): return "Wheel click"
        case .mouseButton(3): return "Back button"
        case .mouseButton(4): return "Forward button"
        case .mouseButton(let n): return "Mouse button \(n + 1)"
        }
    }
}

enum MediaKey: Int, Codable, CaseIterable, Identifiable {
    // NX_KEYTYPE_* values
    case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
    case playPause = 16, next = 17, previous = 18, fast = 19, rewind = 20
    case illuminationUp = 21, illuminationDown = 22
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .volumeUp: return "Volume up"
        case .volumeDown: return "Volume down"
        case .brightnessUp: return "Brightness up"
        case .brightnessDown: return "Brightness down"
        case .mute: return "Mute"
        case .playPause: return "Play / pause"
        case .next: return "Next track"
        case .previous: return "Previous track"
        case .fast: return "Fast forward"
        case .rewind: return "Rewind"
        case .illuminationUp: return "Keyboard light up"
        case .illuminationDown: return "Keyboard light down"
        }
    }
}

/// A keyboard shortcut in macOS terms.
struct Shortcut: Codable, Hashable {
    var keyCode: UInt16
    var command = false
    var option = false
    var control = false
    var shift = false

    var label: String {
        var s = ""
        if control { s += "⌃" }
        if option { s += "⌥" }
        if shift { s += "⇧" }
        if command { s += "⌘" }
        return s + (HIDKeyNames.byMacKeyCode[keyCode]?.name ?? "key \(keyCode)")
    }
}

enum SoftwareAction: Codable, Hashable {
    /// Let the original key or button through unchanged.
    case passThrough
    case disabled
    case shortcut(Shortcut)
    case typeText(String)
    case mouseClick(button: Int)
    case scroll(dx: Int, dy: Int)
    case media(MediaKey)
    case openApp(path: String)
    case openURL(String)
    /// Runs a Shortcuts.app shortcut by name.
    case runShortcut(name: String)
    case macro(UUID)
    case missionControl
    case appExpose
    case showDesktop
    case launchpad
    case switchProfile(UUID)

    var label: String {
        switch self {
        case .passThrough: return "Default"
        case .disabled: return "Do nothing"
        case .shortcut(let s): return s.label
        case .typeText(let t): return "Type \"\(t.prefix(20))\""
        case .mouseClick(let b): return ["Left click", "Right click", "Middle click", "Back", "Forward"][safe: b] ?? "Button \(b + 1)"
        case .scroll(let dx, let dy): return dy != 0 ? (dy > 0 ? "Scroll up" : "Scroll down") : (dx > 0 ? "Scroll right" : "Scroll left")
        case .media(let m): return m.label
        case .openApp(let p): return "Open " + ((p as NSString).lastPathComponent as NSString).deletingPathExtension
        case .openURL(let u): return "Open " + u
        case .runShortcut(let n): return "Shortcut: " + n
        case .macro: return "Macro"
        case .missionControl: return "Mission Control"
        case .appExpose: return "App windows"
        case .showDesktop: return "Show desktop"
        case .launchpad: return "Launchpad"
        case .switchProfile: return "Switch profile"
        }
    }
}

enum MacroStep: Codable, Hashable {
    case keyDown(UInt16)
    case keyUp(UInt16)
    case tap(Shortcut)
    case text(String)
    case delay(ms: Int)
    case mouseDown(button: Int)
    case mouseUp(button: Int)
    case scroll(dx: Int, dy: Int)

    var label: String {
        switch self {
        case .keyDown(let k): return "Press " + (HIDKeyNames.byMacKeyCode[k]?.name ?? "\(k)")
        case .keyUp(let k): return "Release " + (HIDKeyNames.byMacKeyCode[k]?.name ?? "\(k)")
        case .tap(let s): return "Tap " + s.label
        case .text(let t): return "Type \"\(t)\""
        case .delay(let ms): return "Wait \(ms) ms"
        case .mouseDown(let b): return "Mouse \(b + 1) down"
        case .mouseUp(let b): return "Mouse \(b + 1) up"
        case .scroll(let dx, let dy): return "Scroll \(dx), \(dy)"
        }
    }
}

enum MacroRepeat: String, Codable, CaseIterable, Identifiable {
    case once, whileHeld, toggle
    var id: String { rawValue }
    var label: String {
        switch self {
        case .once: return "Once per press"
        case .whileHeld: return "Repeat while held"
        case .toggle: return "Toggle on / off"
        }
    }
}

struct Macro: Codable, Hashable, Identifiable {
    var id = UUID()
    var name = "New macro"
    var steps: [MacroStep] = []
    var repeatMode: MacroRepeat = .once
}

struct AppProfile: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    /// Bundle IDs this profile activates for. Empty = the default profile.
    var bundleIDs: [String] = []
    var bindings: [Trigger: SoftwareAction] = [:]
}

struct SoftwareSettings: Codable {
    var remapperEnabled = false
    var remapSystemMouseButtons = false
    var profiles: [AppProfile] = [AppProfile(name: "Default")]
    var macros: [Macro] = []
    /// Which trigger each physical side button produces (learned, or the factory guess).
    var buttonTriggers: [Int: Trigger] = SoftwareSettings.factoryTriggers
    var launchAtLogin = false

    /// Factory default guess: side buttons 1...12 type 1...9, 0, -, = through the keyboard collection.
    /// Confirm with "Learn" in the Buttons tab, because firmware revisions differ.
    static let factoryTriggers: [Int: Trigger] = {
        let usages: [UInt32] = [0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2D, 0x2E]
        var m: [Int: Trigger] = [:]
        for (i, u) in usages.enumerated() { m[i + 1] = .hid(page: 0x07, usage: u) }
        return m
    }()

    var defaultProfile: AppProfile { profiles.first { $0.bundleIDs.isEmpty } ?? profiles[0] }

    func profile(forBundleID id: String?) -> AppProfile {
        guard let id else { return defaultProfile }
        return profiles.first { $0.bundleIDs.contains(id) } ?? defaultProfile
    }

    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("M913Port", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.json")
    }

    static func load() -> SoftwareSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let s = try? JSONDecoder().decode(SoftwareSettings.self, from: data) else { return SoftwareSettings() }
        return s
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(self) { try? data.write(to: Self.fileURL, options: .atomic) }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
