import AppKit
import M913Kit
import SwiftUI

/// Buttons: the live mouse on the left, the side buttons in the pairs you use together
/// (1 with 4, 2 with 5, 3 with 6, 7 with 10, 8 with 11, 9 with 12) in the middle, and the
/// chosen button's settings on the right.
struct ButtonsView: View {
    @EnvironmentObject var state: AppState
    @State private var profileID: UUID?
    @State private var confirmUnique = false
    @State private var selection: PhysicalButton? = PhysicalButton.allCases.first {
        "\($0)" == ProcessInfo.processInfo.environment["M913_SELECT"] } ?? .side1

    static let pairs: [[Int]] = [[1, 4], [2, 5], [3, 6], [7, 10], [8, 11], [9, 12]]

    private var profileIndex: Int {
        state.software.profiles.firstIndex { $0.id == (profileID ?? state.software.defaultProfile.id) } ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom) {
                PaneHeader(title: "Buttons", subtitle: "Pick a button on the mouse or in the pairs below, then set what it does.")
                profilePicker
            }
            if !state.ambiguousSideButtons.isEmpty && state.software.remapperEnabled {
                Label("Side buttons \(state.ambiguousSideButtons.map(String.init).joined(separator: ", ")) send the same key with different modifiers, so the remapper cannot tell them apart. \"Give each its own key\" fixes this.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
                    .glassCard(padding: 12, corner: 14)
            }
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 14) {
                    MouseView(selection: $selection, showSide: false)
                        .padding(.vertical, 10)
                    Text("Live: buttons light up as you press them")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(width: 230)
                .frame(maxHeight: .infinity, alignment: .top)
                .glassCard()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        pairBlock(title: "Upper side buttons", pairs: Array(Self.pairs.prefix(3)))
                        pairBlock(title: "Lower side buttons", pairs: Array(Self.pairs.suffix(3)))
                        CardTitle(text: "Main buttons", icon: "computermouse")
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach([PhysicalButton.left, .right, .middle, .fire], id: \.self) { b in
                                ButtonChip(button: b, selection: $selection, profileIndex: profileIndex)
                            }
                        }
                    }
                    .padding(2)
                }
                .frame(minWidth: 380)

                ButtonInspector(button: selection ?? .side1, profileIndex: profileIndex, selection: $selection)
                    .frame(width: 320)
            }
            actionBar
        }
        .padding(24)
        .alert("Give each side button its own key?", isPresented: $confirmUnique) {
            Button("Do it") { state.makeSideButtonsRemappable() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The mouse will send F13 to F24 from the side buttons, and this app turns them back into what they do now (in the Default profile), so you can then change each one per app. The setting is stored in the mouse: on a computer without this app, the side buttons will send F13 to F24. A backup is taken first.")
        }
    }

    private var profilePicker: some View {
        HStack(spacing: 8) {
            Image(systemName: "app.badge").foregroundStyle(.secondary)
            Picker("Profile", selection: Binding(
                get: { profileID ?? state.software.defaultProfile.id },
                set: { profileID = $0 })) {
                ForEach(state.software.profiles) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            .frame(width: 180)
        }
        .glassCard(padding: 8, corner: 14)
    }

    private func pairBlock(title: String, pairs: [[Int]]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: title, icon: "square.grid.3x3")
            HStack(spacing: 12) {
                ForEach(pairs, id: \.self) { pair in
                    VStack(spacing: 0) {
                        ButtonChip(button: .side(pair[0]), selection: $selection, profileIndex: profileIndex, compact: true)
                        // The link between the two buttons of a pair
                        Rectangle().fill(state.accent.opacity(0.5)).frame(width: 2, height: 10)
                        ButtonChip(button: .side(pair[1]), selection: $selection, profileIndex: profileIndex, compact: true)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button { state.readFromMouse() } label: { Label("Read from mouse", systemImage: "arrow.down.circle") }
                .disabled(!state.connected || state.busy)
            Button { confirmUnique = true } label: { Label("Give each side button its own key…", systemImage: "wand.and.stars") }
                .disabled(!state.connected || state.busy || !state.onboardLoaded)
            Spacer()
            Text("Saved to the mouse: works on any computer. On this Mac: needs the app running.")
                .font(.caption).foregroundStyle(.secondary)
            Button { state.writeToMouse([.buttons]) } label: { Label("Save to mouse", systemImage: "square.and.arrow.down") }
                .buttonStyle(GlassButtonStyle(prominent: true, tint: state.accent))
                .disabled(!state.connected || state.busy || !state.onboardLoaded)
        }
        .buttonStyle(GlassButtonStyle())
    }
}

/// One button as a tappable glass chip: number, what the mouse does, what the Mac adds.
struct ButtonChip: View {
    @EnvironmentObject var state: AppState
    let button: PhysicalButton
    @Binding var selection: PhysicalButton?
    let profileIndex: Int
    var compact = false

    var body: some View {
        let selected = selection == button
        let pressed = state.livePressed.contains(button)
        HStack(spacing: 10) {
            Text(button.sideNumber.map(String.init) ?? String(button.name.prefix(1)))
                .font(.system(.callout, design: .rounded).weight(.bold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(pressed ? AnyShapeStyle(state.accent.gradient) : AnyShapeStyle(Color.white.opacity(0.10))))
                .overlay(Circle().strokeBorder(selected ? state.accent : .white.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                if !compact || button.sideNumber == nil {
                    Text(button.name).font(.caption).foregroundStyle(.secondary)
                }
                Text(state.onboardLabel(button)).font(.callout.weight(.medium)).lineLimit(2).minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                if let mac = state.remapLabel(button, profileIndex: profileIndex) {
                    Label(mac, systemImage: "laptopcomputer").font(.caption2).foregroundStyle(state.accent).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 10, corner: 14, highlighted: selected || pressed, tint: state.accent)
        .scaleEffect(pressed ? 0.97 : 1)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(Theme.spring) { selection = button } }
        .animation(Theme.quick, value: pressed)
        .animation(Theme.spring, value: selected)
    }
}

/// Everything about the chosen button.
struct ButtonInspector: View {
    @EnvironmentObject var state: AppState
    let button: PhysicalButton
    let profileIndex: Int
    @Binding var selection: PhysicalButton?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Text(button.sideNumber.map(String.init) ?? String(button.name.prefix(1)))
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(state.accent.gradient))
                        .shadow(color: state.accent.opacity(0.6), radius: 10)
                    VStack(alignment: .leading) {
                        Text(button.name).font(.title3.weight(.semibold))
                        if let p = button.partner {
                            Button("Pairs with \(p.name)") { withAnimation(Theme.spring) { selection = p } }
                                .buttonStyle(.link).font(.caption)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(text: "Stored in the mouse", icon: "memorychip")
                    OnboardPicker(action: Binding(
                        get: { state.onboard.buttons[button] ?? .disabled },
                        set: { state.onboard.buttons[button] = $0 }), button: button)
                    Text("Works on any computer, even without this app.").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(padding: 14, corner: 16)

                if let n = button.sideNumber {
                    VStack(alignment: .leading, spacing: 8) {
                        CardTitle(text: "Reaches the Mac as", icon: "keyboard")
                        HStack {
                            Text(state.software.buttonTriggers[n]?.label ?? "Unknown")
                            Spacer()
                            if state.learningButton == n {
                                Text("Press it now…").foregroundStyle(.orange)
                                Button("Cancel") { state.cancelLearn() }.buttonStyle(GlassButtonStyle())
                            } else {
                                Button("Learn") { state.learn(sideButton: n) }
                                    .buttonStyle(GlassButtonStyle()).disabled(!state.connected)
                            }
                        }
                    }
                    .glassCard(padding: 14, corner: 16)
                }

                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(text: "On this Mac", icon: "laptopcomputer")
                    if let trigger = state.trigger(for: button) {
                        SoftwareActionPicker(action: Binding(
                            get: { state.software.profiles[profileIndex].bindings[trigger] ?? .passThrough },
                            set: { state.software.profiles[profileIndex].bindings[trigger] = $0 }),
                            macros: state.software.macros, profiles: state.software.profiles)
                        Text("Profile: \(state.software.profiles[profileIndex].name). Needs the remapper on (Overview).")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(button == .left || button == .right
                             ? "Left and right click are never changed on the Mac, so you always keep a working mouse."
                             : "Set it in the mouse above. Turn on \"Also remap back, forward and wheel click\" in Overview to change the wheel click on the Mac.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(padding: 14, corner: 16)
            }
            .padding(2)
            .id(button)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        }
        .animation(Theme.spring, value: button)
    }
}

extension AppState {
    func trigger(for b: PhysicalButton) -> Trigger? {
        if let n = b.sideNumber { return software.buttonTriggers[n] }
        return b == .middle && software.remapSystemMouseButtons ? .mouseButton(2) : nil
    }

    func onboardLabel(_ b: PhysicalButton) -> String {
        let a = onboard.buttons[b] ?? .disabled
        if case .macro(let slot, let r) = a, let m = onboard.macros.first(where: { $0.slot == Int(slot) }) {
            return "Macro: \(m.name), \(r.label)"
        }
        return a.label
    }

    /// What the Mac adds on top, or nil when the button just does what the mouse sends.
    func remapLabel(_ b: PhysicalButton, profileIndex: Int) -> String? {
        guard let t = trigger(for: b), profileIndex < software.profiles.count,
              let a = software.profiles[profileIndex].bindings[t], a != .passThrough else { return nil }
        return a.label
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
            .frame(maxWidth: .infinity, alignment: .leading)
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
