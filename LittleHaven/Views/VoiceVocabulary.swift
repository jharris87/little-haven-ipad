import SwiftUI

// MARK: - My Voice vocabulary
//
// Words are grouped into colorful categories. Colors loosely follow the
// Fitzgerald key used by many AAC systems: people are yellow, actions are green,
// describing and feeling words are blue, things and needs are orange, social
// words are pink and "no / stop" words are red. Every word keeps the same place
// in its category every time, which helps motor planning.
//
// Id scheme:
//   "v.<category>.<word>"  a word. Tapping it adds it to the sentence strip and says it.
//   "v.core.<word>"        a word on the always-visible core strip.
//   "p.<category>.<word>"  a one-tap phrase. Tapping it says it straight away.
//   "p.check.<level>"      a feelings check-in phrase (one-tap).
// Phrase.coreSet ids ("stop", "help", ...) and caregiver phrases ("custom-...")
// are one-tap phrases too.

enum VoiceCategory: String, CaseIterable, Identifiable {
    case talk, feelings, needs, sensory, people, places, activities, social, mine

    var id: String { rawValue }

    var title: String {
        switch self {
        case .talk: return "Talk"
        case .feelings: return "Feelings"
        case .needs: return "Needs"
        case .sensory: return "Sensory"
        case .people: return "People"
        case .places: return "Places"
        case .activities: return "Do"
        case .social: return "Social"
        case .mine: return "My words"
        }
    }

    var symbol: String {
        switch self {
        case .talk: return "bubble.left.and.bubble.right.fill"
        case .feelings: return "face.smiling.inverse"
        case .needs: return "cup.and.saucer.fill"
        case .sensory: return "ear.fill"
        case .people: return "person.2.fill"
        case .places: return "house.fill"
        case .activities: return "gamecontroller.fill"
        case .social: return "hand.wave.fill"
        case .mine: return "star.fill"
        }
    }

    /// Two-stop gradient for tiles and tabs in this category.
    var colors: [Color] {
        switch self {
        case .talk: return [Color(hex: 0xFF5C9A), Color(hex: 0xB45CFF)]
        case .feelings: return [Color(hex: 0x4FB2FF), Color(hex: 0x4B5BEF)]
        case .needs: return [Color(hex: 0xFFA53D), Color(hex: 0xFF6A2B)]
        case .sensory: return [Color(hex: 0xC07CFF), Color(hex: 0x7B45F0)]
        case .people: return [Color(hex: 0xFFE15C), Color(hex: 0xFFB01F)]
        case .places: return [Color(hex: 0x2FE0C8), Color(hex: 0x0E9AA8)]
        case .activities: return [Color(hex: 0x6EE77F), Color(hex: 0x1FAE6E)]
        case .social: return [Color(hex: 0xFF8AD0), Color(hex: 0xE0409A)]
        case .mine: return [Color(hex: 0x8FA2FF), Color(hex: 0xE05BFF)]
        }
    }

    var tint: Color { colors[0] }

    /// Yellow tiles read better with dark text.
    var prefersDarkText: Bool { self == .people }

    /// One short line shown above the tiles.
    var hint: String {
        switch self {
        case .talk: return "Tap to say it now"
        case .feelings: return "Tell how I feel"
        case .needs: return "What do I need?"
        case .sensory: return "How does my body feel?"
        case .people: return "Who?"
        case .places: return "Where?"
        case .activities: return "What do I want to do?"
        case .social: return "Talk with others"
        case .mine: return "Words a grown-up made for me"
        }
    }

    /// Words shown in this category's grid (Talk and My words are built from phrases instead).
    var words: [Phrase] {
        switch self {
        case .talk, .mine: return []
        case .feelings: return Phrase.feelingWords
        case .needs: return Phrase.needWords
        case .sensory: return Phrase.sensoryWords
        case .people: return Phrase.peopleWords
        case .places: return Phrase.placeWords
        case .activities: return Phrase.activityWords
        case .social: return Phrase.socialWords
        }
    }

    /// The tab's own soft chime.
    var midi: Int {
        let i = VoiceCategory.allCases.firstIndex(of: self) ?? 0
        return Music.pentatonicStep(i, base: 72)
    }
}

