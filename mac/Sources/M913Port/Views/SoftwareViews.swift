import AppKit
import M913Kit
import SwiftUI
import UniformTypeIdentifiers

// MARK: Macros

struct MacrosView: View {
    @EnvironmentObject var state: AppState
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
        PaneHeader(title: "Macros", subtitle: "Sequences of keys, text, clicks and waits. Bind them to any button.")
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading) {
                List(selection: $selection) {
                    Section("On this Mac") {
                        ForEach(state.software.macros) { m in Text(m.name).tag(m.id) }
                    }
                    if !state.onboard.macros.isEmpty {
                        Section("Stored in the mouse") {
                            ForEach(state.onboard.macros) { m in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(m.name)
                                        Text("\(m.events.count) steps, slot \(m.slot + 1)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Import") { state.importOnboardMacro(m) }.buttonStyle(GlassButtonStyle()).controlSize(.small)
                                }
                            }
                        }
                    }
                }
                HStack {
                    Button {
                        let m = Macro()
                        state.software.macros.append(m)
                        selection = m.id
                    } label: { Image(systemName: "plus") }
                    Button {
                        state.software.macros.removeAll { $0.id == selection }
                        selection = nil
                    } label: { Image(systemName: "minus") }.disabled(selection == nil)
                }
                .buttonStyle(GlassButtonStyle())
                .padding(8)
            }
            .scrollContentBackground(.hidden)
            .frame(width: 260)
            .frame(maxHeight: .infinity)
            .glassCard(padding: 8)

            Group {
                if let i = state.software.macros.firstIndex(where: { $0.id == selection }) {
                    MacroEditor(macro: $state.software.macros[i]).scrollContentBackground(.hidden)
                } else {
                    EmptyHint(icon: "list.bullet.rectangle", text: "Macros run in software, so they can use any key, text, delay or click, and repeat while held or toggle. Add one with +, then bind it in Buttons. Macros made of keys and waits can also be stored in the mouse from the Buttons screen.")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassCard(padding: 8)
        }
        }
        .padding(24).padding(.bottom, 40)
    }
}

struct MacroEditor: View {
    @Binding var macro: Macro
    @State private var recording = false
    @State private var recordStart = Date()
    @State private var recordMonitor: Any?

    var body: some View {
        Form {
            TextField("Name", text: $macro.name)
            Picker("When triggered", selection: $macro.repeatMode) {
                ForEach(MacroRepeat.allCases) { Text($0.label).tag($0) }
            }
            Section("Steps") {
                ForEach(Array(macro.steps.enumerated()), id: \.offset) { i, step in
                    HStack {
                        Text("\(i + 1).").foregroundStyle(.secondary).frame(width: 28, alignment: .trailing)
                        if case .delay(let ms) = step {
                            Stepper("Wait \(ms) ms", value: Binding(
                                get: { ms }, set: { macro.steps[i] = .delay(ms: max(0, $0)) }), in: 0...60_000, step: 10)
                        } else {
                            Text(step.label)
                        }
                        Spacer()
                        Button { macro.steps.remove(at: i) } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                    }
                }
                .onMove { macro.steps.move(fromOffsets: $0, toOffset: $1) }
            }
            HStack {
                Button(recording ? "Stop recording" : "Record keys") { recording ? stopRecording() : startRecording() }
                Button("Add delay") { macro.steps.append(.delay(ms: 50)) }
                Menu("Add click") {
                    Button("Left click") { macro.steps += [.mouseDown(button: 0), .delay(ms: 20), .mouseUp(button: 0)] }
                    Button("Right click") { macro.steps += [.mouseDown(button: 1), .delay(ms: 20), .mouseUp(button: 1)] }
                    Button("Scroll down") { macro.steps.append(.scroll(dx: 0, dy: -3)) }
                    Button("Scroll up") { macro.steps.append(.scroll(dx: 0, dy: 3)) }
                }
                Button("Test (3 s countdown)") {
                    let steps = macro.steps
                    DispatchQueue.global().asyncAfter(deadline: .now() + 3) { RemapEngine.play(steps) }
                }
            }
            if recording {
                Text("Recording keys typed in this window, with the gaps between them as delays.").font(.caption).foregroundStyle(.orange)
            }
        }
        .formStyle(.grouped)
    }

    private func startRecording() {
        recording = true
        recordStart = Date()
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { e in
            guard !e.isARepeat else { return nil }
            let gap = Int(Date().timeIntervalSince(recordStart) * 1000)
            if gap >= 5 && !macro.steps.isEmpty { macro.steps.append(.delay(ms: gap)) }
            macro.steps.append(e.type == .keyDown ? .keyDown(e.keyCode) : .keyUp(e.keyCode))
            recordStart = Date()
            return nil
        }
    }

    private func stopRecording() {
        recording = false
        if let m = recordMonitor { NSEvent.removeMonitor(m) }
        recordMonitor = nil
    }
}

// MARK: App profiles

