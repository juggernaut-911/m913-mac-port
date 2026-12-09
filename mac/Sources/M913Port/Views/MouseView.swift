// Live picture of the M913: the lights follow the lighting settings (including unsaved
// edits), and buttons light up while you press them. Clicking a button selects it.

import M913Kit
import SwiftUI

/// Colour of the mouse's LEDs at a moment in time, for the current lighting settings.
func ledColor(_ l: Lighting, at t: TimeInterval) -> Color {
    let period = [6.0, 4.8, 3.6, 2.6, 1.8][max(0, min(4, Int(l.speed) - 1))]
    switch l.mode {
    case .off:
        return .clear
    case .steady:
        return Color(rgb: l.color).opacity(0.25 + 0.75 * Double(l.brightness) / 255)
    case .breathing:
        let phase = 0.5 + 0.5 * sin(2 * .pi * t / period)
        return Color(rgb: l.color).opacity(0.08 + 0.92 * phase)
    case .neon:
        let hue = (t / (period * 2)).truncatingRemainder(dividingBy: 1)
        return Color(hue: hue, saturation: 0.85, brightness: 1)
    }
}

struct MouseView: View {
    @EnvironmentObject var state: AppState
    @Binding var selection: PhysicalButton?
    var showSide = true
    var vertical = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let led = ledColor(state.onboard.lighting, at: tl.date.timeIntervalSinceReferenceDate)
            let layout = vertical ? AnyLayout(VStackLayout(spacing: 22)) : AnyLayout(HStackLayout(spacing: 28))
            layout {
                TopView(led: led, selection: $selection)
                    .frame(width: vertical ? 150 : 190, height: vertical ? 236 : 300)
                if showSide {
                    SidePlate(led: led, selection: $selection)
                }
            }
        }
    }
}

// MARK: Top of the mouse

private struct TopView: View {
    @EnvironmentObject var state: AppState
    let led: Color
    @Binding var selection: PhysicalButton?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let split = h * 0.42
            ZStack(alignment: .topLeading) {
                // Underglow
                Capsule().stroke(led, lineWidth: 10).blur(radius: 14)
                    .frame(width: w, height: h)

                // Body with the two main buttons cut into it
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [Color(white: 0.20), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
                    region(.left, CGRect(x: 0, y: 0, width: w / 2 - 1.5, height: split))
                    region(.right, CGRect(x: w / 2 + 1.5, y: 0, width: w / 2 - 1.5, height: split))
                    // Logo glow
                    Image(systemName: "flame.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(led)
                        .shadow(color: led, radius: 10)
                        .position(x: w / 2, y: h * 0.74)
                }
                .frame(width: w, height: h)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))

                // Scroll wheel
                wheel(w: w, h: h)

                // Fire button, left of the left click
                key(.fire, label: "F")
                    .frame(width: 22, height: 44)
                    .position(x: -6, y: split * 0.45)
            }
        }
    }

    private func region(_ b: PhysicalButton, _ r: CGRect) -> some View {
        let pressed = state.livePressed.contains(b)
        let selected = selection == b
        return Rectangle()
            .fill(pressed ? state.accent.opacity(0.55) : (selected ? Color.white.opacity(0.14) : Color.white.opacity(0.04)))
            .overlay(Rectangle().strokeBorder(selected ? state.accent : .clear, lineWidth: 2))
            .frame(width: r.width, height: r.height)
            .offset(x: r.minX, y: r.minY)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(Theme.spring) { selection = b } }
            .animation(Theme.quick, value: pressed)
    }

    private func wheel(w: CGFloat, h: CGFloat) -> some View {
        let pressed = state.livePressed.contains(.middle)
        let selected = selection == .middle
        return ZStack {
            Capsule().fill(Color(white: 0.12))
            // Ridges move when you scroll
            VStack(spacing: 5) {
                ForEach(0..<6, id: \.self) { _ in Capsule().fill(.white.opacity(0.25)).frame(height: 2) }
            }
            .padding(.horizontal, 6)
            .offset(y: CGFloat(state.liveScroll % 4) * 1.7)
            .clipped()
            Capsule().strokeBorder(pressed ? state.accent : (selected ? state.accent : led.opacity(0.8)), lineWidth: selected || pressed ? 2.5 : 1.5)
                .shadow(color: led, radius: 6)
        }
        .frame(width: 24, height: 58)
        .scaleEffect(pressed ? 0.92 : 1)
        .position(x: w / 2, y: h * 0.2)
        .onTapGesture { withAnimation(Theme.spring) { selection = .middle } }
        .animation(Theme.quick, value: pressed)
        .animation(Theme.quick, value: state.liveScroll)
    }

    private func key(_ b: PhysicalButton, label: String) -> some View {
        KeyCap(button: b, label: label, led: led, selection: $selection)
    }
}

// MARK: Side plate (12 buttons, 4 rows of 3)

struct SidePlate: View {
    @EnvironmentObject var state: AppState
    let led: Color
    @Binding var selection: PhysicalButton?

    var body: some View {
        VStack(spacing: 8) {
            Text("SIDE").font(.caption2.weight(.semibold)).tracking(2).foregroundStyle(.secondary)
            VStack(spacing: 7) {
                row(0)
                row(1).padding(.bottom, 6)
                row(2)
                row(3)
            }
            .fixedSize()
            .padding(12)
            // Flatten the 12 keys into one layer: cheaper to redraw 30 times a second.
            .drawingGroup()
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(white: 0.09)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(led.opacity(0.6), lineWidth: 1.5))
            .shadow(color: led.opacity(0.5), radius: 14)
        }
    }
}

extension SidePlate {
    fileprivate func row(_ r: Int) -> some View {
        HStack(spacing: 7) {
            ForEach(r * 3 + 1 ... r * 3 + 3, id: \.self) { n in
                KeyCap(button: PhysicalButton.side(n), label: "\(n)", led: led, selection: $selection)
                    .frame(width: 44, height: 38)
            }
        }
    }
}

struct KeyCap: View {
    @EnvironmentObject var state: AppState
    let button: PhysicalButton
    let label: String
    let led: Color
    @Binding var selection: PhysicalButton?

    var body: some View {
        let pressed = state.livePressed.contains(button)
        let selected = selection == button
        Text(label)
            .font(.system(.callout, design: .rounded).weight(.bold))
            .foregroundStyle(.white.opacity(pressed ? 1 : 0.85))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(pressed ? AnyShapeStyle(state.accent.gradient) : AnyShapeStyle(Color(white: 0.16))))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(selected ? state.accent : .white.opacity(0.12), lineWidth: selected ? 2 : 1))
            .shadow(color: pressed ? state.accent : led.opacity(0.35), radius: pressed ? 10 : 4)
            .scaleEffect(pressed ? 0.9 : (selected ? 1.06 : 1))
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(Theme.spring) { selection = button } }
            .help(button.name)
    }
}

extension PhysicalButton {
    static func side(_ n: Int) -> PhysicalButton {
        allCases.first { $0.sideNumber == n }!
    }

    /// The button it is naturally used with: the one above or below it on the side plate.
    var partner: PhysicalButton? {
        guard let n = sideNumber else { return nil }
        let row = (n - 1) / 3
        return .side(row % 2 == 0 ? n + 3 : n - 3)
    }
}
