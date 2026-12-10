import SwiftUI
import QuartzCore

// MARK: - Point math

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, s: CGFloat) -> CGPoint { CGPoint(x: a.x * s, y: a.y * s) }
    static func += (a: inout CGPoint, b: CGPoint) { a = a + b }
    static func -= (a: inout CGPoint, b: CGPoint) { a = a - b }

    var length: CGFloat { (x * x + y * y).squareRoot() }
    func distance(to p: CGPoint) -> CGFloat { (self - p).length }
    var normalized: CGPoint {
        let l = length
        return l > 0.0001 ? CGPoint(x: x / l, y: y / l) : .zero
    }
    func lerp(to p: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: x + (p.x - x) * t, y: y + (p.y - y) * t)
    }
    func clamped(to rect: CGRect) -> CGPoint {
        CGPoint(x: min(max(x, rect.minX), rect.maxX), y: min(max(y, rect.minY), rect.maxY))
    }
}

func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }

func rand(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat { CGFloat.random(in: lo...hi) }

// MARK: - Music helpers

enum Music {
    /// C major pentatonic semitone offsets.
    static let pentatonic: [Int] = [0, 2, 4, 7, 9]

    static func freq(_ midi: Int) -> Float {
        Float(440.0 * pow(2.0, Double(midi - 69) / 12.0))
    }

    /// Pentatonic MIDI note from a 0...1 position (0 = low). `base` is the lowest note.
    static func pentatonicNote(_ t: CGFloat, base: Int = 60, octaves: Int = 2) -> Int {
        let steps = pentatonic.count * octaves + 1
        let i = clamp(Int((clamp(t, 0, 1)) * CGFloat(steps - 1) + 0.5), 0, steps - 1)
        return base + 12 * (i / pentatonic.count) + pentatonic[i % pentatonic.count]
    }

    static func randomPentatonic(base: Int = 72, octaves: Int = 1) -> Int {
        base + 12 * Int.random(in: 0..<octaves) + pentatonic.randomElement()!
    }
}

// MARK: - Shapes used by many activities

enum Shapes {
    static func star(center: CGPoint, outer: CGFloat, inner: CGFloat, points: Int = 5, rotation: CGFloat = 0) -> Path {
        var p = Path()
        let n = points * 2
        for i in 0..<n {
            let r = i % 2 == 0 ? outer : inner
            let a = rotation + CGFloat(i) * .pi / CGFloat(points) - .pi / 2
            let pt = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    static func sparkle(center: CGPoint, size: CGFloat, rotation: CGFloat = 0) -> Path {
        star(center: center, outer: size, inner: size * 0.28, points: 4, rotation: rotation)
    }

    static func heart(center: CGPoint, size s: CGFloat) -> Path {
        var p = Path()
        let c = center
        p.move(to: CGPoint(x: c.x, y: c.y + s * 0.9))
        p.addCurve(to: CGPoint(x: c.x - s, y: c.y - s * 0.2),
                   control1: CGPoint(x: c.x - s * 0.45, y: c.y + s * 0.6),
                   control2: CGPoint(x: c.x - s, y: c.y + s * 0.25))
        p.addArc(center: CGPoint(x: c.x - s * 0.5, y: c.y - s * 0.3), radius: s * 0.52,
                 startAngle: .degrees(170), endAngle: .degrees(330), clockwise: false)
        p.addArc(center: CGPoint(x: c.x + s * 0.5, y: c.y - s * 0.3), radius: s * 0.52,
                 startAngle: .degrees(210), endAngle: .degrees(10), clockwise: false)
        p.addCurve(to: CGPoint(x: c.x, y: c.y + s * 0.9),
                   control1: CGPoint(x: c.x + s, y: c.y + s * 0.25),
                   control2: CGPoint(x: c.x + s * 0.45, y: c.y + s * 0.6))
        p.closeSubpath()
        return p
    }

    static func polygon(center: CGPoint, radius: CGFloat, sides: Int, rotation: CGFloat = 0) -> Path {
        var p = Path()
        for i in 0..<sides {
            let a = rotation + CGFloat(i) * 2 * .pi / CGFloat(sides) - .pi / 2
            let pt = CGPoint(x: center.x + cos(a) * radius, y: center.y + sin(a) * radius)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    static func flower(center: CGPoint, radius: CGFloat, petals: Int = 6, rotation: CGFloat = 0) -> Path {
        var p = Path()
        for i in 0..<petals {
            let a = rotation + CGFloat(i) * 2 * .pi / CGFloat(petals)
            let pc = CGPoint(x: center.x + cos(a) * radius * 0.55, y: center.y + sin(a) * radius * 0.55)
            let rect = CGRect(x: -radius * 0.45, y: -radius * 0.28, width: radius * 0.9, height: radius * 0.56)
            let t = CGAffineTransform(translationX: pc.x, y: pc.y).rotated(by: a)
            p.addPath(Path(ellipseIn: rect), transform: t)
        }
        return p
    }

    /// Smooth closed path through points using midpoint quadratic curves.
    static func smoothClosed(_ pts: [CGPoint]) -> Path {
        var p = Path()
        guard pts.count > 2 else { return p }
        let n = pts.count
        let start = pts[n - 1].lerp(to: pts[0], 0.5)
        p.move(to: start)
        for i in 0..<n {
            let cur = pts[i]
            let next = pts[(i + 1) % n]
            p.addQuadCurve(to: cur.lerp(to: next, 0.5), control: cur)
        }
        p.closeSubpath()
        return p
    }

    static func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }
}

// MARK: - Simple throttle for sounds

final class Throttle {
    private var last: [String: TimeInterval] = [:]
    func allow(_ key: String, gap: TimeInterval) -> Bool {
        let now = CACurrentMediaTime()
        if let t = last[key], now - t < gap { return false }
        last[key] = now
        return true
    }
}
