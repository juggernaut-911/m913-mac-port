import AppKit
import M913Kit
import SwiftUI

enum Pane: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case buttons = "Buttons"
    case performance = "DPI and polling"
    case lighting = "Lighting"
    case macros = "Macros"
    case profiles = "App profiles"
    case lab = "Lab"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: return "computermouse"
        case .buttons: return "square.grid.3x3"
        case .performance: return "speedometer"
        case .lighting: return "lightbulb"
        case .macros: return "list.bullet.rectangle"
        case .profiles: return "app.badge"
        case .lab: return "testtube.2"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var state: AppState
    @State private var pane: Pane? = Pane.allCases.first { "\($0)" == ProcessInfo.processInfo.environment["M913_PANE"] } ?? .overview

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { p in
                Label(p.rawValue, systemImage: p.icon).tag(p)
            }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            VStack(spacing: 0) {
                Group {
                    switch pane ?? .overview {
                    case .overview: OverviewView()
                    case .buttons: ButtonsView()
                    case .performance: PerformanceView()
                    case .lighting: LightingView()
                    case .macros: MacrosView()
                    case .profiles: ProfilesView()
                    case .lab: LabView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                StatusBar()
            }
        }
    }
}

struct StatusBar: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(state.connected ? .green : .red).frame(width: 8, height: 8)
            if state.busy { ProgressView().controlSize(.small) }
            Text(state.lastError ?? state.status)
                .foregroundStyle(state.lastError == nil ? Color.secondary : Color.red)
                .lineLimit(1)
            Spacer()
            if let b = state.battery { Label("\(b)%", systemImage: "battery.75") }
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.bar)
    }
}

struct OverviewView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Form {
            Section("Mouse") {
                LabeledContent("Receiver", value: state.connected ? "Connected" : "Not found")
                LabeledContent("Battery", value: state.battery.map { "\($0)%" } ?? "Unknown")
                LabeledContent("Settings read", value: state.onboardLoaded ? "Yes" : "Not yet")
                HStack {
                    Button("Read settings from mouse") { state.readFromMouse() }.disabled(!state.connected || state.busy)
                    Button("Restore first backup…") { state.restoreBackup() }.disabled(!state.connected || state.busy || !Backup.exists)
                }
                if !state.onboard.warnings.isEmpty {
                    ForEach(state.onboard.warnings, id: \.self) { Text($0).foregroundStyle(.orange) }
                }
            }
            Section("Permissions") {
                PermissionRow(title: "Input Monitoring", detail: "Lets the app talk to the receiver and read the side buttons.",
                              granted: state.inputMonitoring) {
                    M913Device.requestInputMonitoringAccess()
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
                }
                PermissionRow(title: "Accessibility", detail: "Lets the remapper send keys, clicks and macros.",
                              granted: state.accessibility) {
                    ActionPerformer.requestAccessibility()
                }
            }
            Section("Remapper") {
                Toggle("Run the remapper (side buttons follow your app profiles)", isOn: $state.software.remapperEnabled)
                Toggle("Also remap back, forward and wheel click (applies to every mouse)", isOn: $state.software.remapSystemMouseButtons)
                    .disabled(!state.software.remapperEnabled)
                Toggle("Open at login", isOn: Binding(get: { state.software.launchAtLogin }, set: { state.setLaunchAtLogin($0) }))
                LabeledContent("Active profile", value: RemapEngine.shared.activeProfile.name)
                LabeledContent("Last button seen", value: state.lastTrigger?.label ?? "None yet")
            }
        }
        .formStyle(.grouped)
    }
}

struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let action: () -> Void
    var body: some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted { Button("Grant…", action: action) }
        }
    }
}
