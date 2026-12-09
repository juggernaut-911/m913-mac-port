import AppKit
import M913Kit
import SwiftUI

struct PerformanceView: View {
    @EnvironmentObject var state: AppState
    @State private var linkXY = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PaneHeader(title: "DPI and polling", subtitle: "Up to five DPI levels, each with its own colour. The DPI button steps through the enabled ones.")
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        CardTitle(text: "DPI levels", icon: "speedometer")
                        Spacer()
                        Toggle("Same DPI for X and Y", isOn: $linkXY).toggleStyle(.switch).controlSize(.small)
                    }
                    HStack(spacing: 8) {
                        Text("Enabled levels").foregroundStyle(.secondary)
                        ForEach(1...5, id: \.self) { n in
                            Button { withAnimation(Theme.spring) { state.onboard.enabledDPILevels = n } } label: {
                                Text("\(n)").font(.callout.weight(.semibold)).frame(width: 30, height: 26)
                                    .background(Capsule().fill(n <= state.onboard.enabledDPILevels ? AnyShapeStyle(state.accent.opacity(0.45)) : AnyShapeStyle(Color.white.opacity(0.06))))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    ForEach(0..<5, id: \.self) { i in
                        DPIRow(index: i, level: $state.onboard.dpiLevels[i], linkXY: linkXY,
                               enabled: i < state.onboard.enabledDPILevels,
                               active: i == state.onboard.activeDPILevel)
                    }
                }
                .glassCard()

                VStack(alignment: .leading, spacing: 14) {
                    CardTitle(text: "Polling rate", icon: "waveform.path.ecg")
                    HStack(spacing: 10) {
                        ForEach(PollingRate.allCases.reversed()) { r in
                            let on = state.onboard.pollingRate == r
                            Button { withAnimation(Theme.spring) { state.onboard.pollingRate = r } } label: {
                                VStack(spacing: 2) {
                                    Text(r.label.replacingOccurrences(of: " Hz", with: "")).font(.system(.title2, design: .rounded).weight(.bold))
                                    Text("Hz").font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .glassCard(padding: 12, corner: 14, highlighted: on, tint: state.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("Higher is smoother and uses more battery.").font(.caption).foregroundStyle(.secondary)
                }
                .glassCard()

                HStack {
                    Button { state.readFromMouse() } label: { Label("Read from mouse", systemImage: "arrow.down.circle") }
                        .disabled(!state.connected || state.busy)
                    Spacer()
                    Button { state.writeToMouse([.performance]) } label: { Label("Save to mouse", systemImage: "square.and.arrow.down") }
                        .buttonStyle(GlassButtonStyle(prominent: true, tint: state.accent))
                        .disabled(!state.connected || state.busy || !state.onboardLoaded)
                }
                .buttonStyle(GlassButtonStyle())
            }
            .padding(24).padding(.bottom, 40)
        }
    }
}

struct DPIRow: View {
    let index: Int
    @Binding var level: DPILevel
    let linkXY: Bool
    let enabled: Bool
    var active = false

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                ColorPicker("", selection: colorBinding).labelsHidden().frame(width: 40)
                Circle().fill(Color(rgb: level.color)).frame(width: 10, height: 10)
                    .shadow(color: Color(rgb: level.color), radius: active ? 6 : 2)
                Text("Level \(index + 1)").frame(width: 60, alignment: .leading)
                Slider(value: dpiBinding(\.x), in: 100...16000, step: 100)
                Text("\(level.x)").font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit().frame(width: 64, alignment: .trailing)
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
        .padding(.vertical, 6).padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(active ? Color(rgb: level.color).opacity(0.12) : .clear))
        .opacity(enabled ? 1 : 0.35)
        .animation(Theme.spring, value: enabled)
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
    @State private var preview: PhysicalButton?
    private let swatches: [RGB] = [RGB(255, 0, 0), RGB(255, 120, 0), RGB(255, 220, 0), RGB(0, 255, 0),
                                   RGB(0, 220, 255), RGB(0, 0, 255), RGB(160, 0, 255), RGB(255, 0, 160), RGB(255, 255, 255)]

    private func icon(_ m: LightingMode) -> String {
        switch m {
        case .off: return "lightbulb.slash"
        case .steady: return "lightbulb.fill"
        case .breathing: return "wind"
        case .neon: return "rainbow"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PaneHeader(title: "Lighting", subtitle: "The preview shows your changes live. Save to send them to the mouse.")
                HStack(alignment: .top, spacing: 20) {
                    MouseView(selection: $preview)
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .glassCard()

                    VStack(alignment: .leading, spacing: 18) {
                        CardTitle(text: "Effect", icon: "sparkles")
                        HStack(spacing: 10) {
                            ForEach(LightingMode.allCases) { m in
                                let on = state.onboard.lighting.mode == m
                                Button { withAnimation(Theme.spring) { state.onboard.lighting.mode = m } } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: icon(m)).font(.title2)
                                        Text(m == .neon ? "Neon" : m.label).font(.caption.weight(.medium))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .glassCard(padding: 12, corner: 14, highlighted: on, tint: state.accent)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if state.onboard.lighting.mode != .neon && state.onboard.lighting.mode != .off {
                            CardTitle(text: "Colour", icon: "paintpalette")
                            HStack(spacing: 10) {
                                ForEach(swatches, id: \.self) { c in
                                    let on = state.onboard.lighting.color == c
                                    Circle().fill(Color(rgb: c))
                                        .frame(width: 28, height: 28)
                                        .overlay(Circle().strokeBorder(.white, lineWidth: on ? 3 : 0))
                                        .shadow(color: Color(rgb: c).opacity(0.8), radius: on ? 8 : 3)
                                        .scaleEffect(on ? 1.15 : 1)
                                        .onTapGesture { withAnimation(Theme.spring) { state.onboard.lighting.color = c } }
                                }
                                ColorPicker("", selection: Binding(
                                    get: { Color(rgb: state.onboard.lighting.color) },
                                    set: { state.onboard.lighting.color = $0.rgb })).labelsHidden()
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        if state.onboard.lighting.mode == .steady {
                            CardTitle(text: "Brightness", icon: "sun.max")
                            Slider(value: Binding(get: { Double(state.onboard.lighting.brightness) },
                                                  set: { state.onboard.lighting.brightness = UInt8($0) }), in: 1...255)
                                .transition(.opacity)
                        }
                        if state.onboard.lighting.mode == .breathing || state.onboard.lighting.mode == .neon {
                            CardTitle(text: "Speed", icon: "hare")
                            HStack {
                                Image(systemName: "tortoise").foregroundStyle(.secondary)
                                Slider(value: Binding(get: { Double(state.onboard.lighting.speed) },
                                                      set: { state.onboard.lighting.speed = UInt8($0.rounded()) }), in: 1...5, step: 1)
                                Image(systemName: "hare").foregroundStyle(.secondary)
                            }
                            .transition(.opacity)
                        }
                        Spacer(minLength: 0)
                        HStack {
                            Spacer()
                            Button { state.writeToMouse([.lighting]) } label: { Label("Save to mouse", systemImage: "square.and.arrow.down") }
                                .buttonStyle(GlassButtonStyle(prominent: true, tint: state.accent))
                                .disabled(!state.connected || state.busy || !state.onboardLoaded)
                        }
                    }
                    .frame(width: 430)
                    .glassCard()
                    .animation(Theme.spring, value: state.onboard.lighting.mode)
                }
            }
            .padding(24).padding(.bottom, 40)
        }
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
