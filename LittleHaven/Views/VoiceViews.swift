import SwiftUI

struct PhraseCard: View {
    let phrase: Phrase
    var compact = false
    var large = false
    let action: () -> Void

    private var color: Color { Palette.rainbow[phrase.colorIndex % Palette.rainbow.count] }

    var body: some View {
        Button(action: action) {
            if compact {
                HStack(spacing: 8) {
                    Image(systemName: phrase.symbol)
                        .font(.system(size: 22, weight: .bold))
                    Text(phrase.text)
                        .font(.rounded(17, .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(minWidth: 110, minHeight: 60)
                .background(cardShape.fill(gradient))
                .overlay(cardShape.strokeBorder(.white.opacity(0.6), lineWidth: 1.5))
                .shadow(color: color.opacity(0.5), radius: 8, y: 4)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: phrase.symbol)
                        .font(.system(size: large ? 56 : 44, weight: .bold))
                        .frame(height: large ? 70 : 56)
                    Text(phrase.text)
                        .font(.rounded(large ? 28 : 22, .heavy))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white)
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: large ? 190 : 150)
                .background(cardShape.fill(gradient))
                .overlay(cardShape.fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center)))
                .overlay(cardShape.strokeBorder(.white.opacity(0.6), lineWidth: 2))
                .shadow(color: color.opacity(0.5), radius: 12, y: 6)
            }
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel("Say \(phrase.text)")
    }

    private var cardShape: RoundedRectangle { RoundedRectangle(cornerRadius: compact ? 20 : 30, style: .continuous) }

    private var gradient: LinearGradient {
        LinearGradient(colors: [color, color.mix(with: .black, by: 0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Big, calm display of a chosen phrase.
struct MessageOverlay: View {
    let phrase: Phrase
    let onClose: () -> Void
    @State private var shown = false

    private var color: Color { Palette.rainbow[phrase.colorIndex % Palette.rainbow.count] }

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 28) {
                Image(systemName: phrase.symbol)
                    .font(.system(size: 120, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 230, height: 230)
                    .background(Circle().fill(LinearGradient(colors: [color, color.mix(with: .purple, by: 0.3)], startPoint: .top, endPoint: .bottom)))
                    .shadow(color: color.opacity(0.6), radius: 30)
                    .scaleEffect(shown ? 1 : 0.6)
                Text(phrase.text)
                    .font(.rounded(72, .heavy))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                Button(action: onClose) {
                    Label("OK", systemImage: "checkmark")
                        .font(.rounded(26, .heavy))
                        .padding(.horizontal, 30)
                }
                .buttonStyle(JellyButtonStyle(colors: [Palette.mint, Color(hex: 0x1FA67A)]))
            }
            .padding(40)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) { shown = true }
        }
    }
}

/// The full My Voice board.
struct VoiceBoardView: View {
    @Environment(AppModel.self) private var app
    var fromPlay: Bool
    var onClose: () -> Void
    var onPhrase: ((Phrase) -> Void)? = nil
    @State private var shown: Phrase? = nil

    var body: some View {
        ZStack {
            AuroraBackground(colors: [Color(hex: 0xFF7AC6), Color(hex: 0xB45CFF), Color(hex: 0x6C63FF), Color(hex: 0xFFB36B)],
                             still: app.reduceMotion)
            VStack(spacing: 20) {
                HStack {
                    Button(action: onClose) {
                        Label(fromPlay ? "Back" : "Home", systemImage: fromPlay ? "chevron.left" : "house.fill")
                            .font(.rounded(20, .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18).frame(height: 54)
                            .background(Capsule().fill(.ultraThinMaterial))
                    }
                    Spacer()
                    Text("My Voice")
                        .font(.rounded(44, .heavy))
                        .foregroundStyle(.white)
                        .shadow(radius: 6)
                    Spacer()
                    Color.clear.frame(width: 120, height: 10)
                }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: app.haven.settings.largeCards ? 240 : 190), spacing: 18)], spacing: 18) {
                        ForEach(app.haven.allPhrases) { p in
                            PhraseCard(phrase: p, large: app.haven.settings.largeCards) { tap(p) }
                        }
                    }
                    .padding(6)
                }
                .scrollIndicators(.hidden)
            }
            .padding(28)

            if let p = shown {
                MessageOverlay(phrase: p) { withAnimation { shown = nil } }
                    .transition(.opacity)
            }
        }
    }

    private func tap(_ p: Phrase) {
        if let onPhrase {
            onPhrase(p)
            return
        }
        if app.haven.settings.speech { Speaker.shared.say(p.text) }
        switch p.id {
        case "break": app.go(.rest)
        default: withAnimation(.spring) { shown = p }
        }
    }
}
