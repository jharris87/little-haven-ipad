import SwiftUI

/// A communication card, used in the play dock (`compact`) and anywhere a single phrase is offered.
struct PhraseCard: View {
    let phrase: Phrase
    var compact = false
    var large = false
    let action: () -> Void

    private var textColor: Color { phrase.prefersDarkText ? Palette.ink : .white }

    var body: some View {
        Button(action: action) {
            if compact { compactLabel } else { fullLabel }
        }
        .buttonStyle(VoiceTileStyle())
        .accessibilityLabel("Say \(phrase.text)")
    }

    private var compactLabel: some View {
        HStack(spacing: 8) {
            VoiceSymbol(phrase: phrase, size: 22)
            Text(phrase.text)
                .font(.rounded(17, .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(textColor)
        .padding(.horizontal, 14)
        .frame(minWidth: 110, minHeight: 60)
        .background(cardShape.fill(gradient))
        .overlay(cardShape.fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center)))
        .overlay(cardShape.strokeBorder(.white.opacity(0.6), lineWidth: 1.5))
        .shadow(color: phrase.tint.opacity(0.5), radius: 8, y: 4)
    }

    private var fullLabel: some View {
        VStack(spacing: 10) {
            VoiceSymbol(phrase: phrase, size: Device.s(large ? 56 : 44, phone: large ? 44 : 34))
                .frame(height: Device.s(large ? 70 : 56, phone: large ? 54 : 42))
            Text(phrase.text)
                .font(.rounded(large ? 28 : 22, .heavy))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(textColor)
        .padding(Device.s(16, phone: 10))
        .frame(maxWidth: .infinity, minHeight: Device.s(large ? 190 : 150, phone: large ? 150 : 112))
        .background(cardShape.fill(gradient))
        .overlay(cardShape.fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center)))
        .overlay(cardShape.strokeBorder(.white.opacity(0.6), lineWidth: 2))
        .shadow(color: phrase.tint.opacity(0.5), radius: 12, y: 6)
    }

    private var cardShape: RoundedRectangle { RoundedRectangle(cornerRadius: compact ? 20 : 30, style: .continuous) }