/// Faces drawn by `VoiceFaceView`. A phrase shows one when its symbol is "mood:<rawValue>".
enum VoiceMood: String, CaseIterable {
    case happy, excited, calm, silly, okay, sad, worried, scared, angry, frustrated, tired, overwhelmed, sick, loved

    var symbol: String { "mood:" + rawValue }
}

extension Phrase {
    private static func w(_ cat: String, _ key: String, _ text: String, _ symbol: String) -> Phrase {
        Phrase(id: "v.\(cat).\(key)", text: text, symbol: symbol, colorIndex: 0, core: false)
    }

    private static func p(_ cat: String, _ key: String, _ text: String, _ symbol: String, _ color: Int = 0) -> Phrase {
        Phrase(id: "p.\(cat).\(key)", text: text, symbol: symbol, colorIndex: color, core: false)
    }

    /// The always-visible core strip. These never move.
    static let coreWords: [Phrase] = [
        Phrase(id: "v.core.i", text: "I", symbol: "person.fill", colorIndex: 2, core: true),
        Phrase(id: "v.core.want", text: "want", symbol: "hand.point.right.fill", colorIndex: 1, core: true),
        Phrase(id: "v.core.more", text: "more", symbol: "plus.circle.fill", colorIndex: 5, core: true),
        Phrase(id: "v.core.help", text: "help", symbol: "hands.and.sparkles.fill", colorIndex: 6, core: true),
        Phrase(id: "v.core.yes", text: "yes", symbol: "hand.thumbsup.fill", colorIndex: 3, core: true),
        Phrase(id: "v.core.no", text: "no", symbol: "xmark.circle.fill", colorIndex: 0, core: true),
        Phrase(id: "v.core.stop", text: "stop", symbol: "hand.raised.fill", colorIndex: 7, core: true),
        Phrase(id: "v.core.done", text: "all done", symbol: "checkmark.circle.fill", colorIndex: 4, core: true),
    ]

    /// "I need…" quick panel on the Talk tab (one-tap).
    static let needPhrases: [Phrase] = [
        p("needs", "toilet", "I need the toilet", "toilet.fill"),
        p("needs", "drink", "I'm thirsty", "drop.fill"),
        p("needs", "hungry", "I'm hungry", "fork.knife"),
        p("needs", "hug", "I need a hug", "heart.circle.fill"),
        p("sensory", "quiet", "I need quiet", "speaker.slash.fill"),
        p("sensory", "move", "I need to move", "figure.run"),
        p("sensory", "squeeze", "I need a squeeze", "hands.clap.fill"),
        p("needs", "hurt", "Something hurts", "bandage.fill"),
    ]

    /// The gentle "How do I feel?" scale, from good to hard (one-tap).
    static let checkIn: [Phrase] = [
        Phrase(id: "p.check.great", text: "I feel great", symbol: VoiceMood.happy.symbol, colorIndex: 3, core: false),
        Phrase(id: "p.check.okay", text: "I feel okay", symbol: VoiceMood.okay.symbol, colorIndex: 4, core: false),
        Phrase(id: "p.check.unsure", text: "I feel a bit worried", symbol: VoiceMood.worried.symbol, colorIndex: 2, core: false),
        Phrase(id: "p.check.upset", text: "I feel upset", symbol: VoiceMood.sad.symbol, colorIndex: 1, core: false),
        Phrase(id: "p.check.over", text: "I feel overwhelmed", symbol: VoiceMood.overwhelmed.symbol, colorIndex: 0, core: false),
    ]

    /// Short labels under the check-in faces.
    static func checkInLabel(_ p: Phrase) -> String {
        switch p.id {
        case "p.check.great": return "Great"
        case "p.check.okay": return "Okay"
        case "p.check.unsure": return "Not sure"
        case "p.check.upset": return "Upset"
        default: return "Too much"
        }
    }

