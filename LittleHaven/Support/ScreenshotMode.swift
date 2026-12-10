import UIKit

/// Lets the cloud build open the app straight onto one screen so it can take
/// a screenshot: launch with `-LHShot play:pond` or `-LHShot play:pond:voice`.
/// The launch argument lives only in the argument domain, so nothing is saved.
enum ScreenshotMode {
    private static var parts: [String] {
        guard let s = UserDefaults.standard.string(forKey: "LHShot"), !s.isEmpty else { return [] }
        return s.split(separator: ":").map(String.init)
    }

    static var isActive: Bool { !parts.isEmpty }

    static var route: Route? {
        let p = parts
        guard let first = p.first else { return nil }
        switch first {
        case "home": return .home
        case "voice": return .voice
        case "rest": return .rest
        case "caregiver": return .caregiver
        case "play":
            guard p.count > 1, let a = ActivityID(rawValue: p[1]) else { return nil }
            return .play(a, choice: nil)
        default: return nil
        }
    }

    static var overlay: PlayOverlay? {
        let p = parts
        guard p.first == "play", p.count > 2 else { return nil }
        switch p[2] {
        case "voice": return .voice
        case "rest": return .rest
        case "ending": return .ending
        case "message": return Phrase.coreSet.first.map { .message($0) }
        default: return nil
        }
    }

    /// `-LHLandscape YES` turns the simulator window to landscape for a shot.
    @MainActor static func applyOrientation() {
        guard UserDefaults.standard.bool(forKey: "LHLandscape") else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
        }
    }
}
