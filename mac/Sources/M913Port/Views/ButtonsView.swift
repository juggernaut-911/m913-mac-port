import AppKit
import M913Kit
import SwiftUI

struct ButtonsView: View {
    @EnvironmentObject var state: AppState
    @State private var profileID: UUID?
    @State private var confirmUnique = false

    private var profileIndex: Int {
        state.software.profiles.firstIndex { $0.id == (profileID ?? state.software.defaultProfile.id) } ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Picker("Profile", selection: Binding(
                    get: { profileID ?? state.software.defaultProfile.id },
                    set: { profileID = $0 })) {
                    ForEach(state.software.profiles) { Text($0.name).tag($0.id) }
                }
                .frame(maxWidth: 260)
                Spacer()
                Button("Read from mouse") { state.readFromMouse() }.disabled(!state.connected || state.busy)
                Button("Save onboard buttons") { state.writeToMouse([.buttons]) }
                    .disabled(!state.connected || state.busy || !state.onboardLoaded)
                    .help("Writes the onboard column to the mouse. A backup is taken first.")
                Button("Make side buttons remappable…") { confirmUnique = true }
                    .disabled(!state.connected || state.busy || !state.onboardLoaded)
            }
            .padding()
            .alert("Give each side button its own key?", isPresented: $confirmUnique) {
                Button("Do it") { state.makeSideButtonsRemappable() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The mouse will send F13 to F24 from the side buttons, and this app turns them back into what they do now (in the Default profile), so you can then change each one per app. The setting is stored in the mouse: on a computer without this app, the side buttons will send F13 to F24. A backup is taken first.")
            }

            if !state.ambiguousSideButtons.isEmpty && state.software.remapperEnabled {
                Text("Side buttons \(state.ambiguousSideButtons.map(String.init).joined(separator: ", ")) send the same key with different modifiers, so the remapper cannot tell them apart. Use \"Make side buttons remappable\" to fix this.")
                    .font(.callout).foregroundStyle(.orange).padding(.horizontal)
            }

            Table(PhysicalButton.displayOrder) {
                TableColumn("Button") { b in
                    Text(b.name).fontWeight(.medium)
                }
                .width(110)
                TableColumn("Onboard (stored in the mouse)") { b in
                    OnboardPicker(action: Binding(
                        get: { state.onboard.buttons[b] ?? .disabled },
                        set: { state.onboard.buttons[b] = $0 }), button: b)
                }
                TableColumn("Sends") { b in
                    if let n = b.sideNumber {
                        HStack {
                            Text(state.software.buttonTriggers[n]?.label ?? "Unknown").foregroundStyle(.secondary)
                            if state.learningButton == n {
                                Text("Press it now…").foregroundStyle(.orange)
                                Button("Cancel") { state.cancelLearn() }
                            } else {
                                Button("Learn") { state.learn(sideButton: n) }.disabled(!state.connected)
                            }
                        }
                    } else {
                        Text(systemTriggerLabel(b)).foregroundStyle(.secondary)
                    }
                }
                .width(220)
                TableColumn("On this Mac (remapper)") { b in
                    if let trigger = trigger(for: b) {
                        SoftwareActionPicker(action: Binding(
                            get: { state.software.profiles[profileIndex].bindings[trigger] ?? .passThrough },
                            set: { state.software.profiles[profileIndex].bindings[trigger] = $0 }),
                            macros: state.software.macros, profiles: state.software.profiles)
                    } else {
                        Text("Onboard only").foregroundStyle(.tertiary)
                    }
                }
            }
            Text("Onboard settings work on any computer with no software. The remapper column needs this app running, and covers actions the mouse cannot store: app shortcuts, text, media keys, macros with delays, per-app profiles.")
                .font(.caption).foregroundStyle(.secondary).padding()
        }
    }

    private func trigger(for b: PhysicalButton) -> Trigger? {
        if let n = b.sideNumber { return state.software.buttonTriggers[n] }
        switch b {
        case .middle: return state.software.remapSystemMouseButtons ? .mouseButton(2) : nil
        default: return nil
        }
    }

    private func systemTriggerLabel(_ b: PhysicalButton) -> String {
        switch b {
        case .left: return "Left click"
        case .right: return "Right click"
        case .middle: return "Wheel click"
        case .fire: return "Rapid left clicks"
        default: return ""
        }
    }
}

// MARK: Onboard action picker

struct OnboardPicker: View {
    @EnvironmentObject var state: AppState
    @Binding var action: OnboardAction
    let button: PhysicalButton
    @State private var recording = false
    @State private var editingFire = false

    private static let repeats: [OnboardMacroRepeat] = [.times(1), .times(2), .times(3), .times(5), .untilReleased, .untilAnyKey]

