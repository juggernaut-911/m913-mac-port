// Visual language: a dark, slowly moving colour backdrop tinted by the mouse's own
// lighting colour, frosted glass cards on top, and springy animations.

import M913Kit
import SwiftUI

enum Theme {
    static let corner: CGFloat = 22
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)
    static let quick = Animation.spring(response: 0.25, dampingFraction: 0.9)
    static let ink = Color(red: 0.05, green: 0.06, blue: 0.10)
}

extension AppState {
    /// The app's accent follows the colour stored in the mouse.
    var accent: Color {
        let c = onboard.lighting.color
        let base = Color(rgb: c)
        // Very dark colours make a poor accent; fall back to a cool blue.
        return Int(c.r) + Int(c.g) + Int(c.b) < 120 ? Color(red: 0.35, green: 0.55, blue: 1) : base
    }
}

/// Moving blurred colour fields behind everything.
struct GlassBackdrop: View {
    var tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack {
                    Theme.ink
                    blob(tint.opacity(0.55), size: w * 0.7)
                        .offset(x: cos(t / 9) * w * 0.25 - w * 0.15, y: sin(t / 11) * h * 0.2 - h * 0.2)
                    blob(Color.purple.opacity(0.45), size: w * 0.6)
                        .offset(x: sin(t / 13) * w * 0.3 + w * 0.25, y: cos(t / 10) * h * 0.25 + h * 0.15)
                    blob(Color.cyan.opacity(0.30), size: w * 0.5)
                        .offset(x: cos(t / 15) * w * 0.2, y: sin(t / 12) * h * 0.3 + h * 0.3)
                }
                .frame(width: w, height: h)
            }
        }
        .ignoresSafeArea()
    }

    private func blob(_ c: Color, size: CGFloat) -> some View {
        Circle().fill(c).frame(width: size, height: size).blur(radius: size * 0.28)
    }
}

/// Frosted glass panel.
struct GlassCard: ViewModifier {
    var padding: CGFloat = 18
    var corner: CGFloat = Theme.corner
    var highlighted = false
    var tint: Color = .white

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .fill(LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.02)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing)))
            }
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [(highlighted ? tint : .white).opacity(highlighted ? 0.9 : 0.28),
                                                          .white.opacity(0.05)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: highlighted ? 1.6 : 1))
            .shadow(color: highlighted ? tint.opacity(0.35) : .black.opacity(0.25), radius: highlighted ? 18 : 14, y: 8)
    }
}

extension View {
    func glassCard(padding: CGFloat = 18, corner: CGFloat = Theme.corner, highlighted: Bool = false, tint: Color = .white) -> some View {
        modifier(GlassCard(padding: padding, corner: corner, highlighted: highlighted, tint: tint))
    }
}

/// Capsule glass button that lifts on hover.
struct GlassButtonStyle: ButtonStyle {
    var prominent = false
    var tint: Color = .accentColor
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        GlassButtonBody(configuration: configuration, prominent: prominent, tint: tint)
    }
}

private struct GlassButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let prominent: Bool
    let tint: Color
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        configuration.label
            .font(.callout.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background {
                Capsule().fill(prominent ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(.ultraThinMaterial))
            }
            .overlay(Capsule().strokeBorder(.white.opacity(prominent ? 0.35 : 0.2)))
            .foregroundStyle(prominent ? .white : .primary)
            .scaleEffect(configuration.isPressed ? 0.96 : (hover && enabled ? 1.03 : 1))
            .opacity(enabled ? 1 : 0.45)
            .shadow(color: prominent ? tint.opacity(hover ? 0.55 : 0.3) : .clear, radius: 10, y: 4)
            .animation(Theme.quick, value: hover)
            .animation(Theme.quick, value: configuration.isPressed)
            .onHover { hover = $0 }
    }
}

struct PaneHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 28, weight: .bold, design: .rounded))
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CardTitle: View {
    let text: String
    var icon: String?
    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).foregroundStyle(.secondary) }
            Text(text.uppercased()).font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
        }
    }
}

/// Small status tile used on the overview.
struct StatTile: View {
    let icon: String
    let title: String
    let value: String
    var good: Bool? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: icon).font(.title3)
                Spacer()
                if let good {
                    Circle().fill(good ? Color.green : Color.orange).frame(width: 8, height: 8)
                        .shadow(color: good ? .green : .orange, radius: 4)
                }
            }
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14, corner: 18)
    }
}
