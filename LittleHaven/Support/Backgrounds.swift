import SwiftUI

/// Slowly flowing mesh-gradient aurora.
struct AuroraBackground: View {
    var colors: [Color]
    var still = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { tl in
            let t = still ? 0 : tl.date.timeIntervalSinceReferenceDate
            ZStack {
                MeshGradient(width: 3, height: 3, points: points(t), colors: meshColors)
                // A slow, soft pool of light drifting across, so the sky never feels flat.
                RadialGradient(colors: [Color.white.opacity(0.16), Color.clear],
                               center: glowCenter(t), startRadius: 0, endRadius: 520)
                    .blendMode(.plusLighter)
            }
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

    private func glowCenter(_ t: Double) -> UnitPoint {
        UnitPoint(x: 0.5 + sin(t * 0.07) * 0.35, y: 0.35 + cos(t * 0.05) * 0.25)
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

/// Big, soft, out-of-focus circles of colored light that drift very slowly. Soothing to watch.
struct BokehField: View {
    var colors: [Color] = [Color(hex: 0xFFB3E6), Color(hex: 0x9EDCFF), Color(hex: 0xFFE7A8), Color(hex: 0xB8F2C9)]
    var count = 14
    var still = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: still)) { tl in
            let t = still ? 40 : tl.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                BokehField.paint(&gc, size: size, t: t, colors: colors, count: count)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    /// A stable 0...1 value for index `i` and salt `k`, so the field looks the same each launch.
    static func seed(_ i: Int, _ k: Double) -> Double {
        let v = sin(Double(i) * 12.9898 + k * 78.233) * 43758.5453
        return v - floor(v)
    }

    static func paint(_ gc: inout GraphicsContext, size: CGSize, t: Double, colors: [Color], count: Int) {
        guard !colors.isEmpty, size.width > 0, size.height > 0 else { return }
        gc.blendMode = .plusLighter
        let unit = max(size.width, size.height)
        for i in 0..<count {
            let sx = seed(i, 1), sy = seed(i, 2), sr = seed(i, 3), sp = seed(i, 4)
            let speed = 0.015 + sp * 0.03
            let x = (sx + sin(t * speed + sp * 6) * 0.12) * Double(size.width)
            let y = (sy + cos(t * speed * 0.8 + sx * 6) * 0.1) * Double(size.height)
            let r = CGFloat(0.06 + sr * 0.12) * unit
            let pulse = 0.75 + 0.25 * sin(t * (0.2 + sp * 0.3) + sx * 6)
            let c = colors[i % colors.count]
            let p = CGPoint(x: x, y: y)
            gc.fill(Shapes.circle(p, r),
                    with: .radialGradient(Gradient(colors: [c.opacity(0.32 * pulse), c.opacity(0.1 * pulse), c.opacity(0)]),
                                          center: p, startRadius: 0, endRadius: r))
        }
    }
}

/// Gentle translucent waves rolling along the bottom of the screen.
struct LightWaves: View {
    var colors: [Color] = [Color.white.opacity(0.16), Color.white.opacity(0.1), Color.white.opacity(0.07)]
    var height: CGFloat = 0.32
    var still = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { tl in
            let t = still ? 3 : tl.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                LightWaves.paint(&gc, size: size, t: t, colors: colors, height: height)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    static func paint(_ gc: inout GraphicsContext, size: CGSize, t: Double, colors: [Color], height: CGFloat) {
        guard size.width > 0 else { return }
        for (i, c) in colors.enumerated() {
            let fi = Double(i)
            let baseY = size.height * (1 - height + CGFloat(fi) * height * 0.22)
            let amp = size.height * 0.025 * CGFloat(1 + fi * 0.4)
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            let steps = 48
            for s in 0...steps {
                let u = Double(s) / Double(steps)
                let freq: Double = 2 * Double.pi * (1.2 + fi * 0.35)
                let drift: Double = t * (0.35 + fi * 0.12) + fi * 1.7
                let wave: Double = sin(u * freq + drift)
                let y = baseY + amp * CGFloat(wave)
                path.addLine(to: CGPoint(x: CGFloat(u) * size.width, y: y))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            gc.fill(path, with: .color(c))
        }
    }
}

/// The full layered home sky: flowing aurora, drifting bokeh, rolling light waves and sparkles.
struct HavenBackdrop: View {
    var colors: [Color]
    var still = false
    var sparkles = 30

    var body: some View {
        ZStack {
            AuroraBackground(colors: colors, still: still)
            BokehField(still: still)
            LightWaves(still: still)
            SparkleField(count: sparkles, still: still)
        }
        .ignoresSafeArea()
    }
}
