import SwiftUI
import Combine

/// Where we are in one slow breath: 4 s in, 1.5 s hold, 5 s out, 1.5 s rest.
struct BreathState {
    static let inhale = 4.0, hold = 1.5, exhale = 5.0, rest = 1.5
    static var cycle: Double { inhale + hold + exhale + rest }

    /// 0 in, 1 hold, 2 out, 3 rest
    let phase: Int
    /// 0...1 progress through the current phase.
    let progress: Double
    /// 0...1 orb fullness, eased.
    let fullness: Double
    /// Completed breaths.
    let count: Int

    init(t: Double) {
        let time = max(0, t)
        let c = time.truncatingRemainder(dividingBy: BreathState.cycle)
        let inEnd = BreathState.inhale
        let holdEnd = inEnd + BreathState.hold
        let outEnd = holdEnd + BreathState.exhale
        var ph = 0
        var pr = 0.0
        var raw = 0.0
        if c < inEnd {
            ph = 0
            pr = c / BreathState.inhale
            raw = pr
        } else if c < holdEnd {
            ph = 1
            pr = (c - inEnd) / BreathState.hold
            raw = 1
        } else if c < outEnd {
            ph = 2
            pr = (c - holdEnd) / BreathState.exhale
            raw = 1 - pr
        } else {
            ph = 3
            pr = (c - outEnd) / BreathState.rest
            raw = 0
        }
        phase = ph
        progress = min(max(pr, 0), 1)
        fullness = 0.5 - 0.5 * cos(raw * Double.pi)
        count = Int(time / BreathState.cycle)
    }

    var label: String {
        switch phase {
        case 0: return "Breathe in"
        case 1: return "Hold"
        case 2: return "Breathe out"
        default: return "Rest"
        }
    }

    var symbol: String {
        switch phase {
        case 0: return "arrow.up.circle.fill"
        case 1: return "pause.circle.fill"
        case 2: return "arrow.down.circle.fill"
        default: return "moon.zzz.fill"
        }
    }

    /// The orb's color for each phase: sky blue in, lilac hold, rose out, mint rest.
    static func tint(_ phase: Int) -> Color {
        switch phase {
        case 0: return Color(hex: 0x7FD8FF)
        case 1: return Color(hex: 0xC3A6FF)
        case 2: return Color(hex: 0xFF9EC7)
        default: return Color(hex: 0x8FF0CF)
        }
    }
}

/// A quiet resting space: a guided breathing orb that blooms like a flower, slow stars,
/// and a soft chord that rises with each breath in and settles with each breath out.
struct BreakView: View {
    @Environment(AppModel.self) private var app
    var onClose: () -> Void
    var closeTitle: String = "Back home"

    @State private var start = Date()

    var body: some View {
        ZStack {
            BreakBackdrop(still: app.reduceMotion)
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
                let b = BreathState(t: tl.date.timeIntervalSince(start))
                BreakScreenContent(breath: b,
                             still: app.reduceMotion,
                             companion: app.haven.companion,
                             closeTitle: closeTitle,
                             onClose: close)
                    .onChange(of: b.phase) { _, p in breathSound(p, count: b.count) }
            }
        }
        .onAppear {
            SoundEngine.shared.stopAllPlaySounds()
            SoundEngine.shared.setMusicBed(app.haven.settings.ambientMusic)
            breathSound(0, count: 0)
        }
        .onDisappear {
            SoundEngine.shared.setMusicBed(false)
        }
    }

    private func close() {
        UICue.back()
        onClose()
    }

    private func breathSound(_ phase: Int, count: Int) {
        switch phase {
        case 0:
            // A warm open chord that swells in, with a gentle star chime for each breath taken.
            SoundEngine.shared.ui(.pad, midi: 60, gain: 0.42)
            SoundEngine.shared.ui(.pad, midi: 67, gain: 0.28)
            if count > 0 {
                SoundEngine.shared.ui(.kalimba, midi: UICue.pentatonic(min(count, 8), base: 72), gain: 0.16)
            }
        case 1:
            SoundEngine.shared.ui(.shimmer, midi: 84, gain: 0.08)
        case 2:
            SoundEngine.shared.ui(.pad, midi: 55, gain: 0.38)
            SoundEngine.shared.ui(.pad, midi: 64, gain: 0.24)
        default:
            break
        }
    }
}

/// Deep, calm night sky: slow aurora, drifting soft lights and stars.
struct BreakBackdrop: View {
    var still: Bool

