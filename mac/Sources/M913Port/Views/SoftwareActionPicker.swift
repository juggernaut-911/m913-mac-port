import AppKit
import M913Kit
import SwiftUI
import UniformTypeIdentifiers

struct SoftwareActionPicker: View {
    @Binding var action: SoftwareAction
    let macros: [Macro]
    let profiles: [AppProfile]
    @State private var recordingShortcut = false
    @State private var askingText = false
    @State private var askingURL = false
    @State private var askingShortcutName = false
    @State private var draft = ""

    var body: some View {
        Menu(label) {
            Button("Default (send what the mouse sends)") { action = .passThrough }
            Button("Do nothing") { action = .disabled }
            Section("Keyboard") {
                Button("Keyboard shortcut…") { recordingShortcut = true }
                Button("Type text…") { draft = ""; askingText = true }
            }
            Section("Mouse") {
                Button("Left click") { action = .mouseClick(button: 0) }
                Button("Right click") { action = .mouseClick(button: 1) }
                Button("Middle click") { action = .mouseClick(button: 2) }
                Button("Back") { action = .mouseClick(button: 3) }
                Button("Forward") { action = .mouseClick(button: 4) }
                Button("Scroll up") { action = .scroll(dx: 0, dy: 3) }
                Button("Scroll down") { action = .scroll(dx: 0, dy: -3) }
                Button("Scroll left") { action = .scroll(dx: -3, dy: 0) }
                Button("Scroll right") { action = .scroll(dx: 3, dy: 0) }
            }
            Menu("Media") {
                ForEach(MediaKey.allCases) { m in Button(m.label) { action = .media(m) } }
            }
            Section("System") {
                Button("Mission Control") { action = .missionControl }
                Button("App windows") { action = .appExpose }
                Button("Show desktop") { action = .showDesktop }
                Button("Launchpad / Apps") { action = .launchpad }
            }
            Section("Launch") {
                Button("Open an app…") { pickApp() }
                Button("Open a URL…") { draft = "https://"; askingURL = true }
                Button("Run a Shortcut…") { draft = ""; askingShortcutName = true }
            }
            if !macros.isEmpty {
                Menu("Macro") { ForEach(macros) { m in Button(m.name) { action = .macro(m.id) } } }
            }
            if profiles.count > 1 {
                Menu("Switch to profile") { ForEach(profiles) { p in Button(p.name) { action = .switchProfile(p.id) } } }
            }
        }
        .frame(maxWidth: 260)
        .sheet(isPresented: $recordingShortcut) {
            ShortcutRecorderSheet { action = .shortcut($0) }
        }
        .alert("Text to type", isPresented: $askingText) {
            TextField("Text", text: $draft)
            Button("OK") { action = .typeText(draft) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("URL to open", isPresented: $askingURL) {
            TextField("URL", text: $draft)
            Button("OK") { action = .openURL(draft) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Shortcut name (from the Shortcuts app)", isPresented: $askingShortcutName) {
            TextField("Name", text: $draft)
            Button("OK") { action = .runShortcut(name: draft) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var label: String {
        if case .macro(let id) = action { return "Macro: " + (macros.first { $0.id == id }?.name ?? "missing") }
        if case .switchProfile(let id) = action { return "Profile: " + (profiles.first { $0.id == id }?.name ?? "missing") }
        return action.label
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url { action = .openApp(path: url.path) }
    }
}

struct ShortcutRecorderSheet: View {
    var onDone: (Shortcut) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var captured: Shortcut?
    @State private var monitor: Any?

    var body: some View {
        VStack(spacing: 16) {
            Text("Press the shortcut").font(.headline)
            Text(captured?.label ?? "Waiting…").font(.title2.monospaced()).frame(minWidth: 240, minHeight: 40)
            HStack {
                Button("Cancel") { dismiss() }
                Button("Use this") { if let c = captured { onDone(c) }; dismiss() }.disabled(captured == nil)
            }
        }
        .padding(24)
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                captured = Shortcut(keyCode: e.keyCode,
                                    command: e.modifierFlags.contains(.command),
                                    option: e.modifierFlags.contains(.option),
                                    control: e.modifierFlags.contains(.control),
                                    shift: e.modifierFlags.contains(.shift))
                return nil
            }
        }
        .onDisappear { if let m = monitor { NSEvent.removeMonitor(m) } }
    }
}
