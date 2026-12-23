import SwiftUI

enum PlayOverlay: Equatable {
    case message(Phrase)
    case voice
    case rest
    case ending
}

/// Hosts one activity. The play area dominates; controls sit in tidy glass pills at the edges.
/// - iPhone portrait: a slim pill bar on top, a slim dock below.
/// - iPhone landscape: slim rails on the left and right.
/// - iPad: a pill bar on top, a collapsible visual choice tray, and a pill dock below.
struct PlayScreen: View {
    @Environment(AppModel.self) private var app
    @State private var ctx: PlayContext
    @State private var showTools = false
    @State private var overlay: PlayOverlay? = nil
    @State private var showCaregiver = false
    @AppStorage("little-haven.choiceTrayOpen") private var trayOpen = true
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    /// iPhone in landscape (short height): controls move to slim side rails.
    private var phoneLandscape: Bool { vSize == .compact }
    /// iPhone in portrait (narrow width): one slim bar on top, one slim dock below.
    private var phonePortrait: Bool { hSize == .compact && vSize != .compact }
    private var isPhoneLayout: Bool { phoneLandscape || phonePortrait }

    /// Button sizes, so every control on a layout is one of two sizes.
    private var orb: CGFloat { isPhoneLayout ? 44 : 58 }
    private var small: CGFloat { isPhoneLayout ? 40 : 50 }

    init(activity: ActivityID, startChoice: String) {
        _ctx = State(initialValue: PlayContext(activity: activity, choice: startChoice))
    }

    private var activity: ActivityID { ctx.activity }
    private var hasChoices: Bool { !activity.choices.isEmpty }
    private var currentChoice: ActivityChoice? { activity.choices.first { $0.id == ctx.choice } }

    var body: some View {
        ZStack {
            background
            layout

            if let overlay {
                overlayView(overlay)
                    .transition(.softBlur(reduce: app.reduceMotion))
                    .zIndex(5)
            }
        }
        .sheet(isPresented: $showTools) {
            ToolsSheet(ctx: ctx)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .fullScreenCover(isPresented: $showCaregiver) {
            CaregiverView(onClose: {
                showCaregiver = false
                syncSettings()
            })
            .environment(app)
        }
        .onAppear {
            syncSettings()
            SoundEngine.shared.setMusicBed(false)
            SoundEngine.shared.setPlayGate(paused: false, muted: false)
            app.caregiverUnlocked = false
            LastPlayed.set(app.haven.id, activity, choice: ctx.choice)
            if let o = ScreenshotMode.overlay {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { open(o) }
            }
        }
        .onDisappear {
            SoundEngine.shared.stopAllPlaySounds()
            SoundEngine.shared.setPlayGate(paused: false, muted: false)
        }
        .onChange(of: ctx.paused) { _, _ in syncGate() }
        .onChange(of: ctx.muted) { _, _ in syncGate() }
        .onChange(of: ctx.choice) { _, c in
            app.remember(activity, c)
            LastPlayed.set(app.haven.id, activity, choice: c)
        }
    }

    @ViewBuilder private var layout: some View {
        if phoneLandscape {
            HStack(spacing: 10) {
                leftRail
                canvasCard
                rightRail
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        } else if phonePortrait {
            VStack(spacing: 10) {
                compactTopBar
                canvasCard
                compactDock
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 4)
        } else {
            VStack(spacing: 12) {
                padTopBar
                if hasChoices && trayOpen {
                    choiceTray
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                canvasCard
                padDock
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
    }

    // MARK: iPhone portrait

    private var compactTopBar: some View {
        HStack(spacing: 8) {
            homeButton(size: orb)
            if hasChoices {
                choiceMenu(size: orb, chip: true)
            } else {
                titleLabel(size: 17)
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                pauseButton(size: small)
                muteButton(size: small)
                moreMenu(size: small)
            }
            .glassPill()
        }
    }

    private var compactDock: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) { quickPhraseButtons(count: 2, showText: false, size: orb) }
                .glassPill()
            Spacer(minLength: 0)
            HStack(spacing: 6) { commButtons(showText: false, size: orb) }
                .glassPill()
            caregiverButton
        }
    }

    // MARK: iPhone landscape

    private var leftRail: some View {
        VStack(spacing: 10) {
            homeButton(size: orb)
            if hasChoices {
                choiceMenu(size: orb, chip: false)
            }
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                pauseButton(size: small)
                muteButton(size: small)
                moreMenu(size: small)
            }
            .glassPill()
        }
    }

    private var rightRail: some View {
        VStack(spacing: 10) {
            VStack(spacing: 6) { quickPhraseButtons(count: 2, showText: false, size: small) }
                .glassPill()
            Spacer(minLength: 0)
            VStack(spacing: 6) { commButtons(showText: false, size: small) }
                .glassPill()
            caregiverButton
        }
    }

    // MARK: iPad

    private var padTopBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                homeButton(size: small)
                if hasChoices {
                    trayToggle
                } else {
                    titleLabel(size: 26)
                        .padding(.trailing, 12)
                }
            }
            .glassPill(padding: 5)