    var body: some View {
        ZStack {
            AuroraBackground(colors: Palette.calmSky, still: still)
            BokehField(colors: [Color(hex: 0x7FD8FF), Color(hex: 0xC3A6FF), Color(hex: 0x8FF0CF)], count: 10, still: still)
            SparkleField(count: Device.isPhone ? 40 : 60,
                         colors: [.white, Color(hex: 0xBFD7FF), Color(hex: 0xFFE7A8)], still: still)
        }
        .ignoresSafeArea()
    }
}

/// The breathing orb, its words, and the way back. Lays out side by side in landscape.
struct BreakScreenContent: View {
    let breath: BreathState
    let still: Bool
    let companion: CompanionSettings
    let closeTitle: String
    let onClose: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height * 1.15
            if wide {
                HStack(spacing: Device.s(40, phone: 20)) {
                    orb
                        .frame(maxWidth: proxy.size.height * 0.82)
                    VStack(spacing: Device.s(22, phone: 12)) {
                        Spacer(minLength: 0)
                        words
                        BreathStars(count: breath.count)
                        Spacer(minLength: 0)
                        closeButton
                    }
                    .frame(maxWidth: 420)
                }
                .padding(.horizontal, Device.s(40, phone: 20))
                .padding(.vertical, Device.s(30, phone: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: Device.s(26, phone: 14)) {
                    Spacer(minLength: 0)
                    orb
                        .frame(maxWidth: 460, maxHeight: 460)
                        .layoutPriority(-1)
                    words
                    BreathStars(count: breath.count)
                    Spacer(minLength: 0)
                    closeButton
                }
                .padding(.horizontal, 20)
                .padding(.vertical, Device.s(30, phone: 14))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var orb: some View {
        ZStack(alignment: .bottomTrailing) {
            BreathOrb(amount: breath.fullness, still: still, phase: breath.phase, progress: breath.progress)
                .aspectRatio(1, contentMode: .fit)
            if companion.presence != .hidden {
                CompanionView(settings: companion, mood: .sleepy, size: Device.s(78, phone: 56), still: still)
                    .offset(x: Device.s(10, phone: 6), y: Device.s(6, phone: 4))
                    .accessibilityHidden(true)
            }
        }
    }

    private var words: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: breath.symbol)
                    .font(.system(size: Device.s(38, phone: 28), weight: .bold))
                    .foregroundStyle(BreathState.tint(breath.phase))
                    .contentTransition(.symbolEffect(.replace))
                Text(breath.label)
                    .font(.rounded(46, .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.opacity)
            }
            .animation(.easeInOut(duration: 0.6), value: breath.phase)
            .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
            Text("Take your time.")
                .font(.rounded(20, .medium))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 20, weight: .bold))
                Text(closeTitle)
                    .font(.rounded(20, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 26)
            .frame(minHeight: Device.s(62, phone: 52))
            .glassPill(padding: 0)
        }
        .buttonStyle(SoftPressStyle(scale: 0.94))
    }
}

/// A row of little stars, one lit for each breath taken (up to eight).
struct BreathStars: View {
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<8, id: \.self) { i in
                Image(systemName: i < count ? "star.fill" : "star")
                    .font(.system(size: Device.s(18, phone: 14), weight: .bold))
                    .foregroundStyle(i < count ? Palette.gold : Color.white.opacity(0.35))
                    .scaleEffect(i < count ? 1.1 : 1)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.6), value: count)
        .accessibilityElement()
        .accessibilityLabel("\(min(count, 8)) breaths")
    }
}

/// A glowing orb ringed by petals that open as you breathe in and fold as you breathe out.
/// A thin ring around it fills through each phase, so a child can see how long is left.
struct BreathOrb: View {
    var amount: Double
    var still: Bool
    var phase: Int = 0
    var progress: Double = 0

    var body: some View {
        Canvas { gc, size in
            BreathOrb.paint(&gc, size: size, amount: amount, phase: phase, progress: progress, still: still)
        }
        .accessibilityHidden(true)
    }

