import SwiftUI

@main
struct LittleHavenApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .onAppear {
                    // Cloud simulators have no audio device, and starting audio there hangs the app.
                    guard !ScreenshotMode.isActive else { return }
                    SoundEngine.shared.start()
                    app.applyAudioSettings()
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        SoundEngine.shared.resume()
                    case .background:
                        SoundEngine.shared.stopAllPlaySounds()
                        SoundEngine.shared.suspend()
                        app.caregiverUnlocked = false
                    default:
                        break
                    }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var launched = false

    var body: some View {
        ZStack {
            content
                .transition(.softBlur(reduce: app.reduceMotion))
            if !launched {
                WelcomeView(still: app.reduceMotion)
                    .transition(app.reduceMotion ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .scale(scale: 1.12)))
                    .zIndex(10)
            }
        }
        .saturation(app.haven.settings.gentleColors ? 0.55 : 1)
        .preferredColorScheme(.light)
        .statusBarHidden(true)
        .onAppear {
            app.systemReduceMotion = systemReduceMotion
            if let r = ScreenshotMode.route {
                ScreenshotMode.applyOrientation()
                app.route = r
                launched = true
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                withAnimation(.easeInOut(duration: 0.7)) { launched = true }
            }
        }
        .onChange(of: systemReduceMotion) { _, v in app.systemReduceMotion = v }
    }

    @ViewBuilder private var content: some View {
        switch app.route {
        case .home:
            HomeView().id("home")
        case .play(let activity, let choice):
            PlayScreen(activity: activity, startChoice: choice ?? app.rememberedChoice(activity))
                .id("play-\(activity.rawValue)-\(app.haven.id.uuidString)")
        case .voice:
            VoiceBoardView(fromPlay: false, onClose: { app.go(.home) }).id("voice")
        case .rest:
            BreakView(onClose: { app.go(.home) }).id("rest")
        case .caregiver:
            CaregiverView().id("caregiver")
        }
    }
}

/// Branded launch moment: Pip waves hello over the flowing sky, with a little rising arpeggio.
struct WelcomeView: View {
    var still = false
    @State private var bloom = false

    var body: some View {
        ZStack {
            HavenBackdrop(colors: [Color(hex: 0x6C3CF0), Color(hex: 0xFF5BC8), Color(hex: 0x23D5C8), Color(hex: 0xFFC83D)],
                          still: still, sparkles: 40)
            VStack(spacing: Device.s(18, phone: 12)) {
                CompanionView(settings: CompanionSettings(), mood: bloom ? .wave : .smile, size: Device.s(170, phone: 130), still: still)
                    .scaleEffect(bloom || still ? 1 : 0.6)
                    .opacity(bloom ? 1 : 0)
                Text("Little Haven")
                    .font(.rounded(64, .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                    .scaleEffect(bloom || still ? 1 : 0.85)
                    .opacity(bloom ? 1 : 0)
                Text("a calm place to play")
                    .font(.rounded(24, .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(bloom ? 1 : 0)
            }
            .padding(.horizontal, 24)
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.6)) { bloom = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                SoundEngine.shared.flourish(base: 72, kind: .bell)
            }
        }
    }
}
