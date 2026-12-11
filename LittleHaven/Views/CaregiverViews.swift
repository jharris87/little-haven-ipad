import SwiftUI

/// Opens caregiver settings. When the optional gate is on, it needs a 3-second press-and-hold
/// (an accidental-tap guard, not a password).
struct CaregiverButton: View {
    @Environment(AppModel.self) private var app
    var compact = false
    var action: (() -> Void)? = nil

    @State private var holding = false
    @State private var progress: CGFloat = 0

    private var gated: Bool { app.haven.settings.caregiverGate && !app.caregiverUnlocked }

    var body: some View {
        let label = HStack(spacing: 8) {
            ZStack {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 20, weight: .bold))
                if gated {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Palette.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 36, height: 36)
                }
            }
            .frame(width: 36, height: 36)
            if !compact {
                Text(gated ? "Caregiver (hold)" : "Caregiver")
                    .font(.rounded(17, .bold))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, compact ? 10 : 16)
        .frame(height: compact ? 50 : 54)
        .background(Capsule().fill(Color.black.opacity(0.22)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.35)))

        Group {
            if gated {
                label
                    .onLongPressGesture(minimumDuration: 3, maximumDistance: 40, perform: {
                        progress = 0
                        app.caregiverUnlocked = true
                        SoundEngine.shared.ui(.bell, midi: 79)
                        open()
                    }, onPressingChanged: { pressing in
                        if pressing {
                            withAnimation(.linear(duration: 3)) { progress = 1 }
                        } else {
                            withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
                        }
                    })
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Caregiver settings")
                    .accessibilityHint("Press and hold for three seconds")
                    .accessibilityAction(named: "Open caregiver settings") {
                        app.caregiverUnlocked = true
                        open()
                    }
            } else {
                Button(action: open) { label }
                    .buttonStyle(TileButtonStyle())
                    .accessibilityLabel("Caregiver settings")
            }
        }
    }

    private func open() {
        if let action { action() } else { app.go(.caregiver) }
    }
}

// MARK: - Caregiver settings screen

/// Caregiver configuration for the active Haven: a warm, card-based page.
/// One column on iPhone (and narrow iPad windows), two columns on wide iPad.
struct CaregiverView: View {
    @Environment(AppModel.self) private var app
    var onClose: (() -> Void)? = nil

    var body: some View {
        GeometryReader { proxy in
            let wide = !Device.isPhone && proxy.size.width >= 760
            ScrollView {
                pageContent(wide: wide, width: proxy.size.width)
                    .padding(.horizontal, Device.isPhone ? 16 : 28)
                    .padding(.top, 14)
                    .padding(.bottom, 44)
                    .frame(maxWidth: wide ? 1180 : 720)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                CareTopBar(onDone: close)
            }
        }
        .background { CareBackdrop(accent: app.accent) }
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onChange(of: app.haven.settings) { _, _ in app.applyAudioSettings() }
    }

    @ViewBuilder
    private func pageContent(wide: Bool, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            CareHero()
            CarePresetsCard(stacked: width < 640)
            if wide {
                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 20) {
                        CareSoundCard()
                        CareSightsCard()
                        CareVoiceCard()
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                    VStack(spacing: 20) {
                        CareEndingsCard()
                        CareActivitiesCard()
                        CareCompanionCard()
                        CareHavensCard()
                        CareSafetyCard()
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            } else {
                VStack(spacing: 20) {
                    CareSoundCard()
                    CareSightsCard()
                    CareEndingsCard()
                    CareVoiceCard()
                    CareActivitiesCard()
                    CareCompanionCard()
                    CareHavensCard()
                    CareSafetyCard()
                }
            }
            CareFooter()
        }
    }

    private func close() {
        app.caregiverUnlocked = false
        if let onClose { onClose() } else { app.go(.home) }
    }
}

// MARK: - Shared styling

/// A soft color pair for each settings card: `soft` for the icon circle, `deep` for controls.
struct CareTheme {
    let deep: Color
    let soft: Color

    static let presets = CareTheme(deep: Color(hex: 0x8A6FD1), soft: Color(hex: 0xF0EAFF))
    static let sound = CareTheme(deep: Color(hex: 0x6E5FD0), soft: Color(hex: 0xECE8FF))
    static let sights = CareTheme(deep: Color(hex: 0x2E8F80), soft: Color(hex: 0xDDF4EE))
    static let voice = CareTheme(deep: Color(hex: 0xC9577D), soft: Color(hex: 0xFCE4EC))
    static let endings = CareTheme(deep: Color(hex: 0xC27A2C), soft: Color(hex: 0xFFF0DC))
    static let activities = CareTheme(deep: Color(hex: 0x3478B8), soft: Color(hex: 0xE1EFFB))
    static let companion = CareTheme(deep: Color(hex: 0x23966F), soft: Color(hex: 0xDDF5EA))
    static let havens = CareTheme(deep: Color(hex: 0x8A5CC0), soft: Color(hex: 0xF1E7FB))
    static let safety = CareTheme(deep: Color(hex: 0x4F6E91), soft: Color(hex: 0xE5ECF4))

    static let ink = Palette.ink
    static let gentleInk = Palette.ink.opacity(0.64)
    static let warmCoral = Color(hex: 0xD2555F)
    static let starGold = Color(hex: 0xE3A21A)
}

extension Font {
    /// Rounded type that follows Dynamic Type.
    static func care(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        Font.system(style, design: .rounded).weight(weight)
    }
}