    static let feelingWords: [Phrase] = [
        w("feelings", "feel", "feel", "heart.fill"),
        w("feelings", "happy", "happy", VoiceMood.happy.symbol),
        w("feelings", "excited", "excited", VoiceMood.excited.symbol),
        w("feelings", "calm", "calm", VoiceMood.calm.symbol),
        w("feelings", "silly", "silly", VoiceMood.silly.symbol),
        w("feelings", "loved", "loved", VoiceMood.loved.symbol),
        w("feelings", "okay", "okay", VoiceMood.okay.symbol),
        w("feelings", "sad", "sad", VoiceMood.sad.symbol),
        w("feelings", "worried", "worried", VoiceMood.worried.symbol),
        w("feelings", "scared", "scared", VoiceMood.scared.symbol),
        w("feelings", "angry", "angry", VoiceMood.angry.symbol),
        w("feelings", "frustrated", "frustrated", VoiceMood.frustrated.symbol),
        w("feelings", "tired", "tired", VoiceMood.tired.symbol),
        w("feelings", "overwhelmed", "overwhelmed", VoiceMood.overwhelmed.symbol),
        w("feelings", "sick", "sick", VoiceMood.sick.symbol),
    ]

    static let needWords: [Phrase] = [
        w("needs", "need", "need", "exclamationmark.bubble.fill"),
        w("needs", "water", "water", "drop.fill"),
        w("needs", "food", "food", "fork.knife"),
        w("needs", "snack", "snack", "carrot.fill"),
        w("needs", "drink", "drink", "cup.and.saucer.fill"),
        w("needs", "toilet", "toilet", "toilet.fill"),
        w("needs", "help", "help", "hands.and.sparkles.fill"),
        w("needs", "break", "a break", "moon.zzz.fill"),
        w("needs", "hug", "a hug", "heart.circle.fill"),
        w("needs", "sleep", "sleep", "bed.double.fill"),
        w("needs", "medicine", "medicine", "pills.fill"),
        w("needs", "hurt", "hurt", "bandage.fill"),
        w("needs", "toy", "my toy", "teddybear.fill"),
        w("needs", "clothes", "clothes", "tshirt.fill"),
    ]

    static let sensoryWords: [Phrase] = [
        w("sensory", "loud", "too loud", "ear.trianglebadge.exclamationmark"),
        w("sensory", "bright", "too bright", "sun.max.fill"),
        w("sensory", "quiet", "quiet", "speaker.slash.fill"),
        w("sensory", "headphones", "headphones", "headphones"),
        w("sensory", "squeeze", "squeeze", "hands.clap.fill"),
        w("sensory", "move", "move", "figure.run"),
        w("sensory", "rock", "rock", "arrow.left.and.right"),
        w("sensory", "spin", "spin", "arrow.triangle.2.circlepath"),
        w("sensory", "fidget", "fidget", "circle.hexagongrid.fill"),
        w("sensory", "dark", "lights off", "lightbulb.slash.fill"),
        w("sensory", "hot", "too hot", "thermometer.sun.fill"),
        w("sensory", "cold", "too cold", "snowflake"),
        w("sensory", "busy", "too busy", "person.3.fill"),
        w("sensory", "soft", "something soft", "cloud.fill"),
    ]

    static let peopleWords: [Phrase] = [
        w("people", "you", "you", "figure.wave"),
        w("people", "mom", "Mom", "figure.and.child.holdinghands"),
        w("people", "dad", "Dad", "figure.2.and.child.holdinghands"),
        w("people", "family", "family", "person.3.fill"),
        w("people", "friend", "friend", "person.2.fill"),
        w("people", "teacher", "teacher", "graduationcap.fill"),
        w("people", "doctor", "doctor", "stethoscope"),
        w("people", "grownup", "a grown-up", "person.fill"),
        w("people", "dog", "dog", "dog.fill"),
        w("people", "cat", "cat", "cat.fill"),
    ]

    static let placeWords: [Phrase] = [
        w("places", "go", "go", "figure.walk"),
        w("places", "home", "home", "house.fill"),
        w("places", "school", "school", "backpack.fill"),
        w("places", "outside", "outside", "sun.max.fill"),
        w("places", "park", "park", "tree.fill"),
        w("places", "car", "car", "car.fill"),
        w("places", "bathroom", "bathroom", "shower.fill"),
        w("places", "bed", "bed", "bed.double.fill"),
        w("places", "shop", "shop", "cart.fill"),
        w("places", "pool", "pool", "figure.pool.swim"),
        w("places", "library", "library", "books.vertical.fill"),
    ]

