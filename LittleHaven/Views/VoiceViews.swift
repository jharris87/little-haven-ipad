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
                        .font(.system(size: Device.s(large ? 56 : 44, phone: large ? 44 : 34), weight: .bold))
                        .frame(height: Device.s(large ? 70 : 56, phone: large ? 54 : 42))
                    Text(phrase.text)
                        .font(.rounded(large ? 28 : 22, .heavy))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white)
                .padding(Device.s(16, phone: 10))
                .frame(maxWidth: .infinity, minHeight: Device.s(large ? 190 : 150, phone: large ? 150 : 112))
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
            VStack(spacing: Device.s(28, phone: 18)) {
                Image(systemName: phrase.symbol)
                    .font(.system(size: Device.s(120, phone: 76), weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: Device.s(230, phone: 150), height: Device.s(230, phone: 150))
                    .background(Circle().fill(LinearGradient(colors: [color, color.mix(with: .purple, by: 0.3)], startPoint: .top, endPoint: .bottom)))
                    .shadow(color: color.opacity(0.6), radius: 30)
                    .scaleEffect(shown ? 1 : 0.6)
                Text(phrase.text)
                    .font(.rounded(72, .heavy))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                Button(action: onClose) {
                    Label("OK", systemImage: "checkmark")
                        .font(.rounded(26, .heavy))
                        .padding(.horizontal, 30)
                }
                .buttonStyle(JellyButtonStyle(colors: [Palette.mint, Color(hex: 0x1FA67A)]))
            }
            .padding(Device.s(40, phone: 20))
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
            VStack(spacing: Device.s(20, phone: 12)) {
                HStack {
                    Button(action: onClose) {
                        Label(fromPlay ? "Back" : "Home", systemImage: fromPlay ? "chevron.left" : "house.fill")
                            .font(.rounded(20, .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, Device.s(18, phone: 14)).frame(height: Device.s(54, phone: 46))
                            .background(Capsule().fill(.ultraThinMaterial))
                    }
                    Spacer()
                    Text("My Voice")
                        .font(.rounded(44, .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .shadow(radius: 6)
                    Spacer()
                    Color.clear.frame(width: Device.s(120, phone: 90), height: 10)
                }
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: Device.s(18, phone: 12)) {
                        ForEach(app.haven.allPhrases) { p in
                            PhraseCard(phrase: p, large: app.haven.settings.largeCards) { tap(p) }
                        }
                    }
                    .padding(6)
                }
                .scrollIndicators(.hidden)
            }
            .padding(Device.s(28, phone: 14))

            if let p = shown {
                MessageOverlay(phrase: p) { withAnimation { shown = nil } }
                    .transition(.opacity)
            }
        }
    }

    private var gridColumns: [GridItem] {
        let large = app.haven.settings.largeCards
        let minimum = Device.s(large ? 240 : 190, phone: large ? 170 : 120)
        return [GridItem(.adaptive(minimum: minimum), spacing: Device.s(18, phone: 12))]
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
