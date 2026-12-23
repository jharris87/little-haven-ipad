import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var vSize
    @State private var appeared = false
    @State private var last: LastPlayed.Entry? = nil

    private var haven: Haven { app.haven }
    private var still: Bool { app.reduceMotion }
    /// iPhone landscape: the big buttons move to a column on the right so the tiles keep the height.
    private var sideDock: Bool { vSize == .compact }

    var body: some View {
        ZStack {
            HavenBackdrop(colors: homeColors, still: still, sparkles: Device.isPhone ? 22 : 32)
            if sideDock {
                scrollContent
                    .safeAreaInset(edge: .trailing, spacing: 0) { dock(vertical: true) }
            } else {
                scrollContent
                    .safeAreaInset(edge: .bottom, spacing: 0) { dock(vertical: false) }
            }
        }
        .onAppear {
            app.caregiverUnlocked = false
            SoundEngine.shared.stopAllPlaySounds()
            SoundEngine.shared.setPlayGate(paused: false, muted: false)
            SoundEngine.shared.setMusicBed(haven.settings.ambientMusic)
            last = LastPlayed.get(haven.id)
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75).delay(0.1)) { appeared = true }
        }
        .onDisappear { SoundEngine.shared.setMusicBed(false) }
        .onChange(of: haven.settings.ambientMusic) { _, on in SoundEngine.shared.setMusicBed(on) }
        .onChange(of: app.activeIndex) { _, _ in last = LastPlayed.get(app.haven.id) }
    }

    private var homeColors: [Color] {
        let a = Palette.accent(haven.accent)
        return [Color(hex: 0x5B2EE0), a, Color(hex: 0xFF5BC8), Color(hex: 0x1FB6E0)]
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Device.s(26, phone: 18)) {
                HomeHeader(still: still)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared || still ? 0 : -20)
                if let entry = continueEntry {
                    ContinueCard(activity: entry.activity,
                                 choice: entry.activity.choices.first(where: { $0.id == entry.choice }),
                                 still: still) { open(entry.activity, entry.choice) }
                        .frame(maxWidth: 680, alignment: .leading)
                        .opacity(appeared ? 1 : 0)
                        .scaleEffect(appeared || still ? 1 : 0.96, anchor: .leading)
                }
                if !favoriteActivities.isEmpty || !favoriteChoices.isEmpty {
                    favoritesSection
                }
                allSection
            }
            .padding(.horizontal, Device.s(32, phone: 16))
            .padding(.top, Device.s(24, phone: 10))
            .padding(.bottom, Device.s(20, phone: 12))
        }
        .scrollIndicators(.hidden)
    }

    private func dock(vertical: Bool) -> some View {
        HomeDock(vertical: vertical, still: still,
                 onVoice: {
                     UICue.open(76)
                     app.go(.voice)
                 },
                 onBreak: {
                     UICue.calm()
                     app.go(.rest)
                 })
    }

    // MARK: Continue

    private var continueEntry: LastPlayed.Entry? {
        guard let last, haven.visibleActivities.contains(last.activity) else { return nil }
        return last
    }

    // MARK: Favorites

    private var favoriteActivities: [ActivityID] {
        haven.visibleActivities.filter { haven.favorites.contains($0.rawValue) }
    }

    private struct FavChoice: Identifiable {
        let activity: ActivityID
        let choice: ActivityChoice
        var id: String { activity.rawValue + "." + choice.id }
    }

    private var favoriteChoices: [FavChoice] {
        var out: [FavChoice] = []
        for key in haven.favoriteChoices {
            let parts = key.split(separator: ".").map(String.init)
            guard parts.count == 2, let a = ActivityID(rawValue: parts[0]), !haven.hidden.contains(a.rawValue),
                  let c = a.choices.first(where: { $0.id == parts[1] }) else { continue }
            out.append(FavChoice(activity: a, choice: c))
        }
        return out
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeSectionTitle(title: "Favorites", symbol: "star.fill", tint: Palette.gold)
            ScrollView(.horizontal) {
                HStack(spacing: Device.s(16, phone: 12)) {
                    ForEach(favoriteActivities) { a in
                        FavoriteChip(title: a.title, symbol: a.symbol, colors: a.colors) { open(a, nil) }
                    }
                    ForEach(favoriteChoices) { fav in
                        FavoriteChip(title: fav.choice.title, symbol: fav.choice.symbol, colors: fav.choice.colors,
                                     caption: fav.activity.title) { open(fav.activity, fav.choice.id) }
                    }
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .opacity(appeared ? 1 : 0)
    }

    // MARK: All activities

    private var allSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HomeSectionTitle(title: "Play", symbol: "sparkles", tint: .white)
            LazyVGrid(columns: columns, spacing: Device.s(20, phone: 12)) {
                ForEach(Array(haven.visibleActivities.enumerated()), id: \.element) { i, a in
                    tile(a, index: i)
                }
            }
        }
    }

    private func tile(_ a: ActivityID, index i: Int) -> some View {
        ActivityTile(activity: a,
                     large: haven.settings.largeTiles,
                     favorite: app.isFavorite(a),
                     still: still,
                     onOpen: { open(a, nil) },
                     onFavorite: {
                         UICue.toggle(!app.isFavorite(a))
                         withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { app.toggleFavorite(a) }
                     })
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || still ? 0 : 40)
            .animation(.spring(response: 0.6, dampingFraction: 0.75).delay(Double(i) * 0.06), value: appeared)
    }

    private var columns: [GridItem] {
        let large = haven.settings.largeTiles
        let min: CGFloat = Device.isPhone ? (large ? 280 : 150) : (large ? 330 : 230)
        return [GridItem(.adaptive(minimum: min), spacing: Device.s(20, phone: 12))]
    }

    private func open(_ a: ActivityID, _ choice: String?) {
        SoundEngine.shared.flourish(base: 67 + (ActivityID.allCases.firstIndex(of: a) ?? 0), kind: .sparkle)
        Haptics.tap()
        app.go(.play(a, choice: choice))
    }
}

