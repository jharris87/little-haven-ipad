import SwiftUI
import UIKit

// MARK: - Light Trails (spec 4.3)

struct LightTrailsView: View {
    let ctx: PlayContext
    @State private var sim = LTSim()

    var body: some View {
        TimelineView(.animation(paused: ctx.paused)) { timeline in
            Canvas { gc, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                sim.update(now: t, size: size, ctx: ctx)
                sim.draw(&gc, size: size)
            }
        }
        .overlay(MultiTouchLayer { e in
            if !ctx.paused { sim.touch(e, ctx: ctx) }
        })
        .onAppear {
            registerTools()
            SoundEngine.shared.setActivityAmbience([.night: 0.6])
        }
        .onChange(of: ctx.choice) { _, _ in
            sim.brushChanged()
            registerTools()
            SoundEngine.shared.play(.shimmer, freq: Music.freq(84), gain: 0.1)
        }
        .onDisappear { sim.endAllTouches() }
    }

    private func registerTools() {
        let sim = self.sim
        let ctx = self.ctx
        let group = "Your drawing"

        let keepTool = ToolItem(
            id: "keep", title: "Keep drawing", symbol: "pin.fill",
            isOn: { sim.keep },
            group: group,
            action: {
                if sim.keep {
                    if sim.hasKept {
                        ctx.showToast("Clear the picture first")
                    } else {
                        sim.setKeep(false)
                    }
                } else {
                    sim.setKeep(true)
                }
                ctx.bumpTools()
            })

        let undoTool = ToolItem(
            id: "undo", title: "Undo stroke", symbol: "arrow.uturn.backward",
            isEnabled: { sim.hasKept },
            group: group,
            action: {
                if sim.hasKept {
                    SoundEngine.shared.play(.whoosh, freq: 700, gain: 0.08, param: 0.4)
                    SoundEngine.shared.play(.glass, freq: Music.freq(76), gain: 0.12)
                }
                sim.undo()
                ctx.bumpTools()
            })

        let clearTool = ToolItem(
            id: "clear", title: "Clear", symbol: "trash",
            group: group,
            action: {
                SoundEngine.shared.play(.whoosh, freq: 900, gain: 0.12, param: 0.9)
                SoundEngine.shared.playLater(0.15, .shimmer, freq: Music.freq(79), gain: 0.1)
                sim.clearAll()
                ctx.bumpTools()
            })

        let saveTool = ToolItem(
            id: "save", title: "Save picture", symbol: "square.and.arrow.down",
            isEnabled: { ctx.settings.allowSaving && sim.hasKept },
            group: group,
            action: {
                MainActor.assumeIsolated { self.savePicture() }
            })

        let mirrorTool = ToolItem(
            id: "mirror", title: "Mirror", symbol: "square.split.2x1",
            isOn: { sim.symmetry == 2 },
            action: {
                sim.setSymmetry(sim.symmetry == 2 ? 1 : 2)
                ctx.bumpTools()
            })

        let kaleidoTool = ToolItem(
            id: "kaleido", title: "Kaleidoscope", symbol: "snowflake",
            isOn: { sim.symmetry == 6 },
            action: {
                sim.setSymmetry(sim.symmetry == 6 ? 1 : 6)
                ctx.bumpTools()
            })

        let glowTool = ToolItem(
            id: "glowink", title: "Glow ink", symbol: "moon.stars.fill",
            isOn: { sim.longGlow },
            action: {
                sim.setLongGlow(!sim.longGlow)
                ctx.bumpTools()
            })

        ctx.tools = [mirrorTool, kaleidoTool, glowTool, keepTool, undoTool, clearTool, saveTool]
        ctx.bumpTools()
    }

    @MainActor
    private func savePicture() {
        guard ctx.settings.allowSaving, sim.hasKept else { return }
        let size: CGSize = sim.size
        guard size.width > 1, size.height > 1 else { return }
        let snap = sim
        let picture = Canvas { gc, sz in
            snap.drawSnapshot(&gc, size: sz)
        }
        .frame(width: size.width, height: size.height)

        let renderer = ImageRenderer(content: picture)
        renderer.scale = 2
        if let image = renderer.uiImage {
            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
            SoundEngine.shared.celebrate(base: 72)
            ctx.showToast("Saved to Photos ✨")
        } else {
            ctx.showToast("The picture could not be saved")
        }
    }
}

// MARK: - Model

private enum LTConst {
    static let fadeLife: TimeInterval = 2.5
    static let keptCap: Int = 3000
    static let maxFingers: Int = 5
    static let maxSparks: Int = 180
    static let maxFadingPoints: Int = 2400
}

private struct LTPoint {
    var p: CGPoint
    var t: TimeInterval
    var hue: Double
    var mark: Bool       // stars brush: a star sits here
    var jx: CGFloat      // random jitter / rotation seeds
    var jy: CGFloat
    var sz: CGFloat
    var ph: CGFloat
}

private final class LTStroke {
    let brush: String
    let kept: Bool
    let hueBase: Double
    let sym: Int         // 1 = plain, 2 = mirror, 6 = kaleidoscope
    var pts: [LTPoint] = []
    var active: Bool = true
    var travel: CGFloat = 0
    var sinceMark: CGFloat = 10000
    var markCount: Int = 0

    init(brush: String, kept: Bool, hueBase: Double, sym: Int) {
        self.brush = brush
        self.kept = kept
        self.hueBase = hueBase
        self.sym = max(1, sym)
    }
}

private struct LTSpark {
    var p: CGPoint
    var v: CGPoint
    var born: TimeInterval
    var life: TimeInterval
    var hue: Double
    var size: CGFloat
    var rot: CGFloat
}

private struct LTBgStar {
    var x: CGFloat
    var y: CGFloat
    var r: CGFloat
    var base: CGFloat
    var phase: CGFloat
}