extension View {
    /// A roomy, friendly text field surface.
    func careField(tint: Color) -> some View {
        self
            .font(.care(.body, .medium))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(tint.opacity(0.3), lineWidth: 1.5)
            )
    }
}

extension AppModel {
    /// A binding into the active haven's sensory settings, with an optional side effect after it changes.
    func careBinding<T>(_ keyPath: WritableKeyPath<SensorySettings, T>,
                        onSet: ((T) -> Void)? = nil) -> Binding<T> {
        Binding(
            get: { self.haven.settings[keyPath: keyPath] },
            set: { newValue in
                self.haven.settings[keyPath: keyPath] = newValue
                onSet?(newValue)
            }
        )
    }
}

/// Little sound samples so caregivers can hear what a change does.
enum CarePreview {
    static func chime(_ app: AppModel) {
        app.applyAudioSettings()
        SoundEngine.shared.ui(.bell, midi: 76, gain: 0.4)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            SoundEngine.shared.ui(.bell, midi: 83, gain: 0.28)
        }
    }
}

/// Warm cream-to-lavender wash with a few soft glows. Static, so it is calm and cheap.
struct CareBackdrop: View {
    var accent: Color

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xFFF8EE), Color(hex: 0xFCEEE8), Color(hex: 0xEFE9FF)],
                           startPoint: .top, endPoint: .bottom)
            GeometryReader { geo in
                glows(geo.size)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func glows(_ size: CGSize) -> some View {
        let w = max(size.width, 1)
        let h = max(size.height, 1)
        return ZStack {
            Circle()
                .fill(accent.opacity(0.20))
                .frame(width: w * 0.8, height: w * 0.8)
                .blur(radius: 90)
                .position(x: w * 0.1, y: h * 0.06)
            Circle()
                .fill(Color(hex: 0xFFC9A8).opacity(0.30))
                .frame(width: w * 0.7, height: w * 0.7)
                .blur(radius: 90)
                .position(x: w * 0.95, y: h * 0.45)
            Circle()
                .fill(Color(hex: 0xC9B8FF).opacity(0.28))
                .frame(width: w * 0.75, height: w * 0.75)
                .blur(radius: 100)
                .position(x: w * 0.2, y: h * 0.95)
        }
    }
}

/// Sticky bar with a clear Done button.
struct CareTopBar: View {
    var onDone: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label {
                Text("Caregiver settings")
            } icon: {
                Image(systemName: "heart.fill")
                    .foregroundStyle(Color(hex: 0xE57A9A))
            }
            .font(.care(.headline, .bold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            Button(action: onDone) {
                Label("Done", systemImage: "checkmark")
                    .lineLimit(1)
                    .fixedSize()
            }
            .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0x9C8CFF), Color(hex: 0x6E5FD0)], radius: 22))
            .accessibilityLabel("Done")
            .accessibilityHint("Closes caregiver settings")
        }
        .padding(.horizontal, Device.isPhone ? 16 : 26)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Palette.ink.opacity(0.07))
                .frame(height: 1)
        }
    }
}

/// The card every group of settings lives in.
struct CareCard<Content: View>: View {
    let theme: CareTheme
    let icon: String
    let title: String
    let blurb: String
    let content: Content

    init(theme: CareTheme, icon: String, title: String, blurb: String, @ViewBuilder content: () -> Content) {
        self.theme = theme
        self.icon = icon
        self.title = title
        self.blurb = blurb
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            content
        }
        .padding(Device.isPhone ? 18 : 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardShape.fill(Color.white.opacity(0.84)))
        .overlay(cardShape.strokeBorder(Color.white, lineWidth: 1.5))
        .shadow(color: Color(hex: 0x7A5C9E).opacity(0.10), radius: 18, x: 0, y: 8)
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(theme.soft)
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.deep)
            }
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.care(.title3, .bold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(blurb)
                    .font(.care(.subheadline))
                    .foregroundStyle(CareTheme.gentleInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A small label above a group of controls.
struct CareSubhead: View {
    let title: String
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.care(.subheadline, .bold))
                .foregroundStyle(Palette.ink.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            if let note {
                Text(note)
                    .font(.care(.footnote))
                    .foregroundStyle(Palette.ink.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }
}

/// A big, soft switch. The whole row is the tap target.
struct CareSwitchStyle: ToggleStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                configuration.isOn.toggle()
            }
            Haptics.tap()
        } label: {
            HStack(alignment: .center, spacing: 14) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
                CareSwitchKnob(isOn: configuration.isOn, tint: tint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

struct CareSwitchKnob: View {
    let isOn: Bool
    let tint: Color

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? tint : Color(hex: 0xDAD4E6))
            Circle()
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.15), radius: 2, x: 0, y: 1)
                .padding(3)
        }
        .frame(width: 60, height: 36)
        .accessibilityHidden(true)
    }
}

/// A labelled switch with a gentle explanation underneath.
struct CareToggleRow: View {
    let title: String
    var detail: String? = nil
    @Binding var isOn: Bool
    let tint: Color

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.care(.body, .semibold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .font(.care(.footnote))
                        .foregroundStyle(Palette.ink.opacity(0.62))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(CareSwitchStyle(tint: tint))
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 62)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(tint.opacity(0.07))
        )
    }
}

struct CarePillOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var symbol: String? = nil
    var spoken: String? = nil
    var id: String { title }
}