// MARK: - Header

struct HomeHeader: View {
    @Environment(AppModel.self) private var app
    var still: Bool

    private var haven: Haven { app.haven }

    var body: some View {
        HStack(alignment: .center, spacing: Device.s(20, phone: 12)) {
            if haven.companion.presence != .hidden {
                TappableCompanion(settings: haven.companion,
                                  size: Device.s(haven.companion.large ? 150 : 118, phone: haven.companion.large ? 96 : 76),
                                  still: still)
            }
            VStack(alignment: .leading, spacing: 4) {
                Label(greeting, systemImage: greetingSymbol)
                    .font(.rounded(20, .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(haven.name)
                    .font(.rounded(48, .heavy))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            }
            Spacer(minLength: 4)
            if app.havens.count > 1 {
                havenSwitcher
            }
        }
    }

    private var hour: Int { Calendar.current.component(.hour, from: Date()) }

    private var greeting: String {
        if hour < 12 { return "Good morning" }
        if hour < 18 { return "Good afternoon" }
        return "Good evening"
    }

    private var greetingSymbol: String {
        if hour < 12 { return "sun.max.fill" }
        if hour < 18 { return "sun.haze.fill" }
        return "moon.stars.fill"
    }

    private var havenSwitcher: some View {
        HStack(spacing: -10) {
            ForEach(Array(app.havens.enumerated()), id: \.element.id) { i, h in
                Button {
                    UICue.pick(i + 2)
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { app.switchHaven(i) }
                } label: {
                    Text(String(h.name.prefix(1)).uppercased())
                        .font(.rounded(22, .heavy))
                        .foregroundStyle(.white)
                        .frame(width: Device.s(56, phone: 46), height: Device.s(56, phone: 46))
                        .background(Circle().fill(Palette.accent(h.accent)))
                        .overlay(Circle().strokeBorder(.white, lineWidth: i == app.activeIndex ? 4 : 1.5))
                        .shadow(radius: 4)
                        .scaleEffect(i == app.activeIndex ? 1.08 : 1)
                        .zIndex(i == app.activeIndex ? 1 : 0)
                }
                .buttonStyle(SoftPressStyle())
                .accessibilityLabel("Switch to \(h.name)")
                .accessibilityAddTraits(i == app.activeIndex ? [.isSelected] : [])
            }
        }
    }
}

struct HomeSectionTitle: View {
    var title: String
    var symbol: String
    var tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .shadow(color: tint.opacity(0.6), radius: 6)
            Text(title)
                .foregroundStyle(.white)
        }
        .font(.rounded(24, .heavy))
        .lineLimit(1)
        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Continue card

/// The last activity played, one tap away.
struct ContinueCard: View {
    let activity: ActivityID
    let choice: ActivityChoice?
    let still: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Device.s(16, phone: 12)) {
                TileArt(activity: activity, still: still)
                    .frame(width: Device.s(150, phone: 96), height: Device.s(100, phone: 70))
                labels
                Spacer(minLength: 4)
                playBadge
            }
            .padding(Device.s(14, phone: 10))
            .background(cardBackground)
            .shadow(color: (activity.colors.last ?? .black).opacity(0.45), radius: 14, y: 7)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel("Play \(activity.title) again")
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label("Play again", systemImage: "arrow.counterclockwise")
                .font(.rounded(15, .bold))
                .opacity(0.88)
            Text(activity.title)
                .font(.rounded(28, .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let choice {
                Label(choice.title, systemImage: choice.symbol)
                    .font(.rounded(15, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(0.9)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
    }

    private var playBadge: some View {
        let size = Device.s(68, phone: 52)
        return Image(systemName: "play.fill")
            .font(.system(size: size * 0.4, weight: .heavy))
            .foregroundStyle(activity.colors.last ?? Palette.ink)
            .offset(x: size * 0.03)
            .frame(width: size, height: size)
            .background(Circle().fill(.white))
            .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
    }

    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: Device.s(30, phone: 24), style: .continuous)
        return shape
            .fill(LinearGradient(colors: activity.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center)))
            .overlay(shape.strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
    }
}

// MARK: - Dock

/// My Voice and Break: huge, always on screen.
struct HomeDock: View {
    var vertical: Bool
    var still: Bool
    var onVoice: () -> Void
    var onBreak: () -> Void

    var body: some View {
        if vertical {
            VStack(spacing: 10) {
                HomeBigButton(title: "My Voice", symbol: "bubble.left.and.text.bubble.right.fill",
                                colors: Palette.voiceColors, vertical: true, still: still, action: onVoice)
                HomeBigButton(title: "Break", symbol: "moon.stars.fill",
                                colors: Palette.breakColors, vertical: true, still: still, action: onBreak)
                Spacer(minLength: 0)
                CaregiverButton(compact: true)
            }
            .frame(width: 128)
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 30, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea(edges: [.trailing, .vertical])
            )
        } else {
            HStack(spacing: Device.s(16, phone: 10)) {
                HomeBigButton(title: "My Voice", symbol: "bubble.left.and.text.bubble.right.fill",
                                colors: Palette.voiceColors, vertical: false, still: still, action: onVoice)
                HomeBigButton(title: "Break", symbol: "moon.stars.fill",
                                colors: Palette.breakColors, vertical: false, still: still, action: onBreak)
                CaregiverButton(compact: true)
            }
            .padding(.horizontal, Device.s(28, phone: 12))
            .padding(.top, Device.s(14, phone: 10))
            .padding(.bottom, Device.s(10, phone: 4))
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea(edges: [.bottom, .horizontal])
            )
        }
    }
}

struct HomeBigButton: View {
    var title: String
    var symbol: String
    var colors: [Color]
    var vertical: Bool
    var still: Bool
    var action: () -> Void

