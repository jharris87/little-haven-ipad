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

    // Gradients shared by the big "always there" actions, so they look the same everywhere.
    static let voiceColors: [Color] = [Color(hex: 0xFF5C9A), Color(hex: 0xB45CFF)]
    static let breakColors: [Color] = [Color(hex: 0x4FC3FF), Color(hex: 0x5B6CFF)]
    static let doneColors: [Color] = [Color(hex: 0x3EE6B5), Color(hex: 0x1FA67A)]
    static let homeColors: [Color] = [Color(hex: 0xFFC83D), Color(hex: 0xFF8A3D)]

    /// Calm night-sky colors for resting screens.
    static let calmSky: [Color] = [Color(hex: 0x0E1B4D), Color(hex: 0x2B2A8C), Color(hex: 0x0F5F7A), Color(hex: 0x3A2380)]
}

// MARK: - Reusable surfaces

struct GlassCard: ViewModifier {
    var radius: CGFloat = 28
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.15)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
    }
}

extension View {
    func glassCard(radius: CGFloat = 28) -> some View { modifier(GlassCard(radius: radius)) }
}

/// Soft frosted capsule that groups controls at the screen edges.
struct GlassPill: ViewModifier {
    var padding: CGFloat = 5

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Capsule(style: .continuous).fill(.ultraThinMaterial))
            .background(Capsule(style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.6), Color.white.opacity(0.14)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.16), radius: 10, y: 4)
    }
}

extension View {
    func glassPill(padding: CGFloat = 5) -> some View { modifier(GlassPill(padding: padding)) }
}

/// A glossy round gradient bubble holding one symbol. Used for icons all over the app.
struct IconOrb: View {
    var symbol: String
    var colors: [Color]
    var size: CGFloat = 52
    var glow = true

    var body: some View {
        let first = colors.first ?? Color.white
        let fill = colors.count > 1 ? colors : [first, first]
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(Color.white)
            .shadow(color: Color.black.opacity(0.18), radius: 1.5, y: 1)
            .frame(width: size, height: size)
            .background(
                Circle().fill(LinearGradient(colors: fill, startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(
                Circle()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.42), Color.clear], startPoint: .top, endPoint: .center))
                    .padding(size * 0.06)
                    .allowsHitTesting(false)
            )
            .overlay(Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: max(1, size * 0.03)))
            .shadow(color: first.opacity(glow ? 0.45 : 0), radius: size * 0.12, y: size * 0.05)
    }
}

/// A big, round, squishy button style with a bright gradient.
struct JellyButtonStyle: ButtonStyle {
    var colors: [Color]
    var radius: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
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
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.4), lineWidth: 1)
                    )
                    .shadow(color: (colors.first ?? Color.black).opacity(0.45), radius: configuration.isPressed ? 4 : 12, y: configuration.isPressed ? 2 : 6)
            )
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .brightness(configuration.isPressed ? 0.05 : 0)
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
            .background(Circle().fill(Color.white.opacity(0.1)))
            .overlay(
                Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.65), Color.white.opacity(0.18)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(.spring(response: 0.22, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

/// The gentle "squish" every big tile and card uses when pressed.
struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .brightness(configuration.isPressed ? 0.04 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

/// A soft, springy press for small chrome buttons: a quick dip and a little glow.
struct SoftPressStyle: ButtonStyle {
    var scale: CGFloat = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .brightness(configuration.isPressed ? 0.07 : 0)
            .animation(.spring(response: 0.24, dampingFraction: 0.5), value: configuration.isPressed)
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

// MARK: - Interface cues

/// One place for the small sounds and taps that go with moving around the app, so every
/// screen feels the same. Sounds go through `SoundEngine.ui`, which is silent until audio has
/// started (never in screenshot mode) and respects quiet effects.
enum UICue {
    /// A light tap: a soft glass note and a haptic.
    static func tap(_ midi: Int = 84, gain: Float = 0.28) {
        SoundEngine.shared.ui(.glass, midi: midi, gain: gain)
        Haptics.tap()
    }

    /// Opening something new: a rising pair of bright notes.
    static func open(_ midi: Int = 76) {
        SoundEngine.shared.ui(.bell, midi: midi, gain: 0.3)
        later(0.08) { SoundEngine.shared.ui(.sparkle, midi: midi + 7, gain: 0.16) }
        Haptics.tap()
    }

    /// Going back or home: a warm falling pair.
    static func back() {
        SoundEngine.shared.ui(.kalimba, midi: 76, gain: 0.3)
        later(0.09) { SoundEngine.shared.ui(.kalimba, midi: 69, gain: 0.22) }
        Haptics.tap()
    }

    /// Something calm (break, pause): a low soft pad with a breath of shimmer.
    static func calm() {
        SoundEngine.shared.ui(.pad, midi: 60, gain: 0.36)
        SoundEngine.shared.ui(.shimmer, midi: 84, gain: 0.08)
        Haptics.tap()
    }

    /// A toggle: brighter when it turns on, softer when it turns off.
    static func toggle(_ on: Bool) {
        if on {
            SoundEngine.shared.ui(.sparkle, midi: 86, gain: 0.26)
        } else {
            SoundEngine.shared.ui(.tok, midi: 67, gain: 0.3)
        }
        Haptics.tap()
    }

    /// Picking item `i` of a set: each item has its own note on a pentatonic ladder.
    static func pick(_ i: Int) {
        SoundEngine.shared.ui(.glass, midi: pentatonic(i, base: 72), gain: 0.3)
        Haptics.tap()
    }

    /// MIDI note `step` degrees up C major pentatonic from `base`.
    static func pentatonic(_ step: Int, base: Int = 72) -> Int {
        let scale = [0, 2, 4, 7, 9]
        let s = max(step, 0)
        return base + 12 * (s / scale.count) + scale[s % scale.count]
    }

    private static func later(_ delay: TimeInterval, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}

// MARK: - Transitions

/// Opacity, blur and a hair of scale: a dreamy dissolve between screens.
struct SoftBlurModifier: ViewModifier {
    var amount: CGFloat

    func body(content: Content) -> some View {
        content
            .blur(radius: amount * 12)
            .opacity(Double(1 - amount))
            .scaleEffect(1 + amount * 0.035)
    }
}

extension AnyTransition {
    /// A soft, blurred dissolve. Falls back to a plain fade when `reduce` is true.
    static func softBlur(reduce: Bool = false) -> AnyTransition {
        if reduce { return .opacity }
        return .modifier(active: SoftBlurModifier(amount: 1), identity: SoftBlurModifier(amount: 0))
    }
}