    static func paint(_ gc: inout GraphicsContext, size: CGSize, amount: Double, phase: Int, progress: Double, still: Bool) {
        let s = min(size.width, size.height)
        guard s > 2 else { return }
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let tint = BreathState.tint(phase)
        let a = CGFloat(amount)
        let scale = 0.5 + 0.5 * a
        let core = s * 0.26 * scale

        // Soft halo
        gc.fill(Shapes.circle(c, s * 0.5),
                with: .radialGradient(Gradient(colors: [tint.opacity(0.45 * Double(0.5 + 0.5 * a)), tint.opacity(0)]),
                                      center: c, startRadius: core * 0.6, endRadius: s * 0.5))

        // Petals
        paintPetals(&gc, center: c, s: s, a: a, tint: tint, phase: phase, progress: progress, still: still)

        // Core
        gc.fill(Shapes.circle(c, core),
                with: .radialGradient(Gradient(colors: [.white, tint, Color(hex: 0x6C5CE7)]),
                                      center: CGPoint(x: c.x - core * 0.3, y: c.y - core * 0.35),
                                      startRadius: 0, endRadius: core * 1.3))
        gc.fill(Shapes.circle(CGPoint(x: c.x - core * 0.35, y: c.y - core * 0.4), core * 0.22), with: .color(.white.opacity(0.55)))

        // Progress ring through the current phase
        let ringR = s * 0.47
        gc.stroke(Shapes.circle(c, ringR), with: .color(.white.opacity(0.14)), lineWidth: max(3, s * 0.012))
        var arc = Path()
        arc.addArc(center: c, radius: ringR, startAngle: .degrees(-90),
                   endAngle: .degrees(-90 + 360 * max(0.001, progress)), clockwise: false)
        gc.stroke(arc, with: .color(tint.opacity(0.9)), style: StrokeStyle(lineWidth: max(3, s * 0.012), lineCap: .round))
    }

    static func paintPetals(_ gc: inout GraphicsContext, center c: CGPoint, s: CGFloat, a: CGFloat,
                            tint: Color, phase: Int, progress: Double, still: Bool) {
        let count = 8
        let spin: Double = still ? 0 : Double(a) * 0.35
        let reach = s * (0.1 + 0.2 * a)
        let petalLen = s * (0.16 + 0.12 * a)
        let petalW = s * (0.08 + 0.06 * a)
        for i in 0..<count {
            let ang = Double(i) / Double(count) * 2 * Double.pi + spin
            let rect = CGRect(x: -petalLen / 2, y: -petalW / 2, width: petalLen, height: petalW)
            let px = c.x + CGFloat(cos(ang)) * reach
            let py = c.y + CGFloat(sin(ang)) * reach
            let tr = CGAffineTransform(translationX: px, y: py).rotated(by: CGFloat(ang))
            let path = Path(ellipseIn: rect).applying(tr)
            let hueShift = Double(i % 2) * 0.25
            gc.fill(path, with: .color(tint.opacity(0.35 + hueShift * 0.4 + 0.25 * Double(a))))
            gc.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: 1)
        }
    }
}

/// A gentle ending with an optional countdown, never forcing anything.
struct GentleEndingView: View {
    @Environment(AppModel.self) private var app
    var seconds: Int
    var colors: [Color]
    var onFinish: () -> Void
    var onKeepPlaying: () -> Void
    var onBreak: () -> Void

    @State private var endDate: Date? = nil
    @State private var remaining: Double = 0
    @State private var finished = false
    @State private var lastWhole = -1
    private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xFF9E7A), Color(hex: 0xFF5C9A), Color(hex: 0x6C3CF0)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            BokehField(colors: [Color(hex: 0xFFE7A8), Color(hex: 0xFFB3E6)], count: 8, still: app.reduceMotion)
            SparkleField(count: 30, still: app.reduceMotion)
            GeometryReader { proxy in
                let wide = proxy.size.width > proxy.size.height * 1.15
                if wide {
                    HStack(spacing: Device.s(40, phone: 24)) {
                        VStack(spacing: Device.s(20, phone: 10)) { heading }
                            .frame(maxWidth: .infinity)
                        VStack(spacing: 12) { endingButtons }
                            .frame(maxWidth: 360)
                    }
                    .padding(Device.s(40, phone: 18))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: Device.s(28, phone: 16)) {
                        heading
                        VStack(spacing: 12) { endingButtons }
                            .frame(maxWidth: 420)
                    }
                    .padding(Device.s(40, phone: 20))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear {
            remaining = Double(seconds)
            finished = seconds == 0
            endDate = seconds > 0 ? Date().addingTimeInterval(Double(seconds)) : nil
            SoundEngine.shared.ui(.pad, midi: 67, gain: 0.35)
            SoundEngine.shared.ui(.shimmer, midi: 88, gain: 0.08)
        }
        .onReceive(timer) { now in tick(now) }
    }

    private func tick(_ now: Date) {
        guard let endDate, !finished else { return }
        remaining = max(0, endDate.timeIntervalSince(now))
        let whole = Int(remaining.rounded(.up))
        if whole != lastWhole {
            lastWhole = whole
            // Soft wooden ticks for the last three seconds, so the end never surprises.
            if whole > 0 && whole <= 3 {
                SoundEngine.shared.ui(.tok, midi: 72 + (3 - whole) * 2, gain: 0.18)
            }
        }
        if remaining <= 0 {
            withAnimation(.spring) { finished = true }
            SoundEngine.shared.flourish(base: 72, kind: .bell)
        }
    }

    @ViewBuilder private var heading: some View {
        SunsetArt(still: app.reduceMotion)
            .frame(width: Device.s(300, phone: 200), height: Device.s(170, phone: 100))
        Text(finished ? "All done. Well played!" : "Time to finish up")
            .font(.rounded(46, .heavy))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .shadow(radius: 6)
            .contentTransition(.opacity)
        if seconds > 0 && !finished {
            countdown
        }
    }

    private var countdown: some View {
        let size = Device.s(140, phone: 96)
        return ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: Device.s(14, phone: 10))
            Circle()
                .trim(from: 0, to: CGFloat(remaining / Double(max(seconds, 1))))
                .stroke(.white, style: StrokeStyle(lineWidth: Device.s(14, phone: 10), lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int(remaining.rounded(.up)))")
                .font(.rounded(50, .heavy))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.3), value: Int(remaining.rounded(.up)))
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("\(Int(remaining.rounded(.up))) seconds left")
    }
}

