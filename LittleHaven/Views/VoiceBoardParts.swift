import SwiftUI

// MARK: - Shared state and guards

/// Keeps the sentence being built while the board is closed and reopened
/// (in play the board closes after speaking), and the last spoken sentence so
/// the message overlay can show its words.
enum VoiceSession {
    static var draft: [Phrase] = []
    static var lastSentence: [Phrase] = []
}

/// Stops accidental double triggers: the same tile within `window`, any two taps
/// closer than a tenth of a second, and anything while locked.
final class VoiceTapGuard {
    private var last: [String: TimeInterval] = [:]
    private var lastAny: TimeInterval = 0
    private var lockedUntil: TimeInterval = 0

    func allow(_ id: String, window: TimeInterval = 0.4) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if now < lockedUntil { return false }
        if now - lastAny < 0.1 { return false }
        if let t = last[id], now - t < window { return false }
        last[id] = now
        lastAny = now
        return true
    }

    func lock(_ seconds: TimeInterval) {
        lockedUntil = ProcessInfo.processInfo.systemUptime + seconds
    }
}

/// A bouncy press. With reduce motion it only brightens.
struct VoiceTileStyle: ButtonStyle {
    var still = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let squash: CGFloat = (pressed && !still) ? 0.92 : 1
        let light: Double = pressed ? 0.08 : 0
        let spring: Animation? = still ? nil : Animation.spring(response: 0.26, dampingFraction: 0.5)
        return configuration.label
            .scaleEffect(squash)
            .brightness(light)
            .animation(spring, value: pressed)
    }
}

/// Sizes shared by the board's pieces.
struct VoiceMetrics {
    var compact: Bool      // phone-sized width
    var large: Bool        // caregiver "large cards"

    var gap: CGFloat { compact ? 10 : 16 }
    var barHeight: CGFloat { compact ? 60 : 80 }
    var keyHeight: CGFloat { compact ? 58 : 76 }
    var tabHeight: CGFloat { compact ? 52 : 62 }

    var wordMinWidth: CGFloat { compact ? (large ? 128 : 96) : (large ? 196 : 152) }
    var wordHeight: CGFloat { compact ? (large ? 132 : 108) : (large ? 180 : 146) }
    var wordSymbol: CGFloat { compact ? (large ? 40 : 32) : (large ? 56 : 44) }
    var wordLabel: CGFloat { compact ? (large ? 18 : 16) : (large ? 28 : 23) }

    var phraseMinWidth: CGFloat { compact ? (large ? 230 : 160) : (large ? 320 : 250) }
    var phraseHeight: CGFloat { compact ? (large ? 96 : 78) : (large ? 128 : 104) }
}

// MARK: - Tile

enum VoiceTileLayout { case tall, wide, key }