/// Big, easy-to-tap segmented choices.
struct CarePills<Value: Hashable>: View {
    let options: [CarePillOption<Value>]
    @Binding var selection: Value
    let tint: Color
    var onPick: ((Value) -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options) { option in
                pill(option)
            }
        }
    }

    private func pill(_ option: CarePillOption<Value>) -> some View {
        let selected = option.value == selection
        return Button {
            selection = option.value
            Haptics.tap()
            onPick?(option.value)
        } label: {
            pillLabel(option, selected: selected)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(option.spoken ?? option.title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func pillLabel(_ option: CarePillOption<Value>, selected: Bool) -> some View {
        VStack(spacing: 4) {
            if let symbol = option.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
            }
            Text(option.title)
                .font(.care(.subheadline, .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(selected ? Color.white : Palette.ink.opacity(0.75))
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(selected ? tint : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(tint.opacity(selected ? 0 : 0.25), lineWidth: 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Header and footer

struct CareHero: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(alignment: .center, spacing: Device.isPhone ? 14 : 22) {
            companion
            VStack(alignment: .leading, spacing: 6) {
                Text("CAREGIVER CORNER")
                    .font(.care(.caption, .heavy))
                    .tracking(1.2)
                    .foregroundStyle(CareTheme.presets.deep)
                Text(title)
                    .font(.care(Device.isPhone ? .title2 : .largeTitle, .bold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Small changes here can help play feel safe, calm and just right. Take your time. You can change anything back whenever you like.")
                    .font(.care(.subheadline))
                    .foregroundStyle(CareTheme.gentleInk)
                    .fixedSize(horizontal: false, vertical: true)
                Label("Changes save automatically", systemImage: "checkmark.seal.fill")
                    .font(.care(.footnote, .semibold))
                    .foregroundStyle(CareTheme.companion.deep)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private var companion: some View {
        if app.haven.companion.presence == .hidden {
            ZStack {
                Circle().fill(Color(hex: 0xFCE4EC))
                Image(systemName: "heart.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Color(hex: 0xE57A9A))
            }
            .frame(width: Device.s(96, phone: 68), height: Device.s(96, phone: 68))
            .accessibilityHidden(true)
        } else {
            TappableCompanion(settings: app.haven.companion,
                              size: Device.s(110, phone: 76),
                              still: app.reduceMotion)
        }
    }

    private var title: String {
        let name = app.haven.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Settings for this haven" }
        if name.lowercased().hasSuffix("haven") { return "Settings for \(name)" }
        let owner = name.hasSuffix("s") ? "\(name)\u{2019}" : "\(name)\u{2019}s"
        return "Settings for \(owner) haven"
    }
}

struct CareFooter: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "heart.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color(hex: 0xE57A9A))
                .accessibilityHidden(true)
            Text("Thank you for all the care you give.")
                .font(.care(.subheadline, .semibold))
                .foregroundStyle(Palette.ink.opacity(0.75))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Every change saves on its own, just for this haven.")
                .font(.care(.footnote))
                .foregroundStyle(Palette.ink.opacity(0.55))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }
}

// MARK: - Presets

struct CarePresetsCard: View {
    @Environment(AppModel.self) private var app
    var stacked: Bool

    private struct Preset: Identifiable {
        let key: String
        let title: String
        let detail: String
        let symbol: String
        let colors: [Color]
        var id: String { key }
    }

    private static let presets: [Preset] = [
        Preset(key: "quiet", title: "Quiet & Gentle", detail: "Soft, lower sounds and gentle colors.",
               symbol: "moon.stars.fill", colors: [Color(hex: 0x9EDCFF), Color(hex: 0x7B6CFF)]),
        Preset(key: "colorful", title: "Colorful & Musical", detail: "Full color and medium sound for lively play.",
               symbol: "paintpalette.fill", colors: [Color(hex: 0xFF7AC6), Color(hex: 0xFFB000)]),
        Preset(key: "still", title: "Still & Simple", detail: "Less motion, soft sound and no background music.",
               symbol: "leaf.fill", colors: [Color(hex: 0xA8E6CF), Color(hex: 0x3EA88F)]),
    ]

    var body: some View {
        CareCard(theme: .presets, icon: "wand.and.stars", title: "Quick presets",
                 blurb: "One tap sets sound, color and motion together. You can fine-tune anything below.") {
            if stacked {
                VStack(spacing: 10) {
                    ForEach(Self.presets) { p in
                        tile(p)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Self.presets) { p in
                        tile(p)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tile(_ p: Preset) -> some View {
        let active = isActive(p.key)
        return Button {
            app.applyPreset(p.key)
            SoundEngine.shared.ui(.sparkle, midi: 79)
            Haptics.tap()
        } label: {
            tileLabel(p, active: active)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel("\(p.title) preset")
        .accessibilityHint(p.detail)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }

    @ViewBuilder
    private func tileLayout(_ p: Preset, active: Bool) -> some View {
        if stacked {
            HStack(spacing: 14) {
                presetIcon(p)
                presetText(p)
                Spacer(minLength: 4)
                activeMark(active)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    presetIcon(p)
                    Spacer(minLength: 4)
                    activeMark(active)
                }
                presetText(p)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func tileLabel(_ p: Preset, active: Bool) -> some View {
        let border: Color = active ? (p.colors.last ?? Palette.lilac) : Palette.ink.opacity(0.08)
        return tileLayout(p, active: active)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(border, lineWidth: active ? 2.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func presetIcon(_ p: Preset) -> some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: p.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: p.symbol)
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 50, height: 50)
        .accessibilityHidden(true)
    }

    private func presetText(_ p: Preset) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(p.title)
                .font(.care(.headline, .bold))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(p.detail)
                .font(.care(.footnote))
                .foregroundStyle(Palette.ink.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func activeMark(_ active: Bool) -> some View {
        Image(systemName: active ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(active ? CareTheme.presets.deep : Palette.ink.opacity(0.2))
            .accessibilityHidden(true)
    }

    /// True when the current settings match what the preset sets.
    private func isActive(_ key: String) -> Bool {
        let s = app.haven.settings
        switch key {
        case "quiet":
            let sound = s.softerSounds && s.soundCeiling == 0 && !s.quietEffects && s.ambientMusic
            return sound && s.gentleColors && !s.reduceMotion
        case "colorful":
            let sound = !s.softerSounds && s.soundCeiling == 1 && !s.quietEffects && s.ambientMusic
            return sound && !s.gentleColors && !s.reduceMotion
        default:
            let sound = s.softerSounds && s.soundCeiling == 0 && !s.ambientMusic
            return sound && s.gentleColors && s.reduceMotion
        }
    }
}

// MARK: - Sound & calm

struct CareSoundCard: View {
    @Environment(AppModel.self) private var app
    private let theme = CareTheme.sound

    private static let volumeOptions: [CarePillOption<Int>] = [
        CarePillOption(value: 0, title: "Soft", symbol: "speaker.wave.1.fill"),
        CarePillOption(value: 1, title: "Medium", symbol: "speaker.wave.2.fill"),
        CarePillOption(value: 2, title: "Full", symbol: "speaker.wave.3.fill"),
    ]

    var body: some View {
        CareCard(theme: theme, icon: "speaker.wave.2.fill", title: "Sound & calm",
                 blurb: "Keep sounds soft and predictable. Quieter audio can help on days when noise feels like too much.") {
            volumeChooser
            CareToggleRow(title: "Softer sound effects",
                          detail: "Rounds off brighter, sharper sounds. You will hear a sample.",
                          isOn: app.careBinding(\SensorySettings.softerSounds, onSet: { _ in CarePreview.chime(app) }),
                          tint: theme.deep)
            CareToggleRow(title: "Quiet game effects",
                          detail: "Turns off tap, splash and pop sounds inside activities.",
                          isOn: app.careBinding(\SensorySettings.quietEffects, onSet: { _ in CarePreview.chime(app) }),
                          tint: theme.deep)
            CareToggleRow(title: "Gentle background music",
                          detail: "A soft, steady hum of music on the home screen.",
                          isOn: app.careBinding(\SensorySettings.ambientMusic),
                          tint: theme.deep)
        }
    }

    private var volumeChooser: some View {
        VStack(alignment: .leading, spacing: 10) {
            CareSubhead(title: "How loud Little Haven can get",
                        note: "Tap a level to hear a gentle sample.")
            CarePills(options: Self.volumeOptions,
                      selection: app.careBinding(\SensorySettings.soundCeiling),
                      tint: theme.deep,
                      onPick: { _ in CarePreview.chime(app) })
        }
    }
}

// MARK: - Sights & touch

struct CareSightsCard: View {
    @Environment(AppModel.self) private var app
    private let theme = CareTheme.sights

    var body: some View {
        CareCard(theme: theme, icon: "eye.fill", title: "Sights & touch",
                 blurb: "Calmer colors, less movement and bigger targets can make the screen feel easier on the senses.") {
            CareToggleRow(title: "Gentle colors",
                          detail: "Softens bright colors across the app.",
                          isOn: app.careBinding(\SensorySettings.gentleColors),
                          tint: theme.deep)
            colorPreview
            CareToggleRow(title: "Reduce motion",
                          detail: "Slows and stills drifting backgrounds and bouncing effects.",
                          isOn: app.careBinding(\SensorySettings.reduceMotion),
                          tint: theme.deep)
            CareToggleRow(title: "Larger activity tiles",
                          detail: "Bigger, fewer tiles on the home screen. Easier to see and tap.",
                          isOn: app.careBinding(\SensorySettings.largeTiles),
                          tint: theme.deep)
            CareToggleRow(title: "Gentle vibrations",
                          detail: "A soft buzz on taps, on devices that support it.",
                          isOn: app.careBinding(\SensorySettings.haptics, onSet: { _ in app.applyAudioSettings() }),
                          tint: theme.deep)
        }
    }

    private var colorPreview: some View {
        let gentle = app.haven.settings.gentleColors
        return HStack(spacing: 8) {
            Text("Preview")
                .font(.care(.footnote, .semibold))
                .foregroundStyle(Palette.ink.opacity(0.6))
            HStack(spacing: 6) {
                ForEach(0..<Palette.rainbow.count, id: \.self) { i in
                    Circle()
                        .fill(Palette.rainbow[i])
                        .frame(width: 22, height: 22)
                }
            }
            .saturation(gentle ? 0.55 : 1)
            .animation(.easeInOut(duration: 0.35), value: gentle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .accessibilityHidden(true)
    }
}

// MARK: - Gentle endings

struct CareEndingsCard: View {
    @Environment(AppModel.self) private var app
    private let theme = CareTheme.endings

    private static let countdownOptions: [CarePillOption<Int>] = [
        CarePillOption(value: 0, title: "None", spoken: "No countdown"),
        CarePillOption(value: 10, title: "10s", spoken: "10 seconds"),
        CarePillOption(value: 20, title: "20s", spoken: "20 seconds"),
        CarePillOption(value: 30, title: "30s", spoken: "30 seconds"),
        CarePillOption(value: 60, title: "60s", spoken: "60 seconds"),
    ]

    var body: some View {
        CareCard(theme: theme, icon: "sunset.fill", title: "Gentle endings",
                 blurb: "Stopping can be the hardest part. A soft goodbye gives time to get ready, instead of a sudden stop.") {
            CareToggleRow(title: "Gentle endings",
                          detail: "A calm goodbye screen, with choices to keep playing or take a break.",
                          isOn: app.careBinding(\SensorySettings.gentleEndings),
                          tint: theme.deep)
            countdownChooser
        }
    }

    private var countdownChooser: some View {
        let on = app.haven.settings.gentleEndings
        return VStack(alignment: .leading, spacing: 10) {
            CareSubhead(title: "Countdown before play ends")
            CarePills(options: Self.countdownOptions,
                      selection: app.careBinding(\SensorySettings.endingSeconds),
                      tint: theme.deep)
                .disabled(!on)
                .opacity(on ? 1 : 0.45)
            Text(endingNote)
                .font(.care(.footnote))
                .foregroundStyle(Palette.ink.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var endingNote: String {
        let s = app.haven.settings
        if !s.gentleEndings {
            return "Turn on gentle endings to use a countdown. Right now play ends straight away."
        }
        if s.endingSeconds == 0 {
            return "The goodbye screen appears with no countdown."
        }
        return "A soft \(s.endingSeconds)-second countdown gives time to finish up."
    }
}

// MARK: - Talking & My Voice

struct CareVoiceCard: View {
    @Environment(AppModel.self) private var app
    @State private var newPhrase = ""
    @State private var phraseToRemove: Phrase? = nil
    private let theme = CareTheme.voice

    var body: some View {
        CareCard(theme: theme, icon: "bubble.left.and.bubble.right.fill", title: "Talking & My Voice",
                 blurb: "My Voice cards let your child say what they need with one tap. Choose which words stay close at hand.") {
            CareToggleRow(title: "Speak cards aloud",
                          detail: "A calm voice reads each card when it is tapped.",
                          isOn: app.careBinding(\SensorySettings.speech),
                          tint: theme.deep)
            CareToggleRow(title: "Larger communication cards",
                          detail: "Bigger cards are easier to see and to tap.",
                          isOn: app.careBinding(\SensorySettings.largeCards),
                          tint: theme.deep)
            CareSubhead(title: "Words",
                        note: "Core words always stay. Mark up to 4 as In play to show them beside activities (\(app.haven.quickCards.count) of 4 chosen). Star favorites to keep them first.")
            phraseList
            addSection
        }
        .confirmationDialog("Remove these words?",
                            isPresented: removeBinding,
                            titleVisibility: .visible,
                            presenting: phraseToRemove) { p in
            Button("Remove \u{201C}\(p.text)\u{201D}", role: .destructive) { removePhrase(p) }
            Button("Keep them", role: .cancel) { }
        } message: { p in
            Text("\u{201C}\(p.text)\u{201D} will be taken off the My Voice board. You can add it again any time.")
        }
    }

    private var removeBinding: Binding<Bool> {
        Binding(
            get: { phraseToRemove != nil },
            set: { if !$0 { phraseToRemove = nil } }
        )
    }

    private var phraseList: some View {
        VStack(spacing: 8) {
            ForEach(Phrase.coreSet + app.haven.customPhrases) { p in
                phraseRow(p)
            }
        }
    }

    private func phraseRow(_ p: Phrase) -> some View {
        let inPlay = app.haven.quickCards.contains(p.id)
        let favorite = app.haven.favoritePhrases.contains(p.id)
        let full = !inPlay && app.haven.quickCards.count >= 4
        let color = Palette.rainbow[abs(p.colorIndex) % Palette.rainbow.count]
        // One line when the words fit; otherwise words on top and buttons underneath.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                phraseIcon(p.symbol, color: color)
                phraseText(p.text)
                    .fixedSize()
                Spacer(minLength: 4)
                phraseControls(p, inPlay: inPlay, favorite: favorite, full: full)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    phraseIcon(p.symbol, color: color)
                    phraseText(p.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 4)
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    phraseControls(p, inPlay: inPlay, favorite: favorite, full: full)
                }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(theme.deep.opacity(0.06))
        )
    }

    private func phraseIcon(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 38, height: 38)
            .background(Circle().fill(color))
            .accessibilityHidden(true)
    }

    private func phraseText(_ text: String) -> some View {
        Text(text)
            .font(.care(.body, .semibold))
            .foregroundStyle(Palette.ink)
    }

    private func phraseControls(_ p: Phrase, inPlay: Bool, favorite: Bool, full: Bool) -> some View {
        HStack(spacing: 4) {
            playChip(p, inPlay: inPlay, full: full)
            favoriteButton(p, favorite: favorite)
            if !p.core {
                deleteButton(p)
            }
        }
    }

    private func playChip(_ p: Phrase, inPlay: Bool, full: Bool) -> some View {
        Button {
            toggleQuick(p.id)
            Haptics.tap()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: inPlay ? "checkmark.circle.fill" : "plus.circle")
                Text(inPlay ? "In play" : "Add")
                    .lineLimit(1)
                    .fixedSize()
            }
            .font(.care(.footnote, .bold))
            .foregroundStyle(inPlay ? Color.white : theme.deep)
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .background(Capsule().fill(inPlay ? theme.deep : Color.white))
            .overlay(Capsule().strokeBorder(theme.deep.opacity(inPlay ? 0 : 0.35), lineWidth: 1.2))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(full)
        .opacity(full ? 0.4 : 1)
        .accessibilityLabel(inPlay ? "Remove \(p.text) from play" : "Show \(p.text) during play")
    }

    private func favoriteButton(_ p: Phrase, favorite: Bool) -> some View {
        Button {
            toggleFavoritePhrase(p.id)
            Haptics.tap()
        } label: {
            Image(systemName: favorite ? "star.fill" : "star")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(favorite ? CareTheme.starGold : Palette.ink.opacity(0.35))
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(favorite ? "Unstar \(p.text)" : "Star \(p.text)")
    }

    private func deleteButton(_ p: Phrase) -> some View {
        Button {
            phraseToRemove = p
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(CareTheme.warmCoral)
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(p.text)")
    }

    @ViewBuilder private var addSection: some View {
        if app.haven.customPhrases.count < 16 {
            VStack(alignment: .leading, spacing: 8) {
                CareSubhead(title: "Add your own words",
                            note: "\(app.haven.customPhrases.count) of 16 added so far.")
                HStack(spacing: 10) {
                    TextField("e.g. I want my headphones", text: $newPhrase)
                        .submitLabel(.done)
                        .onSubmit { addPhrase() }
                        .careField(tint: theme.deep)
                    Button {
                        addPhrase()
                    } label: {
                        Label("Add", systemImage: "plus")
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0xF29BB5), theme.deep], radius: 16))
                    .disabled(trimmedPhrase.isEmpty)
                    .opacity(trimmedPhrase.isEmpty ? 0.5 : 1)
                    .accessibilityLabel("Add words")
                }
            }
        } else {
            Text("All 16 of your own words are in use. Remove one to add another.")
                .font(.care(.footnote))
                .foregroundStyle(Palette.ink.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var trimmedPhrase: String {
        newPhrase.trimmingCharacters(in: .whitespaces)
    }

    private func toggleQuick(_ id: String) {
        if let i = app.haven.quickCards.firstIndex(of: id) {
            app.haven.quickCards.remove(at: i)
        } else if app.haven.quickCards.count < 4 {
            app.haven.quickCards.append(id)
        }
    }

    private func toggleFavoritePhrase(_ id: String) {
        if let i = app.haven.favoritePhrases.firstIndex(of: id) {
            app.haven.favoritePhrases.remove(at: i)
        } else {
            app.haven.favoritePhrases.append(id)
        }
    }

    private func removePhrase(_ p: Phrase) {
        app.haven.customPhrases.removeAll { $0.id == p.id }
        app.haven.quickCards.removeAll { $0 == p.id }
        phraseToRemove = nil
    }

    private func addPhrase() {
        let text = trimmedPhrase
        guard !text.isEmpty, app.haven.customPhrases.count < 16 else { return }
        let symbols = ["heart.circle.fill", "headphones", "figure.wave", "fork.knife", "bed.double.fill",
                       "sun.max.fill", "hand.wave.fill", "music.note", "house.fill", "car.fill"]
        let n = app.haven.customPhrases.count
        let p = Phrase(id: "custom-\(UUID().uuidString)", text: text, symbol: symbols[n % symbols.count],
                       colorIndex: n % Palette.rainbow.count, core: false)
        app.haven.customPhrases.append(p)
        newPhrase = ""
        SoundEngine.shared.ui(.sparkle, midi: 79)
    }
}

// MARK: - Activities shown

struct CareActivitiesCard: View {
    @Environment(AppModel.self) private var app
    private let theme = CareTheme.activities

    var body: some View {
        CareCard(theme: theme, icon: "square.grid.2x2.fill", title: "Activities shown",
                 blurb: "Fewer choices can feel less overwhelming. Show the ones your child loves, in the order they like.") {
            CareSubhead(title: "Show, favorite and order",
                        note: "Use the arrows to move an activity. At least one always stays visible.")
            activityList
        }
    }

    private var activityList: some View {
        let list = app.haven.orderedActivities
        return VStack(spacing: 10) {
            ForEach(Array(list.enumerated()), id: \.element) { index, a in
                activityRow(a, index: index, count: list.count)
            }
        }
    }

    private func activityRow(_ a: ActivityID, index: Int, count: Int) -> some View {
        let shown = !app.haven.hidden.contains(a.rawValue)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                activityIcon(a)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.title)
                        .font(.care(.body, .semibold))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(a.subtitle)
                        .font(.care(.footnote))
                        .foregroundStyle(Palette.ink.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(shown ? 1 : 0.55)
                showSwitch(a, shown: shown)
            }
            HStack(spacing: 8) {
                favoriteChip(a)
                Spacer(minLength: 4)
                moveButton(a, up: true, enabled: index > 0)
                moveButton(a, up: false, enabled: index < count - 1)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(theme.deep.opacity(0.06))
        )
    }

    private func activityIcon(_ a: ActivityID) -> some View {
        Image(systemName: a.symbol)
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(LinearGradient(colors: a.colors, startPoint: .top, endPoint: .bottom))
            )
            .accessibilityHidden(true)
    }

    private func showSwitch(_ a: ActivityID, shown: Bool) -> some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                setVisible(a, !shown)
            }
            Haptics.tap()
        } label: {
            CareSwitchKnob(isOn: shown, tint: theme.deep)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show \(a.title)")
        .accessibilityValue(shown ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    private func favoriteChip(_ a: ActivityID) -> some View {
        let favorite = app.isFavorite(a)
        return Button {
            app.toggleFavorite(a)
            Haptics.tap()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: favorite ? "star.fill" : "star")
                    .foregroundStyle(favorite ? CareTheme.starGold : Palette.ink.opacity(0.45))
                Text(favorite ? "Favorite" : "Make favorite")
                    .foregroundStyle(Palette.ink.opacity(0.8))
                    .lineLimit(1)
                    .fixedSize()
            }
            .font(.care(.footnote, .bold))
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(Capsule().fill(Color.white))
            .overlay(Capsule().strokeBorder(Palette.ink.opacity(0.1), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(favorite ? "Remove \(a.title) from favorites" : "Make \(a.title) a favorite")
    }

    private func moveButton(_ a: ActivityID, up: Bool, enabled: Bool) -> some View {
        Button {
            move(a, by: up ? -1 : 1)
        } label: {
            Image(systemName: up ? "arrow.up" : "arrow.down")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(theme.deep)
                .frame(width: 44, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Palette.ink.opacity(0.1), lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(up ? "Move \(a.title) up" : "Move \(a.title) down")
    }

    private func setVisible(_ a: ActivityID, _ show: Bool) {
        if show {
            app.haven.hidden.removeAll { $0 == a.rawValue }
        } else if app.haven.visibleActivities.count > 1 {
            app.haven.hidden.append(a.rawValue)
        }
    }

    private func move(_ a: ActivityID, by delta: Int) {
        var order = app.haven.orderedActivities.map(\.rawValue)
        guard let i = order.firstIndex(of: a.rawValue) else { return }
        let j = i + delta
        guard order.indices.contains(j) else { return }
        order.swapAt(i, j)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            app.haven.order = order
        }
        Haptics.tap()
    }
}

// MARK: - Companion

struct CareCompanionCard: View {
    @Environment(AppModel.self) private var app
    private let theme = CareTheme.companion

    private static let accessoryOptions: [CarePillOption<CompanionAccessory>] = [
        CarePillOption(value: .sprout, title: "Sprout", symbol: "leaf.fill"),
        CarePillOption(value: .star, title: "Star", symbol: "star.fill"),
        CarePillOption(value: .flower, title: "Flower", symbol: "camera.macro"),
    ]

    private static let presenceOptions: [CarePillOption<CompanionPresence>] = [
        CarePillOption(value: .gentle, title: "Gentle", symbol: "wind"),
        CarePillOption(value: .still, title: "Still", symbol: "pause.circle.fill"),
        CarePillOption(value: .hidden, title: "Hidden", symbol: "eye.slash.fill"),
    ]

    var body: some View {
        @Bindable var app = app
        CareCard(theme: theme, icon: "face.smiling.inverse", title: "Companion",
                 blurb: "A small friend keeps your child company. Pick a look, and how much they move.") {
            HStack(alignment: .center, spacing: 16) {
                TappableCompanion(settings: app.haven.companion,
                                  size: Device.s(100, phone: 78),
                                  still: app.reduceMotion)
                VStack(alignment: .leading, spacing: 6) {
                    CareSubhead(title: "Name")
                    TextField("Companion name", text: $app.haven.companion.name)
                        .careField(tint: theme.deep)
                }
            }
            colorSection
            VStack(alignment: .leading, spacing: 10) {
                CareSubhead(title: "Little accessory")
                CarePills(options: Self.accessoryOptions,
                          selection: $app.haven.companion.accessory,
                          tint: theme.deep)
            }
            presenceSection
            CareToggleRow(title: "Larger companion",
                          detail: "Easier to spot, and to give a little tap.",
                          isOn: $app.haven.companion.large,
                          tint: theme.deep)
            CareToggleRow(title: "Show beside play",
                          detail: "Keeps the companion nearby during activities.",
                          isOn: $app.haven.companion.showInPlay,
                          tint: theme.deep)
        }
    }

    private var presenceSection: some View {
        @Bindable var app = app
        return VStack(alignment: .leading, spacing: 10) {
            CareSubhead(title: "How they appear")
            CarePills(options: Self.presenceOptions,
                      selection: $app.haven.companion.presence,
                      tint: theme.deep)
            Text(presenceNote)
                .font(.care(.footnote))
                .foregroundStyle(Palette.ink.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var presenceNote: String {
        let name = app.haven.companion.name
        switch app.haven.companion.presence {
        case .gentle: return "\(name) softly bobs and blinks. A quiet, friendly presence."
        case .still: return "\(name) stays perfectly still, for children who find movement distracting."
        case .hidden: return "\(name) is tucked away out of sight. You can bring them back any time."
        }
    }

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            CareSubhead(title: "Color")
            HStack(spacing: 10) {
                ForEach(0..<CompanionSettings.colorNames.count, id: \.self) { i in
                    colorButton(i)
                }
            }
        }
    }

    private func colorButton(_ i: Int) -> some View {
        let selected = app.haven.companion.colorIndex == i
        let colors = CompanionSettings.colors[clamp(i, 0, CompanionSettings.colors.count - 1)]
        return Button {
            app.haven.companion.colorIndex = i
            Haptics.tap()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16, weight: .heavy))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 42, height: 42)
                .overlay(Circle().strokeBorder(selected ? theme.deep : Color.clear, lineWidth: 3).padding(-4))
                Text(CompanionSettings.colorNames[i])
                    .font(.care(.caption, .semibold))
                    .foregroundStyle(Palette.ink.opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(CompanionSettings.colorNames[i])
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

// MARK: - Havens & profiles

struct CareHavensCard: View {
    @Environment(AppModel.self) private var app
    @State private var newHavenName = ""
    @State private var removeIndex: Int? = nil
    private let theme = CareTheme.havens

    var body: some View {
        @Bindable var app = app
        CareCard(theme: theme, icon: "house.fill", title: "Havens & profiles",
                 blurb: "Each haven keeps its own settings, words and favorites. Handy for siblings, school, or a therapy room.") {
            VStack(alignment: .leading, spacing: 8) {
                CareSubhead(title: "This haven\u{2019}s name")
                TextField("Name", text: $app.haven.name)
                    .careField(tint: theme.deep)
            }
            accentSection
            CareSubhead(title: "All havens",
                        note: "Up to 6. Switching changes every setting on this screen to that haven\u{2019}s.")
            havenList
            addSection
        }
        .confirmationDialog("Remove this haven?",
                            isPresented: removeBinding,
                            titleVisibility: .visible,
                            presenting: removeIndex) { i in
            Button("Remove \(havenName(i))", role: .destructive) {
                app.removeHaven(at: i)
                removeIndex = nil
            }
            Button("Keep it", role: .cancel) { }
        } message: { i in
            Text("\(havenName(i)) and its settings, words and favorites will be removed from this device.")
        }
    }

    private var removeBinding: Binding<Bool> {
        Binding(
            get: { removeIndex != nil },
            set: { if !$0 { removeIndex = nil } }
        )
    }

    private func havenName(_ i: Int) -> String {
        guard app.havens.indices.contains(i) else { return "This haven" }
        let name = app.havens[i].name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "This haven" : name
    }

    private var accentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            CareSubhead(title: "Accent color")
            HStack(spacing: 4) {
                ForEach(0..<Palette.accents.count, id: \.self) { i in
                    accentButton(i)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func accentButton(_ i: Int) -> some View {
        let selected = app.haven.accent == i
        return Button {
            app.haven.accent = i
            Haptics.tap()
        } label: {
            ZStack {
                Circle().fill(Palette.accents[i])
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                }
            }
            .frame(width: 38, height: 38)
            .overlay(Circle().strokeBorder(selected ? Palette.ink : Color.clear, lineWidth: 2.5).padding(-4))
            .frame(width: 44, height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(Palette.accentNames[i])
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var havenList: some View {
        VStack(spacing: 8) {
            ForEach(Array(app.havens.enumerated()), id: \.element.id) { i, h in
                havenRow(i, h)
            }
        }
    }

    private func havenRow(_ i: Int, _ h: Haven) -> some View {
        let active = i == app.activeIndex
        let name = h.name.isEmpty ? "Unnamed haven" : h.name
        return HStack(spacing: 10) {
            Circle()
                .fill(Palette.accent(h.accent))
                .frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                .accessibilityHidden(true)
            Text(name)
                .font(.care(.body, .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            if active {
                Label("Active", systemImage: "checkmark.circle.fill")
                    .font(.care(.footnote, .bold))
                    .foregroundStyle(theme.deep)
                    .lineLimit(1)
                    .fixedSize()
            } else {
                switchButton(i, name: name)
            }
            if app.havens.count > 1 {
                Button {
                    removeIndex = i
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(CareTheme.warmCoral)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(name)")
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(active ? theme.soft : theme.deep.opacity(0.05))
        )
    }

    private func switchButton(_ i: Int, name: String) -> some View {
        Button {
            app.switchHaven(i)
            SoundEngine.shared.ui(.bell, midi: 76)
            Haptics.tap()
        } label: {
            Text("Switch")
                .font(.care(.footnote, .bold))
                .foregroundStyle(theme.deep)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(Capsule().fill(Color.white))
                .overlay(Capsule().strokeBorder(theme.deep.opacity(0.35), lineWidth: 1.2))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Switch to \(name)")
    }

    @ViewBuilder private var addSection: some View {
        if app.havens.count < 6 {
            VStack(alignment: .leading, spacing: 8) {
                CareSubhead(title: "Add a haven",
                            note: "The new haven opens straight away, with fresh settings.")
                HStack(spacing: 10) {
                    TextField("e.g. Grandma\u{2019}s house", text: $newHavenName)
                        .submitLabel(.done)
                        .onSubmit { addHaven() }
                        .careField(tint: theme.deep)
                    Button {
                        addHaven()
                    } label: {
                        Label("Add", systemImage: "plus")
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0xC3A6F0), theme.deep], radius: 16))
                    .accessibilityLabel("Add haven")
                }
            }
        } else {
            Text("You have 6 havens, the most Little Haven keeps. Remove one to add another.")
                .font(.care(.footnote))
                .foregroundStyle(Palette.ink.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func addHaven() {
        app.addHaven(name: newHavenName.trimmingCharacters(in: .whitespaces))
        newHavenName = ""
        SoundEngine.shared.ui(.sparkle, midi: 79)
    }
}

// MARK: - Safety & saving

struct CareSafetyCard: View {
    @Environment(AppModel.self) private var app
    private let theme = CareTheme.safety

    var body: some View {
        CareCard(theme: theme, icon: "lock.shield.fill", title: "Safety & saving",
                 blurb: "Small guards that keep settings in grown-up hands, and artwork where you want it.") {
            CareToggleRow(title: "Caregiver gate",
                          detail: "Opening settings needs a 3-second press and hold. It stops wandering little fingers. It is not a password.",
                          isOn: app.careBinding(\SensorySettings.caregiverGate),
                          tint: theme.deep)
            CareToggleRow(title: "Allow saving artwork to Photos",
                          detail: "Lets finished pictures be kept in the Photos app.",
                          isOn: app.careBinding(\SensorySettings.allowSaving),
                          tint: theme.deep)
        }
    }
}