struct ProfilesView: View {
    @EnvironmentObject var state: AppState
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
        PaneHeader(title: "App profiles", subtitle: "Buttons can do different things in different apps. Profiles switch by themselves.")
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading) {
                List(selection: $selection) {
                    ForEach(state.software.profiles) { p in
                        VStack(alignment: .leading) {
                            Text(p.name)
                            Text(p.bundleIDs.isEmpty ? "Used everywhere else" : "\(p.bundleIDs.count) app(s)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(p.id)
                    }
                }
                HStack {
                    Button { addProfile() } label: { Image(systemName: "plus") }
                    Button {
                        state.software.profiles.removeAll { $0.id == selection && !$0.bundleIDs.isEmpty }
                        selection = nil
                    } label: { Image(systemName: "minus") }.disabled(selection == nil)
                }
                .buttonStyle(GlassButtonStyle())
                .padding(8)
            }
            .scrollContentBackground(.hidden)
            .frame(width: 260)
            .frame(maxHeight: .infinity)
            .glassCard(padding: 8)

            Group {
            if let i = state.software.profiles.firstIndex(where: { $0.id == selection }) {
                Form {
                    TextField("Name", text: $state.software.profiles[i].name)
                    Section("Activates when one of these apps is in front") {
                        ForEach(state.software.profiles[i].bundleIDs, id: \.self) { id in
                            HStack {
                                Text(appName(id))
                                Spacer()
                                Button { state.software.profiles[i].bundleIDs.removeAll { $0 == id } } label: {
                                    Image(systemName: "xmark.circle")
                                }.buttonStyle(.borderless)
                            }
                        }
                        Button("Add app…") { pickApp(into: i) }
                    }
                    Section {
                        Text("Edit what each button does for this profile in the Buttons tab (choose the profile at the top). Buttons left on Default fall back to what the mouse sends.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
            } else {
                EmptyHint(icon: "app.badge", text: "The Default profile applies everywhere. Add a profile and attach apps to it to change the buttons only while those apps are in front.")
            }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassCard(padding: 8)
        }
        }
        .padding(24).padding(.bottom, 40)
    }

    private func addProfile() {
        var p = AppProfile(name: "New profile")
        p.bundleIDs = []
        // A second "everywhere" profile would never activate, so start with the front app attached.
        if let id = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier })?.bundleIdentifier {
            p.bundleIDs = [id]
        }
        state.software.profiles.append(p)
        selection = p.id
    }

    private func pickApp(into i: Int) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier {
            state.software.profiles[i].bundleIDs.append(id)
        }
    }

    private func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path)
    }
}

// MARK: Lab

struct LabView: View {
    @EnvironmentObject var state: AppState
    @State private var start = "0000"
    @State private var length = "160"
    @State private var raw = "08 00 00 0a"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PaneHeader(title: "Lab", subtitle: "Raw memory and traffic, for checking exactly what the app reads and writes.")
            VStack(alignment: .leading) {
                HStack {
                    TextField("Start (hex)", text: $start).frame(width: 90)
                    TextField("Length", text: $length).frame(width: 70)
                    Button("Dump") {
                        state.dumpMemory(start: UInt16(start, radix: 16) ?? 0, length: Int(length) ?? 160)
                    }.disabled(!state.connected || state.busy)
                    Text("Change a setting with the mouse's own buttons, dump again, and changed bytes turn orange.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ScrollView {
                    Text(hexDump).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxHeight: .infinity)
            .glassCard()
            VStack(alignment: .leading) {
                HStack {
                    TextField("command addrHi addrLo len data…", text: $raw).font(.body.monospaced())
                    Button("Send") { state.sendRaw(hex: raw) }.disabled(!state.connected || state.busy)
                    Button("Clear log") { state.traffic.removeAll() }
                }
                List(Array(state.traffic.enumerated().reversed()), id: \.offset) { Text($0.element).font(.caption.monospaced()) }
                    .scrollContentBackground(.hidden)
            }
            .frame(height: 220)
            .glassCard()
        }
        .textFieldStyle(.roundedBorder)
        .buttonStyle(GlassButtonStyle())
        .padding(24).padding(.bottom, 40)
    }

    private var hexDump: AttributedString {
        var out = AttributedString()
        let addrs = state.memoryDump.keys.sorted()
        guard let first = addrs.first, let last = addrs.last else { return AttributedString("No data yet.") }
        var row = first & 0xFFF0
        while row <= last {
            out += AttributedString(String(format: "%04x  ", row))
            for col in 0..<16 {
                let a = row + UInt16(col)
                if let b = state.memoryDump[a] {
                    var s = AttributedString(String(format: "%02x ", b))
                    if let old = state.previousDump[a], old != b { s.foregroundColor = .orange }
                    out += s
                } else {
                    out += AttributedString("   ")
                }
            }
            out += AttributedString("\n")
            if row > 0xFFEF { break }
            row += 16
        }
        return out
    }
}

/// Centred hint for empty panels.
struct EmptyHint: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(.secondary)
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