struct SunsetArt: View {
    var still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { tl in
            let t = still ? 0 : tl.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                SunsetArt.paint(&gc, size: size, t: t)
            }
        }
        .accessibilityHidden(true)
    }

    static func paint(_ gc: inout GraphicsContext, size: CGSize, t: Double) {
        let sunC = CGPoint(x: size.width / 2, y: size.height * 0.62)
        let glow = 1 + 0.05 * CGFloat(sin(t * 0.8))
        gc.fill(Shapes.circle(sunC, size.height * 0.58 * glow), with: .color(Color(hex: 0xFFE27A).opacity(0.22)))
        gc.fill(Shapes.circle(sunC, size.height * 0.38),
                with: .linearGradient(Gradient(colors: [Color(hex: 0xFFF1A8), Color(hex: 0xFF9E5A)]),
                                      startPoint: CGPoint(x: sunC.x, y: sunC.y - size.height * 0.38),
                                      endPoint: CGPoint(x: sunC.x, y: sunC.y + size.height * 0.38)))
        for layer in 0..<2 {
            let fl = CGFloat(layer)
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: size.height))
            for i in 0...40 {
                let u = CGFloat(i) / 40
                let freq: CGFloat = 6 - fl * 2
                let drift: CGFloat = CGFloat(t) * (0.3 + fl * 0.1) + fl
                let y: CGFloat = size.height * (0.74 + fl * 0.08) + sin(u * freq + drift) * 10
                hills.addLine(to: CGPoint(x: u * size.width, y: y))
            }
            hills.addLine(to: CGPoint(x: size.width, y: size.height))
            hills.closeSubpath()
            let col = layer == 0 ? Color(hex: 0x8E5CF0).opacity(0.8) : Color(hex: 0x6C3CF0).opacity(0.95)
            gc.fill(hills, with: .color(col))
        }
    }
}

extension GentleEndingView {
    @ViewBuilder var endingButtons: some View {
        EndingChoiceButton(title: "Finish", symbol: "house.fill", colors: Palette.doneColors) {
            UICue.back()
            onFinish()
        }
        EndingChoiceButton(title: "Keep playing", symbol: "play.fill", colors: colors) {
            UICue.open(79)
            onKeepPlaying()
        }
        EndingChoiceButton(title: "Break", symbol: "moon.stars.fill", colors: Palette.breakColors) {
            UICue.calm()
            onBreak()
        }
    }
}

/// A wide, friendly choice on the ending screen: a big icon and one or two words.
struct EndingChoiceButton: View {
    var title: String
    var symbol: String
    var colors: [Color]
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                IconOrb(symbol: symbol, colors: [Color.white.opacity(0.35), Color.white.opacity(0.12)],
                        size: Device.s(52, phone: 42), glow: false)
                Text(title)
                    .font(.rounded(26, .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: Device.s(72, phone: 56))
            .background(background)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(title)
    }

    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: Device.s(26, phone: 20), style: .continuous)
        return shape
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center)).padding(2))
            .overlay(shape.strokeBorder(.white.opacity(0.55), lineWidth: 1.5))
            .shadow(color: (colors.first ?? .black).opacity(0.4), radius: 10, y: 5)
    }
}