    @State private var glow = false

    var body: some View {
        Button(action: action) {
            content
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: vertical ? nil : Device.s(92, phone: 70))
                .frame(maxHeight: vertical ? 132 : nil)
                .background(background)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(title)
        .onAppear {
            guard !still else { return }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { glow = true }
        }
    }

    @ViewBuilder private var content: some View {
        if vertical {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 30, weight: .bold))
                Text(title)
                    .font(.rounded(17, .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
        } else {
            HStack(spacing: Device.s(14, phone: 10)) {
                Image(systemName: symbol)
                    .font(.system(size: Device.s(34, phone: 26), weight: .bold))
                Text(title)
                    .font(.rounded(30, .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 10)
        }
    }

    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: Device.s(30, phone: 24), style: .continuous)
        let first = colors.first ?? .black
        return shape
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: .center)).padding(3))
            .overlay(shape.strokeBorder(.white.opacity(0.55), lineWidth: 1.5))
            .shadow(color: first.opacity(glow ? 0.7 : 0.4), radius: glow ? 18 : 10, y: 6)
    }
}

// MARK: - Tiles

struct ActivityTile: View {
    let activity: ActivityID
    var large: Bool
    var favorite: Bool
    var still: Bool
    var onOpen: () -> Void
    var onFavorite: () -> Void

