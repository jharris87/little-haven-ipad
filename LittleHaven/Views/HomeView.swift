import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var appeared = false

    private var haven: Haven { app.haven }

    var body: some View {
        ZStack {
            AuroraBackground(colors: homeColors, still: app.reduceMotion)
            SparkleField(count: 36, still: app.reduceMotion)
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        header
                        if !favoriteActivities.isEmpty || !favoriteChoices.isEmpty {
                            favoritesSection
                        }
                        allSection
                        Text("Little Haven 2.0")
                            .font(.rounded(13, .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 8)
                    }
                    .padding(.horizontal, Device.s(32, phone: 16))
                    .padding(.top, Device.s(28, phone: 12))
                }
                .scrollIndicators(.hidden)
                bottomBar
            }
        }
        .onAppear {
            app.caregiverUnlocked = false
            SoundEngine.shared.stopAllPlaySounds()
            SoundEngine.shared.setPlayGate(paused: false, muted: false)
            SoundEngine.shared.setMusicBed(haven.settings.ambientMusic)
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75).delay(0.1)) { appeared = true }
        }
        .onDisappear { SoundEngine.shared.setMusicBed(false) }
        .onChange(of: haven.settings.ambientMusic) { _, on in SoundEngine.shared.setMusicBed(on) }
    }

    private var homeColors: [Color] {
        let a = Palette.accent(haven.accent)
        return [Color(hex: 0x5B2EE0), a, Color(hex: 0xFF5BC8), Color(hex: 0x1FB6E0)]
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: Device.s(20, phone: 12)) {
            if haven.companion.presence != .hidden {
                TappableCompanion(settings: haven.companion, size: Device.s(haven.companion.large ? 150 : 118, phone: haven.companion.large ? 96 : 76), still: app.reduceMotion)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(greeting)
                    .font(.rounded(20, .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Text(haven.name)
                    .font(.rounded(48, .heavy))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                Text("What would you like to play?")
                    .font(.rounded(20, .medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
            if app.havens.count > 1 {
                havenSwitcher
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : -20)
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        if h < 12 { return "Good morning," }
        if h < 18 { return "Good afternoon," }
        return "Good evening,"
    }

    private var havenSwitcher: some View {
        HStack(spacing: -10) {
            ForEach(Array(app.havens.enumerated()), id: \.element.id) { i, h in
                Button {
                    SoundEngine.shared.ui(.glass, midi: 79 + i * 2)
                    app.switchHaven(i)
                } label: {
                    Text(String(h.name.prefix(1)).uppercased())
                        .font(.rounded(22, .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(Circle().fill(Palette.accent(h.accent)))
                        .overlay(Circle().strokeBorder(.white, lineWidth: i == app.activeIndex ? 4 : 1.5))
                        .shadow(radius: 4)
                }
                .accessibilityLabel("Switch to \(h.name)")
            }
        }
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
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Favorites", symbol: "star.fill")
            ScrollView(.horizontal) {
                HStack(spacing: 16) {
                    ForEach(favoriteActivities) { a in
                        FavoriteChip(title: a.title, symbol: a.symbol, colors: a.colors) { open(a, nil) }
                    }
                    ForEach(favoriteChoices) { fav in
                        FavoriteChip(title: fav.choice.title, symbol: fav.choice.symbol, colors: fav.choice.colors,
                                     caption: fav.activity.title) { open(fav.activity, fav.choice.id) }
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: All activities

    private var allSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("All activities", symbol: "square.grid.2x2.fill")
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(Array(haven.visibleActivities.enumerated()), id: \.element) { i, a in
                    ActivityTile(activity: a,
                                 large: haven.settings.largeTiles,
                                 favorite: app.isFavorite(a),
                                 still: app.reduceMotion,
                                 onOpen: { open(a, nil) },
                                 onFavorite: {
                                     SoundEngine.shared.ui(.sparkle, midi: app.isFavorite(a) ? 72 : 84)
                                     app.toggleFavorite(a)
                                 })
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 40)
                    .animation(.spring(response: 0.6, dampingFraction: 0.75).delay(Double(i) * 0.06), value: appeared)
                }
            }
        }
    }

    private var columns: [GridItem] {
        let min: CGFloat = Device.isPhone ? (haven.settings.largeTiles ? 300 : 150) : (haven.settings.largeTiles ? 330 : 250)
        return [GridItem(.adaptive(minimum: min), spacing: Device.s(20, phone: 12))]
    }

    private func sectionTitle(_ s: String, symbol: String) -> some View {
        Label(s, systemImage: symbol)
            .font(.rounded(24, .heavy))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    }

    private func open(_ a: ActivityID, _ choice: String?) {
        SoundEngine.shared.flourish(base: 67 + (ActivityID.allCases.firstIndex(of: a) ?? 0), kind: .sparkle)
        Haptics.tap()
        app.go(.play(a, choice: choice))
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 16) {
            Button {
                SoundEngine.shared.ui(.bell, midi: 76)
                app.go(.voice)
            } label: {
                Label("My Voice", systemImage: "bubble.left.and.text.bubble.right.fill")
            }
            .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0xFF5C9A), Color(hex: 0xB45CFF)]))

            Button {
                SoundEngine.shared.ui(.pad, midi: 60, gain: 0.4)
                app.go(.rest)
            } label: {
                Label(Device.isPhone ? "Break" : "Take a break", systemImage: "moon.stars.fill")
            }
            .buttonStyle(JellyButtonStyle(colors: [Color(hex: 0x4FC3FF), Color(hex: 0x5B6CFF)]))

            Spacer(minLength: 4)

            CaregiverButton(compact: Device.isPhone)
        }
        .padding(.horizontal, Device.s(28, phone: 14))
        .padding(.vertical, Device.s(14, phone: 8))
        .background(.ultraThinMaterial)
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

    @State private var pressed = false

    var body: some View {
        Button(action: onOpen) {
            ZStack(alignment: .topTrailing) {
                VStack(alignment: .leading, spacing: 10) {
                    TileArt(activity: activity, still: still)
                        .frame(height: Device.s(large ? 190 : 140, phone: large ? 170 : 96))
                        .frame(maxWidth: .infinity)
                    Text(activity.title)
                        .font(.rounded(large ? 28 : 23, .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text(activity.subtitle)
                        .font(.rounded(large ? 18 : 15, .medium))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(2)
                }
                .padding(Device.s(18, phone: 12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .fill(LinearGradient(colors: activity.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center))
                        .allowsHitTesting(false)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .strokeBorder(.white.opacity(0.45), lineWidth: 1.5)
                )
                .shadow(color: (activity.colors.last ?? .black).opacity(0.45), radius: 16, y: 8)

                Button(action: onFavorite) {
                    Image(systemName: favorite ? "star.fill" : "star")
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(favorite ? Palette.gold : .white)
                        .shadow(color: favorite ? Palette.gold.opacity(0.8) : .clear, radius: 6)
                        .frame(width: 44, height: 44)
                }
                .padding(10)
                .accessibilityLabel(favorite ? "Remove \(activity.title) from favorites" : "Add \(activity.title) to favorites")
            }
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(activity.title)
        .accessibilityHint(activity.subtitle)
    }
}

struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .rotation3DEffect(.degrees(configuration.isPressed ? 4 : 0), axis: (x: 1, y: 0, z: 0))
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: configuration.isPressed)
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
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .shadow(color: (colors.first ?? .black).opacity(0.6), radius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.rounded(18, .bold)).foregroundStyle(Palette.ink)
                    if let caption {
                        Text(caption).font(.rounded(13, .medium)).foregroundStyle(Palette.ink.opacity(0.6))
                    }
                }
                Image(systemName: "star.fill").foregroundStyle(Palette.gold).font(.system(size: 14))
            }
            .padding(.leading, 8)
            .padding(.trailing, 18)
            .padding(.vertical, 8)
            .background(Capsule().fill(.white.opacity(0.92)))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
        }
        .buttonStyle(TileButtonStyle())
    }
}