            let comp = app.haven.companion
            if comp.presence != .hidden && comp.showInPlay {
                TappableCompanion(settings: comp, size: comp.large ? 70 : 54, still: app.reduceMotion)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                pauseButton(size: small)
                muteButton(size: small)
                toolsButton(size: small)
                favoriteButton(size: small)
            }
            .glassPill(padding: 5)
        }
    }

    /// The current choice, named, with a chevron that opens or folds the choice tray.
    private var trayToggle: some View {
        let colors = currentChoice?.colors ?? activity.colors
        return Button {
            UICue.toggle(!trayOpen)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) { trayOpen.toggle() }
        } label: {
            HStack(spacing: 10) {
                IconOrb(symbol: currentChoice?.symbol ?? activity.symbol, colors: colors, size: small - 6, glow: false)
                VStack(alignment: .leading, spacing: 0) {
                    Text(activity.title)
                        .font(.rounded(14, .bold))
                        .opacity(0.8)
                    Text(currentChoice?.title ?? activity.title)
                        .font(.rounded(22, .heavy))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .heavy))
                    .rotationEffect(.degrees(trayOpen ? 180 : 0))
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(.trailing, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftPressStyle(scale: 0.95))
        .accessibilityLabel(activity.choicesLabel)
        .accessibilityValue(currentChoice?.title ?? "")
        .accessibilityHint(trayOpen ? "Hides the choices" : "Shows the choices")
    }

    private var choiceTray: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(activity.choices) { c in
                        ChoiceChip(choice: c, selected: c.id == ctx.choice) { pick(c.id) }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 6)
            }
            .scrollIndicators(.hidden)
            if let c = currentChoice {
                choiceFavoriteButton(c)
                    .padding(.trailing, 8)
            }
        }
        .glassCard(radius: 36)
    }

    private func choiceFavoriteButton(_ c: ActivityChoice) -> some View {
        let fav = app.isFavoriteChoice(activity, c.id)
        return Button {
            UICue.toggle(!fav)
            app.toggleFavoriteChoice(activity, c.id)
        } label: {
            Image(systemName: fav ? "star.fill" : "star")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(fav ? Palette.gold : .white)
                .shadow(color: fav ? Palette.gold.opacity(0.7) : .clear, radius: 6)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .contentShape(Circle())
                .symbolEffect(.bounce, value: fav)
        }
        .buttonStyle(SoftPressStyle())
        .accessibilityLabel(fav ? "Remove \(c.title) from favorites" : "Add \(c.title) to favorites")
    }

    private var padDock: some View {
        ViewThatFits(in: .horizontal) {
            padDockRow(phraseText: true, commText: true)
            padDockRow(phraseText: false, commText: true)
            padDockRow(phraseText: false, commText: false)
        }
    }

    private func padDockRow(phraseText: Bool, commText: Bool) -> some View {
        let phraseSize: CGFloat = app.haven.settings.largeCards ? orb : small
        return HStack(spacing: 12) {
            HStack(spacing: 8) { quickPhraseButtons(count: 4, showText: phraseText, size: phraseSize) }
                .glassPill(padding: 6)
            Spacer(minLength: 8)
            HStack(spacing: 8) { commButtons(showText: commText, size: orb) }
                .glassPill(padding: 6)
            caregiverButton
        }
    }

    // MARK: Shared controls

    private func titleLabel(size: CGFloat) -> some View {
        Label(activity.title, systemImage: activity.symbol)
            .font(.rounded(size, .heavy))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
    }

    private var caregiverButton: some View {
        CaregiverButton(compact: true) {
            setPaused(true)
            showCaregiver = true
        }
    }

    private func homeButton(size: CGFloat) -> some View {
        Button {
            UICue.back()
            app.go(.home)
        } label: { Image(systemName: "house.fill") }
        .buttonStyle(OrbButtonStyle(size: size))
        .accessibilityLabel("Home")
    }

    private func pauseButton(size: CGFloat) -> some View {
        Button {
            let pausing = !ctx.paused
            if pausing {
                SoundEngine.shared.ui(.pad, midi: 64, gain: 0.3)
            } else {
                SoundEngine.shared.ui(.glass, midi: 79, gain: 0.3)
            }
            Haptics.tap()
            setPaused(pausing)
        } label: {
            flatIcon(ctx.paused ? "play.fill" : "pause.fill", size: size, lit: ctx.paused)
        }
        .buttonStyle(SoftPressStyle())
        .accessibilityLabel(ctx.paused ? "Resume" : "Pause")
    }

    private func muteButton(size: CGFloat) -> some View {
        Button {
            // The cue plays before muting so the change can be heard; unmuting plays it after.
            let muting = !ctx.muted
            if muting { UICue.toggle(false) }
            ctx.muted = muting
            if !muting {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { UICue.toggle(true) }
            }
        } label: {
            flatIcon(ctx.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", size: size, lit: ctx.muted)
        }
        .buttonStyle(SoftPressStyle())
        .accessibilityLabel(ctx.muted ? "Turn sound on" : "Turn sound off for now")
    }

    private func toolsButton(size: CGFloat) -> some View {
        Button {
            UICue.tap(79, gain: 0.25)
            showTools = true
        } label: {
            flatIcon("slider.horizontal.3", size: size, lit: false)
        }
        .buttonStyle(SoftPressStyle())
        .accessibilityLabel("Tools")
    }

    private func favoriteButton(size: CGFloat) -> some View {
        let fav = app.isFavorite(activity)
        return Button {
            UICue.toggle(!fav)
            app.toggleFavorite(activity)
        } label: {
            Image(systemName: fav ? "star.fill" : "star")
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundStyle(fav ? Palette.gold : .white)
                .shadow(color: fav ? Palette.gold.opacity(0.7) : .clear, radius: 6)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .contentShape(Circle())
                .symbolEffect(.bounce, value: fav)
        }
        .buttonStyle(SoftPressStyle())
        .accessibilityLabel(fav ? "Remove \(activity.title) from favorites" : "Add \(activity.title) to favorites")
    }

    /// A round icon on a faint glass disc. `lit` gives it a warm ring so a changed state stands out.
    private func flatIcon(_ symbol: String, size: CGFloat, lit: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(lit ? Palette.gold : .white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size, height: size)
            .background(Circle().fill(Color.white.opacity(lit ? 0.24 : 0.14)))
            .overlay(Circle().strokeBorder(Palette.gold.opacity(lit ? 0.8 : 0), lineWidth: 2))
            .contentShape(Circle())
    }

    @ViewBuilder private var choiceMenuItems: some View {
        Picker(activity.choicesLabel, selection: Binding(get: { ctx.choice }, set: { pick($0) })) {
            ForEach(activity.choices) { c in
                Label(c.title, systemImage: c.symbol).tag(c.id)
            }
        }
        if let c = currentChoice {
            let fav = app.isFavoriteChoice(activity, c.id)
            Button {
                UICue.toggle(!fav)
                app.toggleFavoriteChoice(activity, c.id)
            } label: {
                Label(fav ? "Unfavorite \(c.title)" : "Favorite \(c.title)", systemImage: fav ? "star.slash" : "star")
            }
        }
    }

    @ViewBuilder private func choiceMenu(size: CGFloat, chip: Bool) -> some View {
        let symbol = currentChoice?.symbol ?? "square.grid.2x2"
        let colors = currentChoice?.colors ?? activity.colors
        Menu {
            choiceMenuItems
        } label: {
            if chip {
                HStack(spacing: 7) {
                    IconOrb(symbol: symbol, colors: colors, size: size - 10, glow: false)
                    Text(currentChoice?.title ?? activity.title)
                        .font(.rounded(16, .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .heavy))
                        .opacity(0.8)
                }
                .foregroundStyle(.white)
                .padding(.leading, 5)
                .padding(.trailing, 12)
                .frame(height: size)
                .glassPill(padding: 0)
            } else {
                IconOrb(symbol: symbol, colors: colors, size: size)
            }
        }
        .accessibilityLabel(activity.choicesLabel)
        .accessibilityValue(currentChoice?.title ?? "")
    }

    private func moreMenu(size: CGFloat) -> some View {
        Menu {
            Button {
                UICue.tap(79, gain: 0.25)
                showTools = true
            } label: { Label("Tools", systemImage: "slider.horizontal.3") }
            Button {
                UICue.toggle(!app.isFavorite(activity))
                app.toggleFavorite(activity)
            } label: {
                Label(app.isFavorite(activity) ? "Remove from favorites" : "Add to favorites",
                      systemImage: app.isFavorite(activity) ? "star.slash" : "star")
            }
        } label: {
            flatIcon("slider.horizontal.3", size: size, lit: false)
        }
        .accessibilityLabel("Tools and favorites")
    }

    @ViewBuilder private func quickPhraseButtons(count: Int, showText: Bool, size: CGFloat) -> some View {
        ForEach(Array(app.haven.quickCards.prefix(count)), id: \.self) { id in
            if let p = app.haven.phrase(id) {
                PlayPhraseButton(phrase: p, showText: showText, size: size) { say(p) }
            }
        }
    }

    @ViewBuilder private func commButtons(showText: Bool, size: CGFloat) -> some View {
        PlayCommButton(title: "My Voice", symbol: "bubble.left.and.text.bubble.right.fill",
                   colors: Palette.voiceColors, showText: showText, size: size) {
            UICue.open(76)
            open(.voice)
        }
        PlayCommButton(title: "Break", symbol: "moon.stars.fill",
                   colors: Palette.breakColors, showText: showText, size: size) {
            UICue.calm()
            open(.rest)
        }
        PlayCommButton(title: "All done", symbol: "checkmark",
                   colors: Palette.doneColors, showText: showText, size: size) {
            SoundEngine.shared.ui(.kalimba, midi: 72, gain: 0.3)
            Haptics.tap()
            allDone()
        }
    }

    private func pick(_ id: String) {
        guard id != ctx.choice, let c = activity.choices.first(where: { $0.id == id }) else { return }
        UICue.pick(activity.choices.firstIndex(of: c) ?? 0)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { ctx.choice = id }
    }

    private func syncSettings() {
        ctx.settings = app.haven.settings
        ctx.reduceMotion = app.reduceMotion
        app.applyAudioSettings()
        syncGate()
    }

    private func syncGate() {
        SoundEngine.shared.setPlayGate(paused: ctx.paused, muted: ctx.muted)
    }

    private func setPaused(_ p: Bool) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { ctx.paused = p }
    }

    // MARK: Background

    private var background: some View {
        ZStack {
            LinearGradient(colors: activity.colors.map { $0.opacity(0.95) }, startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            BokehField(colors: activity.colors.map { $0.mix(with: .white, by: 0.4) }, count: 8, still: app.reduceMotion)
            Color.black.opacity(0.16).ignoresSafeArea()
        }
    }

    // MARK: Canvas

    private var canvasRadius: CGFloat { isPhoneLayout ? 24 : 34 }

    private var canvasCard: some View {
        ZStack {
            activityView
            if ctx.paused && overlay == nil {
                pausedVeil.transition(.opacity)
            }
            if let toast = ctx.toast {
                VStack {
                    Text(toast)
                        .font(.rounded(20, .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .background(Capsule().fill(.white))
                        .shadow(radius: 10)
                        .padding(.top, 18)
                        .padding(.horizontal, 12)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: canvasRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: canvasRadius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.25)], startPoint: .top, endPoint: .bottom),
                              lineWidth: isPhoneLayout ? 1.5 : 2)
        )
        .shadow(color: .black.opacity(0.3), radius: isPhoneLayout ? 10 : 18, y: isPhoneLayout ? 5 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var activityView: some View {
        switch activity {
        case .pond: RipplePondView(ctx: ctx)
        case .bubbles: BubbleGardenView(ctx: ctx)
        case .trails: LightTrailsView(ctx: ctx)
        case .stars: MusicalStarsView(ctx: ctx)
        case .playground: SensoryPlaygroundView(ctx: ctx)
        case .garden: SoundGardenView(ctx: ctx)
        case .fidgets: PocketFidgetsView(ctx: ctx)
        }
    }

    private var pausedVeil: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            VStack(spacing: Device.s(18, phone: 12)) {
                Button {
                    SoundEngine.shared.ui(.glass, midi: 79, gain: 0.3)
                    Haptics.tap()
                    setPaused(false)
                } label: {
                    IconOrb(symbol: "play.fill", colors: activity.colors, size: Device.s(120, phone: 88))
                }
                .buttonStyle(SoftPressStyle(scale: 0.92))
                .accessibilityLabel("Keep playing")
                Text("Paused")
                    .font(.rounded(30, .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
            }
        }
    }

    // MARK: Messages and overlays

    private func say(_ p: Phrase) {
        SoundEngine.shared.ui(.bell, midi: 79, gain: 0.2)
        Haptics.tap()
        if app.haven.settings.speech { Speaker.shared.say(p.text) }
        switch p.id {
        case "break":
            open(.rest)
        case "done":
            allDone()
        case "loud":
            ctx.muted = true
            setPaused(true)
            show(.message(p))
        default:
            setPaused(true)
            show(.message(p))
        }
    }

    private func allDone() {
        if app.haven.settings.gentleEndings {
            open(.ending)
        } else {
            app.go(.home)
        }
    }

    private func open(_ o: PlayOverlay) {
        setPaused(true)
        show(o)
    }

    private func show(_ o: PlayOverlay) {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { overlay = o }
    }

    private func closeOverlay() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { overlay = nil }
    }

    @ViewBuilder private func overlayView(_ o: PlayOverlay) -> some View {
        switch o {
        case .message(let p):
            MessageOverlay(phrase: p, onClose: { closeOverlay() })
        case .voice:
            VoiceBoardView(fromPlay: true, onClose: { closeOverlay() }, onPhrase: { p in
                closeOverlay()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { say(p) }
            })
        case .rest:
            BreakView(onClose: { closeOverlay() }, closeTitle: "Back to \(activity.title)")
        case .ending:
            GentleEndingView(seconds: app.haven.settings.endingSeconds,
                             colors: activity.colors,
                             onFinish: { app.go(.home) },
                             onKeepPlaying: {
                                 closeOverlay()
                                 setPaused(false)
                             },
                             onBreak: { show(.rest) })
        }
    }
}

// MARK: - Chrome buttons

/// A quick communication card in the dock: a colored orb, with its words when there is room.
struct PlayPhraseButton: View {
    let phrase: Phrase
    var showText: Bool
    var size: CGFloat
    let action: () -> Void

    private var color: Color { Palette.rainbow[abs(phrase.colorIndex) % Palette.rainbow.count] }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                IconOrb(symbol: phrase.symbol, colors: [color, color.mix(with: .black, by: 0.15)], size: size, glow: false)
                if showText {
                    Text(phrase.text)
                        .font(.rounded(17, .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.trailing, 14)
                }
            }
            .background(Capsule().fill(Color.white.opacity(showText ? 0.14 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(SoftPressStyle(scale: 0.92))
        .accessibilityLabel(phrase.text)
    }
}

/// My Voice, Break and All done: bright gradient capsules, round when there is no room for words.
struct PlayCommButton: View {
    var title: String
    var symbol: String
    var colors: [Color]
    var showText: Bool
    var size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.4, weight: .bold))
                if showText {
                    Text(title)
                        .font(.rounded(19, .heavy))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
            .padding(.horizontal, showText ? 18 : 0)
            .frame(minWidth: size, minHeight: size)
            .background(Capsule().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(
                Capsule()
                    .fill(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: .center))
                    .padding(2)
                    .allowsHitTesting(false)
            )
            .overlay(Capsule().strokeBorder(.white.opacity(0.55), lineWidth: 1.5))
            .shadow(color: (colors.first ?? .black).opacity(0.4), radius: 5, y: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(SoftPressStyle(scale: 0.9))
        .accessibilityLabel(title)
    }
}

// MARK: - Choice chip

struct ChoiceChip: View {
    let choice: ActivityChoice
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                IconOrb(symbol: choice.symbol, colors: choice.colors, size: 46, glow: selected)
                Text(choice.title)
                    .font(.rounded(17, .bold))
                    .foregroundStyle(selected ? Palette.ink : .white)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.leading, 5)
            .padding(.trailing, 16)
            .padding(.vertical, 5)
            .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.14)))
            .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0 : 0.4), lineWidth: 1.5))
            .shadow(color: selected ? (choice.colors.first ?? .clear).opacity(0.6) : .clear, radius: 10, y: 3)
            .scaleEffect(selected ? 1.03 : 1)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: selected)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

