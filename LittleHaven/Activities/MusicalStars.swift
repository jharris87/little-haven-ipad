import SwiftUI

// MARK: - Musical Stars (spec 4.4)

struct MusicalStarsView: View {
    let ctx: PlayContext
    @State private var sim = MSSim()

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
            SoundEngine.shared.setActivityAmbience([.night: 0.5, .crickets: 0.16])
        }
        .onChange(of: ctx.choice) { _, _ in
            sim.reset()
            registerTools()
        }
        .onDisappear { sim.cancelTune() }
    }

    private func registerTools() {
        let sim = self.sim
        let ctx = self.ctx

        let chord = ToolItem(id: "chord", title: "Play a chord", symbol: "music.quarternote.3", action: {
            if ctx.paused { return }
            sim.playChord(ctx: ctx)
        })
        let tune = ToolItem(id: "tune", title: "Play a little tune", symbol: "music.note.list", action: {
            if ctx.paused { return }
            sim.playTune(ctx: ctx)
        })
        let one = ToolItem(id: "star", title: "Play a star", symbol: "star.fill", action: {
            if ctx.paused { return }
            sim.playRandomStar(ctx: ctx)
        })
        let fresh = ToolItem(id: "fresh", title: "Start fresh", symbol: "arrow.counterclockwise", action: {
            sim.reset()
        })
        ctx.tools = [chord, tune, one, fresh]
        ctx.bumpTools()
    }
}

// MARK: - Model

private enum MSConst {
    static let midis: [Int] = [60, 62, 64, 67, 69, 72, 74, 76, 79]
    static let maxParticles: Int = 320
    static let maxRings: Int = 40
    static let maxFingers: Int = 5
}

private struct MSStar {
    var center: CGPoint = .zero
    var hue: Double = 0
    var swell: CGFloat = 0        // 0...1, decays after a hit
    var flash: CGFloat = 0        // brightness boost, decays
    var litUntil: TimeInterval = 0
    var phase: CGFloat = 0
    var hitAt: TimeInterval = -100   // for squash and stretch
}

/// A line of light joining two stars played one after the other.
private struct MSLink {
    var a: Int
    var b: Int
    var born: TimeInterval
    var group: Int
    var shine: TimeInterval = -100   // when its constellation completed and sang
}

private struct MSRing {
    var center: CGPoint
    var born: TimeInterval
    var hue: Double
    var base: CGFloat
}

private struct MSParticle {
    var p: CGPoint
    var v: CGPoint
    var born: TimeInterval
    var life: TimeInterval
    var hue: Double
    var size: CGFloat
    var rot: CGFloat
}

private struct MSBgStar {
    var x: CGFloat
    var y: CGFloat
    var r: CGFloat
    var base: CGFloat
    var phase: CGFloat
    var speed: CGFloat
}

private struct MSCloud {
    var x: CGFloat
    var y: CGFloat
    var r: CGFloat
    var hue: Double
    var vx: CGFloat
    var vy: CGFloat
}

private struct MSShooting {
    var start: CGPoint
    var dir: CGPoint
    var born: TimeInterval
    var life: TimeInterval
    var length: CGFloat
}

// MARK: - Simulation

private final class MSSim {
    var clock = SimClock()
    var size: CGSize = .zero
    var simTime: TimeInterval = 0
    var reduceMotion: Bool = false

    var stars: [MSStar] = []
    var radius: CGFloat = 60
    var fingers: [Int: Int] = [:]     // touch id -> star index (-1 = none)
    var rings: [MSRing] = []
    var particles: [MSParticle] = []
    var bgStars: [MSBgStar] = []
    var clouds: [MSCloud] = []
    var shooting: MSShooting? = nil
    var nextShoot: TimeInterval = 8
    var tuneToken: Int = 0
    let throttle = Throttle()

    // Constellations: stars played in a row are linked; three or more sing together as a chord.
    var links: [MSLink] = []
    var chain: [Int] = []
    var chainLast: TimeInterval = 0
    var chainGroup: Int = 0
    var lastInstrument: Instrument = .chimes

    // Aurora: soft curtains of light that brighten and take on colour as stars are played.
    var auroraEnergy: CGFloat = 0
    var auroraHue: Double = 0.42
    var auroraTarget: Double = 0.42
    var auroraClock: Double = 0
    var holdTick: TimeInterval = 0

