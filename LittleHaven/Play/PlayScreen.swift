import SwiftUI

enum PlayOverlay: Equatable {
    case message(Phrase)
    case voice
    case rest
    case ending
}

struct PlayScreen: View {
    @Environment(AppModel.self) private var app
    @State private var ctx: PlayContext
    @State private var showTools = false
    @State private var stripCollapsed = false
    @State private var overlay: PlayOverlay? = nil
    @State private var showCaregiver = false
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    /// iPhone in landscape (short height): controls move to slim side rails.
    private var phoneLandscape: Bool { vSize == .compact }
    /// iPhone in portrait (narrow width): one slim bar on top, one slim dock below.
    private var phonePortrait: Bool { hSize == .compact && vSize != .compact }
    private var isPhoneLayout: Bool { phoneLandscape || phonePortrait }

    init(activity: ActivityID, startChoice: String) {
        _ctx = State(initialValue: PlayContext(activity: activity, choice: startChoice))
    }

    private var activity: ActivityID { ctx.activity }

    var body: some View {
        ZStack {
            background
            layout

            if let overlay {
                overlayView(overlay)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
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
        .onChange(of: ctx.choice) { _, c in app.remember(activity, c) }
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
            VStack(spacing: 14) {
                topBar
                if !activity.choices.isEmpty { choiceStrip }
                canvasCard
                communicationRow
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 12)
        }
    }

    // MARK: Phone controls

    private let phoneOrb: CGFloat = 44

    private var compactTopBar: some View {
        HStack(spacing: 8) {
            homeButton(size: phoneOrb)
            if activity.choices.isEmpty {
                Label(activity.title, systemImage: activity.symbol)
                    .font(.rounded(17, .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
            } else {
                choiceMenu(size: phoneOrb, chip: true)
            }
            Spacer(minLength: 4)
            controlCluster(vertical: false) {
                pauseButton(size: 38)
                muteButton(size: 38)
                moreMenu(size: 38)
            }
        }
    }

    private var compactDock: some View {
        HStack(spacing: 8) {
            controlCluster(vertical: false) {
                quickPhraseButtons(size: 40)
            }
            Spacer(minLength: 0)
            controlCluster(vertical: false) {
                commButtons(size: 40)
            }
            CaregiverButton(compact: true) {
                setPaused(true)
                showCaregiver = true
            }
        }
    }

    private var leftRail: some View {
        VStack(spacing: 10) {
            homeButton(size: phoneOrb)
            if !activity.choices.isEmpty {
                choiceMenu(size: phoneOrb, chip: false)
            }
            Spacer(minLength: 0)
            controlCluster(vertical: true) {
                pauseButton(size: 38)
                muteButton(size: 38)
                moreMenu(size: 38)
            }
        }
    }

    private var rightRail: some View {
        VStack(spacing: 10) {
            controlCluster(vertical: true) {
                quickPhraseButtons(size: 38)
            }
            Spacer(minLength: 0)
            controlCluster(vertical: true) {
                commButtons(size: 38)
            }
            CaregiverButton(compact: true) {
                setPaused(true)
                showCaregiver = true
            }
        }
    }

    /// Groups related buttons on one soft glass capsule so the edges stay tidy.
    @ViewBuilder private func controlCluster<Content: View>(vertical: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        Group {
            if vertical {
                VStack(spacing: 6) { content() }
            } else {
                HStack(spacing: 6) { content() }
            }
        }
            .padding(5)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }

    private func homeButton(size: CGFloat) -> some View {
        Button {
            SoundEngine.shared.ui(.glass, midi: 72)
            app.go(.home)
        } label: { Image(systemName: "house.fill") }
        .buttonStyle(OrbButtonStyle(size: size))
        .accessibilityLabel("Home")
    }

    private func pauseButton(size: CGFloat) -> some View {
        Button { setPaused(!ctx.paused) } label: {
            flatIcon(ctx.paused ? "play.fill" : "pause.fill", size: size)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(ctx.paused ? "Resume" : "Pause")
    }

    private func muteButton(size: CGFloat) -> some View {
        Button { ctx.muted.toggle() } label: {
            flatIcon(ctx.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", size: size)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(ctx.muted ? "Turn sound on" : "Turn sound off for now")
    }

    private func flatIcon(_ symbol: String, size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Color.white.opacity(0.14)))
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
                SoundEngine.shared.ui(.sparkle, midi: fav ? 72 : 84)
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
                    roundIcon(symbol, colors: colors, size: 32)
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
                .background(Capsule().fill(.ultraThinMaterial))
                .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            } else {
                roundIcon(symbol, colors: colors, size: size)
            }
        }
        .accessibilityLabel(activity.choicesLabel)
        .accessibilityValue(currentChoice?.title ?? "")
    }

    private func moreMenu(size: CGFloat) -> some View {
        Menu {
            Button {
                SoundEngine.shared.ui(.glass, midi: 79, gain: 0.25)
                showTools = true
            } label: { Label("Tools", systemImage: "slider.horizontal.3") }
            Button {
                SoundEngine.shared.ui(.sparkle, midi: app.isFavorite(activity) ? 72 : 84)
                app.toggleFavorite(activity)
            } label: {
                Label(app.isFavorite(activity) ? "Remove from favorites" : "Add to favorites",
                      systemImage: app.isFavorite(activity) ? "star.slash" : "star")
            }
        } label: {
            flatIcon("slider.horizontal.3", size: size)
        }
        .accessibilityLabel("Tools and favorites")
    }

    @ViewBuilder private func quickPhraseButtons(size: CGFloat) -> some View {
        ForEach(app.haven.quickCards.prefix(2), id: \.self) { id in
            if let p = app.haven.phrase(id) {
                let color = Palette.rainbow[p.colorIndex % Palette.rainbow.count]
                Button { say(p) } label: {
                    roundIcon(p.symbol, colors: [color, color.opacity(0.75)], size: size)
                }
                .buttonStyle(TileButtonStyle())
                .accessibilityLabel(p.text)
            }
        }
    }

    @ViewBuilder private func commButtons(size: CGFloat) -> some View {
        Button { open(.voice) } label: {
            roundIcon("bubble.left.and.text.bubble.right.fill", colors: [Color(hex: 0xFF5C9A), Color(hex: 0xB45CFF)], size: size)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel("My Voice")
        Button { open(.rest) } label: {
            roundIcon("moon.stars.fill", colors: [Color(hex: 0x4FC3FF), Color(hex: 0x5B6CFF)], size: size)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel("Break")
        Button { allDone() } label: {
            roundIcon("checkmark", colors: [Color(hex: 0x3EE6B5), Color(hex: 0x1FA67A)], size: size)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel("All done")
    }

    private func roundIcon(_ symbol: String, colors: [Color], size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1.5))
            .shadow(color: (colors.first ?? .black).opacity(0.4), radius: 5, y: 2)
    }

    private func pick(_ id: String) {
        guard id != ctx.choice, let c = activity.choices.first(where: { $0.id == id }) else { return }
        SoundEngine.shared.ui(.glass, midi: 76 + (activity.choices.firstIndex(of: c) ?? 0) * 2, gain: 0.3)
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
            Color.black.opacity(0.18).ignoresSafeArea()
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                SoundEngine.shared.ui(.glass, midi: 72)
                app.go(.home)
            } label: { Image(systemName: "house.fill") }
            .buttonStyle(OrbButtonStyle(size: 56))
            .accessibilityLabel("Home")

            HStack(spacing: 10) {
                Image(systemName: activity.symbol)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                Text(activity.title)
                    .font(.rounded(30, .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)

            let comp = app.haven.companion
            if comp.presence != .hidden && comp.showInPlay {
                TappableCompanion(settings: comp, size: comp.large ? 70 : 54, still: app.reduceMotion)
            }

            Spacer(minLength: 8)

            Button { setPaused(!ctx.paused) } label: {
                Image(systemName: ctx.paused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(OrbButtonStyle())
            .accessibilityLabel(ctx.paused ? "Resume" : "Pause")

            Button { ctx.muted.toggle() } label: {
                Image(systemName: ctx.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }
            .buttonStyle(OrbButtonStyle())
            .accessibilityLabel(ctx.muted ? "Turn sound on" : "Turn sound off for now")

            Button {
                SoundEngine.shared.ui(.glass, midi: 79, gain: 0.25)
                showTools = true
            } label: {
                Label("Tools", systemImage: "slider.horizontal.3")
                    .font(.rounded(18, .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 52)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.4)))
            }
            .buttonStyle(TileButtonStyle())

            Button {
                SoundEngine.shared.ui(.sparkle, midi: app.isFavorite(activity) ? 72 : 84)
                app.toggleFavorite(activity)
            } label: {
                Image(systemName: app.isFavorite(activity) ? "star.fill" : "star")
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(app.isFavorite(activity) ? Palette.gold : .white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(app.isFavorite(activity) ? "Remove \(activity.title) from favorites" : "Add \(activity.title) to favorites")
        }
    }

    // MARK: Choice strip

    private var choiceStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { stripCollapsed.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(activity.choicesLabel).font(.rounded(17, .heavy))
                        if stripCollapsed, let c = currentChoice {
                            Text("· \(c.title)").font(.rounded(17, .semibold)).opacity(0.85)
                        }
                        Image(systemName: stripCollapsed ? "chevron.down" : "chevron.up")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.white)
                }
                .accessibilityValue(stripCollapsed ? "collapsed" : "expanded")

                if let c = currentChoice {
                    let fav = app.isFavoriteChoice(activity, c.id)
                    Button {
                        SoundEngine.shared.ui(.sparkle, midi: fav ? 72 : 84)
                        app.toggleFavoriteChoice(activity, c.id)
                    } label: {
                        Image(systemName: fav ? "star.fill" : "star")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(fav ? Palette.gold : .white.opacity(0.9))
                            .frame(width: 44, height: 36)
                    }
                    .accessibilityLabel(fav ? "Remove \(c.title) from favorites" : "Add \(c.title) to favorites")
                }
                Spacer()
            }
            if !stripCollapsed {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(activity.choices) { c in
                            ChoiceChip(choice: c, selected: c.id == ctx.choice) {
                                guard c.id != ctx.choice else { return }
                                SoundEngine.shared.ui(.glass, midi: 76 + (activity.choices.firstIndex(of: c) ?? 0) * 2, gain: 0.3)
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { ctx.choice = c.id }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
                .scrollIndicators(.hidden)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var currentChoice: ActivityChoice? { activity.choices.first { $0.id == ctx.choice } }

    // MARK: Canvas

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
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .background(Capsule().fill(.white))
                        .shadow(radius: 10)
                        .padding(.top, 18)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: isPhoneLayout ? 24 : 34, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: isPhoneLayout ? 24 : 34, style: .continuous).strokeBorder(.white.opacity(0.5), lineWidth: isPhoneLayout ? 1.5 : 2))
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
            VStack(spacing: 16) {
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.white)
                Text("Paused").font(.rounded(34, .heavy)).foregroundStyle(.white)
                Button { setPaused(false) } label: {
                    Label("Keep playing", systemImage: "play.fill")
                }
                .buttonStyle(JellyButtonStyle(colors: activity.colors))
            }
        }
    }

    // MARK: Communication row

    private var communicationRow: some View {
        HStack(spacing: 12) {
            let large = app.haven.settings.largeCards
            ForEach(app.haven.quickCards.prefix(4), id: \.self) { id in
                if let p = app.haven.phrase(id) {
                    PhraseCard(phrase: p, compact: !large) { say(p) }
                }
            }
            Spacer(minLength: 8)
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button { open(.voice) } label: {
                        Label("My Voice", systemImage: "bubble.left.and.text.bubble.right.fill")
                    }
                    .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0xFF5C9A), Color(hex: 0xB45CFF)], radius: 20))
                    Button { open(.rest) } label: {
                        Label("Break", systemImage: "moon.stars.fill")
                    }
                    .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0x4FC3FF), Color(hex: 0x5B6CFF)], radius: 20))
                }
                HStack(spacing: 8) {
                    Button { allDone() } label: {
                        Label("All done", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0x3EE6B5), Color(hex: 0x1FA67A)], radius: 20))
                    CaregiverButton(compact: true) {
                        setPaused(true)
                        showCaregiver = true
                    }
                }
            }
        }
    }

    private func say(_ p: Phrase) {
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

// MARK: - Choice chip

struct ChoiceChip: View {
    let choice: ActivityChoice
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: choice.symbol)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(LinearGradient(colors: choice.colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .shadow(color: (choice.colors.first ?? .clear).opacity(selected ? 0.9 : 0.3), radius: selected ? 10 : 3)
                Text(choice.title)
                    .font(.rounded(17, .bold))
                    .foregroundStyle(selected ? Palette.ink : .white)
            }
            .padding(.leading, 6)
            .padding(.trailing, 16)
            .padding(.vertical, 6)
            .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.18)))
            .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0 : 0.45), lineWidth: 1.5))
            .scaleEffect(selected ? 1.04 : 1)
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
