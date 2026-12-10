import SwiftUI
import Combine

/// A quiet resting space: a breathing orb, slow stars and a soft rising/falling tone.
struct BreakView: View {
    @Environment(AppModel.self) private var app
    var onClose: () -> Void
    var closeTitle: String = "Back home"

    @State private var start = Date()
    @State private var lastPhase = -1

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x0E0A3A), Color(hex: 0x2B1C7A), Color(hex: 0x3E2D9C)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            SparkleField(count: 60, colors: [.white, Color(hex: 0xBFD7FF), Color(hex: 0xFFE7A8)], still: app.reduceMotion)
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
                let t = tl.date.timeIntervalSince(start)
                let cycle = t.truncatingRemainder(dividingBy: 10)   // 4 in, 1 hold, 4 out, 1 rest
                let phase = cycle < 4 ? 0 : (cycle < 5 ? 1 : (cycle < 9 ? 2 : 3))
                let amount: Double = cycle < 4 ? cycle / 4 : (cycle < 5 ? 1 : (cycle < 9 ? 1 - (cycle - 5) / 4 : 0))
                let eased = 0.5 - 0.5 * cos(amount * .pi)
                VStack(spacing: Device.s(40, phone: 16)) {
                    Spacer(minLength: 0)
                    BreathOrb(amount: eased, still: app.reduceMotion)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 420, maxHeight: 420)
                        .layoutPriority(-1)
                    Text(label(phase))
                        .font(.rounded(44, .heavy))
                        .foregroundStyle(.white)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.6), value: phase)
                    Text("Take your time. You can stay as long as you like.")
                        .font(.rounded(20, .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Spacer(minLength: 0)
                    Button(action: onClose) {
                        Label(closeTitle, systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0x7B6CFF), Color(hex: 0x4FC3FF)]))
                    .padding(.bottom, Device.s(30, phone: 12))
                }
                .onChange(of: phase) { _, p in breathSound(p) }
            }
        }
        .onAppear {
            SoundEngine.shared.stopAllPlaySounds()
            SoundEngine.shared.setMusicBed(app.haven.settings.ambientMusic)
            breathSound(0)
        }
        .onDisappear {
            SoundEngine.shared.setMusicBed(false)
        }
    }

    private func label(_ phase: Int) -> String {
        switch phase {
        case 0: return "Breathe in…"
        case 1: return "Hold gently"
        case 2: return "Breathe out…"
        default: return "Rest"
        }
    }

    private func breathSound(_ phase: Int) {
        switch phase {
        case 0: SoundEngine.shared.ui(.pad, midi: 60, gain: 0.45); SoundEngine.shared.ui(.pad, midi: 67, gain: 0.3)
        case 2: SoundEngine.shared.ui(.pad, midi: 55, gain: 0.4); SoundEngine.shared.ui(.pad, midi: 64, gain: 0.25)
        default: break
        }
    }
}

struct BreathOrb: View {
    var amount: Double
    var still: Bool

    var body: some View {
        let scale = 0.55 + 0.45 * amount
        ZStack {
            ForEach(0..<3) { i in
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0x9EDCFF).opacity(0.35 - Double(i) * 0.1), .clear],
                                         center: .center, startRadius: 10, endRadius: 210))
                    .scaleEffect(scale + Double(i) * 0.15)
            }
            Circle()
                .fill(RadialGradient(colors: [Color.white, Color(hex: 0x8FD3FF), Color(hex: 0x7B6CFF)],
                                     center: UnitPoint(x: 0.4, y: 0.35), startRadius: 5, endRadius: 190))
                .scaleEffect(scale)
                .shadow(color: Color(hex: 0x8FD3FF).opacity(0.8), radius: 40)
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

    @State private var remaining: Double = 0
    @State private var running = false
    @State private var finished = false
    private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xFF9E7A), Color(hex: 0xFF5C9A), Color(hex: 0x6C3CF0)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            SparkleField(count: 30, still: app.reduceMotion)
            VStack(spacing: Device.s(30, phone: 16)) {
                SunsetArt(still: app.reduceMotion)
                    .frame(width: Device.s(320, phone: 220), height: Device.s(200, phone: 120))
                Text(finished ? "All done. Well played!" : "Time to finish up")
                    .font(.rounded(50, .heavy))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                    .shadow(radius: 6)
                if seconds > 0 && !finished {
                    ZStack {
                        Circle().stroke(.white.opacity(0.25), lineWidth: 14)
                        Circle()
                            .trim(from: 0, to: CGFloat(remaining / Double(seconds)))
                            .stroke(.white, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(Int(remaining.rounded(.up)))")
                            .font(.rounded(54, .heavy))
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                    }
                    .frame(width: Device.s(150, phone: 110), height: Device.s(150, phone: 110))
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { endingButtons }
                    VStack(spacing: 12) { endingButtons }
                }
            }
            .padding(Device.s(40, phone: 20))
        }
        .onAppear {
            remaining = Double(seconds)
            running = seconds > 0
            finished = seconds == 0
            SoundEngine.shared.ui(.pad, midi: 67, gain: 0.35)
        }
        .onReceive(timer) { _ in
            guard running else { return }
            remaining = max(0, remaining - 0.1)
            if remaining <= 0 {
                running = false
                withAnimation(.spring) { finished = true }
                SoundEngine.shared.flourish(base: 72, kind: .bell)
            }
        }
    }
}

struct SunsetArt: View {
    var still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { tl in
            let t = still ? 0 : tl.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                let sunC = CGPoint(x: size.width / 2, y: size.height * 0.62)
                gc.fill(Shapes.circle(sunC, size.height * 0.55), with: .color(Color(hex: 0xFFE27A).opacity(0.25)))
                gc.fill(Shapes.circle(sunC, size.height * 0.38),
                        with: .linearGradient(Gradient(colors: [Color(hex: 0xFFF1A8), Color(hex: 0xFF9E5A)]),
                                              startPoint: CGPoint(x: sunC.x, y: sunC.y - 80), endPoint: CGPoint(x: sunC.x, y: sunC.y + 80)))
                var hills = Path()
                hills.move(to: CGPoint(x: 0, y: size.height))
                for i in 0...40 {
                    let u = CGFloat(i) / 40
                    let y = size.height * 0.78 + sin(u * 6 + CGFloat(t) * 0.3) * 10
                    hills.addLine(to: CGPoint(x: u * size.width, y: y))
                }
                hills.addLine(to: CGPoint(x: size.width, y: size.height))
                hills.closeSubpath()
                gc.fill(hills, with: .color(Color(hex: 0x6C3CF0).opacity(0.85)))
            }
        }
    }
}

extension GentleEndingView {
    @ViewBuilder var endingButtons: some View {
        Button(action: onFinish) { Label("Finish now", systemImage: "house.fill") }
            .buttonStyle(JellyButtonStyle(colors: [Palette.mint, Color(hex: 0x1FA67A)]))
        Button(action: onKeepPlaying) { Label("Keep playing", systemImage: "play.fill") }
            .buttonStyle(JellyButtonStyle(colors: colors))
        Button(action: onBreak) { Label("Take a break", systemImage: "moon.stars.fill") }
            .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0x4FC3FF), Color(hex: 0x5B6CFF)]))
    }
}