    private var radius: CGFloat { Device.s(32, phone: 26) }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) {
                card
            }
            .buttonStyle(TileButtonStyle())
            .accessibilityLabel(activity.title)
            .accessibilityHint(activity.subtitle)

            Button(action: onFavorite) {
                Image(systemName: favorite ? "star.fill" : "star")
                    .font(.system(size: Device.s(24, phone: 20), weight: .bold))
                    .foregroundStyle(favorite ? Palette.gold : .white)
                    .shadow(color: favorite ? Palette.gold.opacity(0.8) : .clear, radius: 6)
                    .frame(width: Device.s(48, phone: 42), height: Device.s(48, phone: 42))
                    .background(Circle().fill(.black.opacity(0.18)))
                    .contentShape(Circle())
                    .symbolEffect(.bounce, value: favorite)
            }
            .buttonStyle(SoftPressStyle())
            .padding(Device.s(12, phone: 8))
            .accessibilityLabel(favorite ? "Remove \(activity.title) from favorites" : "Add \(activity.title) to favorites")
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Device.s(10, phone: 8)) {
            TileArt(activity: activity, still: still)
                .frame(height: Device.s(large ? 220 : 160, phone: large ? 180 : 112))
                .frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                Image(systemName: activity.symbol)
                    .font(.system(size: Device.s(large ? 26 : 22, phone: 18), weight: .bold))
                Text(activity.title)
                    .font(.rounded(large ? 28 : 23, .heavy))
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Device.s(14, phone: 10))
        .background(tileBackground)
        .shadow(color: (activity.colors.last ?? .black).opacity(0.45), radius: 16, y: 8)
    }

    private var tileBackground: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape
            .fill(LinearGradient(colors: activity.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .center)))
            .overlay(shape.strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
    }
}

struct FavoriteChip: View {
    var title: String
    var symbol: String
    var colors: [Color]
    var caption: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconOrb(symbol: symbol, colors: colors, size: Device.s(56, phone: 48))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.rounded(18, .heavy))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if let caption {
                        Text(caption)
                            .font(.rounded(13, .semibold))
                            .foregroundStyle(Palette.ink.opacity(0.6))
                            .lineLimit(1)
                    }
                }
                Image(systemName: "star.fill")
                    .foregroundStyle(Palette.gold)
                    .font(.system(size: 14))
            }
            .padding(.leading, 6)
            .padding(.trailing, 18)
            .padding(.vertical, 6)
            .background(Capsule().fill(.white.opacity(0.94)))
            .overlay(Capsule().strokeBorder(.white, lineWidth: 1))
            .shadow(color: (colors.first ?? .black).opacity(0.35), radius: 10, y: 4)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(caption.map { "\(title), \($0)" } ?? title)
    }
}