private struct LTMote {
    var x: CGFloat
    var y: CGFloat
    var r: CGFloat
    var speed: CGFloat
    var hue: Double
    var phase: CGFloat
}

private struct LTHead {
    var p: CGPoint
    var hue: Double
}

/// A soft ring of light that blooms where a stroke begins.
private struct LTBloom {
    var p: CGPoint
    var born: TimeInterval
    var hue: Double
    var sym: Int
}

// MARK: - Simulation

private final class LTSim {
    var clock = SimClock()
    var size: CGSize = .zero
    var simTime: TimeInterval = 0
    var reduceMotion: Bool = false

    var fading: [LTStroke] = []
    var kept: [LTStroke] = []
    var keptPoints: Int = 0
    var keep: Bool = false
    var refSize: CGSize = .zero
    var fullWarned: Bool = false

    var active: [Int: LTStroke] = [:]
    var heads: [Int: LTHead] = [:]
    var sparks: [LTSpark] = []
    var bgStars: [LTBgStar] = []
    var motes: [LTMote] = []
    let throttle = Throttle()
    // Finger speed tracking for sound (points per second, smoothed).
    var lastPos: [Int: CGPoint] = [:]
    var lastTime: [Int: TimeInterval] = [:]
    var speed: [Int: CGFloat] = [:]

    // Magic modes
    /// 1 = plain, 2 = mirror (left/right), 6 = kaleidoscope. New strokes take the current value.
    var symmetry: Int = 1
    /// Glow ink: unkept strokes linger and fade slowly instead of in a couple of seconds.
    var longGlow: Bool = false
    var fadeLife: TimeInterval { longGlow ? 9.0 : LTConst.fadeLife }

    var blooms: [LTBloom] = []
    /// Gentle parallax offset for the starry background, following the fingers.
    var parallax: CGPoint = .zero
    var auraPulse: CGFloat = 0

    var hasKept: Bool { !kept.isEmpty }

    func setSymmetry(_ n: Int) {
        symmetry = n
        let engine = SoundEngine.shared
        if n == 1 {
            engine.play(.glass, freq: Music.freq(76), gain: 0.1)
        } else {
            let base: Int = n == 2 ? 72 : 79
            engine.play(.shimmer, freq: Music.freq(base), gain: 0.1)
            for k in 0..<3 {
                engine.playLater(Double(k) * 0.08, .sparkle, freq: Music.freq(Music.pentatonicStep(k * 2 + 5, base: base)),
                                 gain: 0.09, pan: CGFloat(k - 1) * 0.5)
            }
        }
    }

    func setLongGlow(_ on: Bool) {
        longGlow = on
        let engine = SoundEngine.shared
        if on {
            engine.play(.pad, freq: Music.freq(60), gain: 0.12)
            engine.playLater(0.1, .shimmer, freq: Music.freq(84), gain: 0.08)
        } else {
            engine.play(.glass, freq: Music.freq(79), gain: 0.08)
        }
    }