    init() {
        for i in 0..<MSConst.midis.count {
            var s = MSStar()
            s.hue = Double(i) / Double(MSConst.midis.count)
            s.phase = CGFloat(i) * 0.83
            stars.append(s)
        }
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
        let w: CGFloat = newSize.width
        let h: CGFloat = newSize.height
        let count = stars.count
        let byWidth: CGFloat = w / CGFloat(count) * 0.40
        let byHeight: CGFloat = h * 0.10
        radius = clamp(min(byWidth, byHeight), 34, 78)

        // A graceful arc: low notes on the left, rising to the middle and gently back down.
        for i in 0..<count {
            let t: CGFloat = CGFloat(i) / CGFloat(count - 1)
            let x: CGFloat = w * (0.09 + 0.82 * t)
            let lift: CGFloat = CGFloat(sin(Double(t) * Double.pi))
            let tilt: CGFloat = (0.5 - t) * 0.10      // the right end sits a little higher
            let y: CGFloat = h * (0.70 - 0.36 * lift + tilt * 0.5)
            stars[i].center = CGPoint(x: x, y: y)
        }

        if bgStars.isEmpty {
            for _ in 0..<150 {
                let b = MSBgStar(x: rand(0, 1), y: rand(0, 1), r: rand(0.5, 1.8),
                                 base: rand(0.25, 0.85), phase: rand(0, 6.28), speed: rand(0.6, 2.2))
                bgStars.append(b)
            }
        }
        if clouds.isEmpty {
            let hues: [Double] = [0.78, 0.88, 0.58, 0.95, 0.70, 0.50]
            for i in 0..<hues.count {
                let c = MSCloud(x: rand(0.05, 0.95), y: rand(0.05, 0.9), r: rand(0.28, 0.45),
                                hue: hues[i], vx: rand(-0.006, 0.006), vy: rand(-0.004, 0.004))
                clouds.append(c)
            }
        }
    }

    func reset() {
        cancelTune()
        fingers.removeAll()
        rings.removeAll()
        particles.removeAll()
        links.removeAll()
        chain.removeAll()
        auroraEnergy = 0
        for i in 0..<stars.count {
            stars[i].swell = 0
            stars[i].flash = 0
            stars[i].litUntil = 0
        }
    }

    func cancelTune() {
        tuneToken += 1
    }

    private func step(dt: TimeInterval) {
        simTime += dt
        let fdt = CGFloat(dt)
        let motion: CGFloat = reduceMotion ? 0 : 1

        for i in 0..<stars.count {
            stars[i].swell = max(0, stars[i].swell - fdt * 2.2)
            stars[i].flash = max(0, stars[i].flash - fdt * 1.4)
        }

        // Nebula clouds drift slowly and wrap.
        if motion > 0 {
            for i in 0..<clouds.count {
                clouds[i].x += clouds[i].vx * fdt
                clouds[i].y += clouds[i].vy * fdt
                if clouds[i].x < -0.3 { clouds[i].x = 1.3 }
                if clouds[i].x > 1.3 { clouds[i].x = -0.3 }
                if clouds[i].y < -0.3 { clouds[i].y = 1.2 }
                if clouds[i].y > 1.3 { clouds[i].y = -0.2 }
            }
        }

        // Particles drift upward and fade.
        var alive: [MSParticle] = []
        alive.reserveCapacity(particles.count)
        let driftScale: CGFloat = reduceMotion ? 0.35 : 1
        for var p in particles {
            if simTime - p.born < p.life {
                let damp: CGFloat = 0.965
                p.v = CGPoint(x: p.v.x * damp, y: p.v.y * damp - 26 * fdt)
                p.p = CGPoint(x: p.p.x + p.v.x * fdt * driftScale, y: p.p.y + p.v.y * fdt * driftScale)
                p.rot += fdt * 1.5 * motion
                alive.append(p)
            }
        }
        particles = alive

        let nowT = simTime
        rings.removeAll { nowT - $0.born > 1.1 }

        // Aurora: brightness eases away; colour glides toward the last star played.
        if motion > 0 { auroraClock += dt }
        auroraEnergy = max(0, auroraEnergy - fdt * 0.16)
        var dh: Double = auroraTarget - auroraHue
        dh -= (dh + 0.5).rounded(.down)
        auroraHue += dh * min(1, dt * 0.6)
        if auroraHue > 1 { auroraHue -= 1 }
        if auroraHue < 0 { auroraHue += 1 }

        // Constellation lines fade; ones that sang last a little longer.
        links.removeAll { l in
            let life: TimeInterval = l.shine > 0 ? 5.5 : 4.0
            return nowT - l.born > life
        }
        if !chain.isEmpty && simTime - chainLast > 1.0 && !fingerOnStar() {
            if Set(chain).count >= 3 { resolveConstellation() }
            chain.removeAll()
        }

        // A star held down keeps softly ringing, like a sustained chime.
        if simTime >= holdTick {
            holdTick = simTime + 1.3
            for (_, i) in fingers where i >= 0 && i < stars.count {
                if simTime - stars[i].hitAt > 0.8 { sustain(i) }
            }
        }

        // Shooting stars (never in reduce motion).
        if let s = shooting, simTime - s.born > s.life { shooting = nil }
        if reduceMotion {
            shooting = nil
        } else if shooting == nil && simTime >= nextShoot && size.width > 1 {
            let start = CGPoint(x: rand(0.1, 0.7) * size.width, y: rand(0.02, 0.25) * size.height)
            let ang: CGFloat = rand(0.35, 0.65)
            let dir = CGPoint(x: cos(ang), y: sin(ang))
            shooting = MSShooting(start: start, dir: dir, born: simTime, life: 1.3, length: size.width * 0.45)
            // A shooting star sighs across the sky with a soft falling sparkle.
            let pan: CGFloat = clamp(start.x / size.width, 0, 1) * 2 - 1
            let engine = SoundEngine.shared
            engine.play(.whoosh, freq: 1100, gain: 0.05, pan: pan, param: 1.2)
            let fall: [Int] = [96, 93, 91, 88]
            for (k, m) in fall.enumerated() {
                engine.playLater(0.1 + Double(k) * 0.12, .sparkle, freq: Music.freq(m), gain: 0.05,
                                 pan: clamp(pan + CGFloat(k) * 0.2, -1, 1))
            }
            nextShoot = simTime + TimeInterval(rand(7, 15))
        }
    }