    var body: some View {
        HStack {
            Menu(displayLabel) {
                Section("Mouse") {
                    Button("Left click") { action = .mouse(.left) }
                    Button("Right click") { action = .mouse(.right) }
                    Button("Middle click") { action = .mouse(.middle) }
                    Button("Back") { action = .mouse(.back) }
                    Button("Forward") { action = .mouse(.forward) }
                    Button("Three click") { action = .fire(interval: 0x32, count: 3) }
                    Button("Fire key…") { editingFire = true }
                }
                Section("Keyboard") {
                    Button("Record a key or combo…") { recording = true }
                    Menu("Multimedia") {
                        ForEach(MediaUsage.all, id: \.usage) { m in
                            Button(m.name) { action = .media(m.usage) }
                        }
                    }
                    Menu("Macro (stored in the mouse)") {
                        if !state.onboard.macros.isEmpty {
                            Section("Already in the mouse") {
                                ForEach(state.onboard.macros) { m in macroMenu(m.name, m) }
                            }
                        }
                        let soft = state.software.macros.compactMap { m in state.onboardMacro(from: m).map { (m.id, $0) } }
                        if !soft.isEmpty {
                            Section("From your Mac macros (keys and waits only)") {
                                ForEach(soft, id: \.0) { item in macroMenu(item.1.name, item.1) }
                            }
                        }
                        if state.onboard.macros.isEmpty && soft.isEmpty {
                            Text("No macros yet. Make one in the Macros tab.")
                        }
                    }
                }
                Section("Mouse functions") {
                    Button("DPI cycle") { action = .dpiCycle }
                    Button("DPI up") { action = .dpiUp }
                    Button("DPI down") { action = .dpiDown }
                    Button("Polling rate cycle") { action = .pollingRateCycle }
                    Button("RGB on/off") { action = .lightingToggle }
                    Button("Profile switch") { action = .profileSwitch }
                }
                Divider()
                Button("Disabled") { action = .disabled }
            }
            .frame(maxWidth: 230)
            if button == .left, action != .mouse(.left) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .help("Left click is not a left click any more. Keep another button on left click so you can undo this.")
            }
        }
        .sheet(isPresented: $editingFire) {
            FireKeySheet(action: $action)
        }
        .sheet(isPresented: $recording) {
            KeyRecorderSheet { mods, keys in
                action = .keyCombo(modifiers: mods, keys: keys)
            }
        }
    }
}

extension OnboardPicker {
    /// Names the macro instead of its slot number.
    var displayLabel: String {
        if case .macro(let slot, let r) = action, let m = state.onboard.macros.first(where: { $0.slot == Int(slot) }) {
            return "Macro: \(m.name), \(r.label)"
        }
        return action.label
    }

    @ViewBuilder
    func macroMenu(_ title: String, _ m: OnboardMacro) -> some View {
        Menu(title) {
            ForEach(Self.repeats, id: \.byte) { r in
                Button("Run " + r.label) { state.assignOnboardMacro(m, to: button, repeat: r) }
            }
        }
    }
}

/// Fire key settings, as in the Windows app: speed 3...255 (smaller is faster) and times 0...3.
struct FireKeySheet: View {
    @Binding var action: OnboardAction
    @Environment(\.dismiss) private var dismiss
    @State private var speed = 20
    @State private var times = 3

    var body: some View {
        Form {
            Stepper("Speed: \(speed) (smaller is faster)", value: $speed, in: 3...255)
            Stepper("Times: \(times)", value: $times, in: 0...3)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("OK") { action = .fire(interval: UInt8(speed), count: UInt8(times)); dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 340)
        .onAppear {
            if case .fire(let i, let c) = action { speed = Int(i); times = Int(c) }
        }
    }
}

/// Captures one key press with modifiers and turns it into HID usages for the mouse.
struct KeyRecorderSheet: View {
    var onDone: (HIDModifiers, [UInt8]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var captured: (HIDModifiers, [UInt8])?
    @State private var monitor: Any?

    var body: some View {
        VStack(spacing: 16) {
            Text("Press the key or combo the button should send").font(.headline)
            Text(captured.map { HIDKeyNames.describe(modifiers: $0.0, keys: $0.1) } ?? "Waiting…")
                .font(.title2.monospaced())
                .frame(minWidth: 280, minHeight: 40)
            HStack {
                Button("Cancel") { dismiss() }
                Button("Use this") {
                    if let c = captured { onDone(c.0, c.1) }
                    dismiss()
                }
                .disabled(captured == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                var mods: HIDModifiers = []
                if e.modifierFlags.contains(.control) { mods.insert(.leftControl) }
                if e.modifierFlags.contains(.shift) { mods.insert(.leftShift) }
                if e.modifierFlags.contains(.option) { mods.insert(.leftAlt) }
                if e.modifierFlags.contains(.command) { mods.insert(.leftGUI) }
                if let k = HIDKeyNames.byMacKeyCode[e.keyCode] { captured = (mods, [k.usage]) }
                return nil
            }
        }
        .onDisappear { if let m = monitor { NSEvent.removeMonitor(m) } }
    }
}