    static let activityWords: [Phrase] = [
        w("activities", "play", "play", "gamecontroller.fill"),
        w("activities", "music", "music", "music.note"),
        w("activities", "draw", "draw", "paintbrush.pointed.fill"),
        w("activities", "read", "read", "book.fill"),
        w("activities", "watch", "watch", "tv.fill"),
        w("activities", "sing", "sing", "music.mic"),
        w("activities", "run", "run", "figure.run"),
        w("activities", "swim", "swim", "figure.pool.swim"),
        w("activities", "bath", "bath", "bathtub.fill"),
        w("activities", "build", "build", "square.stack.3d.up.fill"),
        w("activities", "bubbles", "bubbles", "bubbles.and.sparkles.fill"),
        w("activities", "eat", "eat", "fork.knife"),
    ]

    static let socialWords: [Phrase] = [
        w("social", "hi", "hi", "hand.wave.fill"),
        w("social", "bye", "bye", "hand.wave"),
        w("social", "please", "please", "hands.sparkles.fill"),
        w("social", "thanks", "thank you", "heart.fill"),
        w("social", "sorry", "sorry", "heart.slash.fill"),
        w("social", "myturn", "my turn", "person.fill.checkmark"),
        w("social", "yourturn", "your turn", "arrow.right.circle.fill"),
        w("social", "wait", "wait", "hourglass"),
        w("social", "goodjob", "good job", "star.fill"),
        w("social", "love", "I love you", "heart.circle.fill"),
        w("social", "playwithme", "play with me", "person.2.fill"),
        w("social", "highfive", "high five", "hand.raised.fill"),
    ]

    /// Every built-in My Voice word and phrase (not counting `coreSet`).
    static let vocabulary: [Phrase] = {
        var all: [Phrase] = Phrase.coreWords
        all.append(contentsOf: Phrase.needPhrases)
        all.append(contentsOf: Phrase.checkIn)
        all.append(contentsOf: Phrase.feelingWords)
        all.append(contentsOf: Phrase.needWords)
        all.append(contentsOf: Phrase.sensoryWords)
        all.append(contentsOf: Phrase.peopleWords)
        all.append(contentsOf: Phrase.placeWords)
        all.append(contentsOf: Phrase.activityWords)
        all.append(contentsOf: Phrase.socialWords)
        return all
    }()

    // MARK: Helpers

    /// True for words that build a sentence; false for one-tap phrases.
    var isWord: Bool { id.hasPrefix("v.") }

    /// The category named in the id, if any.
    var listedCategory: VoiceCategory? {
        let parts = id.split(separator: ".")
        guard parts.count >= 3, parts[0] == "v" || parts[0] == "p" else { return nil }
        return VoiceCategory(rawValue: String(parts[1]))
    }

    /// Gradient stops for this tile.
    var tintColors: [Color] {
        if let c = listedCategory { return c.colors }
        let base = Palette.rainbow[((colorIndex % Palette.rainbow.count) + Palette.rainbow.count) % Palette.rainbow.count]
        return [base, base.mix(with: .black, by: 0.18)]
    }

    var tint: Color { tintColors[0] }

    var prefersDarkText: Bool {
        if let c = listedCategory { return c.prefersDarkText }
        return ((colorIndex % Palette.rainbow.count) + Palette.rainbow.count) % Palette.rainbow.count == 2
    }

    var mood: VoiceMood? {
        guard symbol.hasPrefix("mood:") else { return nil }
        return VoiceMood(rawValue: String(symbol.dropFirst(5)))
    }

    /// How the word reads inside a sentence.
    var sentencePart: String { text }

    /// A stable soft note for this tile, so it always sounds the same.
    var chimeMidi: Int {
        let sum = id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return Music.pentatonicStep(sum % 8, base: 67)
    }

    /// Joins words into a sentence with a capital first letter.
    static func sentenceText(_ words: [Phrase]) -> String {
        let joined = words.map(\.sentencePart).joined(separator: " ")
        guard let first = joined.first else { return "" }
        return first.uppercased() + String(joined.dropFirst())
    }

    /// A phrase that stands for a whole built sentence.
    static func sentence(_ words: [Phrase]) -> Phrase {
        let first = words.first
        return Phrase(id: "sentence", text: sentenceText(words),
                      symbol: first?.symbol ?? "text.bubble.fill",
                      colorIndex: first?.colorIndex ?? 5, core: false)
    }
}
