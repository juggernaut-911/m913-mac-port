import AppKit
import M913Kit
import SwiftUI

struct PerformanceView: View {
    @EnvironmentObject var state: AppState
    @State private var linkXY = true

    var body: some View {
        Form {
            Section("DPI levels") {
                Stepper("Enabled levels: \(state.onboard.enabledDPILevels)", value: $state.onboard.enabledDPILevels, in: 1...5)
                Toggle("Same DPI for X and Y", isOn: $linkXY)
                ForEach(0..<5, id: \.self) { i in
                    DPIRow(index: i, level: $state.onboard.dpiLevels[i], linkXY: linkXY,
                           enabled: i < state.onboard.enabledDPILevels)
                }
            }
            Section("Polling rate") {
                Picker("Report rate", selection: $state.onboard.pollingRate) {
                    ForEach(PollingRate.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                HStack {
                    Button("Read from mouse") { state.readFromMouse() }.disabled(!state.connected || state.busy)
                    Button("Save DPI and polling to mouse") { state.writeToMouse([.performance]) }
                        .disabled(!state.connected || state.busy || !state.onboardLoaded)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct DPIRow: View {
    let index: Int
    @Binding var level: DPILevel
    let linkXY: Bool
    let enabled: Bool

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                ColorPicker("", selection: colorBinding).labelsHidden().frame(width: 40)
                Text("Level \(index + 1)").frame(width: 60, alignment: .leading)
                Slider(value: dpiBinding(\.x), in: 100...16000, step: 100)
                Text("\(level.x)").monospacedDigit().frame(width: 60, alignment: .trailing)
            }
            if !linkXY {
                HStack {
                    Spacer().frame(width: 108)
                    Text("Y").frame(width: 0)
                    Slider(value: dpiBinding(\.y), in: 100...16000, step: 100)
                    Text("\(level.y)").monospacedDigit().frame(width: 60, alignment: .trailing)
                }
            }
        }
        .opacity(enabled ? 1 : 0.4)
    }

    private func dpiBinding(_ kp: WritableKeyPath<DPILevel, Int>) -> Binding<Double> {
        Binding(get: { Double(level[keyPath: kp]) }, set: { v in
            let dpi = DPITable.nearest(Int(v))
            level[keyPath: kp] = dpi
            if linkXY { level.x = dpi; level.y = dpi }
        })
    }

    private var colorBinding: Binding<Color> {
        Binding(get: { Color(rgb: level.color) }, set: { level.color = $0.rgb })
    }
}

struct LightingView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Form {
            Section {
                Text("Every lighting setting here was checked against the Windows app on this mouse. Brightness applies to Steady; speed applies to Respiration and Neon.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Effect") {
                Picker("Mode", selection: $state.onboard.lighting.mode) {
                    ForEach(LightingMode.allCases) { Text($0.label).tag($0) }
                }
                ColorPicker("Colour", selection: Binding(
                    get: { Color(rgb: state.onboard.lighting.color) },
                    set: { state.onboard.lighting.color = $0.rgb }))
                Slider(value: Binding(get: { Double(state.onboard.lighting.brightness) },
                                      set: { state.onboard.lighting.brightness = UInt8($0) }), in: 1...255) { Text("Brightness") }
                    .disabled(state.onboard.lighting.mode != .steady)
                Stepper("Speed: \(state.onboard.lighting.speed) of 5", value: Binding(
                    get: { Int(state.onboard.lighting.speed) }, set: { state.onboard.lighting.speed = UInt8($0) }), in: 1...5)
                    .disabled(state.onboard.lighting.mode == .steady || state.onboard.lighting.mode == .off)
            }
            Section {
                Button("Save lighting to mouse") { state.writeToMouse([.lighting]) }
                    .disabled(!state.connected || state.busy || !state.onboardLoaded)
            }
        }
        .formStyle(.grouped)
    }
}

extension Color {
    init(rgb: RGB) {
        self.init(red: Double(rgb.r) / 255, green: Double(rgb.g) / 255, blue: Double(rgb.b) / 255)
    }

    var rgb: RGB {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .red
        return RGB(UInt8(max(0, min(255, ns.redComponent * 255))),
                   UInt8(max(0, min(255, ns.greenComponent * 255))),
                   UInt8(max(0, min(255, ns.blueComponent * 255))))
    }
}
