import AppKit
import M913Kit
import SwiftUI

/// Modifier choice shown as checkboxes, so system shortcuts such as Command + Tab
/// never fire while a combo is being set up.
struct ComboModifiers: Equatable {
    var control = false
    var option = false
    var shift = false
    var command = false

    var isEmpty: Bool { !(control || option || shift || command) }

    init(control: Bool = false, option: Bool = false, shift: Bool = false, command: Bool = false) {
        self.control = control; self.option = option; self.shift = shift; self.command = command
    }

    init(hid m: HIDModifiers) {
        control = !m.isDisjoint(with: [.leftControl, .rightControl])
        option = !m.isDisjoint(with: [.leftAlt, .rightAlt])
        shift = !m.isDisjoint(with: [.leftShift, .rightShift])
        command = !m.isDisjoint(with: [.leftGUI, .rightGUI])
    }

    var hid: HIDModifiers {
        var m: HIDModifiers = []
        if control { m.insert(.leftControl) }
        if option { m.insert(.leftAlt) }
        if shift { m.insert(.leftShift) }
        if command { m.insert(.leftGUI) }
        return m
    }
}

/// Sets up a key combo the way the Redragon app does: tick the modifiers, then record
/// the key (or keys) to pair with them. Only plain key presses are recorded.
struct ComboEditorSheet: View {
    var title: String
    /// How many ordinary keys the combo may hold.
    var maxKeys: Int
    /// Only offer keys macOS can send (software shortcuts need a Mac key code).
    var macKeysOnly: Bool
    var accent: Color
    var initialModifiers: ComboModifiers
    var initialKeys: [UInt8]
    var onDone: (ComboModifiers, [UInt8]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var mods = ComboModifiers()
    @State private var keys: [UInt8] = []
    @State private var listening = true
    @State private var monitor: Any?
    @State private var pulse = false
    @State private var flash: UInt8?

    var body: some View {
        ZStack {
            GlassBackdrop(tint: accent).opacity(0.85)
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 22, weight: .bold, design: .rounded))
                    Text("Tick the modifiers, then press the key to pair with them. Hold nothing down: the Mac never sees the shortcut while you set it up.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(text: "Modifiers", icon: "command")
                    HStack(spacing: 10) {
                        ModifierCheck(symbol: "⌃", name: "Control", on: $mods.control, accent: accent)
                        ModifierCheck(symbol: "⌥", name: "Option", on: $mods.option, accent: accent)
                        ModifierCheck(symbol: "⇧", name: "Shift", on: $mods.shift, accent: accent)
                        ModifierCheck(symbol: "⌘", name: "Command", on: $mods.command, accent: accent)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        CardTitle(text: maxKeys > 1 ? "Keys (up to \(maxKeys))" : "Key", icon: "keyboard")
                        Spacer()
                        keyMenu
                    }
                    keyField
                }

                HStack(spacing: 10) {
                    Image(systemName: "sparkles").foregroundStyle(accent)
                    Text(preview).font(.system(.title3, design: .rounded).weight(.semibold))
                        .contentTransition(.opacity)
                        .animation(Theme.quick, value: preview)
                    Spacer()
                }
                .glassCard(padding: 14, corner: 16)

                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .buttonStyle(GlassButtonStyle())
                    Button("Use this") { onDone(mods, keys); dismiss() }
                        .buttonStyle(GlassButtonStyle(prominent: true, tint: accent))
                        .disabled(keys.isEmpty)
                }
            }
            .padding(26)
        }
        .frame(width: 520)
        .onAppear {
            mods = initialModifiers
            keys = Array(initialKeys.prefix(maxKeys))
            listening = keys.isEmpty
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                guard listening else { return e }
                record(e)
                return nil   // swallow it so the sheet never acts on the key
            }
        }
        .onDisappear { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
    }

    // MARK: Key field

    private var keyField: some View {
        Button {
            withAnimation(Theme.quick) { listening.toggle() }
        } label: {
            keyFieldContent
        }
        .buttonStyle(.plain)
        .animation(Theme.spring, value: keys)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    private var fieldBorder: Color {
        listening ? accent.opacity(pulse ? 0.95 : 0.45) : Color.white.opacity(0.18)
    }

    private var keyFieldContent: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(spacing: 8) {
            keyCaps
            Spacer()
            clearButton
            recordDot
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(shape.fill(.ultraThinMaterial))
        .overlay(shape.strokeBorder(fieldBorder, lineWidth: listening ? 1.6 : 1))
        .shadow(color: listening ? accent.opacity(0.35) : Color.clear, radius: 12)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var keyCaps: some View {
        if keys.isEmpty {
            Text(listening ? "Press a key…" : "Click to record a key")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)
        } else {
            ForEach(keys, id: \.self) { k in
                ComboKeyCap(text: HIDKeyNames.name(k), accent: accent, lit: flash == k)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            if listening && keys.count < maxKeys {
                Text("+ another key").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var clearButton: some View {
        if !keys.isEmpty {
            Button {
                withAnimation(Theme.spring) { keys.removeAll(); listening = true }
            } label: {
                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Clear the keys")
        }
    }

    private var recordDot: some View {
        Image(systemName: listening ? "record.circle.fill" : "record.circle")
            .font(.title3)
            .foregroundStyle(listening ? Color.red : Color.secondary)
            .opacity(listening && pulse ? 0.45 : 1)
    }

    /// For keys the Mac keeps to itself or that a keyboard lacks.
    private var keyMenu: some View {
        Menu {
            ForEach(Self.groups, id: \.0) { group in
                Menu(group.0) {
                    ForEach(group.1.filter { !macKeysOnly || $0.macKeyCode != nil }, id: \.usage) { k in
                        Button(k.name) { add(k.usage) }
                    }
                }
            }
        } label: {
            Label("Pick from list", systemImage: "list.bullet")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .font(.caption)
    }

    private static let groups: [(String, [HIDKey])] = {
        let all = HIDKeyNames.all
        func pick(_ r: ClosedRange<UInt8>) -> [HIDKey] { all.filter { r.contains($0.usage) } }
        return [
            ("Letters", pick(0x04...0x1D)),
            ("Numbers", pick(0x1E...0x27)),
            ("Editing and navigation", pick(0x28...0x2C) + pick(0x49...0x52)),
            ("Symbols", pick(0x2D...0x38)),
            ("Function keys", pick(0x3A...0x45) + pick(0x68...0x73)),
            ("Keypad", pick(0x53...0x63)),
            ("Other", pick(0x39...0x39) + pick(0x46...0x48)),
        ]
    }()

    // MARK: Recording

    private func record(_ e: NSEvent) {
        guard !e.isARepeat, let k = HIDKeyNames.byMacKeyCode[e.keyCode] else { NSSound.beep(); return }
        // Modifiers held while pressing a key tick their boxes too, as a shortcut.
        let f = e.modifierFlags
        if f.contains(.control) { mods.control = true }
        if f.contains(.option) { mods.option = true }
        if f.contains(.shift) { mods.shift = true }
        if f.contains(.command) { mods.command = true }
        add(k.usage)
    }

    private func add(_ usage: UInt8) {
        withAnimation(Theme.spring) {
            if maxKeys == 1 {
                keys = [usage]
            } else if !keys.contains(usage) {
                if keys.count >= maxKeys { keys.removeFirst() }
                keys.append(usage)
            }
            flash = usage
            if keys.count >= maxKeys { listening = false }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            withAnimation(Theme.quick) { if flash == usage { flash = nil } }
        }
    }

    private var preview: String {
        var parts: [String] = []
        if mods.control { parts.append("⌃ Control") }
        if mods.option { parts.append("⌥ Option") }
        if mods.shift { parts.append("⇧ Shift") }
        if mods.command { parts.append("⌘ Command") }
        parts += keys.map { HIDKeyNames.name($0) }
        if keys.isEmpty { parts.append("…") }
        return parts.joined(separator: "  +  ")
    }
}

/// A checkbox drawn as a glass key with its symbol, lit in the accent colour when ticked.
private struct ModifierCheck: View {
    let symbol: String
    let name: String
    @Binding var on: Bool
    let accent: Color
    @State private var hover = false

    var body: some View {
        Button {
            withAnimation(Theme.spring) { on.toggle() }
        } label: {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: on ? "checkmark.square.fill" : "square")
                        .foregroundStyle(on ? accent : .secondary)
                    Text(symbol).font(.system(size: 20, weight: .semibold, design: .rounded))
                }
                Text(name).font(.caption.weight(.medium)).foregroundStyle(on ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(on ? AnyShapeStyle(accent.opacity(0.28)) : AnyShapeStyle(.ultraThinMaterial)))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(on ? accent.opacity(0.9) : .white.opacity(hover ? 0.35 : 0.16), lineWidth: on ? 1.5 : 1))
            .shadow(color: on ? accent.opacity(0.45) : .clear, radius: 10, y: 3)
            .scaleEffect(hover ? 1.03 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Theme.quick) { hover = h } }
        .accessibilityLabel(name)
        .accessibilityValue(on ? "on" : "off")
    }
}

private struct ComboKeyCap: View {
    let text: String
    let accent: Color
    var lit = false

    var body: some View {
        Text(text)
            .font(.system(.callout, design: .rounded).weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(lit ? AnyShapeStyle(accent.gradient) : AnyShapeStyle(Color.white.opacity(0.12))))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.3)))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 2)
            .scaleEffect(lit ? 1.08 : 1)
    }
}
