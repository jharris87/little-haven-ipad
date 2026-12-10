import SwiftUI

/// Slowly flowing mesh-gradient aurora.
struct AuroraBackground: View {
    var colors: [Color]
    var still = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { tl in
            let t = still ? 0 : tl.date.timeIntervalSinceReferenceDate
            MeshGradient(width: 3, height: 3, points: points(t), colors: meshColors)
                .ignoresSafeArea()
        }
    }

    private var meshColors: [Color] {
        let c = colors.isEmpty ? [Color.purple] : colors
        func at(_ i: Int) -> Color { c[i % c.count] }
        return [at(0), at(1), at(2),
                at(3), at(1), at(0),
                at(2), at(3), at(1)]
    }

    private func points(_ t: Double) -> [SIMD2<Float>] {
        func wob(_ speed: Double, _ phase: Double, _ amp: Double) -> Float {
            Float(sin(t * speed + phase) * amp)
        }
        let mx: Float = 0.5 + wob(0.21, 0.0, 0.18)
        let my: Float = 0.5 + wob(0.17, 1.3, 0.16)
        return [
            SIMD2<Float>(0, 0), SIMD2<Float>(0.5 + wob(0.13, 0.4, 0.2), 0), SIMD2<Float>(1, 0),
            SIMD2<Float>(0, 0.5 + wob(0.15, 2.1, 0.2)), SIMD2<Float>(mx, my), SIMD2<Float>(1, 0.5 + wob(0.19, 3.3, 0.2)),
            SIMD2<Float>(0, 1), SIMD2<Float>(0.5 + wob(0.11, 4.2, 0.2), 1), SIMD2<Float>(1, 1),
        ]
    }
}

/// Floating, twinkling motes of light layered over backgrounds.
struct SparkleField: View {
    var count = 40
    var colors: [Color] = [.white, Palette.gold, Color(hex: 0xFFB3E6)]
    var still = false

    private struct Mote {
        let x: CGFloat, y: CGFloat, size: CGFloat, speed: CGFloat, phase: Double, color: Int
    }

    @State private var motes: [Mote] = []

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { tl in
            Canvas { gc, size in
                let t = tl.date.timeIntervalSinceReferenceDate
                gc.blendMode = .plusLighter
                for m in motes {
                    let rise = still ? 0 : CGFloat(t) * m.speed
                    var y = (m.y - rise / max(size.height, 1)).truncatingRemainder(dividingBy: 1)
                    if y < 0 { y += 1 }
                    let sway = still ? 0 : CGFloat(sin(t * 0.6 + m.phase)) * 14
                    let p = CGPoint(x: m.x * size.width + sway, y: y * size.height)
                    let tw = 0.45 + 0.55 * (0.5 + 0.5 * sin(t * 2.1 + m.phase))
                    let c = colors[m.color % max(colors.count, 1)]
                    gc.fill(Shapes.circle(p, m.size * 2.6), with: .color(c.opacity(0.12 * tw)))
                    gc.fill(Shapes.sparkle(center: p, size: m.size * 1.4, rotation: CGFloat(t * 0.3 + m.phase)),
                            with: .color(c.opacity(0.85 * tw)))
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            if motes.isEmpty {
                motes = (0..<count).map { i in
                    Mote(x: rand(0, 1), y: rand(0, 1), size: rand(2, 5.5), speed: rand(8, 26),
                         phase: Double.random(in: 0...6.28), color: i)
                }
            }
        }
    }
}