    private var gradient: LinearGradient {
        LinearGradient(colors: phrase.tintColors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Message overlay

/// Big, calm display of a chosen phrase or a spoken sentence.
struct MessageOverlay: View {
    @Environment(AppModel.self) private var app
    let phrase: Phrase
    var words: [Phrase]
    var extraTitle: String?
    var extraSymbol: String
    var onExtra: (() -> Void)?
    let onClose: () -> Void
    @State private var shown = false
    @State private var breathe = false

    init(phrase: Phrase, onClose: @escaping () -> Void) {
        self.phrase = phrase
        self.words = phrase.id == "sentence" ? VoiceSession.lastSentence : []
        self.extraTitle = nil
        self.extraSymbol = "moon.stars.fill"
        self.onExtra = nil
        self.onClose = onClose
    }

    init(phrase: Phrase, words: [Phrase], extraTitle: String? = nil, extraSymbol: String = "moon.stars.fill",
         onExtra: (() -> Void)? = nil, onClose: @escaping () -> Void) {
        self.phrase = phrase
        self.words = words
        self.extraTitle = extraTitle
        self.extraSymbol = extraSymbol
        self.onExtra = onExtra
        self.onClose = onClose
    }

    private var still: Bool { app.reduceMotion }

    var body: some View {
        ZStack {
            backdrop
            VStack(spacing: Device.s(28, phone: 16)) {
                hero
                Text(phrase.text)
                    .font(.rounded(72, .heavy))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.5)
                    .accessibilityAddTraits(.isHeader)
                buttons
            }
            .padding(Device.s(40, phone: 20))
            .scaleEffect(shown || still ? 1 : 0.9)
            .opacity(shown ? 1 : 0)
        }
        .onAppear(perform: appear)
    }

    private var backdrop: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            RadialGradient(colors: [phrase.tint.opacity(0.5), phrase.tint.opacity(0.12), .clear],
                           center: .center, startRadius: 20, endRadius: 700)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder private var hero: some View {
        if words.count > 1 {
            wordsRow
        } else {
            orb
        }
    }

    private var orb: some View {
        let d = Device.s(230, phone: 150)
        return ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .strokeBorder(phrase.tint.opacity(0.35 - Double(i) * 0.09), lineWidth: 3)
                    .frame(width: d + CGFloat(i + 1) * 34, height: d + CGFloat(i + 1) * 34)
                    .scaleEffect(breathe ? 1.08 : 0.96)
            }
            Circle()
                .fill(LinearGradient(colors: phrase.tintColors, startPoint: .top, endPoint: .bottom))
                .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: .center)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 3))
                .frame(width: d, height: d)
                .shadow(color: phrase.tint.opacity(0.65), radius: 30)
            VoiceSymbol(phrase: phrase, size: Device.s(110, phone: 70))
                .foregroundStyle(phrase.prefersDarkText ? Palette.ink : Color.white)
        }
        .frame(height: d + 60)
        .scaleEffect(shown || still ? 1 : 0.6)
    }

    private var wordsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { wordTiles }
            ScrollView(.horizontal) {
                HStack(spacing: 10) { wordTiles }.padding(.horizontal, 8)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var wordTiles: some View {
        ForEach(words.indices, id: \.self) { i in
            miniTile(words[i])
        }
    }

    private func miniTile(_ w: Phrase) -> some View {
        let shape = RoundedRectangle(cornerRadius: Device.s(24, phone: 18), style: .continuous)
        return VStack(spacing: 6) {
            VoiceSymbol(phrase: w, size: Device.s(40, phone: 26))
                .frame(height: Device.s(52, phone: 34))
            Text(w.text)
                .font(.rounded(18, .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .foregroundStyle(w.prefersDarkText ? Palette.ink : Color.white)
        .padding(8)
        .frame(width: Device.s(116, phone: 76), height: Device.s(124, phone: 84))
        .background(shape.fill(LinearGradient(colors: w.tintColors, startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(shape.strokeBorder(Color.white.opacity(0.7), lineWidth: 2))
        .shadow(color: w.tint.opacity(0.5), radius: 10, y: 4)
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { buttonSet }
            VStack(spacing: 10) { buttonSet }
        }
    }

    @ViewBuilder private var buttonSet: some View {
        if app.haven.settings.speech {
            Button {
                SoundEngine.shared.ui(.glass, midi: 79, gain: 0.22)
                app.speak(phrase.text)
            } label: {
                Label("Say again", systemImage: "speaker.wave.2.fill")
                    .font(.rounded(24, .heavy))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
            }
            .buttonStyle(JellyButtonStyle(colors: [Palette.sky, Color(hex: 0x5B6CFF)]))
        }
        if let extraTitle, let onExtra {
            Button(action: onExtra) {
                Label(extraTitle, systemImage: extraSymbol)
                    .font(.rounded(24, .heavy))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
            }
            .buttonStyle(JellyButtonStyle(colors: [Palette.lilac, Color(hex: 0x7B45F0)]))
        }
        Button(action: onClose) {
            Label("OK", systemImage: "checkmark")
                .font(.rounded(26, .heavy))
                .lineLimit(1)
                .padding(.horizontal, 24)
                .frame(minHeight: 44)
        }
        .buttonStyle(JellyButtonStyle(colors: [Palette.mint, Color(hex: 0x1FA67A)]))
    }

    private func appear() {
        SoundEngine.shared.ui(.shimmer, midi: 88, gain: 0.12)
        if still {
            shown = true
            return
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { shown = true }
        withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { breathe = true }
    }
}

// MARK: - My Voice board

struct VoiceShown {
    var phrase: Phrase
    var words: [Phrase]
    var offerBreak: Bool
}

/// The full My Voice board: a sentence strip, an always-visible core strip,
/// colorful category tabs and big word tiles.
struct VoiceBoardView: View {
    @Environment(AppModel.self) private var app
    var fromPlay: Bool
    var onClose: () -> Void
    var onPhrase: ((Phrase) -> Void)? = nil

    @State private var category: VoiceCategory = .talk
    @State private var sentence: [Phrase] = VoiceSession.draft
    @State private var litID: String? = nil
    @State private var litToken = 0
    @State private var speaking = false
    @State private var speakToken = 0
    @State private var shown: VoiceShown? = nil
    @State private var tapGuard = VoiceTapGuard()

    private static let maxWords = 10

    private var still: Bool { app.reduceMotion }

    var body: some View {
        ZStack {
            AuroraBackground(colors: [Color(hex: 0xFF7AC6), Color(hex: 0xB45CFF), Color(hex: 0x4FB2FF), Color(hex: 0xFFB36B)],
                             still: still)
            SparkleField(count: 16, still: still)
                .opacity(0.45)
                .ignoresSafeArea()
            GeometryReader { geo in
                layout(for: geo.size)
            }
            .padding(.horizontal, Device.s(24, phone: 12))
            .padding(.vertical, Device.s(18, phone: 8))

            if let s = shown {
                overlay(s)
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .onChange(of: sentence) { _, v in VoiceSession.draft = v }
    }

    // MARK: Layouts

    @ViewBuilder private func layout(for size: CGSize) -> some View {
        let short = size.height < 520 && size.width > size.height
        let m = VoiceMetrics(compact: size.width < 700 || size.height < 520, large: app.haven.settings.largeCards)
        if short {
            shortLayout(m)
        } else {
            tallLayout(m, coreColumns: size.width < 640 ? 4 : 8)
        }
    }

    /// Portrait phones, iPads in any orientation.
    private func tallLayout(_ m: VoiceMetrics, coreColumns: Int) -> some View {
        VStack(spacing: m.compact ? 10 : 14) {
            topBar(m)
            sentenceBar(m)
            coreStrip(m, columns: coreColumns)
            tabBar(m, vertical: false)
                .frame(height: m.tabHeight + 16)
            page(m)
        }
    }

    /// Landscape phones: tabs down the left, core words down the right.
    private func shortLayout(_ m: VoiceMetrics) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                backButton(m)
                sentenceBar(m)
            }
            HStack(alignment: .top, spacing: 10) {
                tabBar(m, vertical: true)
                    .frame(width: 96)
                page(m)
                ScrollView {
                    coreStrip(m, columns: 2)
                }
                .scrollIndicators(.hidden)
                .frame(width: 196)
            }
        }
    }

    // MARK: Pieces

    private func topBar(_ m: VoiceMetrics) -> some View {
        ZStack {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: m.compact ? 22 : 32, weight: .bold))
                Text("My Voice")
                    .font(.rounded(m.compact ? 26 : 40, .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            .accessibilityAddTraits(.isHeader)
            HStack {
                backButton(m)
                Spacer()
            }
        }
    }

    private func backButton(_ m: VoiceMetrics) -> some View {
        Button {
            SoundEngine.shared.ui(.glass, midi: 72, gain: 0.22)
            onClose()
        } label: {
            Label(fromPlay ? "Back" : "Home", systemImage: fromPlay ? "chevron.left" : "house.fill")
                .font(.rounded(20, .bold))
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, m.compact ? 14 : 18)
                .frame(height: m.compact ? 46 : 54)
                .background(Capsule().fill(.ultraThinMaterial))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.4), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(VoiceTileStyle(still: still))
        .accessibilityLabel(fromPlay ? "Back to play" : "Home")
    }

    private func sentenceBar(_ m: VoiceMetrics) -> some View {
        VoiceSentenceBar(words: sentence, speaking: speaking, metrics: m, still: still,
                         onSpeak: { speakSentence() },
                         onUndo: { undo() },
                         onClear: { clearSentence() },
                         onSayWord: { w in sayChip(w) })
    }

    private func coreStrip(_ m: VoiceMetrics, columns: Int) -> some View {
        let spacing: CGFloat = m.compact ? 6 : 10
        let grid = Array(repeating: GridItem(.flexible(), spacing: spacing), count: max(columns, 1))
        return LazyVGrid(columns: grid, spacing: spacing) {
            ForEach(Phrase.coreWords) { w in
                VoiceTile(phrase: w, layout: .key, lit: litID == w.id, metrics: m, still: still) { tapWord(w) }
            }
        }
        .padding(m.compact ? 6 : 8)
        .background(RoundedRectangle(cornerRadius: m.compact ? 22 : 26, style: .continuous).fill(Color.white.opacity(0.2)))
        .overlay(RoundedRectangle(cornerRadius: m.compact ? 22 : 26, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
    }

    private func tabBar(_ m: VoiceMetrics, vertical: Bool) -> some View {
        VoiceTabBar(selected: category, vertical: vertical, metrics: m, still: still, onSelect: { c in select(c) })
    }

    private func page(_ m: VoiceMetrics) -> some View {
        VoiceCategoryPage(category: category,
                          quick: app.haven.talkPhrases,
                          mine: app.haven.myWords,
                          litID: litID,
                          metrics: m,
                          still: still,
                          onWord: { w in tapWord(w) },
                          onPhrase: { p in tapPhrase(p) })
            .id(category)
            .transition(.opacity)
    }

    private func overlay(_ s: VoiceShown) -> some View {
        MessageOverlay(phrase: s.phrase,
                       words: s.words,
                       extraTitle: s.offerBreak ? "Take a break" : nil,
                       extraSymbol: "moon.stars.fill",
                       onExtra: {
                           dismissOverlay()
                           app.go(.rest)
                       },
                       onClose: { dismissOverlay() })
    }

    // MARK: Actions

    private func tapWord(_ w: Phrase) {
        guard shown == nil, tapGuard.allow(w.id) else { return }
        light(w.id)
        SoundEngine.shared.ui(.kalimba, midi: w.chimeMidi, gain: 0.3)
        Haptics.tap()
        if sentence.count < VoiceBoardView.maxWords {
            if still {
                sentence.append(w)
            } else {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { sentence.append(w) }
            }
        }
        app.speak(w.text)
    }

    private func tapPhrase(_ p: Phrase) {
        guard shown == nil, tapGuard.allow(p.id, window: 0.9) else { return }
        light(p.id)
        SoundEngine.shared.ui(.bell, midi: p.chimeMidi, gain: 0.26)
        Haptics.tap()
        if let onPhrase {
            // In play, the play screen says it and shows it (and handles break, all done and too loud).
            tapGuard.lock(1.2)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { onPhrase(p) }
            return
        }
        app.speak(p.text)
        if p.id == "break" {
            tapGuard.lock(1.2)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.go(.rest) }
            return
        }
        let hard = p.id == "p.check.over" || p.id == "p.check.upset"
        present(VoiceShown(phrase: p, words: [], offerBreak: hard))
    }

    private func speakSentence() {
        guard shown == nil, !sentence.isEmpty, tapGuard.allow("speak", window: 0.9) else { return }
        let words = sentence
        let phrase = Phrase.sentence(words)
        VoiceSession.lastSentence = words
        SoundEngine.shared.ui(.kalimba, midi: 72, gain: 0.26)
        SoundEngine.shared.ui(.shimmer, midi: 84, gain: 0.14)
        Haptics.tap()
        pulseSpeaking(words.count)
        if let onPhrase {
            tapGuard.lock(1.2)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onPhrase(phrase) }
            return
        }
        app.speak(phrase.text)
        present(VoiceShown(phrase: phrase, words: words, offerBreak: false))
    }

    private func sayChip(_ w: Phrase) {
        guard shown == nil, tapGuard.allow("chip." + w.id, window: 0.5) else { return }
        SoundEngine.shared.ui(.kalimba, midi: w.chimeMidi, gain: 0.24)
        Haptics.tap()
        app.speak(w.text)
    }

    private func undo() {
        guard shown == nil, !sentence.isEmpty, tapGuard.allow("undo", window: 0.25) else { return }
        SoundEngine.shared.ui(.tok, midi: 64, gain: 0.32)
        Haptics.tap()
        if still {
            sentence.removeLast()
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { sentence.removeLast() }
        }
    }

    private func clearSentence() {
        guard shown == nil, !sentence.isEmpty, tapGuard.allow("clear", window: 0.5) else { return }
        SoundEngine.shared.ui(.pop, midi: 72, gain: 0.26)
        Haptics.tap()
        if still {
            sentence.removeAll()
        } else {
            withAnimation(.easeOut(duration: 0.25)) { sentence.removeAll() }
        }
    }

    private func select(_ c: VoiceCategory) {
        guard c != category, tapGuard.allow("tab." + c.rawValue, window: 0.3) else { return }
        SoundEngine.shared.ui(.glass, midi: c.midi, gain: 0.24)
        Haptics.tap()
        if still {
            category = c
        } else {
            withAnimation(.easeInOut(duration: 0.22)) { category = c }
        }
    }

    private func light(_ id: String) {
        litToken += 1
        let token = litToken
        litID = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            if litToken == token { litID = nil }
        }
    }

    private func pulseSpeaking(_ count: Int) {
        speakToken += 1
        let token = speakToken
        speaking = true
        let delay: Double = 0.6 + Double(count) * 0.35
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if speakToken == token { speaking = false }
        }
    }

    private func present(_ s: VoiceShown) {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { shown = s }
    }

    private func dismissOverlay() {
        withAnimation(.easeOut(duration: 0.3)) { shown = nil }
    }
}
