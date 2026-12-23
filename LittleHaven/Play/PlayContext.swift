import SwiftUI
import Observation

/// A secondary action shown in an activity's Tools sheet.
struct ToolItem: Identifiable {
    let id: String
    var title: String
    var symbol: String
    var color: Color? = nil          // set for paint swatches
    var isOn: (() -> Bool)? = nil    // set for toggles
    var isEnabled: (() -> Bool)? = nil
    var group: String = "Touch & play"
    var action: () -> Void
}

/// Shared state between the play chrome (PlayScreen) and the activity inside it.
///
/// Activities:
/// - read `paused`, `reduceMotion`, `choice`, `settings`
/// - set `tools` once (in `.onAppear`) with closures that capture their simulation object
/// - call `bumpTools()` after a toggle changes so the sheet refreshes
/// - play sounds through `SoundEngine.shared` (it already respects pause, mute and quiet mode)
@Observable
final class PlayContext {
    let activity: ActivityID
    var choice: String
    var paused = false
    var muted = false
    var reduceMotion = false
    var settings = SensorySettings()
    var tools: [ToolItem] = []
    var toolsVersion = 0
    /// Set by an activity to show a short friendly hint over the canvas (e.g. "Picture saved!").
    var toast: String? = nil

    init(activity: ActivityID, choice: String) {
        self.activity = activity
        self.choice = choice
    }

    func bumpTools() { toolsVersion += 1 }

    func showToast(_ text: String) {
        withAnimation(.spring) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard let self, self.toast == text else { return }
            withAnimation(.easeOut) { self.toast = nil }
        }
    }

    /// Motion multiplier: 0 when motion should be still.
    var motion: CGFloat { reduceMotion ? 0 : 1 }
}

/// Remembers the last activity (and choice) played in each Haven, so Home can offer it one tap away.
/// Kept in its own small UserDefaults key; nothing is written in screenshot mode.
enum LastPlayed {
    struct Entry: Equatable {
        let activity: ActivityID
        let choice: String?
    }

    private static func key(_ haven: UUID) -> String { "little-haven.lastPlayed.\(haven.uuidString)" }

    static func get(_ haven: UUID) -> Entry? {
        if ScreenshotMode.isActive { return Entry(activity: .bubbles, choice: nil) }
        guard let s = UserDefaults.standard.string(forKey: key(haven)) else { return nil }
        let parts = s.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard let first = parts.first, let a = ActivityID(rawValue: first) else { return nil }
        let c: String? = (parts.count > 1 && !parts[1].isEmpty) ? parts[1] : nil
        return Entry(activity: a, choice: c)
    }

    static func set(_ haven: UUID, _ activity: ActivityID, choice: String) {
        guard !ScreenshotMode.isActive else { return }
        UserDefaults.standard.set("\(activity.rawValue)|\(choice)", forKey: key(haven))
    }
}

/// Fixed-step clock for simulations drawn inside `TimelineView` + `Canvas`.
/// Call `steps(now:)` each frame; it returns how many 1/60 s steps to run (capped to avoid bursts).
struct SimClock {
    private var last: TimeInterval = 0
    private var acc: TimeInterval = 0
    let step: TimeInterval = 1.0 / 60.0

    mutating func steps(now: TimeInterval) -> Int {
        if last == 0 { last = now; return 1 }
        acc += min(now - last, 0.1)
        last = now
        var n = 0
        while acc >= step && n < 4 { acc -= step; n += 1 }
        if n == 4 { acc = 0 }
        return n
    }

    mutating func reset() { last = 0; acc = 0 }
}