// MARK: - Living tile art

/// Small living illustration for each activity tile.
struct TileArt: View {
    let activity: ActivityID
    var still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { tl in
            // A fixed, pretty moment when still, rather than t = 0 where everything lines up.
            let t = still ? 12.5 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            Canvas { gc, size in
                TileArtPainter.paint(activity, &gc, size, t)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Device.s(22, phone: 18), style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom))
        )
        .clipShape(RoundedRectangle(cornerRadius: Device.s(22, phone: 18), style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum TileArtPainter {
    static func paint(_ a: ActivityID, _ gc: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        guard size.width > 1, size.height > 1 else { return }
        switch a {
        case .pond: pond(&gc, size, t)
        case .bubbles: bubbles(&gc, size, t)
        case .trails: trails(&gc, size, t)
        case .stars: stars(&gc, size, t)
        case .playground: playground(&gc, size, t)
        case .garden: garden(&gc, size, t)
        case .fidgets: fidgets(&gc, size, t)
        default: break
        }
    }

    // MARK: Pond: ripples, a lily pad and two koi

    static func pond(_ gc: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let c = CGPoint(x: size.width * 0.45, y: size.height * 0.55)
        let s = min(size.width, size.height)
        gc.blendMode = .plusLighter
        for i in 0..<4 {
            let phase = (t * 0.35 + Double(i) / 4).truncatingRemainder(dividingBy: 1)
            let r = s * 0.08 + CGFloat(phase) * s * 0.75
            let col = Color.hue(0.48 + Double(i) * 0.05, s: 0.35, b: 1)
            gc.stroke(Shapes.circle(c, r), with: .color(col.opacity(0.85 * (1 - phase))), lineWidth: 3)
        }
        gc.blendMode = .normal
        let pad = CGPoint(x: size.width * 0.82, y: size.height * 0.3)
        var lily = Path()
        lily.addArc(center: pad, radius: s * 0.14, startAngle: .degrees(25), endAngle: .degrees(335), clockwise: false)
        lily.addLine(to: pad)
        lily.closeSubpath()
        gc.fill(lily, with: .color(Color(hex: 0x5BE37D).opacity(0.92)))
        gc.fill(Shapes.flower(center: CGPoint(x: pad.x - s * 0.03, y: pad.y - s * 0.02), radius: s * 0.07, petals: 6,
                              rotation: CGFloat(t * 0.2)),
                with: .color(Color(hex: 0xFFB3E6)))
        gc.fill(Shapes.circle(CGPoint(x: pad.x - s * 0.03, y: pad.y - s * 0.02), s * 0.022), with: .color(Palette.gold))
        for k in 0..<2 {
            let dir: Double = k == 0 ? 1 : -1
            let a = t * 0.6 * dir + Double(k) * 2.5
            let p = CGPoint(x: c.x + CGFloat(cos(a)) * size.width * 0.28, y: c.y + CGFloat(sin(a)) * size.height * 0.26)
            let heading = a + dir * Double.pi / 2
            let col = k == 0 ? Color(hex: 0xFF8A3D) : Color(hex: 0xFFF1E0)
            fish(&gc, at: p, heading: heading, len: s * 0.28, color: col, t: t + Double(k))
        }
    }

    static func fish(_ gc: inout GraphicsContext, at p: CGPoint, heading: Double, len: CGFloat, color: Color, t: Double) {
        var g = gc
        g.translateBy(x: p.x, y: p.y)
        g.rotate(by: .radians(heading + Double.pi))
        let bodyRect = CGRect(x: -len * 0.5, y: -len * 0.18, width: len * 0.78, height: len * 0.36)
        g.fill(Path(ellipseIn: bodyRect), with: .color(color))
        let wag = CGFloat(sin(t * 8)) * len * 0.08
        var tail = Path()
        tail.move(to: CGPoint(x: len * 0.22, y: 0))
        tail.addLine(to: CGPoint(x: len * 0.5, y: -len * 0.18 + wag))
        tail.addLine(to: CGPoint(x: len * 0.5, y: len * 0.18 + wag))
        tail.closeSubpath()
        g.fill(tail, with: .color(color.opacity(0.85)))
        g.fill(Shapes.circle(CGPoint(x: -len * 0.32, y: -len * 0.05), len * 0.035), with: .color(Palette.ink))
    }

    // MARK: Bubbles: rainbow-rimmed bubbles drifting up

    static func bubbles(_ gc: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let s = min(size.width, size.height)
        let rim = Gradient(colors: [Color(hex: 0xFF9AE0), Color(hex: 0x9EDCFF), Color(hex: 0xB8F2C9),
                                    Color(hex: 0xFFE7A8), Color(hex: 0xFF9AE0)])
        for i in 0..<7 {
            let fi = Double(i)
            let speed = 0.08 + BokehField.seed(i, 9) * 0.07
            let prog = (t * speed + fi / 7).truncatingRemainder(dividingBy: 1)
            let y = Double(size.height) * (1.2 - prog * 1.45)
            let x = Double(size.width) * (0.08 + fi * 0.14) + sin(t * 1.1 + fi) * Double(s) * 0.05
            let r = s * (0.08 + 0.05 * CGFloat(i % 3))
            let p = CGPoint(x: x, y: y)
            gc.fill(Shapes.circle(p, r), with: .color(.white.opacity(0.16)))
            gc.stroke(Shapes.circle(p, r),
                      with: .conicGradient(rim, center: p, angle: .radians(t * 0.8 + fi)),
                      lineWidth: max(2, r * 0.14))
            gc.fill(Shapes.circle(CGPoint(x: p.x - r * 0.35, y: p.y - r * 0.35), r * 0.2), with: .color(.white.opacity(0.95)))
        }
    }

    // MARK: Trails: three glowing rainbow ribbons

    static func trails(_ gc: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let s = Double(min(size.width, size.height))
        gc.blendMode = .plusLighter
        for ribbon in 0..<3 {
            let fr = Double(ribbon)
            var prev: CGPoint? = nil
            for i in 0..<36 {
                let u = Double(i) / 35
                let x = Double(size.width) * (0.06 + 0.88 * u)
                let wave = sin(u * 6 + t * 1.6 + fr * 1.4)
                let y = Double(size.height) * (0.3 + fr * 0.2) + wave * s * 0.12
                let p = CGPoint(x: x, y: y)
                if let q = prev {
                    var seg = Path()
                    seg.move(to: q)
                    seg.addLine(to: p)
                    let col = Color.hue(u * 0.7 + t * 0.05 + fr * 0.22, s: 0.65)
                    gc.stroke(seg, with: .color(col.opacity(0.3)), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    gc.stroke(seg, with: .color(col), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                }
                prev = p
            }
            if let tip = prev {
                gc.fill(Shapes.sparkle(center: tip, size: 9, rotation: CGFloat(t)), with: .color(.white))
            }
        }
    }

    // MARK: Stars: a twinkling constellation with floating notes

    static func stars(_ gc: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let s = min(size.width, size.height)
        let colors: [Color] = [Palette.gold, Color(hex: 0xFF9AE0), Color(hex: 0x9EDCFF), Palette.gold, Color(hex: 0xB8F2C9), Color(hex: 0xFFE7A8)]
        var pts: [CGPoint] = []
        for i in 0..<6 {
            let x = size.width * (0.1 + CGFloat(i) * 0.16)
            let y = size.height * (0.25 + 0.45 * CGFloat(BokehField.seed(i, 5)))
            pts.append(CGPoint(x: x, y: y))
        }
        var line = Path()
        line.addLines(pts)
        gc.stroke(line, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 5]))
        gc.blendMode = .plusLighter
        for (i, p) in pts.enumerated() {
            let pulse = 1 + 0.2 * CGFloat(sin(t * 2.2 + Double(i) * 1.3))
            let col = colors[i % colors.count]
            gc.fill(Shapes.circle(p, s * 0.16 * pulse),
                    with: .radialGradient(Gradient(colors: [col.opacity(0.45), col.opacity(0)]),
                                          center: p, startRadius: 0, endRadius: s * 0.16 * pulse))
            gc.fill(Shapes.star(center: p, outer: s * 0.085 * pulse, inner: s * 0.036 * pulse, rotation: CGFloat(t * 0.3)),
                    with: .color(col))
        }
        gc.blendMode = .normal
        for k in 0..<2 {
            let prog = (t * 0.18 + Double(k) * 0.5).truncatingRemainder(dividingBy: 1)
            let p = CGPoint(x: size.width * (0.3 + CGFloat(k) * 0.4) + CGFloat(sin(t + Double(k))) * 8,
                            y: size.height * CGFloat(1.0 - prog))
            note(&gc, at: p, size: s * 0.12, color: .white.opacity(1 - prog))
        }
    }

    static func note(_ gc: inout GraphicsContext, at p: CGPoint, size: CGFloat, color: Color) {
        let head = CGRect(x: p.x - size * 0.32, y: p.y - size * 0.22, width: size * 0.64, height: size * 0.44)
        gc.fill(Path(ellipseIn: head), with: .color(color))
        var stem = Path()
        stem.move(to: CGPoint(x: p.x + size * 0.28, y: p.y))
        stem.addLine(to: CGPoint(x: p.x + size * 0.28, y: p.y - size * 1.1))
        stem.addLine(to: CGPoint(x: p.x + size * 0.7, y: p.y - size * 0.8))
        gc.stroke(stem, with: .color(color), style: StrokeStyle(lineWidth: max(1.5, size * 0.12), lineCap: .round, lineJoin: .round))
    }

    // MARK: Playground: sand dunes, a wobbling slime and paint drops

    static func playground(_ gc: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let s = min(size.width, size.height)
        var dune = Path()
        dune.move(to: CGPoint(x: 0, y: size.height))
        for i in 0...30 {
            let u = CGFloat(i) / 30
            let y = size.height * 0.72 + sin(u * 5 + CGFloat(t) * 0.4) * size.height * 0.06
            dune.addLine(to: CGPoint(x: u * size.width, y: y))
        }
        dune.addLine(to: CGPoint(x: size.width, y: size.height))
        dune.closeSubpath()
        gc.fill(dune, with: .linearGradient(Gradient(colors: [Color(hex: 0xFFD9B0), Color(hex: 0xFFAF8A)]),
                                            startPoint: CGPoint(x: 0, y: size.height * 0.65),
                                            endPoint: CGPoint(x: 0, y: size.height)))
        // Slime blob
        let bc = CGPoint(x: size.width * 0.3, y: size.height * 0.48)
        var blob: [CGPoint] = []
        for i in 0..<10 {
            let a = Double(i) / 10 * 2 * Double.pi
            let wob = 1 + 0.12 * sin(t * 2.2 + Double(i) * 1.7)
            let r = Double(s) * 0.24 * wob
            blob.append(CGPoint(x: Double(bc.x) + cos(a) * r * 1.2, y: Double(bc.y) + sin(a) * r * 0.85))
        }
        gc.fill(Shapes.smoothClosed(blob), with: .linearGradient(Gradient(colors: [Color(hex: 0xC6F432), Color(hex: 0x1FC8A0)]),
                                                                  startPoint: CGPoint(x: bc.x, y: bc.y - s * 0.25),
                                                                  endPoint: CGPoint(x: bc.x, y: bc.y + s * 0.25)))
        gc.fill(Shapes.circle(CGPoint(x: bc.x - s * 0.08, y: bc.y - s * 0.08), s * 0.05), with: .color(.white.opacity(0.6)))
        // Paint drops
        for i in 0..<4 {
            let fi = Double(i)
            let bounce = abs(sin(t * 1.6 + fi * 0.9))
            let p = CGPoint(x: size.width * (0.6 + CGFloat(i) * 0.1), y: size.height * (0.55 - 0.22 * CGFloat(bounce)))
            gc.fill(Shapes.circle(p, s * 0.07), with: .color(Palette.rainbow[(i * 2) % Palette.rainbow.count]))
            gc.fill(Shapes.circle(CGPoint(x: p.x - s * 0.02, y: p.y - s * 0.02), s * 0.02), with: .color(.white.opacity(0.7)))
        }
    }

    // MARK: Garden: swaying rainbow flowers

    static func garden(_ gc: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let s = min(size.width, size.height)
        for i in 0..<4 {
            let fi = CGFloat(i)
            let base = CGPoint(x: size.width * (0.16 + fi * 0.22), y: size.height * 1.02)
            let sway = CGFloat(sin(t * 1.3 + Double(i))) * s * 0.06
            let head = CGPoint(x: base.x + sway, y: size.height * (0.38 + 0.1 * CGFloat(i % 2)))
            var stem = Path()
            stem.move(to: base)
            stem.addQuadCurve(to: head, control: CGPoint(x: base.x, y: head.y + s * 0.2))
            gc.stroke(stem, with: .color(Color(hex: 0x2FA84F)), lineWidth: max(3, s * 0.03))
            let leaf = CGRect(x: -s * 0.07, y: -s * 0.03, width: s * 0.14, height: s * 0.06)
            let lt = CGAffineTransform(translationX: base.x + s * 0.05, y: size.height * 0.82).rotated(by: -0.5)
            gc.fill(Path(ellipseIn: leaf).applying(lt), with: .color(Color(hex: 0x4ED46B)))
            let petal = Palette.rainbow[(i * 2 + 1) % Palette.rainbow.count]
            let bloom = 1 + 0.08 * CGFloat(sin(t * 2 + Double(i)))
            gc.fill(Shapes.flower(center: head, radius: s * 0.17 * bloom, petals: 6, rotation: CGFloat(t * 0.35 + Double(i))),
                    with: .color(petal))
            gc.fill(Shapes.circle(head, s * 0.055), with: .color(Palette.gold))
        }
        let prog = (t * 0.22).truncatingRemainder(dividingBy: 1)
        note(&gc, at: CGPoint(x: size.width * 0.86, y: size.height * CGFloat(0.9 - prog * 0.8)), size: s * 0.1,
             color: .white.opacity(1 - prog))
    }

    // MARK: Fidgets: a rainbow pop-it with a wave of pops

    static func fidgets(_ gc: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let rows = 3, cols = 6
        let cellW = size.width / CGFloat(cols + 1)
        let cellH = size.height / CGFloat(rows + 1)
        let r = min(cellW, cellH) * 0.42
        let wave = t * 2.2
        for row in 0..<rows {
            let col = Palette.rainbow[(row * 3) % Palette.rainbow.count]
            for c in 0..<cols {
                let p = CGPoint(x: cellW * CGFloat(c + 1), y: cellH * CGFloat(row + 1))
                let d = (wave - Double(c) * 0.5 - Double(row) * 0.3).truncatingRemainder(dividingBy: 6)
                let popped = d > 0 && d < 1.2
                gc.fill(Shapes.circle(p, r), with: .color(col.opacity(popped ? 0.55 : 1)))
                if popped {
                    gc.stroke(Shapes.circle(p, r * 0.7), with: .color(.black.opacity(0.12)), lineWidth: 2)
                } else {
                    gc.fill(Shapes.circle(CGPoint(x: p.x - r * 0.3, y: p.y - r * 0.3), r * 0.3), with: .color(.white.opacity(0.75)))
                }
            }
        }
    }
}
