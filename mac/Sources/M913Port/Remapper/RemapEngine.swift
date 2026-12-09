// The background remapper.
//
// Side buttons: the M913 types its side buttons through a keyboard collection on the
// receiver. The engine opens that receiver exclusively (seize), so those key presses
// reach only this app, then performs whatever the active profile says. Keys with no
// binding are passed through unchanged, so nothing is lost.
//
// Back / forward / wheel click: these arrive as ordinary mouse buttons. macOS gives no
// device identity in an event tap, so when "remap system mouse buttons" is on, the
// bindings apply to every mouse attached. Left and right click are never touched in
// software; change those onboard if you must.
//
// UNTESTED ON macOS.

import AppKit
import CoreGraphics
import M913Kit

final class RemapEngine {
    static let shared = RemapEngine()

    var settings = SoftwareSettings()
    /// Set while the Buttons tab is waiting for "press the button you want to learn".
    var learnHandler: ((Trigger) -> Void)?
    /// Called whenever a trigger fires, for the live indicator in the UI.
    var onTriggerSeen: ((Trigger) -> Void)?

    private var frontBundleID: String? = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    private var heldModifiers: HIDModifiers = []
    private var eventTap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private let macroQueue = DispatchQueue(label: "m913.macros", qos: .userInteractive)
    private var runningMacros: [UUID: Bool] = [:]   // macro id -> should keep running
    private let macroLock = NSLock()
    private var forcedProfile: UUID?

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.frontBundleID = app?.bundleIdentifier
            self?.forcedProfile = nil
        }
    }

    var activeProfile: AppProfile {
        if let id = forcedProfile, let p = settings.profiles.first(where: { $0.id == id }) { return p }
        return settings.profile(forBundleID: frontBundleID)
    }

    // MARK: Start / stop

    func apply(_ s: SoftwareSettings) {
        settings = s
        M913Device.shared.onInput = { [weak self] e in self?.handleHID(e) }
        M913Device.shared.setSeize(s.remapperEnabled)
        if s.remapperEnabled && s.remapSystemMouseButtons { installEventTap() } else { removeEventTap() }
    }

    // MARK: HID input from the mouse

    private func handleHID(_ e: M913InputEvent) {
        let trigger = Trigger.hid(page: e.usagePage, usage: e.usage)

        if e.pressed, let learn = learnHandler {
            DispatchQueue.main.async { learn(trigger) }
            return
        }
        if e.pressed { DispatchQueue.main.async { [weak self] in self?.onTriggerSeen?(trigger) } }

        // Track modifiers the mouse itself holds (onboard combos like Control+C).
        if e.usagePage == 0x07, let bit = HIDKeyNames.modifierBit(forUsage: e.usage) {
            if e.pressed { heldModifiers.insert(bit) } else { heldModifiers.remove(bit) }
            passThroughModifiers()
            return
        }

        guard settings.remapperEnabled else { return }
        let action = activeProfile.bindings[trigger] ?? .passThrough
        if case .passThrough = action {
            passThrough(e)
        } else {
            perform(action, pressed: e.pressed, trigger: trigger)
        }
    }

    private func passThroughModifiers() {
        // Nothing to post on its own: the flags ride along on the next key event.
    }

    private var cgFlagsFromMouse: CGEventFlags {
        var f: CGEventFlags = []
        if !heldModifiers.isDisjoint(with: [.leftGUI, .rightGUI]) { f.insert(.maskCommand) }
        if !heldModifiers.isDisjoint(with: [.leftAlt, .rightAlt]) { f.insert(.maskAlternate) }
        if !heldModifiers.isDisjoint(with: [.leftControl, .rightControl]) { f.insert(.maskControl) }
        if !heldModifiers.isDisjoint(with: [.leftShift, .rightShift]) { f.insert(.maskShift) }
        return f
    }

    /// Re-posts the original key so a seized receiver still types what it would have.
    private func passThrough(_ e: M913InputEvent) {
        switch e.usagePage {
        case 0x07:
            if let code = HIDKeyNames.byUsage[UInt8(truncatingIfNeeded: e.usage)]?.macKeyCode {
                ActionPerformer.key(code, down: e.pressed, flags: cgFlagsFromMouse)
            }
        case 0x0C:
            if e.pressed, let m = ActionPerformer.mediaKey(forConsumerUsage: e.usage) { ActionPerformer.media(m) }
        default:
            break
        }
    }

    // MARK: Performing actions

    func perform(_ action: SoftwareAction, pressed: Bool, trigger: Trigger) {
        switch action {
        case .passThrough, .disabled:
            return
        case .shortcut(let s):
            // Mirror press and release so holding the button holds the shortcut.
            ActionPerformer.key(s.keyCode, down: pressed, flags: ActionPerformer.flags(for: s))
        case .mouseClick(let b):
            ActionPerformer.mouse(b, down: pressed)
        case .macro(let id):
            guard let macro = settings.macros.first(where: { $0.id == id }) else { return }
            runMacro(macro, pressed: pressed)
        default:
            guard pressed else { return }
            DispatchQueue.main.async { Self.fire(action, engine: self) }
        }
    }

    private static func fire(_ action: SoftwareAction, engine: RemapEngine) {
        switch action {
        case .typeText(let t): DispatchQueue.global(qos: .userInteractive).async { ActionPerformer.type(t) }
        case .scroll(let dx, let dy): ActionPerformer.scroll(dx: dx, dy: dy)
        case .media(let m): ActionPerformer.media(m)
        case .openApp(let p): ActionPerformer.open(appPath: p)
        case .openURL(let u): ActionPerformer.open(url: u)
        case .runShortcut(let n): ActionPerformer.runShortcut(n)
        case .missionControl: ActionPerformer.missionControl()
        case .appExpose: ActionPerformer.appExpose()
        case .showDesktop: ActionPerformer.showDesktop()
        case .launchpad: ActionPerformer.launchpad()
        case .switchProfile(let id): engine.forcedProfile = id
        default: break
        }
    }

    // MARK: Macros

    private func runMacro(_ m: Macro, pressed: Bool) {
        macroLock.lock()
        let running = runningMacros[m.id] ?? false
        switch m.repeatMode {
        case .once:
            macroLock.unlock()
            if pressed { macroQueue.async { Self.play(m.steps) } }
            return
        case .whileHeld:
            runningMacros[m.id] = pressed
            macroLock.unlock()
            if pressed && !running { loop(m) }
        case .toggle:
            guard pressed else { macroLock.unlock(); return }
            runningMacros[m.id] = !running
            macroLock.unlock()
            if !running { loop(m) }
        }
    }

    private func loop(_ m: Macro) {
        macroQueue.async { [weak self] in
            while let self {
                self.macroLock.lock()
                let keepGoing = self.runningMacros[m.id] ?? false
                self.macroLock.unlock()
                if !keepGoing { break }
                Self.play(m.steps)
                if m.steps.isEmpty { usleep(50_000) }
            }
        }
    }

    static func play(_ steps: [MacroStep]) {
        for step in steps {
            switch step {
            case .keyDown(let k): ActionPerformer.key(k, down: true)
            case .keyUp(let k): ActionPerformer.key(k, down: false)
            case .tap(let s): ActionPerformer.tap(s)
            case .text(let t): ActionPerformer.type(t)
            case .delay(let ms): usleep(useconds_t(max(0, ms)) * 1000)
            case .mouseDown(let b): ActionPerformer.mouse(b, down: true)
            case .mouseUp(let b): ActionPerformer.mouse(b, down: false)
            case .scroll(let dx, let dy): ActionPerformer.scroll(dx: dx, dy: dy)
            }
        }
    }

    // MARK: Event tap for back / forward / wheel click

    private func installEventTap() {
        guard eventTap == nil else { return }
        let types: [CGEventType] = [.otherMouseDown, .otherMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, ctx in
            guard let ctx else { return Unmanaged.passUnretained(event) }
            let engine = Unmanaged<RemapEngine>.fromOpaque(ctx).takeUnretainedValue()
            return engine.handleTap(type: type, event: event)
        }, userInfo: ctx) else {
            NSLog("M913: could not create event tap (Accessibility permission?)")
            return
        }
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        tapSource = src
    }

    private func removeEventTap() {
        if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        eventTap = nil
        tapSource = nil
    }

    private func handleTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == syntheticEventMarker { return Unmanaged.passUnretained(event) }
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        let trigger = Trigger.mouseButton(button)
        let pressed = type == .otherMouseDown
        if pressed, let learn = learnHandler {
            DispatchQueue.main.async { learn(trigger) }
            return nil
        }
        guard let action = activeProfile.bindings[trigger] else { return Unmanaged.passUnretained(event) }
        if case .passThrough = action { return Unmanaged.passUnretained(event) }
        perform(action, pressed: pressed, trigger: trigger)
        return nil
    }
}