    /// The transform that places copy `k` of an `n`-fold symmetric stroke, around `c`.
    func symTransform(_ k: Int, _ n: Int, _ c: CGPoint) -> CGAffineTransform {
        if k == 0 || n <= 1 { return .identity }
        if n == 2 {
            return CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: -1, y: 1).translatedBy(x: -c.x, y: -c.y)
        }
        let a: CGFloat = CGFloat(k) * 2 * CGFloat.pi / CGFloat(n)
        return CGAffineTransform(translationX: c.x, y: c.y).rotated(by: a).translatedBy(x: -c.x, y: -c.y)
    }

    // MARK: Lifecycle

    func update(now: TimeInterval, size: CGSize, ctx: PlayContext) {
        if size.width < 1 || size.height < 1 { return }
        if size != self.size { layout(size) }
        reduceMotion = ctx.reduceMotion
        let n = clock.steps(now: now)
        if n > 0 {
            for _ in 0..<n { step(dt: 1.0 / 60.0) }
        }
    }

    private func layout(_ newSize: CGSize) {
        size = newSize
        if bgStars.isEmpty {
            for _ in 0..<110 {
                let s = LTBgStar(x: rand(0, 1), y: rand(0, 1), r: rand(0.5, 1.6),
                                 base: rand(0.15, 0.55), phase: rand(0, 6.28))
                bgStars.append(s)
            }
        }
        if motes.isEmpty {
            let hues: [Double] = [0.78, 0.86, 0.55, 0.92, 0.12]
            for i in 0..<24 {
                let m = LTMote(x: rand(0, 1), y: rand(0, 1), r: rand(1.5, 3.5),
                               speed: rand(0.004, 0.012), hue: hues[i % hues.count],
                               phase: rand(0, 6.28))
                motes.append(m)
            }
        }
    }

    private func step(dt: TimeInterval) {
        simTime += dt
        let motion: CGFloat = reduceMotion ? 0 : 1
        let fdt = CGFloat(dt)

        // Floating motes drift upward slowly.
        if motion > 0 {
            for i in 0..<motes.count {
                motes[i].y -= motes[i].speed * fdt
                if motes[i].y < -0.03 {
                    motes[i].y = 1.03
                    motes[i].x = rand(0, 1)
                }
            }
        }

        // Sparks
        var keptSparks: [LTSpark] = []
        keptSparks.reserveCapacity(sparks.count)
        for var s in sparks {
            if simTime - s.born < s.life {
                let damp: CGFloat = 0.96
                s.v = CGPoint(x: s.v.x * damp, y: s.v.y * damp - 18 * fdt * motion)
                s.p = CGPoint(x: s.p.x + s.v.x * fdt * motion, y: s.p.y + s.v.y * fdt * motion)
                keptSparks.append(s)
            }
        }
        sparks = keptSparks

        let bloomCut: TimeInterval = simTime - 0.9
        blooms.removeAll { $0.born < bloomCut }
        auraPulse = max(0, auraPulse - fdt * 0.8)

        // The starry background leans gently away from the fingers, for a little depth.
        var target: CGPoint = .zero
        if motion > 0 && !heads.isEmpty && size.width > 1 {
            var sx: CGFloat = 0
            var sy: CGFloat = 0
            for (_, h) in heads {
                sx += h.p.x
                sy += h.p.y
            }
            let n: CGFloat = CGFloat(heads.count)
            let unit: CGFloat = min(size.width, size.height)
            let fx: CGFloat = (sx / n) / size.width - 0.5
            let fy: CGFloat = (sy / n) / size.height - 0.5
            let reach: CGFloat = unit * 0.035
            target = CGPoint(x: -fx * reach, y: -fy * reach)
        }
        parallax = parallax.lerp(to: target, min(1, fdt * 1.6))

        // Fade old marks
        let cutoff = simTime - fadeLife
        for s in fading {
            var k = 0
            while k < s.pts.count && s.pts[k].t < cutoff { k += 1 }
            if k > 0 { s.pts.removeFirst(k) }
        }
        fading.removeAll { !$0.active && $0.pts.isEmpty }
    }

    func brushChanged() {
        endAllTouches()
    }

    func endAllTouches() {
        for (_, s) in active { s.active = false }
        active.removeAll()
        heads.removeAll()
        kept.removeAll { $0.pts.isEmpty }
    }

    func setKeep(_ on: Bool) {
        keep = on
        if !on && kept.isEmpty { refSize = .zero }
    }

    func undo() {
        guard let last = kept.last else { return }
        for (id, s) in active where s === last {
            active[id] = nil
            heads[id] = nil
        }
        keptPoints -= last.pts.count * last.sym
        if keptPoints < 0 { keptPoints = 0 }
        kept.removeLast()
        fullWarned = false
        if kept.isEmpty { refSize = .zero }
    }

    func clearAll() {
        for (_, s) in active { s.active = false }
        active.removeAll()
        heads.removeAll()
        kept.removeAll()
        fading.removeAll()
        sparks.removeAll()
        blooms.removeAll()
        keptPoints = 0
        fullWarned = false
        refSize = .zero
    }

    // MARK: Kept drawing fit (no stretching after rotation)

    private func fitScale() -> CGFloat {
        if refSize.width < 1 || refSize.height < 1 || size.width < 1 || size.height < 1 { return 1 }
        let sx: CGFloat = size.width / refSize.width
        let sy: CGFloat = size.height / refSize.height
        return min(sx, sy)
    }

    private func fitOffset() -> CGPoint {
        let s = fitScale()
        if refSize.width < 1 || refSize.height < 1 { return .zero }
        let ox: CGFloat = (size.width - refSize.width * s) * 0.5
        let oy: CGFloat = (size.height - refSize.height * s) * 0.5
        return CGPoint(x: ox, y: oy)
    }

    private func toDrawing(_ p: CGPoint) -> CGPoint {
        let s = fitScale()
        let o = fitOffset()
        return CGPoint(x: (p.x - o.x) / s, y: (p.y - o.y) / s)
    }

    private func insideDrawing(_ q: CGPoint) -> Bool {
        return q.x >= 0 && q.y >= 0 && q.x <= refSize.width && q.y <= refSize.height
    }

    // MARK: Touch

    private func validBrush(_ choice: String) -> String {
        switch choice {
        case "rainbow", "stars", "glitter", "ribbon": return choice
        default: return "rainbow"
        }
    }

    func touch(_ e: TouchEvent, ctx: PlayContext) {
        guard size.width > 1, size.height > 1 else { return }
        switch e.phase {
        case .began:
            if active.count >= LTConst.maxFingers { return }
            lastPos[e.id] = e.point
            lastTime[e.id] = e.time
            speed[e.id] = 0
            begin(id: e.id, at: e.point, ctx: ctx)
        case .moved:
            guard let s = active[e.id] else { return }
            trackSpeed(id: e.id, p: e.point, time: e.time)
            extend(s, id: e.id, screen: e.point, ctx: ctx)
        case .ended:
            if let s = active[e.id] {
                playRelease(brush: s.brush, id: e.id, at: e.point)
                s.active = false
                if s.kept && s.pts.isEmpty {
                    kept.removeAll { $0 === s }
                }
            }
            active[e.id] = nil
            heads[e.id] = nil
            lastPos[e.id] = nil
            lastTime[e.id] = nil
            speed[e.id] = nil
        }
    }

    private func trackSpeed(id: Int, p: CGPoint, time: TimeInterval) {
        guard let lp = lastPos[id], let lt = lastTime[id] else {
            lastPos[id] = p
            lastTime[id] = time
            return
        }
        let dtT: TimeInterval = time - lt
        if dtT > 0.0005 {
            let inst: CGFloat = min(lp.distance(to: p) / CGFloat(dtT), 4000)
            let old: CGFloat = speed[id] ?? 0
            speed[id] = old * 0.75 + inst * 0.25
            lastPos[id] = p
            lastTime[id] = time
        }
    }

    private func begin(id: Int, at screen: CGPoint, ctx: PlayContext) {
        let brush = validBrush(ctx.choice)
        var makeKept = keep
        if keep && keptPoints >= LTConst.keptCap {
            makeKept = false
            if !fullWarned {
                fullWarned = true
                ctx.showToast("Your picture is full. Save it or clear to keep going")
            }
        }
        if makeKept {
            if kept.isEmpty { refSize = size }
            let q = toDrawing(screen)
            if !insideDrawing(q) { return }   // letterbox margin
        }

        let stroke = LTStroke(brush: brush, kept: makeKept, hueBase: Double.random(in: 0..<1), sym: symmetry)
        if makeKept {
            let wasEmpty = kept.isEmpty
            kept.append(stroke)
            if wasEmpty { ctx.bumpTools() }
        } else {
            fading.append(stroke)
        }
        active[id] = stroke
        addPoint(stroke, screen: screen)
        heads[id] = LTHead(p: screen, hue: stroke.pts.last?.hue ?? stroke.hueBase)

        let startHue: Double = stroke.pts.last?.hue ?? stroke.hueBase
        burst(at: screen, hue: startHue, count: 10)
        if blooms.count >= 16 { blooms.removeFirst() }
        blooms.append(LTBloom(p: screen, born: simTime, hue: startHue, sym: stroke.sym))
        auraPulse = min(1, auraPulse + 0.35)
        playSound(brush: brush, id: id, at: screen, force: true)
        if stroke.sym > 1 {
            // Mirrored and kaleidoscope strokes start with a soft harmony a few steps above.
            let h: CGFloat = max(size.height, 1)
            let height: CGFloat = 1 - clamp(screen.y / h, 0, 1)
            let midi: Int = Music.pentatonicNote(height, base: 72, octaves: 2)
            let harmony: Int = Music.pentatonicShift(midi, by: stroke.sym == 2 ? 2 : 3)
            SoundEngine.shared.playLater(0.05, .shimmer, freq: Music.freq(harmony), gain: 0.06)
        }
    }

    private func extend(_ s: LTStroke, id: Int, screen: CGPoint, ctx: PlayContext) {
        let hueNow = s.pts.last?.hue ?? s.hueBase
        heads[id] = LTHead(p: screen, hue: hueNow)

        if s.kept {
            if keptPoints >= LTConst.keptCap {
                if !fullWarned {
                    fullWarned = true
                    ctx.showToast("Your picture is full. Save it or clear to keep going")
                }
                return
            }
            let q = toDrawing(screen)
            if !insideDrawing(q) { return }
        }
        if addPoint(s, screen: screen) {
            if Int.random(in: 0..<3) == 0 {
                burst(at: screen, hue: s.pts.last?.hue ?? hueNow, count: 1)
            }
            // The stars brush rings a bell exactly when a star is placed.
            let marked: Bool = s.brush == "stars" && (s.pts.last?.mark ?? false)
            playSound(brush: s.brush, id: id, at: screen, force: marked)
        }
    }

    /// Adds a point (converted to the stroke's space). Returns false when too close to the last one.
    @discardableResult
    private func addPoint(_ s: LTStroke, screen: CGPoint) -> Bool {
        let q: CGPoint = s.kept ? toDrawing(screen) : screen
        let spacing: CGFloat = (s.brush == "glitter") ? 5 : 3
        var dist: CGFloat = 0
        if let last = s.pts.last {
            dist = last.p.distance(to: q)
            if dist < spacing { return false }
        }
        s.travel += dist
        s.sinceMark += dist

        var hue: Double = s.hueBase
        var mark = false
        let travel = Double(s.travel)
        switch s.brush {
        case "rainbow":
            hue = s.hueBase + travel / 700.0
        case "stars":
            if s.sinceMark >= 38 {
                mark = true
                s.sinceMark = 0
                s.markCount += 1
            }
            hue = s.hueBase + Double(s.markCount) * 0.11
        case "glitter":
            let hues: [Double] = [0.80, 0.88, 0.95, 0.55, 0.13, 0.72]
            hue = hues[Int.random(in: 0..<hues.count)]
        default: // ribbon
            hue = s.hueBase + travel / 1400.0
        }

        let pt = LTPoint(p: q, t: simTime, hue: hue, mark: mark,
                         jx: rand(-16, 16), jy: rand(-16, 16),
                         sz: rand(0, 1), ph: rand(0, 6.28))
        s.pts.append(pt)
        if s.kept {
            keptPoints += s.sym
        } else {
            trimFading()
        }
        return true
    }

    private func trimFading() {
        // Symmetric strokes are drawn several times, so each of their points counts that many times.
        var total = 0
        for s in fading { total += s.pts.count * s.sym }
        if total <= LTConst.maxFadingPoints { return }
        // Drop the oldest non-empty stroke's earliest points.
        if let first = fading.first(where: { !$0.pts.isEmpty }) {
            let excess: Int = total - LTConst.maxFadingPoints
            let k = min(first.pts.count, (excess + first.sym - 1) / first.sym)
            first.pts.removeFirst(k)
        }
    }

    private func burst(at p: CGPoint, hue: Double, count: Int) {
        for _ in 0..<count {
            if sparks.count >= LTConst.maxSparks { sparks.removeFirst() }
            let a = rand(0, 6.28)
            let sp = rand(20, 90)
            let v = CGPoint(x: cos(a) * sp, y: sin(a) * sp)
            let s = LTSpark(p: p, v: v, born: simTime, life: TimeInterval(rand(0.6, 1.1)),
                            hue: hue + Double(rand(-0.05, 0.05)), size: rand(3, 7), rot: rand(0, 6.28))
            sparks.append(s)
        }
    }

    private func playSound(brush: String, id: Int, at p: CGPoint, force: Bool) {
        let h: CGFloat = max(size.height, 1)
        let w: CGFloat = max(size.width, 1)
        let height: CGFloat = 1 - clamp(p.y / h, 0, 1)
        let pan: CGFloat = clamp(p.x / w, 0, 1) * 2 - 1
        let sp: CGFloat = speed[id] ?? 0
        let fast: CGFloat = clamp(sp / 1600, 0, 1)
        let engine = SoundEngine.shared

        // A soft shimmer follows the finger: louder and brighter the faster it moves, never more than ~3 a second.
        if !force && fast > 0.08 && throttle.allow("lt.shimmer\(id)", gap: 0.32) {
            let midi = Music.pentatonicNote(height, base: 84, octaves: 1)
            engine.play(.shimmer, freq: Music.freq(midi), gain: Float(0.03 + 0.08 * fast), pan: pan)
        }

        // Notes come a little quicker when the finger is quick (but never machine-gun).
        let baseGap: TimeInterval = (brush == "ribbon") ? 0.35 : 0.14
        let gap: TimeInterval = brush == "stars" ? 0.12 : max(0.07, baseGap - TimeInterval(fast) * 0.07)
        let key: String = "lt\(id)"
        if force {
            _ = throttle.allow(key, gap: 0)
        } else {
            if brush == "stars" { return }   // stars only sing when a star lands
            if !throttle.allow(key, gap: gap) { return }
        }
        let lift = Float(0.75 + 0.45 * fast)
        switch brush {
        case "rainbow":
            let midi = Music.pentatonicNote(height, base: 72, octaves: 2)
            engine.play(.sparkle, freq: Music.freq(midi), gain: 0.26 * lift, pan: pan)
            if Int.random(in: 0..<3) == 0 {
                engine.play(.glass, freq: Music.freq(midi + 12), gain: 0.07 * lift, pan: -pan * 0.5)
            }
        case "stars":
            let midi = Music.pentatonicNote(height, base: 60, octaves: 2)
            engine.play(.bell, freq: Music.freq(midi), gain: 0.34, pan: pan)
            engine.play(.sparkle, freq: Music.freq(midi + 24), gain: 0.07, pan: -pan * 0.5)
        case "glitter":
            let midi = Music.pentatonicNote(height, base: 84, octaves: 2)
            engine.play(.glass, freq: Music.freq(midi), gain: 0.2 * lift, pan: pan)
            engine.play(.fizz, freq: 2600, gain: 0.05 + 0.06 * Float(fast), pan: pan, param: 0.25)
        default:
            let midi = Music.pentatonicNote(height, base: 48, octaves: 2)
            engine.play(.pad, freq: Music.freq(midi), gain: 0.28, pan: pan)
            // Ribbons swish through the air; the swish brightens with speed.
            engine.play(.whoosh, freq: Float(300 + 500 * fast), gain: Float(0.04 + 0.08 * fast), pan: pan, param: 0.5)
        }
    }

    /// Lifting a finger leaves a gentle twinkle that fades into the night.
    private func playRelease(brush: String, id: Int, at p: CGPoint) {
        guard throttle.allow("lt.release", gap: 0.1) else { return }
        let h: CGFloat = max(size.height, 1)
        let w: CGFloat = max(size.width, 1)
        let height: CGFloat = 1 - clamp(p.y / h, 0, 1)
        let pan: CGFloat = clamp(p.x / w, 0, 1) * 2 - 1
        let midi = Music.pentatonicNote(height, base: brush == "ribbon" ? 72 : 84, octaves: 1)
        SoundEngine.shared.play(.sparkle, freq: Music.freq(midi), gain: 0.1, pan: pan)
        SoundEngine.shared.playLater(0.09, .sparkle, freq: Music.freq(Music.pentatonicShift(midi, by: 2)), gain: 0.06, pan: -pan * 0.6)
    }

    // MARK: Drawing

    func draw(_ gc: inout GraphicsContext, size: CGSize) {
        drawBackground(&gc, size: size, live: true)
        drawSymmetryGuide(&gc, size: size)

        if !kept.isEmpty {
            var kg = gc
            let o = fitOffset()
            let s = fitScale()
            kg.translateBy(x: o.x, y: o.y)
            kg.scaleBy(x: s, y: s)
            let kc = CGPoint(x: refSize.width * 0.5, y: refSize.height * 0.5)
            drawStrokes(kept, in: &kg, fade: false, center: kc)
        }
        let sc = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        if !fading.isEmpty {
            drawStrokes(fading, in: &gc, fade: true, center: sc)
        }
        drawBlooms(&gc, center: sc)
        drawSparks(&gc, center: sc)
        drawHeads(&gc, center: sc)
    }

    /// Kept drawing only, for saving. Uses the same fit as on screen.
    func drawSnapshot(_ gc: inout GraphicsContext, size: CGSize) {
        drawBackground(&gc, size: size, live: false)
        if kept.isEmpty { return }
        var kg = gc
        let o = fitOffset()
        let s = fitScale()
        kg.translateBy(x: o.x, y: o.y)
        kg.scaleBy(x: s, y: s)
        let kc = CGPoint(x: refSize.width * 0.5, y: refSize.height * 0.5)
        drawStrokes(kept, in: &kg, fade: false, center: kc)
    }

    private func drawBackground(_ gc: inout GraphicsContext, size: CGSize, live: Bool) {
        let rect = CGRect(origin: .zero, size: size)
        let bg = Gradient(colors: [Color(hex: 0x1D0950), Color(hex: 0x33106E), Color(hex: 0x12053A)])
        gc.fill(Path(rect), with: .linearGradient(bg, startPoint: .zero,
                                                  endPoint: CGPoint(x: size.width * 0.35, y: size.height)))

        // Three soft nebula glows that drift very slowly and brighten a little as you draw.
        let drift: Double = (live && !reduceMotion) ? simTime : 0
        let r1: CGFloat = max(size.width, size.height) * 0.55
        let glow: Double = 1 + 0.35 * Double(auraPulse)
        let dx1: CGFloat = CGFloat(sin(drift * 0.05)) * size.width * 0.05
        let dy1: CGFloat = CGFloat(cos(drift * 0.04)) * size.height * 0.04
        let c1 = CGPoint(x: size.width * 0.22 + dx1, y: size.height * 0.28 + dy1)
        let g1 = Gradient(colors: [Color(hex: 0x8A3BFF, opacity: 0.36 * glow), Color(hex: 0x8A3BFF, opacity: 0)])
        gc.fill(Path(rect), with: .radialGradient(g1, center: c1, startRadius: 0, endRadius: r1))
        let dx2: CGFloat = CGFloat(cos(drift * 0.045)) * size.width * 0.05
        let c2 = CGPoint(x: size.width * 0.82 + dx2, y: size.height * 0.78)
        let g2 = Gradient(colors: [Color(hex: 0xFF4FB0, opacity: 0.26 * glow), Color(hex: 0xFF4FB0, opacity: 0)])
        gc.fill(Path(rect), with: .radialGradient(g2, center: c2, startRadius: 0, endRadius: r1 * 0.8))
        let dy3: CGFloat = CGFloat(sin(drift * 0.035 + 1.3)) * size.height * 0.05
        let c3 = CGPoint(x: size.width * 0.7, y: size.height * 0.18 + dy3)
        let g3 = Gradient(colors: [Color(hex: 0x24D4FF, opacity: 0.16 * glow), Color(hex: 0x24D4FF, opacity: 0)])
        gc.fill(Path(rect), with: .radialGradient(g3, center: c3, startRadius: 0, endRadius: r1 * 0.6))

        // Faint twinkling stars, on a layer that leans gently with the fingers.
        let twinkleOn = live && !reduceMotion
        let px: CGPoint = live ? parallax : .zero
        for st in bgStars {
            var tw: CGFloat = 1
            if twinkleOn {
                tw = 0.6 + 0.4 * CGFloat(sin(simTime * 1.4 + Double(st.phase)))
            }
            let depth: CGFloat = 0.4 + st.r * 0.4
            let c = CGPoint(x: st.x * size.width + px.x * depth, y: st.y * size.height + px.y * depth)
            let a = Double(st.base * tw)
            gc.fill(Shapes.circle(c, st.r), with: .color(Color.white.opacity(a)))
        }

        // Floating motes (nearer, so they lean a little more).
        if live {
            var mg = gc
            mg.blendMode = .plusLighter
            for m in motes {
                let c = CGPoint(x: m.x * size.width + px.x * 1.6, y: m.y * size.height + px.y * 1.6)
                let pulse: CGFloat = reduceMotion ? 1 : (0.7 + 0.3 * CGFloat(sin(simTime * 0.9 + Double(m.phase))))
                let rr: CGFloat = m.r * 4
                let grad = Gradient(colors: [Color.hue(m.hue, s: 0.6, b: 1, opacity: Double(0.4 * pulse)),
                                             Color.hue(m.hue, s: 0.6, b: 1, opacity: 0)])
                mg.fill(Shapes.circle(c, rr), with: .radialGradient(grad, center: c, startRadius: 0, endRadius: rr))
            }
        }
    }

    /// Faint lines showing the mirror or kaleidoscope, so a child can see where the copies will appear.
    private func drawSymmetryGuide(_ gc: inout GraphicsContext, size: CGSize) {
        if symmetry <= 1 { return }
        let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let reach: CGFloat = max(size.width, size.height)
        var g = gc
        g.blendMode = .plusLighter
        var lines = Path()
        if symmetry == 2 {
            lines.move(to: CGPoint(x: c.x, y: 0))
            lines.addLine(to: CGPoint(x: c.x, y: size.height))
        } else {
            for k in 0..<symmetry {
                let a: CGFloat = CGFloat(k) * 2 * CGFloat.pi / CGFloat(symmetry) - CGFloat.pi / 2
                lines.move(to: c)
                lines.addLine(to: CGPoint(x: c.x + cos(a) * reach, y: c.y + sin(a) * reach))
            }
        }
        let breathe: Double = reduceMotion ? 1 : (0.75 + 0.25 * sin(simTime * 0.8))
        g.stroke(lines, with: .color(Color(hex: 0xC9B6FF, opacity: 0.09 * breathe)),
                 style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 10]))
        let hubR: CGFloat = min(size.width, size.height) * 0.05
        let hub = Gradient(colors: [Color(hex: 0xE9DDFF, opacity: 0.22 * breathe), Color(hex: 0xE9DDFF, opacity: 0)])
        g.fill(Shapes.circle(c, hubR), with: .radialGradient(hub, center: c, startRadius: 0, endRadius: hubR))
    }

    private func drawStrokes(_ list: [LTStroke], in g: inout GraphicsContext, fade: Bool, center: CGPoint) {
        // Glow pass: blurred, added light.
        var lg = g
        lg.blendMode = .plusLighter
        lg.drawLayer { layer in
            layer.addFilter(.blur(radius: 13))
            for s in list {
                for k in 0..<s.sym {
                    var copy = layer
                    if k > 0 { copy.concatenate(self.symTransform(k, s.sym, center)) }
                    self.drawStroke(s, in: &copy, glow: true, fade: fade)
                }
            }
        }
        // Crisp core pass.
        for s in list {
            for k in 0..<s.sym {
                var copy = g
                if k > 0 { copy.concatenate(symTransform(k, s.sym, center)) }
                drawStroke(s, in: &copy, glow: false, fade: fade)
            }
        }
    }

    private func alpha(_ p: LTPoint, fade: Bool) -> Double {
        if !fade { return 1 }
        let age: Double = simTime - p.t
        let a: Double = 1 - age / fadeLife
        return min(max(a, 0), 1)
    }

    private func drawStroke(_ s: LTStroke, in g: inout GraphicsContext, glow: Bool, fade: Bool) {
        if s.pts.isEmpty { return }
        switch s.brush {
        case "stars": drawStars(s, in: &g, glow: glow, fade: fade)
        case "glitter": drawGlitter(s, in: &g, glow: glow, fade: fade)
        case "ribbon": drawRibbon(s, in: &g, glow: glow, fade: fade)
        default: drawRainbow(s, in: &g, glow: glow, fade: fade)
        }
    }

    // Rainbow: thick glowing hue-cycling line with a bright core.
    private func drawRainbow(_ s: LTStroke, in g: inout GraphicsContext, glow: Bool, fade: Bool) {
        let pts = s.pts
        if pts.count == 1 {
            let p0 = pts[0]
            let a = alpha(p0, fade: fade)
            let r: CGFloat = glow ? 16 : 6
            let col = Color.hue(p0.hue, s: glow ? 0.9 : 0.7, b: 1, opacity: a)
            g.fill(Shapes.circle(p0.p, r), with: .color(col))
            return
        }
        let glowStyle = StrokeStyle(lineWidth: 30, lineCap: .round, lineJoin: .round)
        let coreStyle = StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round)
        let hotStyle = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
        let chunk = 4
        var i = 0
        while i < pts.count - 1 {
            let end = min(i + chunk, pts.count - 1)
            var path = Path()
            path.move(to: pts[i].p)
            var j = i + 1
            while j <= end {
                path.addLine(to: pts[j].p)
                j += 1
            }
            let mid = pts[(i + end) / 2]
            let a = alpha(mid, fade: fade)
            if a > 0.01 {
                if glow {
                    g.stroke(path, with: .color(Color.hue(mid.hue, s: 0.95, b: 1, opacity: 0.85 * a)), style: glowStyle)
                } else {
                    g.stroke(path, with: .color(Color.hue(mid.hue, s: 0.72, b: 1, opacity: a)), style: coreStyle)
                    g.stroke(path, with: .color(Color.white.opacity(0.85 * a)), style: hotStyle)
                }
            }
            i = end
        }
    }

    // Stars: spaced, gently rotating 5-point stars with glow.
    private func drawStars(_ s: LTStroke, in g: inout GraphicsContext, glow: Bool, fade: Bool) {
        let pts = s.pts
        let spin: CGFloat = reduceMotion ? 0 : CGFloat(simTime) * 0.9

        if glow && pts.count > 1 {
            // A faint thread of light linking the stars.
            var thread = Path()
            thread.move(to: pts[0].p)
            for k in 1..<pts.count { thread.addLine(to: pts[k].p) }
            let a = alpha(pts[pts.count - 1], fade: fade)
            let col = Color.hue(s.hueBase + 0.1, s: 0.6, b: 1, opacity: 0.35 * a)
            g.stroke(thread, with: .color(col), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        }

        var sg = g
        sg.blendMode = .plusLighter
        for p in pts where p.mark {
            let a = alpha(p, fade: fade)
            if a < 0.01 { continue }
            let outer: CGFloat = 16 + p.sz * 9
            let dir: CGFloat = p.jx >= 0 ? 1 : -1
            let rot: CGFloat = p.ph + spin * dir
            if glow {
                let path = Shapes.star(center: p.p, outer: outer * 1.6, inner: outer * 0.8, points: 5, rotation: rot)
                sg.fill(path, with: .color(Color.hue(p.hue, s: 0.9, b: 1, opacity: a)))
            } else {
                let path = Shapes.star(center: p.p, outer: outer, inner: outer * 0.45, points: 5, rotation: rot)
                let grad = Gradient(colors: [Color.white.opacity(a),
                                             Color.hue(p.hue, s: 0.45, b: 1, opacity: a),
                                             Color.hue(p.hue, s: 0.9, b: 1, opacity: a)])
                sg.fill(path, with: .radialGradient(grad, center: p.p, startRadius: 0, endRadius: outer))
                sg.stroke(path, with: .color(Color.white.opacity(0.55 * a)),
                          style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
    }

    // Glitter: many twinkling 4-point sparkles scattered along the path.
    private func drawGlitter(_ s: LTStroke, in g: inout GraphicsContext, glow: Bool, fade: Bool) {
        var sg = g
        sg.blendMode = .plusLighter
        let t = simTime
        for p in s.pts {
            let a0 = alpha(p, fade: fade)
            if a0 < 0.01 { continue }
            var tw: Double = 0.85
            if !reduceMotion {
                tw = 0.5 + 0.5 * sin(t * 5.0 + Double(p.ph))
            }
            let a: Double = a0 * (0.35 + 0.65 * tw)
            let c = CGPoint(x: p.p.x + p.jx, y: p.p.y + p.jy)
            let size: CGFloat = 3 + p.sz * 6
            if glow {
                sg.fill(Shapes.circle(c, size * 1.3), with: .color(Color.hue(p.hue, s: 0.8, b: 1, opacity: a)))
            } else {
                let path = Shapes.sparkle(center: c, size: size, rotation: p.ph)
                sg.fill(path, with: .color(Color.hue(p.hue, s: 0.35, b: 1, opacity: a)))
                sg.fill(Shapes.circle(c, size * 0.22), with: .color(Color.white.opacity(a)))
            }
        }
    }

    // Ribbon: wide translucent flowing band with a shifting gradient.
    private func drawRibbon(_ s: LTStroke, in g: inout GraphicsContext, glow: Bool, fade: Bool) {
        let pts = s.pts
        let n = pts.count
        if n < 2 {
            let p0 = pts[0]
            let a = alpha(p0, fade: fade)
            g.fill(Shapes.circle(p0.p, 14), with: .color(Color.hue(p0.hue, s: 0.7, b: 1, opacity: 0.4 * a)))
            return
        }
        let wave: Double = reduceMotion ? 0 : simTime * 2.2
        let shift: Double = reduceMotion ? 0 : simTime * 0.04

        var left: [CGPoint] = []
        var right: [CGPoint] = []
        left.reserveCapacity(n)
        right.reserveCapacity(n)
        for i in 0..<n {
            let prev = pts[max(i - 1, 0)].p
            let next = pts[min(i + 1, n - 1)].p
            let d = CGPoint(x: next.x - prev.x, y: next.y - prev.y).normalized
            let normal = CGPoint(x: -d.y, y: d.x)
            let wv: CGFloat = CGFloat(sin(Double(i) * 0.16 + wave))
            var half: CGFloat = 15 + 6 * wv
            let fromStart = CGFloat(i) / 5
            let fromEnd = CGFloat(n - 1 - i) / 5
            let taper: CGFloat = min(1, min(fromStart, fromEnd) + 0.25)
            half = half * taper
            let p = pts[i].p
            left.append(CGPoint(x: p.x + normal.x * half, y: p.y + normal.y * half))
            right.append(CGPoint(x: p.x - normal.x * half, y: p.y - normal.y * half))
        }

        let chunk = 6
        var i = 0
        while i < n - 1 {
            let end = min(i + chunk, n - 1)
            var poly = Path()
            poly.move(to: left[i])
            var j = i + 1
            while j <= end { poly.addLine(to: left[j]); j += 1 }
            j = end
            while j >= i { poly.addLine(to: right[j]); j -= 1 }
            poly.closeSubpath()

            let aStart = alpha(pts[i], fade: fade)
            let aEnd = alpha(pts[end], fade: fade)
            if aStart > 0.01 || aEnd > 0.01 {
                let k: Double = glow ? 0.55 : 0.42
                let c0 = Color.hue(pts[i].hue + shift, s: 0.75, b: 1, opacity: k * aStart)
                let c1 = Color.hue(pts[end].hue + shift, s: 0.75, b: 1, opacity: k * aEnd)
                let grad = Gradient(colors: [c0, c1])
                g.fill(poly, with: .linearGradient(grad, startPoint: pts[i].p, endPoint: pts[end].p))

                if !glow {
                    var center = Path()
                    center.move(to: pts[i].p)
                    var m = i + 1
                    while m <= end { center.addLine(to: pts[m].p); m += 1 }
                    let ca = 0.5 * min(aStart, aEnd)
                    g.stroke(center, with: .color(Color.white.opacity(ca)),
                             style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
            i = end
        }
    }

    private func drawSparks(_ gc: inout GraphicsContext, center: CGPoint) {
        if sparks.isEmpty { return }
        // Sparks follow the current mirror setting, but a kaleidoscope only echoes them twice to stay light.
        let copies: Int = symmetry == 6 ? 3 : symmetry
        let step: Int = symmetry == 6 ? 2 : 1
        for c in 0..<copies {
            var sg = gc
            sg.blendMode = .plusLighter
            if c > 0 { sg.concatenate(symTransform(c * step, symmetry, center)) }
            for s in sparks {
                let age: Double = simTime - s.born
                let k: Double = 1 - age / s.life
                if k <= 0 { continue }
                let size: CGFloat = s.size * CGFloat(0.5 + 0.5 * k)
                let path = Shapes.sparkle(center: s.p, size: size, rotation: s.rot)
                sg.fill(path, with: .color(Color.hue(s.hue, s: 0.4, b: 1, opacity: k)))
            }
        }
    }

    /// Rings of light that open where each stroke begins.
    private func drawBlooms(_ gc: inout GraphicsContext, center: CGPoint) {
        if blooms.isEmpty { return }
        let unit: CGFloat = min(size.width, size.height)
        for b in blooms {
            let k: CGFloat = clamp(CGFloat((simTime - b.born) / 0.9), 0, 1)
            let ease: CGFloat = 1 - (1 - k) * (1 - k)
            let r: CGFloat = unit * (0.02 + 0.09 * ease)
            let op: Double = Double(1 - k) * 0.7
            if op < 0.01 { continue }
            let width: CGFloat = 1.5 + 5 * (1 - k)
            for c in 0..<b.sym {
                var bg = gc
                bg.blendMode = .plusLighter
                if c > 0 { bg.concatenate(symTransform(c, b.sym, center)) }
                bg.stroke(Shapes.circle(b.p, r), with: .color(Color.hue(b.hue, s: 0.6, b: 1, opacity: op)), lineWidth: width)
                bg.stroke(Shapes.circle(b.p, r * 0.72), with: .color(Color.white.opacity(op * 0.4)), lineWidth: 1)
            }
        }
    }

    private func drawHeads(_ gc: inout GraphicsContext, center: CGPoint) {
        if heads.isEmpty { return }
        let pulse: CGFloat = reduceMotion ? 1 : (1 + 0.08 * CGFloat(sin(simTime * 6)))
        let r: CGFloat = 34 * pulse
        for (id, h) in heads {
            let copies: Int = active[id]?.sym ?? 1
            for c in 0..<copies {
                var hg = gc
                hg.blendMode = .plusLighter
                if c > 0 { hg.concatenate(symTransform(c, copies, center)) }
                let grad = Gradient(colors: [Color.white.opacity(0.8),
                                             Color.hue(h.hue, s: 0.75, b: 1, opacity: 0.4),
                                             Color.hue(h.hue, s: 0.75, b: 1, opacity: 0)])
                hg.fill(Shapes.circle(h.p, r), with: .radialGradient(grad, center: h.p, startRadius: 0, endRadius: r))
                hg.stroke(Shapes.circle(h.p, r * 0.55), with: .color(Color.hue(h.hue, s: 0.5, b: 1, opacity: 0.45)),
                          lineWidth: 1.5)
            }
        }
    }
}