/// One big, vivid word or phrase tile.
struct VoiceTile: View {
    let phrase: Phrase
    var layout: VoiceTileLayout = .tall
    var lit = false
    var metrics: VoiceMetrics
    var still = false
    let action: () -> Void

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: layout == .key ? 18 : (metrics.compact ? 22 : 28), style: .continuous)
    }

    private var textColor: Color { phrase.prefersDarkText ? Palette.ink : .white }

    var body: some View {
        Button(action: action) { face }
            .buttonStyle(VoiceTileStyle(still: still))
            .accessibilityLabel(phrase.text)
            .accessibilityHint(phrase.isWord ? "Says it and adds it to your sentence" : "Says it now")
    }

    private var face: some View {
        let isKey = layout == .key
        let hPad: CGFloat = isKey ? 4 : (metrics.compact ? 8 : 12)
        let vPad: CGFloat = isKey ? 4 : 8
        let rim: Double = lit ? 1 : 0.55
        let rimWidth: CGFloat = lit ? 4 : 1.5
        let glow: Double = lit ? 0.95 : 0.4
        let glowRadius: CGFloat = lit ? 20 : 8
        let drop: CGFloat = lit ? 0 : 4
        let grow: CGFloat = (lit && !still) ? 1.05 : 1
        let fill = LinearGradient(colors: phrase.tintColors, startPoint: .topLeading, endPoint: .bottomTrailing)
        let shine = LinearGradient(colors: [Color.white.opacity(0.4), Color.clear], startPoint: .top, endPoint: .center)
        let bounce: Animation? = still ? nil : Animation.spring(response: 0.32, dampingFraction: 0.5)
        return content
            .foregroundStyle(textColor)
            .padding(.horizontal, hPad)
            .padding(.vertical, vPad)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background(shape.fill(fill))
            .overlay(shape.fill(shine).allowsHitTesting(false))
            .overlay(shape.strokeBorder(Color.white.opacity(rim), lineWidth: rimWidth))
            .overlay(alignment: .topTrailing) { badge }
            .shadow(color: phrase.tint.opacity(glow), radius: glowRadius, y: drop)
            .scaleEffect(grow)
            .animation(bounce, value: lit)
            .contentShape(shape)
    }

    private var height: CGFloat {
        switch layout {
        case .tall: return metrics.wordHeight
        case .wide: return metrics.phraseHeight
        case .key: return metrics.keyHeight
        }
    }

    @ViewBuilder private var content: some View {
        switch layout {
        case .tall:
            VStack(spacing: metrics.compact ? 4 : 8) {
                VoiceSymbol(phrase: phrase, size: metrics.wordSymbol)
                    .frame(height: metrics.wordSymbol * 1.3)
                label(metrics.wordLabel, lines: 2)
            }
        case .wide:
            HStack(spacing: metrics.compact ? 10 : 14) {
                VoiceSymbol(phrase: phrase, size: metrics.wordSymbol * 0.9)
                    .frame(width: metrics.wordSymbol * 1.35, height: metrics.wordSymbol * 1.35)
                label(metrics.wordLabel, lines: 2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .key:
            VStack(spacing: 2) {
                VoiceSymbol(phrase: phrase, size: metrics.compact ? 20 : 26)
                    .frame(height: metrics.compact ? 24 : 32)
                label(metrics.compact ? 15 : 18, lines: 1)
            }
        }
    }

    private func label(_ size: CGFloat, lines: Int) -> some View {
        Text(phrase.text)
            .font(.rounded(size, .heavy))
            .multilineTextAlignment(.center)
            .lineLimit(lines)
            .minimumScaleFactor(0.5)
    }

    @ViewBuilder private var badge: some View {
        if !phrase.isWord && layout != .key {
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: metrics.compact ? 10 : 13, weight: .heavy))
                .foregroundStyle(textColor)
                .padding(metrics.compact ? 5 : 7)
                .background(Circle().fill(Color.white.opacity(0.28)))
                .padding(metrics.compact ? 6 : 9)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Sentence strip

struct VoiceSentenceBar: View {
    let words: [Phrase]
    var speaking: Bool
    var metrics: VoiceMetrics
    var still: Bool
    let onSpeak: () -> Void
    let onUndo: () -> Void
    let onClear: () -> Void
    let onSayWord: (Phrase) -> Void

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: metrics.compact ? 20 : 26, style: .continuous) }

    var body: some View {
        HStack(spacing: metrics.compact ? 8 : 12) {
            strip
            speakButton
        }
        .frame(height: metrics.barHeight)
    }

    private var strip: some View {
        let glowColor: Color = speaking ? Palette.gold : Color.black
        let glow: Double = speaking ? 0.8 : 0.15
        let glowRadius: CGFloat = speaking ? 18 : 8
        let drop: CGFloat = speaking ? 0 : 4
        let rim: CGFloat = speaking ? 4 : 0
        let ease: Animation? = still ? nil : Animation.easeInOut(duration: 0.3)
        return HStack(spacing: metrics.compact ? 4 : 8) {
            chips
            controlButton("arrow.uturn.backward", label: "Undo", action: onUndo)
            controlButton("xmark", label: "Clear", action: onClear)
        }
        .padding(.leading, metrics.compact ? 8 : 12)
        .padding(.trailing, metrics.compact ? 4 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Color.white.opacity(0.93)))
        .overlay(shape.strokeBorder(Palette.gold, lineWidth: rim))
        .shadow(color: glowColor.opacity(glow), radius: glowRadius, y: drop)
        .animation(ease, value: speaking)
    }

    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: metrics.compact ? 5 : 8) {
                    if words.isEmpty {
                        Text("Tap words to build a sentence")
                            .font(.rounded(metrics.compact ? 15 : 20, .bold))
                            .foregroundStyle(Palette.ink.opacity(0.45))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    ForEach(words.indices, id: \.self) { i in
                        chip(words[i]).id(i)
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .onChange(of: words.count) { _, n in
                guard n > 0 else { return }
                if still {
                    proxy.scrollTo(n - 1, anchor: .trailing)
                } else {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(n - 1, anchor: .trailing) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(words.isEmpty ? "Sentence is empty" : "Sentence: \(Phrase.sentenceText(words))")
    }

    private var chipTransition: AnyTransition {
        still ? AnyTransition.opacity : AnyTransition.scale(scale: 0.6).combined(with: AnyTransition.opacity)
    }

    private func chip(_ w: Phrase) -> some View {
        Button { onSayWord(w) } label: {
            HStack(spacing: 5) {
                VoiceSymbol(phrase: w, size: metrics.compact ? 15 : 20)
                Text(w.text)
                    .font(.rounded(metrics.compact ? 16 : 22, .heavy))
                    .lineLimit(1)
            }
            .foregroundStyle(w.prefersDarkText ? Palette.ink : Color.white)
            .padding(.horizontal, metrics.compact ? 9 : 13)
            .frame(height: metrics.barHeight - (metrics.compact ? 18 : 24))
            .background(Capsule().fill(LinearGradient(colors: w.tintColors, startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(VoiceTileStyle(still: still))
        .transition(chipTransition)
        .accessibilityLabel("Say \(w.text)")
    }

    private func controlButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        let size: CGFloat = metrics.compact ? 42 : 54
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .heavy))
                .foregroundStyle(Palette.ink.opacity(words.isEmpty ? 0.25 : 0.75))
                .frame(width: size, height: size)
                .background(Circle().fill(Palette.ink.opacity(0.07)))
                .contentShape(Circle())
        }
        .buttonStyle(VoiceTileStyle(still: still))
        .disabled(words.isEmpty)
        .accessibilityLabel(label)
    }

    private var speakButton: some View {
        Button(action: onSpeak) {
            Group {
                if metrics.compact {
                    VStack(spacing: 2) {
                        Image(systemName: "speaker.wave.3.fill").font(.system(size: 22, weight: .heavy))
                        Text("Speak").font(.system(size: 13, weight: .heavy, design: .rounded))
                    }
                } else {
                    HStack(spacing: 10) {
                        Image(systemName: "speaker.wave.3.fill").font(.system(size: 28, weight: .heavy))
                        Text("Speak").font(.rounded(26, .heavy))
                    }
                }
            }
            .foregroundStyle(.white)
            .frame(width: metrics.compact ? 74 : 170)
            .frame(maxHeight: .infinity)
            .background(shape.fill(LinearGradient(colors: [Color(hex: 0x3EE6B5), Color(hex: 0x14A37F)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: .center)))
            .overlay(shape.strokeBorder(Color.white.opacity(0.7), lineWidth: 2))
            .shadow(color: Color(hex: 0x3EE6B5).opacity(words.isEmpty ? 0.2 : 0.7), radius: 12, y: 4)
            .opacity(words.isEmpty ? 0.55 : 1)
        }
        .buttonStyle(VoiceTileStyle(still: still))
        .disabled(words.isEmpty)
        .accessibilityLabel("Speak the sentence")
    }
}

// MARK: - Category tabs

struct VoiceTabBar: View {
    let selected: VoiceCategory
    var vertical: Bool
    var metrics: VoiceMetrics
    var still: Bool
    let onSelect: (VoiceCategory) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(vertical ? .vertical : .horizontal) {
                stack.padding(6)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selected) { _, c in
                if still {
                    proxy.scrollTo(c.id, anchor: .center)
                } else {
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(c.id, anchor: .center) }
                }
            }
        }
    }

    @ViewBuilder private var stack: some View {
        if vertical {
            VStack(spacing: 8) { tabs }
        } else {
            HStack(spacing: metrics.compact ? 8 : 12) { tabs }
        }
    }

    private var tabs: some View {
        ForEach(VoiceCategory.allCases) { c in
            tab(c).id(c.id)
        }
    }

    private func tab(_ c: VoiceCategory) -> some View {
        let on = c == selected
        let shape = RoundedRectangle(cornerRadius: metrics.compact ? 18 : 22, style: .continuous)
        let width: CGFloat? = vertical ? 84 : nil
        let height: CGFloat = vertical ? 62 : metrics.tabHeight
        let inset: CGFloat = vertical ? 4 : (metrics.compact ? 12 : 18)
        let ink: Color = c.prefersDarkText ? Palette.ink : Color.white
        let fill = LinearGradient(colors: c.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        let shine = LinearGradient(colors: [Color.white.opacity(0.35), Color.clear], startPoint: .top, endPoint: .center)
        let rim: Double = on ? 1 : 0.4
        let rimWidth: CGFloat = on ? 3.5 : 1
        let glow: Double = on ? 0.85 : 0.25
        let glowRadius: CGFloat = on ? 14 : 4
        let drop: CGFloat = on ? 0 : 3
        let fade: Double = on ? 1 : 0.72
        let grow: CGFloat = (on && !still) ? 1.06 : 1
        let spring: Animation? = still ? nil : Animation.spring(response: 0.3, dampingFraction: 0.6)
        return Button { onSelect(c) } label: {
            tabLabel(c)
                .foregroundStyle(ink)
                .padding(.horizontal, inset)
                .frame(width: width, height: height)
                .background(shape.fill(fill))
                .overlay(shape.fill(shine))
                .overlay(shape.strokeBorder(Color.white.opacity(rim), lineWidth: rimWidth))
                .shadow(color: c.tint.opacity(glow), radius: glowRadius, y: drop)
                .opacity(fade)
                .scaleEffect(grow)
                .animation(spring, value: on)
        }
        .buttonStyle(VoiceTileStyle(still: still))
        .accessibilityLabel(c.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func tabLabel(_ c: VoiceCategory) -> some View {
        if vertical {
            VStack(spacing: 3) {
                Image(systemName: c.symbol).font(.system(size: 20, weight: .bold))
                Text(c.title).font(.system(size: 12, weight: .heavy, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: c.symbol).font(.system(size: metrics.compact ? 18 : 22, weight: .bold))
                Text(c.title).font(.rounded(metrics.compact ? 16 : 20, .heavy))
                    .lineLimit(1).fixedSize()
            }
        }
    }
}

// MARK: - Feelings check-in

/// A gentle five-step "How do I feel?" scale, from great to too much.
struct VoiceCheckIn: View {
    var litID: String?
    var metrics: VoiceMetrics
    var still: Bool
    let onTap: (Phrase) -> Void

    var body: some View {
        VStack(spacing: metrics.compact ? 8 : 12) {
            Text("How do I feel right now?")
                .font(.rounded(metrics.compact ? 17 : 24, .heavy))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: metrics.compact ? 6 : 14) {
                ForEach(Phrase.checkIn) { p in
                    step(p)
                }
            }
        }
        .padding(metrics.compact ? 12 : 18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: metrics.compact ? 24 : 32, style: .continuous)
                .fill(Color.white.opacity(0.9))
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.compact ? 24 : 32, style: .continuous)
                .strokeBorder(LinearGradient(colors: Phrase.checkIn.map(\.tint), startPoint: .leading, endPoint: .trailing),
                              lineWidth: 3)
        )
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private func step(_ p: Phrase) -> some View {
        let lit = litID == p.id
        let face: CGFloat = metrics.compact ? 44 : (metrics.large ? 84 : 70)
        let ring: CGFloat = lit ? 4 : 2
        let glow: Double = lit ? 0.9 : 0.4
        let glowRadius: CGFloat = lit ? 16 : 6
        let grow: CGFloat = (lit && !still) ? 1.08 : 1
        let spring: Animation? = still ? nil : Animation.spring(response: 0.32, dampingFraction: 0.5)
        let fill = LinearGradient(colors: p.tintColors, startPoint: .top, endPoint: .bottom)
        return Button { onTap(p) } label: {
            VStack(spacing: metrics.compact ? 4 : 8) {
                VoiceSymbol(phrase: p, size: face / 1.25)
                    .padding(metrics.compact ? 6 : 10)
                    .background(Circle().fill(fill))
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: ring))
                    .shadow(color: p.tint.opacity(glow), radius: glowRadius)
                Text(Phrase.checkInLabel(p))
                    .font(.rounded(metrics.compact ? 13 : 18, .heavy))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity)
            .scaleEffect(grow)
            .animation(spring, value: lit)
            .contentShape(Rectangle())
        }
        .buttonStyle(VoiceTileStyle(still: still))
        .accessibilityLabel(p.text)
    }
}

// MARK: - A category's page

struct VoiceCategoryPage: View {
    let category: VoiceCategory
    var quick: [Phrase]          // one-tap phrases for Talk (core set, favorites first)
    var mine: [Phrase]           // caregiver phrases
    var litID: String?
    var metrics: VoiceMetrics
    var still: Bool
    let onWord: (Phrase) -> Void
    let onPhrase: (Phrase) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.gap) {
                header(category.hint)
                sections
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private var sections: some View {
        switch category {
        case .talk:
            phraseGrid(quick)
            header("I need…")
            phraseGrid(Phrase.needPhrases)
        case .feelings:
            VoiceCheckIn(litID: litID, metrics: metrics, still: still, onTap: onPhrase)
            header("Feeling words")
            wordGrid(category.words)
        case .mine:
            if mine.isEmpty {
                VoiceMineEmpty(metrics: metrics)
            } else {
                phraseGrid(mine)
            }
        default:
            wordGrid(category.words)
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.rounded(metrics.compact ? 18 : 24, .heavy))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.leading, 4)
    }

    private func wordGrid(_ words: [Phrase]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: metrics.wordMinWidth), spacing: metrics.gap)], spacing: metrics.gap) {
            ForEach(words) { w in
                VoiceTile(phrase: w, layout: .tall, lit: litID == w.id, metrics: metrics, still: still) { onWord(w) }
            }
        }
    }

    private func phraseGrid(_ phrases: [Phrase]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: metrics.phraseMinWidth), spacing: metrics.gap)], spacing: metrics.gap) {
            ForEach(phrases) { p in
                VoiceTile(phrase: p, layout: .wide, lit: litID == p.id, metrics: metrics, still: still) { onPhrase(p) }
            }
        }
    }
}

/// Shown in My words before a grown-up has added any.
struct VoiceMineEmpty: View {
    var metrics: VoiceMetrics

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "star.bubble.fill")
                .font(.system(size: metrics.compact ? 40 : 56, weight: .bold))
                .foregroundStyle(LinearGradient(colors: VoiceCategory.mine.colors, startPoint: .top, endPoint: .bottom))
            Text("Your own words will live here")
                .font(.rounded(metrics.compact ? 18 : 26, .heavy))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text("A grown-up can add them in Caregiver settings, under My Voice.")
                .font(.rounded(metrics.compact ? 14 : 18, .semibold))
                .foregroundStyle(Palette.ink.opacity(0.65))
                .multilineTextAlignment(.center)
        }
        .padding(metrics.compact ? 20 : 32)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.white.opacity(0.9)))
    }
}