/// Small living illustration for each activity tile.
struct TileArt: View {
    let activity: ActivityID
    var still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { tl in
            let t = still ? 0 : tl.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                TileArtPainter.paint(activity, &gc, size, t)
            }
        }
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.14)))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .allowsHitTesting(false)
    }
}

enum TileArtPainter {
    static func paint(_ a: ActivityID, _ gc: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let s = min(size.width, size.height)
        gc.blendMode = .plusLighter
        switch a {
        case .pond:
            for i in 0..<3 {
                let phase = (t * 0.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let r = s * 0.1 + CGFloat(phase) * s * 0.55
                gc.stroke(Shapes.circle(c, r), with: .color(.white.opacity(0.8 * (1 - phase))), lineWidth: 3)
            }
            let fishA = CGFloat(t * 0.8)
            let fp = CGPoint(x: c.x + cos(fishA) * s * 0.32, y: c.y + sin(fishA) * s * 0.18)
            gc.blendMode = .normal
            gc.fill(Path(ellipseIn: CGRect(x: fp.x - 16, y: fp.y - 8, width: 32, height: 16)), with: .color(Color(hex: 0xFF8A3D)))
        case .bubbles:
            for i in 0..<6 {
                let fi = Double(i)
                let y = (1.1 - (t * 0.12 + fi / 6).truncatingRemainder(dividingBy: 1.2)) * Double(size.height)
                let x = Double(size.width) * (0.15 + fi * 0.14) + sin(t + fi) * 10
                let r = CGFloat(10 + (i % 3) * 8)
                let p = CGPoint(x: x, y: y)
                gc.fill(Shapes.circle(p, r), with: .color(.white.opacity(0.18)))
                gc.stroke(Shapes.circle(p, r), with: .color(.white.opacity(0.85)), lineWidth: 2)
                gc.fill(Shapes.circle(CGPoint(x: x - Double(r) * 0.35, y: y - Double(r) * 0.35), r * 0.22), with: .color(.white))
            }
        case .trails:
            var path = Path()
            for i in 0..<60 {
                let u = Double(i) / 59
                let x = Double(size.width) * (0.08 + 0.84 * u)
                let y = Double(size.height) * 0.5 + sin(u * 7 + t * 2) * Double(s) * 0.25
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            gc.stroke(path, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 16, lineCap: .round))
            gc.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        case .stars:
            for i in 0..<5 {
                let fi = CGFloat(i)
                let p = CGPoint(x: size.width * (0.14 + fi * 0.18), y: size.height * (0.6 - sin(fi * 0.8) * 0.25))
                let pulse = 1 + 0.15 * CGFloat(sin(t * 2 + Double(i)))
                gc.fill(Shapes.star(center: p, outer: 16 * pulse, inner: 7 * pulse, rotation: CGFloat(t * 0.3)), with: .color(Palette.gold))
                gc.fill(Shapes.circle(p, 26 * pulse), with: .color(Palette.gold.opacity(0.18)))
            }
        case .playground:
            gc.blendMode = .normal
            let pastel: [Color] = [Color(hex: 0xFFB3C7), Color(hex: 0xFFE07A), Color(hex: 0xB8F2C9), Color(hex: 0xC9B8FF)]
            for i in 0..<40 {
                let fi = Double(i)
                let x = (fi * 37).truncatingRemainder(dividingBy: Double(size.width))
                let y = Double(size.height) * 0.55 + sin(fi * 1.7 + t) * 14 + (fi * 13).truncatingRemainder(dividingBy: 30)
                gc.fill(Shapes.circle(CGPoint(x: x, y: y), 6), with: .color(pastel[i % 4]))
            }
        case .garden:
            for i in 0..<4 {
                let fi = CGFloat(i)
                let base = CGPoint(x: size.width * (0.18 + fi * 0.22), y: size.height * 0.95)
                let sway = CGFloat(sin(t * 1.4 + Double(i))) * 8
                let head = CGPoint(x: base.x + sway, y: size.height * (0.4 + 0.08 * CGFloat(i % 2)))
                var stem = Path(); stem.move(to: base); stem.addQuadCurve(to: head, control: CGPoint(x: base.x, y: head.y + 20))
                gc.stroke(stem, with: .color(.white.opacity(0.7)), lineWidth: 4)
                gc.fill(Shapes.flower(center: head, radius: 22, petals: 6, rotation: CGFloat(t * 0.4)), with: .color(.white.opacity(0.85)))
                gc.fill(Shapes.circle(head, 7), with: .color(Palette.gold))
            }
        case .fidgets:
            gc.blendMode = .normal
            for row in 0..<3 {
                for col in 0..<6 {
                    let p = CGPoint(x: size.width * (0.12 + CGFloat(col) * 0.152), y: size.height * (0.25 + CGFloat(row) * 0.25))
                    let on = (Int(t * 2) + row + col) % 5 == 0
                    gc.fill(Shapes.circle(p, 15), with: .color(.white.opacity(on ? 0.4 : 0.85)))
                    gc.fill(Shapes.circle(CGPoint(x: p.x - 4, y: p.y - 4), 5), with: .color(.white.opacity(on ? 0.2 : 1)))
                }
            }
        }
    }
}
