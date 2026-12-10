import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// Vivid hue color. `h` wraps around 0...1.
    static func hue(_ h: Double, s: Double = 0.85, b: Double = 1, opacity: Double = 1) -> Color {
        var x = h.truncatingRemainder(dividingBy: 1)
        if x < 0 { x += 1 }
        return Color(hue: x, saturation: s, brightness: b, opacity: opacity)
    }
}

/// The app's palette. Saturated, candy-bright colors with deep jewel backgrounds.
enum Palette {
    static let ink = Color(hex: 0x241A4A)
    static let cream = Color(hex: 0xFFF8EE)
    static let gold = Color(hex: 0xFFD23F)
    static let night = Color(hex: 0x130B33)

    static let mint = Color(hex: 0x3EE6B5)
    static let lilac = Color(hex: 0xB07CFF)
    static let sky = Color(hex: 0x4FC3FF)
    static let peach = Color(hex: 0xFF9E7A)
    static let coral = Color(hex: 0xFF5C7A)
    static let sun = Color(hex: 0xFFC83D)
    static let berry = Color(hex: 0xE0409A)
    static let lime = Color(hex: 0x9BEA4A)

    /// Haven accent choices.
    static let accents: [Color] = [mint, lilac, sky, peach, coral, sun]
    static let accentNames = ["Mint", "Lilac", "Sky", "Peach", "Coral", "Sunshine"]

    static func accent(_ i: Int) -> Color { accents[clamp(i, 0, accents.count - 1)] }

    /// Rainbow used by communication cards and swatches.
    static let rainbow: [Color] = [
        Color(hex: 0xFF4D6D), Color(hex: 0xFF8A3D), Color(hex: 0xFFC93C), Color(hex: 0x5BE37D),
        Color(hex: 0x2EC4F1), Color(hex: 0x5B6CFF), Color(hex: 0xA65BFF), Color(hex: 0xFF5BC8),
    ]
}

// MARK: - Reusable surfaces

struct GlassCard: ViewModifier {
    var radius: CGFloat = 28
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
            )
    }
}

extension View {
    func glassCard(radius: CGFloat = 28) -> some View { modifier(GlassCard(radius: radius)) }
}

/// A big, round, squishy button style with a bright gradient.
struct JellyButtonStyle: ButtonStyle {
    var colors: [Color]
    var radius: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, Device.isPhone ? 14 : 20)
            .padding(.vertical, Device.isPhone ? 11 : 14)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(LinearGradient(colors: [Color.white.opacity(0.45), .clear],
                                                 startPoint: .top, endPoint: .center))
                            .padding(3)
                    )
                    .shadow(color: (colors.first ?? .black).opacity(0.45), radius: configuration.isPressed ? 4 : 12, y: configuration.isPressed ? 2 : 6)
            )
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

/// Round icon button used in toolbars.
struct OrbButtonStyle: ButtonStyle {
    var tint: Color = .white
    var size: CGFloat = 52

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Circle().fill(.ultraThinMaterial))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.4), lineWidth: 1))
            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

/// Phone sizing. The layouts were drawn for iPad; on iPhone big type and fixed
/// sizes shrink so text keeps room to breathe.
enum Device {
    static let isPhone = UIDevice.current.userInterfaceIdiom == .phone
    /// A size for iPad, scaled down on iPhone.
    static func s(_ ipad: CGFloat, phone: CGFloat? = nil) -> CGFloat {
        isPhone ? (phone ?? ipad * 0.7) : ipad
    }
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        let sized = (Device.isPhone && size > 18) ? max(18, (size * 0.72).rounded()) : size
        return .system(size: sized, weight: weight, design: .rounded)
    }
}
