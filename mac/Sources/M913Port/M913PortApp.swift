import AppKit
import M913Kit
import SwiftUI

@main
struct M913PortApp: App {
    @StateObject private var state = AppState()
    static let fitScale: CGFloat? = ProcessInfo.processInfo.environment["M913_FIT"].flatMap { Double($0) }.map { CGFloat($0) }

    var body: some Scene {
        Window("M913 Port", id: "main") {
            Group {
                if let s = Self.fitScale {
                    // Screenshot mode for small screens (the CI Mac is 1024 x 768): lay out at
                    // full size and scale the whole window down, so nothing is cut off.
                    ContentView()
                        .frame(width: 1280, height: 820)
                        .scaleEffect(s, anchor: .topLeading)
                        .frame(width: 1280 * s, height: 820 * s, alignment: .topLeading)
                } else {
                    ContentView().frame(minWidth: 1180, minHeight: 760)
                }
            }
            .environmentObject(state)
            .onAppear { state.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: Self.fitScale.map { 1280 * $0 } ?? 1280, height: Self.fitScale.map { 820 * $0 } ?? 820)

        MenuBarExtra {
            MenuBarView().environmentObject(state)
        } label: {
            Image(systemName: state.connected ? "computermouse.fill" : "computermouse")
        }
    }
}

struct MenuBarView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(state.connected ? "M913 connected" : "M913 not connected")
        if let b = state.battery { Text("Battery \(b)%") }
        Text("Profile: \(RemapEngine.shared.activeProfile.name)")
        Divider()
        Toggle("Remapper on", isOn: Binding(
            get: { state.software.remapperEnabled },
            set: { state.software.remapperEnabled = $0 }))
        Button("Open M913 Port…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        Button("Quit") { NSApp.terminate(nil) }
    }
}
