import AntigravityQuotaCore
import SwiftUI

extension Color {
    init(hex: UInt32, _ opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// Material 3 tokens from the GNOME extension's stylesheet.
public struct Theme: Sendable {
    public let isDark: Bool
    public init(_ scheme: ColorScheme) { isDark = scheme == .dark }

    private func pick(_ dark: Color, _ light: Color) -> Color { isDark ? dark : light }

    public var surface: Color { pick(Color(hex: 0x1B1D23), .white) }
    public var text: Color { pick(Color(hex: 0xE3E3E3), Color(hex: 0x1F1F1F)) }
    public var muted: Color { pick(Color(hex: 0xB3B9C4), Color(hex: 0x444746)) }
    public var tile: Color { pick(Color(hex: 0x262932), Color(hex: 0xF1F5FB)) }
    public var hairline: Color { pick(.white.opacity(0.09), Color(hex: 0x0F172A, 0.08)) }
    public var track: Color { pick(Color(hex: 0x373C49), Color(hex: 0xDDE3EA)) }
    var badge: Color { pick(Color(hex: 0x8AB4F8, 0.18), Color(hex: 0xD3E3FD)) }
    var badgeText: Color { pick(Color(hex: 0xD3E3FD), Color(hex: 0x041E49)) }
    var creditPill: Color { pick(Color(hex: 0x303440), Color(hex: 0xE2EAF6)) }
    var iconButton: Color { pick(Color(hex: 0x262932), Color(hex: 0xEEF3FB)) }
    var switchOff: Color { pick(Color(hex: 0x3B404E), Color(hex: 0xC4CDD8)) }

    public func color(_ tone: Tone) -> Color {
        switch tone {
        case .primary: pick(Color(hex: 0x8AB4F8), Color(hex: 0x1A73E8))
        case .partner: pick(Color(hex: 0xC58AF9), Color(hex: 0x7B42F6))
        case .good: pick(Color(hex: 0x81C995), Color(hex: 0x188038))
        case .teal: pick(Color(hex: 0x4DD0E1), Color(hex: 0x00796B))
        case .warn: pick(Color(hex: 0xFDD663), Color(hex: 0xB06000))
        case .danger: pick(Color(hex: 0xF28B82), Color(hex: 0xC5221F))
        }
    }

    func fill(_ tone: Tone) -> Color { color(tone).opacity(isDark ? 0.16 : 0.12) }
}

extension Severity {
    func tone(healthy: Tone) -> Tone { self == .danger ? .danger : self == .warn ? .warn : healthy }
}

extension JobTile {
    var tone: Tone { ["cli": .good, "ide": .partner, "acp": .partner, "remote": .teal][environment] ?? .primary }
}

public struct Spark: Shape {
    public init() {}
    public func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height) / 24
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.midX + (x - 12) * s, y: r.midY + (y - 12) * s) }
        var path = Path()
        path.move(to: p(12, 2.2))
        path.addCurve(to: p(21.8, 12), control1: p(12.95, 8.05), control2: p(15.95, 11.05))
        path.addCurve(to: p(12, 21.8), control1: p(15.95, 12.95), control2: p(12.95, 15.95))
        path.addCurve(to: p(2.2, 12), control1: p(11.05, 15.95), control2: p(8.05, 12.95))
        path.addCurve(to: p(12, 2.2), control1: p(8.05, 11.05), control2: p(11.05, 8.05))
        path.closeSubpath()
        return path
    }
}

struct Gauge: View {
    @Environment(\.colorScheme) private var scheme
    var percent: Double
    var tone: Tone
    var height: CGFloat

    var body: some View {
        let theme = Theme(scheme)
        GeometryReader { geo in
            let fraction = min(1, max(0, percent / 100))
            Capsule().fill(theme.track)
            if fraction > 0 { Capsule().fill(theme.color(tone)).frame(width: max(height, geo.size.width * fraction)) }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("\(Int(percent)) percent")
    }
}

struct Pill: View {
    var text: String
    var foreground: Color
    var background: Color
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1).foregroundStyle(foreground)
            .padding(.horizontal, 8).padding(.vertical, 2).background(background, in: Capsule())
    }
}

struct Dot: View {
    var color: Color
    var body: some View { Circle().fill(color).frame(width: 7, height: 7) }
}

struct Tile: ViewModifier {
    var theme: Theme
    var radius: CGFloat = 16
    var border: Color?
    func body(content: Content) -> some View {
        content.padding(.horizontal, 13).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.tile, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(border ?? theme.hairline))
    }
}

/// Two texts on one line, pushed apart.
struct Row: View {
    var left: Text
    var right: Text
    var body: some View {
        HStack(spacing: 8) { left.lineLimit(1); Spacer(minLength: 0); right.lineLimit(1).layoutPriority(1) }
    }
}
