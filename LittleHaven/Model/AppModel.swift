import SwiftUI
import Observation

struct SensorySettings: Codable, Equatable {
    var quietEffects = false
    var speech = true
    var reduceMotion = false
    var gentleColors = false
    var softerSounds = false
    var soundCeiling = 1          // 0 soft, 1 medium, 2 full
    var ambientMusic = true
    var haptics = true
    var largeCards = false
    var allowSaving = false
    var gentleEndings = true
    var endingSeconds = 20        // 0 = no countdown
    var caregiverGate = false
    var largeTiles = false
}

enum CompanionPresence: String, Codable, CaseIterable {
    case gentle, still, hidden
}

enum CompanionAccessory: String, Codable, CaseIterable {
    case sprout, star, flower
}

struct CompanionSettings: Codable, Equatable {
    var name = "Pip"
    var colorIndex = 0            // mint, lilac, sky, peach
    var accessory: CompanionAccessory = .sprout
    var presence: CompanionPresence = .gentle
    var large = false
    var showInPlay = true

    static let colors: [[Color]] = [
        [Color(hex: 0x7CF5C8), Color(hex: 0x2FD39A)],
        [Color(hex: 0xD7B4FF), Color(hex: 0x9B6BFF)],
        [Color(hex: 0x9EDCFF), Color(hex: 0x3EA8FF)],
        [Color(hex: 0xFFC9A8), Color(hex: 0xFF8C6B)],
    ]
    static let colorNames = ["Mint", "Lilac", "Sky", "Peach"]

    var palette: [Color] { CompanionSettings.colors[clamp(colorIndex, 0, 3)] }
}

struct Haven: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var accent: Int = 0
    var settings = SensorySettings()
    var companion = CompanionSettings()
    var favorites: [String] = []            // ActivityID raw values
    var favoriteChoices: [String] = []      // "activity.choice"
    var hidden: [String] = []
    var order: [String] = ActivityID.allCases.map(\.rawValue)
    var remembered: [String: String] = [:]  // activity -> choice
    var customPhrases: [Phrase] = []
    var quickCards: [String] = ["help", "loud", "break", "done"]
    var favoritePhrases: [String] = []

    var orderedActivities: [ActivityID] {
        var out = order.compactMap(ActivityID.init(rawValue:))
        for a in ActivityID.allCases where !out.contains(a) { out.append(a) }
        return out
    }

    var visibleActivities: [ActivityID] { orderedActivities.filter { !hidden.contains($0.rawValue) } }

    var allPhrases: [Phrase] {
        let all = Phrase.coreSet + customPhrases
        let favs = all.filter { favoritePhrases.contains($0.id) }
        let rest = all.filter { !favoritePhrases.contains($0.id) }
        return favs + rest
    }

    func phrase(_ id: String) -> Phrase? {
        if let p = (Phrase.coreSet + customPhrases).first(where: { $0.id == id }) { return p }
        return Phrase.vocabulary.first { $0.id == id }
    }

    /// One-tap core phrases for the My Voice Talk tab, favorites first.
    var talkPhrases: [Phrase] { allPhrases.filter { $0.core } }

    /// The caregiver's own phrases for the My Voice "My words" tab, favorites first.
    var myWords: [Phrase] { allPhrases.filter { !$0.core } }
}

enum Route: Equatable {
    case home
    case play(ActivityID, choice: String?)
    case voice
    case rest
    case caregiver
}

@Observable
final class AppModel {
    var havens: [Haven]
    var activeIndex: Int
    var route: Route = .home
    var caregiverUnlocked = false
    var systemReduceMotion = false