// MARK: - Tools sheet

struct ToolsSheet: View {
    let ctx: PlayContext
    @Environment(\.dismiss) private var dismiss

    private var groups: [String] {
        var out: [String] = []
        for t in ctx.tools where !out.contains(t.group) { out.append(t.group) }
        return out
    }

    var body: some View {
        let _ = ctx.toolsVersion
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if ctx.tools.isEmpty {
                        Text("Nothing extra here, just play!")
                            .font(.rounded(20, .semibold))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(groups, id: \.self) { g in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(g).font(.rounded(20, .heavy)).foregroundStyle(Palette.ink)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                                ForEach(ctx.tools.filter { $0.group == g }) { tool in
                                    ToolButton(tool: tool, version: ctx.toolsVersion) {
                                        tool.action()
                                        ctx.bumpTools()
                                        SoundEngine.shared.ui(.glass, midi: 81, gain: 0.25)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle("Tools")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.font(.rounded(18, .bold))
                }
            }
        }
    }
}

struct ToolButton: View {
    let tool: ToolItem
    let version: Int
    let action: () -> Void

    var body: some View {
        let enabled = tool.isEnabled?() ?? true
        let on = tool.isOn?()
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(tool.color ?? (on == true ? Palette.mint : Color(hex: 0xEDE7FF)))
                    if tool.color == nil {
                        Image(systemName: tool.symbol)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(on == true ? .white : Palette.ink)
                    } else if on == true {
                        Image(systemName: "checkmark").font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                    }
                }
                .frame(width: 40, height: 40)
                Text(tool.title)
                    .font(.rounded(17, .bold))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let on, tool.color == nil {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(on ? Palette.mint : .secondary)
                        .font(.system(size: 22))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(hex: 0xF7F3FF)))
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(TileButtonStyle())
        .disabled(!enabled)
        .accessibilityValue(on == nil ? "" : (on! ? "on" : "off"))
    }
}