    // MARK: Touch

    private func starIndex(at p: CGPoint) -> Int {
        var best = -1
        var bestD: CGFloat = radius * 1.3
        for i in 0..<stars.count {
            let d = stars[i].center.distance(to: p)
            if d < bestD {
                bestD = d
                best = i
            }
        }
        return best
    }

    func touch(_ e: TouchEvent, ctx: PlayContext) {
        guard size.width > 1 else { return }
        switch e.phase {
        case .began:
            if fingers.count >= MSConst.maxFingers { return }
            let i = starIndex(at: e.point)
            fingers[e.id] = i
            if i >= 0 {
                hit(i, ctx: ctx, gain: 0.8)
                addToChain(i)
            } else if throttle.allow("ms.sky", gap: 0.15) {
                // Touching the empty sky makes a faint, faraway twinkle.
                let h: CGFloat = max(size.height, 1)
                let midi = Music.pentatonicNote(1 - clamp(e.point.y / h, 0, 1), base: 84, octaves: 1)
                let pan: CGFloat = clamp(e.point.x / size.width, 0, 1) * 2 - 1
                SoundEngine.shared.play(.sparkle, freq: Music.freq(midi), gain: 0.08, pan: pan)
            }
        case .moved:
            guard let old = fingers[e.id] else { return }
            let i = starIndex(at: e.point)
            if i != old {
                fingers[e.id] = i
                if i >= 0 {
                    hit(i, ctx: ctx, gain: 0.75)
                    addToChain(i)
                }
            }
        case .ended:
            if let i = fingers[e.id], i >= 0, i < stars.count, throttle.allow("ms.release", gap: 0.12) {
                // Letting go of a star leaves a soft echo an octave up.
                let pan: CGFloat = clamp(stars[i].center.x / size.width, 0, 1) * 2 - 1
                SoundEngine.shared.play(.shimmer, freq: Music.freq(MSConst.midis[i] + 12), gain: 0.06, pan: -pan * 0.5)
            }
            fingers[e.id] = nil
        }
    }

    private func instrument(_ ctx: PlayContext) -> Instrument {
        return Instrument(rawValue: ctx.choice) ?? .chimes
    }

    func hit(_ i: Int, ctx: PlayContext, gain: Float) {
        guard i >= 0, i < stars.count, size.width > 1 else { return }
        let c = stars[i].center
        let pan: CGFloat = clamp(c.x / size.width, 0, 1) * 2 - 1
        let inst = instrument(ctx)
        let midi = MSConst.midis[i]
        let engine = SoundEngine.shared
        engine.note(inst, midi: midi, gain: gain, pan: pan)
        // A quiet second layer per instrument gives each star more body; throttled so glissandos stay clear.
        if throttle.allow("ms.layer", gap: 0.18) {
            switch inst {
            case .chimes:
                engine.play(.shimmer, freq: Music.freq(midi + 12), gain: gain * 0.1, pan: -pan * 0.5)
            case .wooden:
                engine.play(.kalimba, freq: Music.freq(midi + 12), gain: gain * 0.16, pan: -pan * 0.5)
            case .harp:
                engine.play(.pad, freq: Music.freq(midi - 12), gain: gain * 0.1, pan: pan * 0.5)
            }
        }
        Haptics.tap()
        lastInstrument = inst

        if !reduceMotion { stars[i].swell = 1 }
        stars[i].flash = 1
        stars[i].hitAt = simTime
        auroraEnergy = min(1, auroraEnergy + 0.16)
        auroraTarget = stars[i].hue

        if rings.count >= MSConst.maxRings { rings.removeFirst() }
        rings.append(MSRing(center: c, born: simTime, hue: stars[i].hue, base: radius))

        for _ in 0..<14 {
            if particles.count >= MSConst.maxParticles { particles.removeFirst() }
            let a: CGFloat = rand(0, 6.28)
            let sp: CGFloat = rand(40, 140)
            let start = CGPoint(x: c.x + cos(a) * radius * 0.5, y: c.y + sin(a) * radius * 0.5)
            let v = CGPoint(x: cos(a) * sp, y: sin(a) * sp - 30)
            let hue: Double = stars[i].hue + Double(rand(-0.06, 0.06))
            let p = MSParticle(p: start, v: v, born: simTime, life: TimeInterval(rand(1.0, 1.8)),
                               hue: hue, size: rand(3, 8), rot: rand(0, 6.28))
            particles.append(p)
        }
    }

