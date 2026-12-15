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
    @State private var pane: Pane = Pane.allCases.first { "\($0)" == ProcessInfo.processInfo.environment["M913_PANE"] } ?? .overview
    @Namespace private var sidebarNS

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ZStack {
                Group {
                    switch pane {
                    case .overview: OverviewView(pane: $pane)
                    case .buttons: ButtonsView()
                    case .performance: PerformanceView()
                    case .lighting: LightingView()
                    case .macros: MacrosView()
                    case .profiles: ProfilesView()
                    case .lab: LabView()
                    }
                }
                .id(pane)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 14)), removal: .opacity))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .animation(Theme.spring, value: pane)
        }
        .background(GlassBackdrop(tint: state.accent))
        .preferredColorScheme(.dark)
        .tint(state.accent)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "computermouse.fill")
                    .font(.title2)
                    .foregroundStyle(state.accent.gradient)
                    .shadow(color: state.accent, radius: 8)
                VStack(alignment: .leading, spacing: 0) {
                    Text("M913").font(.system(.title3, design: .rounded).weight(.bold))
                    Text("Impact Elite").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.top, 34).padding(.bottom, 18)

            ForEach(Pane.allCases) { p in
                Button { withAnimation(Theme.spring) { pane = p } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.icon).frame(width: 20)
                        Text(p.rawValue)
                        Spacer()
                    }
                    .font(.callout.weight(pane == p ? .semibold : .regular))
                    .foregroundStyle(pane == p ? .primary : .secondary)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background {
                        if pane == p {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(state.accent.opacity(0.28))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(state.accent.opacity(0.6)))
                                .shadow(color: state.accent.opacity(0.4), radius: 8)
                                .matchedGeometryEffect(id: "sel", in: sidebarNS)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            StatusPill()
        }
        .padding(12)
        .frame(width: 210)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.08)).frame(width: 1) }
    }
}

/// Connection, activity and battery, floating bottom right.
struct StatusPill: View {
    @EnvironmentObject var state: AppState
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(state.connected ? .green : .red).frame(width: 8, height: 8)
                .shadow(color: state.connected ? .green : .red, radius: pulse ? 6 : 2)
                .onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever()) { pulse = true } }
            if state.busy { ProgressView().controlSize(.small) }
            Text(state.lastError ?? state.status)
                .foregroundStyle(state.lastError == nil ? Color.secondary : Color.red)
                .lineLimit(2)
            Spacer(minLength: 0)
            if let b = state.battery {
                Divider().frame(height: 12)
                Label("\(b)%", systemImage: b > 50 ? "battery.75" : "battery.25")
            }
        }
        .font(.caption)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(.ultraThinMaterial))
        .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        .animation(Theme.spring, value: state.status)
    }
}

struct OverviewView: View {
    @EnvironmentObject var state: AppState
    @Binding var pane: Pane
    @State private var selection: PhysicalButton?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PaneHeader(title: "Your M913", subtitle: state.connected ? "Connected. Press any button to see it light up." : "Plug in the receiver and switch the mouse on.")

                HStack(alignment: .top, spacing: 20) {
                    VStack {
                        MouseView(selection: $selection)
                            .padding(.vertical, 16)
                        if let s = selection {
                            Button("Edit \(s.name) →") { withAnimation(Theme.spring) { pane = .buttons } }
                                .buttonStyle(GlassButtonStyle(prominent: true, tint: state.accent))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .glassCard()
                    .animation(Theme.spring, value: selection)

                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            StatTile(icon: "dot.radiowaves.left.and.right", title: "Receiver", value: state.connected ? "Connected" : "Not found", good: state.connected)
                            StatTile(icon: "battery.75", title: "Battery", value: state.battery.map { "\($0)%" } ?? "Unknown")
                        }
                        HStack(spacing: 12) {
                            StatTile(icon: "speedometer", title: "DPI level \(state.onboard.activeDPILevel + 1)",
                                     value: "\(state.onboard.dpiLevels[min(4, max(0, state.onboard.activeDPILevel))].x) DPI")
                            StatTile(icon: "waveform.path.ecg", title: "Polling", value: state.onboard.pollingRate.label)
                        }
                        HStack(spacing: 12) {
                            StatTile(icon: "lightbulb.fill", title: "Lighting", value: state.onboard.lighting.mode.label)
                            StatTile(icon: "app.badge", title: "Active profile", value: RemapEngine.shared.activeProfile.name)
                        }
                        HStack {
                            Button { state.readFromMouse() } label: { Label("Read from mouse", systemImage: "arrow.down.circle") }
                                .disabled(!state.connected || state.busy)
                            Button { state.restoreBackup() } label: { Label("Restore first backup…", systemImage: "clock.arrow.circlepath") }
                                .disabled(!state.connected || state.busy || !Backup.exists)
                        }
                        .buttonStyle(GlassButtonStyle())
                    }
                    .frame(width: 360)
                }

                if !state.onboard.warnings.isEmpty {
                    VStack(alignment: .leading) {
                        ForEach(state.onboard.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                    }
                    .glassCard()
                }

                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 14) {
                        CardTitle(text: "Permissions", icon: "lock.shield")
                        PermissionRow(title: "Input Monitoring", detail: "Lets the app talk to the receiver and read the side buttons.",
                                      granted: state.inputMonitoring) {
                            M913Device.requestInputMonitoringAccess()
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
                        }
                        PermissionRow(title: "Accessibility", detail: "Lets the remapper send keys, clicks and macros.",
                                      granted: state.accessibility) {
                            ActionPerformer.requestAccessibility()
                        }
                        if !state.inputMonitoring || !state.accessibility {
                            HStack(alignment: .top, spacing: 10) {
                                Text("Switched on in System Settings but still shown here? macOS is holding a grant from an older build. Reset clears it, then grant both again and reopen the app.")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Button("Reset permissions") { resetPermissions() }
                                    .buttonStyle(GlassButtonStyle())
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard()

                    VStack(alignment: .leading, spacing: 12) {
                        CardTitle(text: "Remapper", icon: "arrow.triangle.swap")
                        Toggle("Side buttons follow your app profiles", isOn: $state.software.remapperEnabled)
                        Toggle("Also remap back, forward and wheel click (every mouse)", isOn: $state.software.remapSystemMouseButtons)
                            .disabled(!state.software.remapperEnabled)
                        Toggle("Open at login", isOn: Binding(get: { state.software.launchAtLogin }, set: { state.setLaunchAtLogin($0) }))
                        Text("Last button seen: \(state.lastTrigger?.label ?? "none yet")").font(.caption).foregroundStyle(.secondary)
                    }
                    .toggleStyle(.switch)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard()
                }
            }
            .padding(24)
            .padding(.bottom, 40)
        }
    }
}

/// Clears this app's Input Monitoring and Accessibility entries so macOS asks afresh.
private func resetPermissions() {
    let id = Bundle.main.bundleIdentifier ?? "local.mouseport.m913"
    for service in ["ListenEvent", "Accessibility"] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", service, id]
        try? p.run()
        p.waitUntilExit()
    }
    M913Device.requestInputMonitoringAccess()
    ActionPerformer.requestAccessibility()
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
