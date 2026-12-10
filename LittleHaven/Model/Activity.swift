import SwiftUI

struct ActivityChoice: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let colors: [Color]
}

enum ActivityID: String, CaseIterable, Codable, Identifiable {
    case pond, bubbles, trails, stars, playground, garden, fidgets

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pond: return "Ripple Pond"
        case .bubbles: return "Bubble Garden"
        case .trails: return "Light Trails"
        case .stars: return "Musical Stars"
        case .playground: return "Sensory Playground"
        case .garden: return "Sound Garden"
        case .fidgets: return "Pocket Fidgets"
        }
    }

    var subtitle: String {
        switch self {
        case .pond: return "Touch the water, meet the fish"
        case .bubbles: return "Grow, float and pop"
        case .trails: return "Paint with glowing light"
        case .stars: return "Make music in the sky"
        case .playground: return "Sand, water, slime and more"
        case .garden: return "Grow a garden of sounds"
        case .fidgets: return "Pop, spin, stretch and bounce"
        }
    }

    var symbol: String {
        switch self {
        case .pond: return "drop.circle.fill"
        case .bubbles: return "bubbles.and.sparkles.fill"
        case .trails: return "scribble.variable"
        case .stars: return "star.circle.fill"
        case .playground: return "hand.draw.fill"
        case .garden: return "leaf.circle.fill"
        case .fidgets: return "circle.hexagongrid.circle.fill"
        }
    }

    /// Vivid card gradient.
    var colors: [Color] {
        switch self {
        case .pond: return [Color(hex: 0x00D4E0), Color(hex: 0x2F6BFF), Color(hex: 0x4B2BD9)]
        case .bubbles: return [Color(hex: 0xFF7AC6), Color(hex: 0xB45CFF), Color(hex: 0x6C63FF)]
        case .trails: return [Color(hex: 0xFFB000), Color(hex: 0xFF3D7F), Color(hex: 0x9B2CFF)]
        case .stars: return [Color(hex: 0x3A1C9E), Color(hex: 0x7B2FF7), Color(hex: 0xF7B32B)]
        case .playground: return [Color(hex: 0x6EF0B0), Color(hex: 0x1FC8DB), Color(hex: 0x2A7BFF)]
        case .garden: return [Color(hex: 0xC6F432), Color(hex: 0x23D18B), Color(hex: 0x0EA5A4)]
        case .fidgets: return [Color(hex: 0xFFD23F), Color(hex: 0xFF6B6B), Color(hex: 0xEE3E9C)]
        }
    }

    var choicesLabel: String {
        switch self {
        case .pond: return ""
        case .bubbles: return "Bubble play"
        case .trails: return "Brushes"
        case .stars: return "Instruments"
        case .playground: return "Materials"
        case .garden: return "Sound collections"
        case .fidgets: return "Fidgets"
        }
    }

    var choices: [ActivityChoice] {
        switch self {
        case .pond: return []
        case .bubbles: return [
            ActivityChoice(id: "grow", title: "Grow & pop", symbol: "circle.circle.fill", colors: [Color(hex: 0xFF7AC6), Color(hex: 0xB45CFF)]),
            ActivityChoice(id: "gentle", title: "Gentle bubbles", symbol: "bubbles.and.sparkles", colors: [Color(hex: 0x7FD8FF), Color(hex: 0x6C63FF)]),
            ActivityChoice(id: "giant", title: "Giant bubbles", symbol: "circle.fill", colors: [Color(hex: 0xFFC56E), Color(hex: 0xFF5C9A)]),
        ]
        case .trails: return [
            ActivityChoice(id: "rainbow", title: "Rainbow", symbol: "rainbow", colors: [Color(hex: 0xFF4D6D), Color(hex: 0x5B6CFF)]),
            ActivityChoice(id: "stars", title: "Stars", symbol: "star.fill", colors: [Color(hex: 0xFFD23F), Color(hex: 0xFF8A3D)]),
            ActivityChoice(id: "glitter", title: "Glitter", symbol: "sparkles", colors: [Color(hex: 0xE0B0FF), Color(hex: 0xFF5BC8)]),
            ActivityChoice(id: "ribbon", title: "Ribbon", symbol: "wind", colors: [Color(hex: 0x2EC4F1), Color(hex: 0x5BE37D)]),
        ]
        case .stars: return [
            ActivityChoice(id: "chimes", title: "Crystal chimes", symbol: "bell.fill", colors: [Color(hex: 0x7FD8FF), Color(hex: 0xA65BFF)]),
            ActivityChoice(id: "wooden", title: "Wooden keys", symbol: "pianokeys", colors: [Color(hex: 0xFFB36B), Color(hex: 0xD9733B)]),
            ActivityChoice(id: "harp", title: "Harp", symbol: "music.note", colors: [Color(hex: 0xFFD23F), Color(hex: 0xFF5BC8)]),
        ]
        case .playground: return [
            ActivityChoice(id: "sand", title: "Kinetic sand", symbol: "circle.dotted", colors: [Color(hex: 0xFFC59E), Color(hex: 0xFF7FA8)]),
            ActivityChoice(id: "water", title: "Water", symbol: "water.waves", colors: [Color(hex: 0x37D5FF), Color(hex: 0x2F6BFF)]),
            ActivityChoice(id: "slime", title: "Slime", symbol: "drop.fill", colors: [Color(hex: 0xA8F542), Color(hex: 0x1FC8A0)]),
            ActivityChoice(id: "bubbles", title: "Bubbles", symbol: "bubbles.and.sparkles.fill", colors: [Color(hex: 0xFF9AE0), Color(hex: 0x8C7BFF)]),
            ActivityChoice(id: "paint", title: "Paint", symbol: "paintbrush.pointed.fill", colors: [Color(hex: 0xFF5C5C), Color(hex: 0xFFC83D)]),
            ActivityChoice(id: "floaters", title: "Floating objects", symbol: "star.square.on.square.fill", colors: [Color(hex: 0x7B9CFF), Color(hex: 0xE05BFF)]),
        ]
        case .garden: return [
            ActivityChoice(id: "tones", title: "Gentle tones", symbol: "music.note.list", colors: [Color(hex: 0xFF9E7A), Color(hex: 0xFF5C9A)]),
            ActivityChoice(id: "rain", title: "Rain & wind", symbol: "cloud.rain.fill", colors: [Color(hex: 0x6FB8FF), Color(hex: 0x4B5BD9)]),
            ActivityChoice(id: "nature", title: "Nature", symbol: "bird.fill", colors: [Color(hex: 0x9BEA4A), Color(hex: 0x1FA67A)]),
        ]
        case .fidgets: return [
            ActivityChoice(id: "pops", title: "Pop board", symbol: "circle.grid.3x3.fill", colors: [Color(hex: 0xFF5C7A), Color(hex: 0xFFC83D)]),
            ActivityChoice(id: "wheel", title: "Spinning wheel", symbol: "circle.dashed.inset.filled", colors: [Color(hex: 0x5BE37D), Color(hex: 0x2EC4F1)]),
            ActivityChoice(id: "bands", title: "Elastic bands", symbol: "alternatingcurrent", colors: [Color(hex: 0xA65BFF), Color(hex: 0xFF5BC8)]),
            ActivityChoice(id: "balls", title: "Bouncing balls", symbol: "circle.circle", colors: [Color(hex: 0xFF8A3D), Color(hex: 0xFF4D6D)]),
            ActivityChoice(id: "patterns", title: "Patterns", symbol: "square.grid.3x3.fill", colors: [Color(hex: 0x2EC4F1), Color(hex: 0x5B6CFF)]),
        ]
        }
    }

    var defaultChoice: String { choices.first?.id ?? "" }
}

/// One communication card.
struct Phrase: Codable, Identifiable, Hashable {
    var id: String
    var text: String
    var symbol: String
    var colorIndex: Int
    var core: Bool

    static let coreSet: [Phrase] = [
        Phrase(id: "stop", text: "Stop", symbol: "hand.raised.fill", colorIndex: 0, core: true),
        Phrase(id: "help", text: "Help me", symbol: "hands.and.sparkles.fill", colorIndex: 1, core: true),
        Phrase(id: "water", text: "Water", symbol: "drop.fill", colorIndex: 4, core: true),
        Phrase(id: "loud", text: "Too loud", symbol: "ear.trianglebadge.exclamationmark", colorIndex: 6, core: true),
        Phrase(id: "break", text: "I need a break", symbol: "moon.zzz.fill", colorIndex: 5, core: true),
        Phrase(id: "like", text: "I like this", symbol: "heart.fill", colorIndex: 7, core: true),
        Phrase(id: "more", text: "More please", symbol: "plus.circle.fill", colorIndex: 3, core: true),
        Phrase(id: "done", text: "All done", symbol: "checkmark.circle.fill", colorIndex: 2, core: true),
    ]
}