    private func light(_ i: Int, ctx: PlayContext, gain: Float, hold: TimeInterval) {
        guard i >= 0, i < stars.count else { return }
        stars[i].litUntil = simTime + hold
        hit(i, ctx: ctx, gain: gain)
    }

    func playChord(ctx: PlayContext) {
        // C - E - G
        light(0, ctx: ctx, gain: 0.6, hold: 0.9)
        light(2, ctx: ctx, gain: 0.6, hold: 0.9)
        light(3, ctx: ctx, gain: 0.6, hold: 0.9)
        // A warm low root and an airy top make the chord bloom.
        SoundEngine.shared.play(.pad, freq: Music.freq(48), gain: 0.2)
        SoundEngine.shared.playLater(0.12, .shimmer, freq: Music.freq(84), gain: 0.08)
    }

    func playRandomStar(ctx: PlayContext) {
        let i = Int.random(in: 0..<stars.count)
        light(i, ctx: ctx, gain: 0.8, hold: 0.5)
    }

    func playTune(ctx: PlayContext) {
        tuneToken += 1
        let token = tuneToken
        var idx = Int.random(in: 0..<4)
        var notes: [Int] = []
        for _ in 0..<6 {
            notes.append(idx)
            let move = [-2, -1, 1, 1, 2].randomElement() ?? 1
            idx = clamp(idx + move, 0, stars.count - 1)
        }
        notes[5] = [0, 3, 5].randomElement() ?? 0     // land on a home note

        for k in 0..<notes.count {
            let delay: Double = Double(k) * 0.42
            let note = notes[k]
            let isLast: Bool = k == notes.count - 1
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self else { return }
                if self.tuneToken != token || ctx.paused { return }
                self.light(note, ctx: ctx, gain: 0.75, hold: 0.45)
                if isLast {
                    // The tune lands home with a small cheerful flourish.
                    SoundEngine.shared.celebrate(base: 72)
                }
            }
        }
    }

    private func heldStars() -> [Int] {
        var set = Set<Int>()
        for (_, i) in fingers where i >= 0 { set.insert(i) }
        for i in 0..<stars.count where stars[i].litUntil > simTime { set.insert(i) }
        return set.sorted()
    }

    // MARK: Constellations

    private func fingerOnStar() -> Bool {
        for (_, i) in fingers where i >= 0 { return true }
        return false
    }

    /// Links a star played by a finger to the one played just before it.
    private func addToChain(_ i: Int) {
        guard i >= 0, i < stars.count else { return }
        if chain.isEmpty || simTime - chainLast > 1.0 {
            chain.removeAll()
            chainGroup += 1
        }
        if let last = chain.last, last != i {
            if links.count >= 24 { links.removeFirst() }
            links.append(MSLink(a: last, b: i, born: simTime, group: chainGroup))
        }
        if chain.last != i { chain.append(i) }
        if chain.count > 12 { chain.removeFirst() }
        chainLast = simTime
    }

    /// Three or more linked stars sing together: a strummed chord over a warm pad,
    /// and the constellation shines.
    private func resolveConstellation() {
        guard size.width > 1 else { return }
        var unique: [Int] = []
        for i in chain where !unique.contains(i) { unique.append(i) }
        unique.sort()
        if unique.count > 5 {
            // Keep an even spread of up to five notes.
            var picked: [Int] = []
            for k in 0..<5 {
                let idx: Int = k * (unique.count - 1) / 4
                if !picked.contains(unique[idx]) { picked.append(unique[idx]) }
            }
            unique = picked
        }
        guard let lowest = unique.first else { return }

        var cx: CGFloat = 0
        for i in unique { cx += stars[i].center.x }
        cx /= CGFloat(unique.count)
        let pan: CGFloat = clamp(cx / size.width, 0, 1) * 2 - 1

        let engine = SoundEngine.shared
        engine.play(.pad, freq: Music.freq(MSConst.midis[lowest] - 12), gain: 0.18, pan: pan * 0.5)
        engine.play(.boom, freq: Music.freq(MSConst.midis[lowest] - 24), gain: 0.08, pan: 0)
        for (k, i) in unique.enumerated() {
            let midi: Int = MSConst.midis[i]
            let p: CGFloat = clamp(stars[i].center.x / size.width, 0, 1) * 2 - 1
            let inst: Instrument = lastInstrument
            let delay: Double = 0.12 + Double(k) * 0.07
            engine.playLater(delay, inst.voice, freq: Music.freq(midi), gain: 0.42, pan: p)
        }
        let top: Int = MSConst.midis[unique[unique.count - 1]] + 12
        let tail: Double = 0.2 + Double(unique.count) * 0.07
        engine.playLater(tail, .shimmer, freq: Music.freq(top), gain: 0.1, pan: -pan * 0.5)
        engine.playLater(tail + 0.08, .sparkle, freq: Music.freq(Music.pentatonicShift(top, by: 2)), gain: 0.08, pan: pan)

        // Light every star of it briefly, and let the lines shine.
        for i in unique {
            stars[i].flash = 1
            stars[i].litUntil = max(stars[i].litUntil, simTime + 0.7)
            stars[i].hitAt = simTime + 0.12
        }
        for k in links.indices where links[k].group == chainGroup {
            links[k].born = simTime
            links[k].shine = simTime
            let a: CGPoint = stars[links[k].a].center
            let b: CGPoint = stars[links[k].b].center
            let puffs: Int = reduceMotion ? 2 : 6
            for n in 0..<puffs {
                if particles.count >= MSConst.maxParticles { particles.removeFirst() }
                let u: CGFloat = (CGFloat(n) + 0.5) / CGFloat(puffs)
                let p = a.lerp(to: b, u)
                let ang: CGFloat = rand(0, 6.28)
                let sp: CGFloat = rand(15, 55)
                let hue: Double = stars[links[k].a].hue + Double(u) * 0.1
                particles.append(MSParticle(p: p, v: CGPoint(x: cos(ang) * sp, y: sin(ang) * sp - 20),
                                            born: simTime, life: TimeInterval(rand(0.9, 1.6)),
                                            hue: hue, size: rand(3, 6), rot: rand(0, 6.28)))
            }
        }
        auroraEnergy = 1
        Haptics.tap()
    }

    /// A gentle ring that keeps a held star singing.
    private func sustain(_ i: Int) {
        guard size.width > 1 else { return }
        let pan: CGFloat = clamp(stars[i].center.x / size.width, 0, 1) * 2 - 1
        let midi: Int = MSConst.midis[i]
        SoundEngine.shared.play(.shimmer, freq: Music.freq(midi + 12), gain: 0.05, pan: pan)
        if !reduceMotion { stars[i].swell = max(stars[i].swell, 0.45) }
        if rings.count >= MSConst.maxRings { rings.removeFirst() }
        rings.append(MSRing(center: stars[i].center, born: simTime, hue: stars[i].hue, base: radius * 0.8))
        auroraEnergy = min(1, auroraEnergy + 0.06)
    }

    // MARK: Drawing

    func draw(_ gc: inout GraphicsContext, size: CGSize) {
        drawSky(&gc, size: size)
        drawAurora(&gc, size: size)
        drawMoon(&gc, size: size)
        drawHills(&gc, size: size)
        drawLinks(&gc)
        drawConstellation(&gc)
        drawRings(&gc)
        drawStars(&gc)
        drawParticles(&gc)
    }

    private func drawSky(_ gc: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        let sky = Gradient(colors: [Color(hex: 0x0A0626), Color(hex: 0x1E0C52), Color(hex: 0x3A1470)])
        gc.fill(Path(rect), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))

        // Nebula clouds
        let span: CGFloat = max(size.width, size.height)
        var cg = gc
        cg.blendMode = .plusLighter
        for c in clouds {
            let center = CGPoint(x: c.x * size.width, y: c.y * size.height)
            let r: CGFloat = c.r * span
            let grad = Gradient(colors: [Color.hue(c.hue, s: 0.8, b: 0.85, opacity: 0.22),
                                         Color.hue(c.hue + 0.05, s: 0.8, b: 0.7, opacity: 0.08),
                                         Color.hue(c.hue, s: 0.8, b: 0.7, opacity: 0)])
            cg.fill(Shapes.circle(center, r), with: .radialGradient(grad, center: center, startRadius: 0, endRadius: r))
        }

        // Twinkling background stars
        for b in bgStars {
            var tw: CGFloat = 1
            if !reduceMotion {
                let s: Double = sin(simTime * Double(b.speed) + Double(b.phase))
                tw = 0.55 + 0.45 * CGFloat(s)
            }
            let c = CGPoint(x: b.x * size.width, y: b.y * size.height)
            let a = Double(b.base * tw)
            gc.fill(Shapes.circle(c, b.r), with: .color(Color.white.opacity(a)))
        }

        // Shooting star
        if let s = shooting {
            let k: CGFloat = CGFloat((simTime - s.born) / s.life)
            let travel: CGFloat = s.length * k
            let head = CGPoint(x: s.start.x + s.dir.x * travel, y: s.start.y + s.dir.y * travel)
            let tailLen: CGFloat = min(travel, 160)
            let tail = CGPoint(x: head.x - s.dir.x * tailLen, y: head.y - s.dir.y * tailLen)
            let fade: Double = Double(sin(k * .pi))
            var path = Path()
            path.move(to: tail)
            path.addLine(to: head)
            let grad = Gradient(colors: [Color.white.opacity(0), Color.white.opacity(0.9 * fade)])
            cg.stroke(path, with: .linearGradient(grad, startPoint: tail, endPoint: head),
                      style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            cg.fill(Shapes.circle(head, 2.5), with: .color(Color.white.opacity(fade)))
        }
    }

    // MARK: Aurora, moon and hills

    private func auroraY(_ x: CGFloat, width w: CGFloat, base: CGFloat, amp: CGFloat, layer fk: Double) -> CGFloat {
        let u: Double = Double(x / max(w, 1))
        let t: Double = auroraClock
        let a: Double = sin(u * 4.2 + t * 0.35 + fk * 1.7)
        let b: Double = sin(u * 9.0 - t * 0.22 + fk)
        return base + CGFloat(a) * amp + CGFloat(b) * amp * 0.35
    }

    /// Soft curtains of light across the top of the sky.
    private func drawAurora(_ gc: inout GraphicsContext, size: CGSize) {
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        let e: Double = Double(auroraEnergy)
        let cols: Int = 28
        let hueOffsets: [Double] = [0, 0.1, -0.12]
        var g = gc
        g.blendMode = .plusLighter
        g.drawLayer { l in
            l.addFilter(.blur(radius: 16))
            for k in 0..<3 {
                let fk: Double = Double(k)
                let baseY: CGFloat = h * CGFloat(0.1 + 0.07 * fk)
                let amp: CGFloat = h * 0.05
                let thick: CGFloat = h * CGFloat(0.17 - 0.03 * fk)
                var path = Path()
                for c in 0...cols {
                    let x: CGFloat = w * CGFloat(c) / CGFloat(cols)
                    let y: CGFloat = self.auroraY(x, width: w, base: baseY, amp: amp, layer: fk)
                    if c == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                var c2: Int = cols
                while c2 >= 0 {
                    let x: CGFloat = w * CGFloat(c2) / CGFloat(cols)
                    let wave: Double = sin(Double(x / max(w, 1)) * 7 + self.auroraClock * 0.6 + fk)
                    let y: CGFloat = self.auroraY(x, width: w, base: baseY, amp: amp, layer: fk) + thick * CGFloat(0.7 + 0.3 * wave)
                    path.addLine(to: CGPoint(x: x, y: y))
                    c2 -= 1
                }
                path.closeSubpath()
                let hue: Double = self.auroraHue + hueOffsets[k]
                let op: Double = (0.1 + 0.3 * e) * (1 - fk * 0.2)
                let grad = Gradient(colors: [Color.hue(hue, s: 0.75, b: 1, opacity: op),
                                             Color.hue(hue + 0.08, s: 0.8, b: 1, opacity: op * 0.5),
                                             Color.hue(hue + 0.15, s: 0.8, b: 1, opacity: 0)])
                let p0 = CGPoint(x: 0, y: baseY - amp)
                let p1 = CGPoint(x: 0, y: baseY + amp + thick)
                l.fill(path, with: .linearGradient(grad, startPoint: p0, endPoint: p1))
            }
        }
    }

    private func drawMoon(_ gc: inout GraphicsContext, size: CGSize) {
        let unit: CGFloat = min(size.width, size.height)
        let r: CGFloat = unit * 0.055
        let c = CGPoint(x: size.width * 0.9, y: size.height * 0.12)
        var g = gc
        g.blendMode = .plusLighter
        let glowR: CGFloat = r * 4
        let glow = Gradient(colors: [Color(hex: 0xFFF3C4, opacity: 0.22), Color(hex: 0xFFF3C4, opacity: 0)])
        g.fill(Shapes.circle(c, glowR), with: .radialGradient(glow, center: c, startRadius: 0, endRadius: glowR))
        let disk = Gradient(colors: [Color(hex: 0xFFFBEA), Color(hex: 0xFFE7A8)])
        let hlC = CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.3)
        gc.fill(Shapes.circle(c, r), with: .radialGradient(disk, center: hlC, startRadius: 0, endRadius: r * 1.3))
        let craters: [(CGFloat, CGFloat, CGFloat)] = [(0.3, 0.2, 0.22), (-0.25, 0.35, 0.14), (0.05, -0.35, 0.12)]
        for cr in craters {
            let cc = CGPoint(x: c.x + cr.0 * r, y: c.y + cr.1 * r)
            gc.fill(Shapes.circle(cc, cr.2 * r), with: .color(Color(hex: 0xE8C98A, opacity: 0.45)))
        }
    }

    private func drawHills(_ gc: inout GraphicsContext, size: CGSize) {
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        let layers: [(base: CGFloat, amp: CGFloat, f: CGFloat, top: UInt32, bottom: UInt32)] = [
            (base: 0.86, amp: 0.035, f: 5.0, top: 0x2A1460, bottom: 0x170A3C),
            (base: 0.93, amp: 0.025, f: 8.0, top: 0x1A0B42, bottom: 0x0C0526),
        ]
        for (k, lay) in layers.enumerated() {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: h))
            let steps: Int = 24
            for i in 0...steps {
                let u: CGFloat = CGFloat(i) / CGFloat(steps)
                let wave: CGFloat = sin(u * lay.f + CGFloat(k) * 2.1) + 0.4 * sin(u * lay.f * 2.3 + 1.1)
                let y: CGFloat = h * (lay.base + lay.amp * wave)
                p.addLine(to: CGPoint(x: u * w, y: y))
            }
            p.addLine(to: CGPoint(x: w, y: h))
            p.closeSubpath()
            let grad = Gradient(colors: [Color(hex: lay.top), Color(hex: lay.bottom)])
            gc.fill(p, with: .linearGradient(grad, startPoint: CGPoint(x: 0, y: h * (lay.base - lay.amp)),
                                             endPoint: CGPoint(x: 0, y: h)))
        }
    }

    /// Lines of light between stars played one after another; they shine when the constellation sings.
    private func drawLinks(_ gc: inout GraphicsContext) {
        if links.isEmpty { return }
        var lg = gc
        lg.blendMode = .plusLighter
        let now: TimeInterval = simTime
        lg.drawLayer { layer in
            layer.addFilter(.blur(radius: 8))
            for l in self.links {
                let k: Double = self.linkAlpha(l, now: now)
                if k < 0.01 { continue }
                let shine: Double = l.shine > 0 ? max(0, 1 - (now - l.shine) / 1.2) : 0
                let a: CGPoint = self.stars[l.a].center
                let b: CGPoint = self.stars[l.b].center
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                let ca = Color.hue(self.stars[l.a].hue, s: 0.6, b: 1, opacity: k * (0.5 + 0.5 * shine))
                let cb = Color.hue(self.stars[l.b].hue, s: 0.6, b: 1, opacity: k * (0.5 + 0.5 * shine))
                let width: CGFloat = 8 + 10 * CGFloat(shine)
                layer.stroke(path, with: .linearGradient(Gradient(colors: [ca, cb]), startPoint: a, endPoint: b),
                             style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
        }
        for l in links {
            let k: Double = linkAlpha(l, now: now)
            if k < 0.01 { continue }
            let a: CGPoint = stars[l.a].center
            let b: CGPoint = stars[l.b].center
            var path = Path()
            path.move(to: a)
            path.addLine(to: b)
            lg.stroke(path, with: .color(Color.white.opacity(0.7 * k)),
                      style: StrokeStyle(lineWidth: 2, lineCap: .round))
            if l.shine > 0 && !reduceMotion {
                // A spark of light runs along each line of a singing constellation.
                let run: Double = (now - l.shine) * 0.8
                let u: CGFloat = CGFloat(run - run.rounded(.down))
                let dot: CGPoint = a.lerp(to: b, u)
                lg.fill(Shapes.sparkle(center: dot, size: 7, rotation: CGFloat(now * 2)),
                        with: .color(Color.white.opacity(0.9 * k)))
            }
        }
    }

    private func linkAlpha(_ l: MSLink, now: TimeInterval) -> Double {
        let life: TimeInterval = l.shine > 0 ? 5.5 : 4.0
        let age: TimeInterval = now - l.born
        if age < 0 || age > life { return 0 }
        let fadeIn: Double = min(1, age / 0.15)
        let fadeOut: Double = min(1, (life - age) / 1.5)
        return min(fadeIn, fadeOut)
    }

    private func drawConstellation(_ gc: inout GraphicsContext) {
        let held = heldStars()
        if held.count < 2 { return }
        var segments: [(CGPoint, CGPoint, Color, Color)] = []
        for k in 0..<(held.count - 1) {
            let a = stars[held[k]]
            let b = stars[held[k + 1]]
            let ca = Color.hue(a.hue, s: 0.6, b: 1, opacity: 0.9)
            let cb = Color.hue(b.hue, s: 0.6, b: 1, opacity: 0.9)
            segments.append((a.center, b.center, ca, cb))
        }

        var lg = gc
        lg.blendMode = .plusLighter
        lg.drawLayer { layer in
            layer.addFilter(.blur(radius: 10))
            for seg in segments {
                var path = Path()
                path.move(to: seg.0)
                path.addLine(to: seg.1)
                let grad = Gradient(colors: [seg.2, seg.3])
                layer.stroke(path, with: .linearGradient(grad, startPoint: seg.0, endPoint: seg.1),
                             style: StrokeStyle(lineWidth: 12, lineCap: .round))
            }
        }
        for seg in segments {
            var path = Path()
            path.move(to: seg.0)
            path.addLine(to: seg.1)
            lg.stroke(path, with: .color(Color.white.opacity(0.85)),
                      style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [2, 9]))
        }
    }

    private func drawRings(_ gc: inout GraphicsContext) {
        if rings.isEmpty { return }
        var rg = gc
        rg.blendMode = .plusLighter
        for r in rings {
            let k: CGFloat = CGFloat((simTime - r.born) / 1.1)
            if k >= 1 { continue }
            let ease: CGFloat = 1 - (1 - k) * (1 - k)
            let rad: CGFloat = r.base * (1.0 + 1.5 * ease)
            let a: Double = Double(1 - k) * 0.85
            let width: CGFloat = 2 + 6 * (1 - k)
            rg.stroke(Shapes.circle(r.center, rad), with: .color(Color.hue(r.hue, s: 0.55, b: 1, opacity: a)),
                      lineWidth: width)
        }
    }

    private func starScale(_ s: MSStar, index: Int) -> CGFloat {
        if reduceMotion { return 1 }
        let breathe: CGFloat = 0.05 * CGFloat(sin(simTime * 1.3 + Double(s.phase)))
        let swell: CGFloat = 0.38 * s.swell
        return 1 + breathe + swell
    }

    /// Squash and stretch: a struck star squishes wide, springs tall, and settles.
    private func squashTransform(_ s: MSStar) -> CGAffineTransform {
        if reduceMotion { return .identity }
        let k: Double = simTime - s.hitAt
        if k < 0 || k > 0.9 { return .identity }
        let w: CGFloat = CGFloat(exp(-k * 5.5) * sin(k * 24)) * 0.15
        let c: CGPoint = s.center
        return CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: 1 + w, y: 1 - w).translatedBy(x: -c.x, y: -c.y)
    }

    private func starRotation(_ s: MSStar, index: Int) -> CGFloat {
        if reduceMotion { return 0 }
        let dir: CGFloat = index % 2 == 0 ? 1 : -1
        return CGFloat(sin(simTime * 0.35 + Double(s.phase))) * 0.22 * dir
    }

    private func drawStars(_ gc: inout GraphicsContext) {
        let held = Set(heldStars())

        // Glow layer
        var lg = gc
        lg.blendMode = .plusLighter
        lg.drawLayer { layer in
            layer.addFilter(.blur(radius: 18))
            for i in 0..<self.stars.count {
                let s = self.stars[i]
                let on: CGFloat = held.contains(i) ? 1 : 0
                let boost: CGFloat = max(on, s.flash)
                let r: CGFloat = self.radius * self.starScale(s, index: i)
                let a: Double = Double(0.55 + 0.45 * boost)
                let path = Shapes.star(center: s.center, outer: r * 1.25, inner: r * 0.7,
                                       points: 5, rotation: self.starRotation(s, index: i))
                    .applying(self.squashTransform(s))
                layer.fill(path, with: .color(Color.hue(s.hue, s: 0.9, b: 1, opacity: a)))
            }
        }

        // Soft halo + crisp star
        for i in 0..<stars.count {
            let s = stars[i]
            let on: CGFloat = held.contains(i) ? 1 : 0
            let boost: CGFloat = max(on, s.flash)
            let r: CGFloat = radius * starScale(s, index: i)
            let rot: CGFloat = starRotation(s, index: i)

            let haloR: CGFloat = r * (1.9 + 0.5 * boost)
            let haloGrad = Gradient(colors: [Color.hue(s.hue, s: 0.7, b: 1, opacity: Double(0.30 + 0.35 * boost)),
                                             Color.hue(s.hue, s: 0.7, b: 1, opacity: 0)])
            lg.fill(Shapes.circle(s.center, haloR),
                    with: .radialGradient(haloGrad, center: s.center, startRadius: 0, endRadius: haloR))

            let squash: CGAffineTransform = squashTransform(s)
            let body = Shapes.star(center: s.center, outer: r, inner: r * 0.5, points: 5, rotation: rot)
                .applying(squash)
            let coreWhite: Double = Double(0.75 + 0.25 * boost)
            let grad = Gradient(colors: [Color.white.opacity(coreWhite),
                                         Color.hue(s.hue, s: 0.45, b: 1),
                                         Color.hue(s.hue, s: 0.9, b: 0.95)])
            gc.fill(body, with: .radialGradient(grad, center: s.center, startRadius: 0, endRadius: r))
            gc.stroke(body, with: .color(Color.white.opacity(0.7)),
                      style: StrokeStyle(lineWidth: 2, lineJoin: .round))

            // Little highlight sparkle
            let hl = CGPoint(x: s.center.x - r * 0.18, y: s.center.y - r * 0.22)
            let sparkle = Shapes.sparkle(center: hl, size: r * 0.2, rotation: rot).applying(squash)
            lg.fill(sparkle, with: .color(Color.white.opacity(0.9)))
        }
    }

    private func drawParticles(_ gc: inout GraphicsContext) {
        if particles.isEmpty { return }
        var pg = gc
        pg.blendMode = .plusLighter
        for p in particles {
            let age: Double = simTime - p.born
            let k: Double = 1 - age / p.life
            if k <= 0 { continue }
            let size: CGFloat = p.size * CGFloat(0.4 + 0.6 * k)
            let path = Shapes.sparkle(center: p.p, size: size, rotation: p.rot)
            pg.fill(path, with: .color(Color.hue(p.hue, s: 0.45, b: 1, opacity: k)))
            pg.fill(Shapes.circle(p.p, size * 0.25), with: .color(Color.white.opacity(k)))
        }
    }
}