    private static let key = "little-haven.native.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: AppModel.key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data), !saved.havens.isEmpty {
            havens = saved.havens
            activeIndex = clamp(saved.active, 0, saved.havens.count - 1)
        } else {
            havens = [Haven(name: "My Haven", accent: 0)]
            activeIndex = 0
        }
    }

    private struct Saved: Codable {
        var havens: [Haven]
        var active: Int
    }

    func save() {
        let snapshot = Saved(havens: havens, active: activeIndex)
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: AppModel.key)
        }
    }

    var haven: Haven {
        get { havens[clamp(activeIndex, 0, havens.count - 1)] }
        set { havens[clamp(activeIndex, 0, havens.count - 1)] = newValue; save() }
    }

    var settings: SensorySettings {
        get { haven.settings }
        set { haven.settings = newValue; applyAudioSettings() }
    }

    var reduceMotion: Bool { systemReduceMotion || haven.settings.reduceMotion }
    var accent: Color { Palette.accent(haven.accent) }

    func applyAudioSettings() {
        let s = haven.settings
        SoundEngine.shared.configure(effects: !s.quietEffects, ceilingIndex: s.soundCeiling, softer: s.softerSounds)
        Haptics.enabled = s.haptics
    }

    // MARK: Speech

    /// Says text aloud when the haven's "Speak aloud" setting is on.
    func speak(_ text: String) {
        guard haven.settings.speech, !text.isEmpty else { return }
        Speaker.shared.say(text)
    }

    // MARK: Navigation

    func go(_ r: Route) {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { route = r }
    }

    // MARK: Favorites

    func isFavorite(_ a: ActivityID) -> Bool { haven.favorites.contains(a.rawValue) }

    func toggleFavorite(_ a: ActivityID) {
        if let i = haven.favorites.firstIndex(of: a.rawValue) { haven.favorites.remove(at: i) }
        else { haven.favorites.append(a.rawValue) }
    }

    func isFavoriteChoice(_ a: ActivityID, _ c: String) -> Bool { haven.favoriteChoices.contains("\(a.rawValue).\(c)") }

    func toggleFavoriteChoice(_ a: ActivityID, _ c: String) {
        let k = "\(a.rawValue).\(c)"
        if let i = haven.favoriteChoices.firstIndex(of: k) { haven.favoriteChoices.remove(at: i) }
        else { haven.favoriteChoices.append(k) }
    }

    func rememberedChoice(_ a: ActivityID) -> String {
        let c = haven.remembered[a.rawValue] ?? a.defaultChoice
        return a.choices.contains { $0.id == c } ? c : a.defaultChoice
    }

    func remember(_ a: ActivityID, _ c: String) {
        if haven.remembered[a.rawValue] != c { haven.remembered[a.rawValue] = c }
    }

    // MARK: Havens

    func addHaven(name: String) {
        guard havens.count < 6 else { return }
        var h = Haven(name: name.isEmpty ? "Haven \(havens.count + 1)" : name, accent: havens.count % Palette.accents.count)
        h.settings.caregiverGate = haven.settings.caregiverGate
        havens.append(h)
        activeIndex = havens.count - 1
        save()
        applyAudioSettings()
    }

    func removeHaven(at i: Int) {
        guard havens.count > 1, havens.indices.contains(i) else { return }
        havens.remove(at: i)
        activeIndex = clamp(activeIndex >= i ? activeIndex - 1 : activeIndex, 0, havens.count - 1)
        save()
        applyAudioSettings()
    }

    func switchHaven(_ i: Int) {
        guard havens.indices.contains(i) else { return }
        activeIndex = i
        save()
        applyAudioSettings()
    }

    // MARK: Presets

    func applyPreset(_ name: String) {
        var s = haven.settings
        switch name {
        case "quiet":
            s.quietEffects = false; s.softerSounds = true; s.soundCeiling = 0; s.gentleColors = true
            s.reduceMotion = false; s.ambientMusic = true
        case "colorful":
            s.softerSounds = false; s.soundCeiling = 1; s.gentleColors = false; s.reduceMotion = false
            s.ambientMusic = true; s.quietEffects = false
        default: // still & simple
            s.reduceMotion = true; s.gentleColors = true; s.softerSounds = true; s.soundCeiling = 0
            s.ambientMusic = false
        }
        settings = s
    }
}
