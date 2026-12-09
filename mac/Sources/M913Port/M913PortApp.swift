import AppKit
import M913Kit
import SwiftUI

@main
struct M913PortApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        Window("M913 Port", id: "main") {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 1180, minHeight: 760)
                .onAppear { state.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)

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
