import SwiftUI

// MARK: - Sound Garden (spec 4.6)
//
// Collections (ctx.choice): "tones", "rain", "nature".
// Tap a plant to start its sound, tap again to stop. Several can play together.

struct SoundGardenView: View {
    let ctx: PlayContext
    @State private var sim = GardenSim()

    var body: some View {
        TimelineView(.animation(paused: ctx.paused)) { timeline in
            Canvas { gc, size in
                let now = timeline.date.timeIntervalSinceReferenceDate
                sim.update(now: now, size: size, ctx: ctx)
                sim.draw(&gc, size: size)
            }
        }
        .overlay(MultiTouchLayer { e in
            if !ctx.paused { sim.touch(e, ctx: ctx) }
        })
        .onAppear {
            sim.configure(ctx.choice)
            registerTools()
        }
        .onChange(of: ctx.choice) { _, _ in
            sim.configure(ctx.choice)
            registerTools()
        }
        .onChange(of: ctx.paused) { _, isPaused in
            if isPaused {
                sim.stopAll()
                ctx.bumpTools()
            }
        }
        .onChange(of: ctx.muted) { _, isMuted in
            if isMuted {
                sim.stopAll()
                ctx.bumpTools()
            }
        }
        .onDisappear {
            sim.stopAll()
        }
    }

    private func registerTools() {
        let s = sim
        let c = ctx
        var items: [ToolItem] = []
        items.append(ToolItem(id: "garden.stopAll", title: "Stop all sounds", symbol: "speaker.slash.fill", action: {
            s.stopAll()
            c.bumpTools()
        }))
        for i in 0..<s.plantCount {
            let title = s.plantLabel(i)
            let symbol = s.plantSymbol(i)
            items.append(ToolItem(id: "garden.plant.\(i)", title: title, symbol: symbol,
                                  isOn: { s.isPlantOn(i) },
                                  group: "Plants",
                                  action: {
                                      s.toggle(i)
                                      c.bumpTools()
                                  }))
        }
        ctx.tools = items
    }
}

// MARK: - Model types

private enum GardenPlantKind {
    case flower, cloudTree, pinwheel, reeds, birdhouse, lily, fireflyBush
}

private struct GardenPlant {
    var kind: GardenPlantKind
    var label: String
    var symbol: String
    var hue: Double
    var petals: Int
    var midi: Int
    var toneSlot: Int
    var ambience: AmbienceKind?
    var on: Bool = false
    var bloom: CGFloat = 0
    var base: CGPoint = .zero
    var size: CGFloat = 120
    var phase: CGFloat = 0
    var wobble: CGFloat = 0
    var spin: CGFloat = 0
    var emit: CGFloat = 0
    var hop: CGFloat = 0             // squash-and-stretch dance offset
    var hopVel: CGFloat = 0
    var hopDelay: CGFloat = -1       // seconds until the next beat reaches this plant
    var hopAmp: CGFloat = 0
}

/// A little flower that grows wherever the grass is tapped, sways a while, then sinks back.
private struct GardenSprout {
    var pos: CGPoint
    var age: CGFloat
    var life: CGFloat
    var hue: Double
    var size: CGFloat
    var petals: Int
    var phase: CGFloat
}

private struct GardenParticle {
    var pos: CGPoint
    var vel: CGPoint
    var life: CGFloat
    var maxLife: CGFloat
    var hue: Double
    var size: CGFloat
    var isNote: Bool
    var seed: CGFloat
}

private struct GardenRing {
    var center: CGPoint
    var age: CGFloat
    var hue: Double
    var radius: CGFloat
}

private struct GardenTheme {
    var sky: [Color]
    var hillFar: Color
    var hillMid: Color
    var groundTop: Color
    var groundBottom: Color
    var water: Color
    var orb: Color
    var orbX: CGFloat
    var orbY: CGFloat
    var orbR: CGFloat
    var stars: Bool

    static func make(_ c: String) -> GardenTheme {
        switch c {
        case "rain":
            return GardenTheme(sky: [Color(hex: 0x0B1538), Color(hex: 0x1D3F7A), Color(hex: 0x2F7FA8), Color(hex: 0x46C2C0)],
                               hillFar: Color(hex: 0x1E3D6B), hillMid: Color(hex: 0x1F5F78),
                               groundTop: Color(hex: 0x2F9A80), groundBottom: Color(hex: 0x144F50),
                               water: Color(hex: 0x5FD3E8), orb: Color(hex: 0xDDF0FF),
                               orbX: 0.2, orbY: 0.18, orbR: 0.055, stars: true)
        case "nature":
            return GardenTheme(sky: [Color(hex: 0x2C7A6B), Color(hex: 0x7CC98A), Color(hex: 0xD9E07A), Color(hex: 0xFFD36B)],
                               hillFar: Color(hex: 0x4F9E6A), hillMid: Color(hex: 0x3B8A4C),
                               groundTop: Color(hex: 0x86D24F), groundBottom: Color(hex: 0x2F8A3A),
                               water: Color(hex: 0x6FD8E0), orb: Color(hex: 0xFFF1A0),
                               orbX: 0.82, orbY: 0.17, orbR: 0.075, stars: false)
        default:
            return GardenTheme(sky: [Color(hex: 0x2A1458), Color(hex: 0x8A3FA0), Color(hex: 0xFF6F91), Color(hex: 0xFFB86B)],
                               hillFar: Color(hex: 0x7A3E8E), hillMid: Color(hex: 0xB0508A),
                               groundTop: Color(hex: 0x6CC66A), groundBottom: Color(hex: 0x2B7F55),
                               water: Color(hex: 0xFF9EC4), orb: Color(hex: 0xFFD27A),
                               orbX: 0.7, orbY: 0.5, orbR: 0.11, stars: false)
        }
    }
}

// MARK: - Simulation

private final class GardenSim {
    private var clock = SimClock()
    private var size: CGSize = .zero
    private var collection: String = ""
    private var plants: [GardenPlant] = []
    private var particles: [GardenParticle] = []
    private var rings: [GardenRing] = []
    private var needsLayout = true
    private var motion: CGFloat = 1
    private var time: CGFloat = 0
    private var animT: CGFloat = 0
    private let throttle = Throttle()
    private var strum: [Int: Int] = [:]      // touch id -> plant under the finger (-1 = none)
    private var sprouts: [GardenSprout] = []
    private let groundStreak = SoundStreak(window: 1.6)
    private let strumStreak = SoundStreak(window: 1.2)
    private static let contour: [Int] = [0, 1, 2, 4, 3, 5, 4, 7]

    // Dancing: plants bounce to the rhythm of taps, and keep the beat a little while on their own.
    private var tapTimes: [CGFloat] = []
    private var tempo: CGFloat = 0
    private var nextBeat: CGFloat = 0
    private var grooveBeats: Int = 0
    private var beatGlow: CGFloat = 0

    private var rainAmt: CGFloat = 0
    private var windAmt: CGFloat = 0
    private var waterAmt: CGFloat = 0
    private var birdAmt: CGFloat = 0
    private var cricketAmt: CGFloat = 0
    private var toneAmt: CGFloat = 0

    // MARK: Public API used by the view

    var plantCount: Int { plants.count }
    func plantLabel(_ i: Int) -> String { plants.indices.contains(i) ? plants[i].label : "" }
    func plantSymbol(_ i: Int) -> String { plants.indices.contains(i) ? plants[i].symbol : "leaf.fill" }
    func isPlantOn(_ i: Int) -> Bool { plants.indices.contains(i) ? plants[i].on : false }

    func configure(_ choice: String) {
        SoundEngine.shared.stopAllPlaySounds()
        collection = choice
        plants = GardenSim.makePlants(choice)
        particles.removeAll()
        rings.removeAll()
        sprouts.removeAll()
        tapTimes.removeAll()
        tempo = 0
        grooveBeats = 0
        beatGlow = 0
        rainAmt = 0; windAmt = 0; waterAmt = 0; birdAmt = 0; cricketAmt = 0; toneAmt = 0
        needsLayout = true
    }

    func stopAll() {
        SoundEngine.shared.stopAllPlaySounds()
        for i in plants.indices { plants[i].on = false }
    }

    func toggle(_ i: Int) {
        guard plants.indices.contains(i) else { return }
        plants[i].on.toggle()
        let p = plants[i]
        if p.toneSlot >= 0 {
            SoundEngine.shared.setTone(slot: p.toneSlot, midi: p.midi, on: p.on)
        } else if let k = p.ambience {
            SoundEngine.shared.setAmbience(k, on: p.on)
        }
        let w: CGFloat = max(size.width, 1)
        let pan: CGFloat = clamp(p.base.x / w * 2 - 1, -1, 1)
        let chime: Int = p.on ? p.midi + 12 : p.midi
        SoundEngine.shared.play(.glass, freq: Music.freq(chime), gain: 0.22, pan: pan)
        playPlantVoice(p, pan: pan, on: p.on)
        Haptics.tap()

        plants[i].wobble = 1
        let head = headPoint(plants[i])
        if rings.count < 12 {
            rings.append(GardenRing(center: head, age: 0, hue: p.hue, radius: p.size * 0.35))
        }
        let burst = p.on ? 12 : 5
        for _ in 0..<burst {
            if particles.count >= 160 { break }
            let a: CGFloat = rand(0, .pi * 2)
            let sp: CGFloat = rand(60, 170)
            let v = CGPoint(x: cos(a) * sp, y: sin(a) * sp - 30)
            particles.append(GardenParticle(pos: head, vel: v, life: 1.1, maxLife: 1.1,
                                            hue: p.hue + Double(rand(-0.06, 0.06)),
                                            size: rand(3, 6), isNote: false, seed: rand(0, 6)))
        }
    }

    // MARK: Setup

    private static func makePlants(_ choice: String) -> [GardenPlant] {
        switch choice {
        case "rain":
            return [
                GardenPlant(kind: .cloudTree, label: "Rain", symbol: "cloud.rain.fill", hue: 0.58, petals: 0,
                            midi: 67, toneSlot: -1, ambience: .rain),
                GardenPlant(kind: .pinwheel, label: "Wind", symbol: "wind", hue: 0.86, petals: 4,
                            midi: 72, toneSlot: -1, ambience: .wind),
                GardenPlant(kind: .reeds, label: "River", symbol: "water.waves", hue: 0.48, petals: 0,
                            midi: 76, toneSlot: -1, ambience: .river),
            ]
        case "nature":
            return [
                GardenPlant(kind: .birdhouse, label: "Birds", symbol: "bird.fill", hue: 0.99, petals: 0,
                            midi: 69, toneSlot: -1, ambience: .birds),
                GardenPlant(kind: .lily, label: "Brook", symbol: "drop.fill", hue: 0.91, petals: 5,
                            midi: 74, toneSlot: -1, ambience: .brook),
                GardenPlant(kind: .fireflyBush, label: "Crickets", symbol: "sparkles", hue: 0.2, petals: 0,
                            midi: 79, toneSlot: -1, ambience: .crickets),
            ]
        default:
            let labels = ["Rose C", "Marigold D", "Sunny E", "Violet G", "Bluebell A"]
            let midis = [60, 62, 64, 67, 69]
            let hues: [Double] = [0.96, 0.07, 0.14, 0.78, 0.58]
            let petals = [6, 9, 5, 7, 8]
            var out: [GardenPlant] = []
            for i in 0..<5 {
                out.append(GardenPlant(kind: .flower, label: labels[i], symbol: "camera.macro", hue: hues[i],
                                       petals: petals[i], midi: midis[i], toneSlot: i, ambience: nil))
            }
            return out
        }
    }

    private func groundY(_ x: CGFloat) -> CGFloat {
        let w: CGFloat = max(size.width, 1)
        let h: CGFloat = size.height
        let u: CGFloat = x / w
        let wave: CGFloat = sin(u * .pi * 1.8 + 0.6)
        return h * 0.80 + wave * h * 0.022
    }

    private func layout() {
        let w = size.width
        let h = size.height
        let n = max(plants.count, 1)
        let spacing: CGFloat = w / CGFloat(n)
        let s1: CGFloat = spacing * 0.72
        let s2: CGFloat = h * 0.34
        let s: CGFloat = max(40, min(s1, s2))
        for i in plants.indices {
            let x: CGFloat = spacing * (CGFloat(i) + 0.5)
            plants[i].base = CGPoint(x: x, y: groundY(x))
            plants[i].size = s
            plants[i].phase = CGFloat(i) * 1.7
        }
    }

    private func headPoint(_ p: GardenPlant) -> CGPoint {
        CGPoint(x: p.base.x, y: p.base.y - p.size * 0.8)
    }

    // MARK: Update

    func update(now: TimeInterval, size: CGSize, ctx: PlayContext) {
        if collection != ctx.choice { configure(ctx.choice) }
        motion = ctx.motion
        guard size.width > 1, size.height > 1 else { return }
        if size != self.size || needsLayout {
            self.size = size
            layout()
            needsLayout = false
        }
        let n = clock.steps(now: now)
        if n > 0 {
            for _ in 0..<n { step() }
        }
    }

    private func ease(_ v: CGFloat, _ target: CGFloat, _ rate: CGFloat) -> CGFloat {
        v + (target - v) * rate
    }

    private func step() {
        let dt: CGFloat = 1.0 / 60.0
        time += dt
        animT += dt * motion

        var rainT: CGFloat = 0, windT: CGFloat = 0, waterT: CGFloat = 0
        var birdT: CGFloat = 0, cricketT: CGFloat = 0, toneT: CGFloat = 0

        for i in plants.indices {
            let target: CGFloat = plants[i].on ? 1 : 0
            plants[i].bloom = ease(plants[i].bloom, target, 0.06)
            plants[i].wobble *= 0.95
            let spinSpeed: CGFloat = 0.004 + 0.1 * plants[i].bloom
            plants[i].spin += spinSpeed * motion
            if plants[i].on {
                if plants[i].toneSlot >= 0 { toneT = 1 }
                if let k = plants[i].ambience {
                    switch k {
                    case .rain: rainT = 1
                    case .wind: windT = 1
                    case .river, .brook: waterT = 1
                    case .birds: birdT = 1
                    case .crickets: cricketT = 1
                    default: break
                    }
                }
                if motion > 0 {
                    plants[i].emit += dt
                    if plants[i].emit > 0.8 {
                        plants[i].emit = 0
                        emitNote(i)
                    }
                }
            }
        }
        rainAmt = ease(rainAmt, rainT, 0.02)
        windAmt = ease(windAmt, windT, 0.02)
        waterAmt = ease(waterAmt, waterT, 0.02)
        birdAmt = ease(birdAmt, birdT, 0.02)
        cricketAmt = ease(cricketAmt, cricketT, 0.02)
        toneAmt = ease(toneAmt, toneT, 0.02)

        stepDance(dt)
        var sIdx = 0
        while sIdx < sprouts.count {
            sprouts[sIdx].age += dt
            if sprouts[sIdx].age >= sprouts[sIdx].life {
                sprouts.remove(at: sIdx)
                continue
            }
            sIdx += 1
        }

        var k = 0
        while k < particles.count {
            particles[k].life -= dt
            if particles[k].life <= 0 {
                particles.remove(at: k)
                continue
            }
            let sway: CGFloat = sin(time * 2 + particles[k].seed) * 14 * motion
            particles[k].pos.x += (particles[k].vel.x + sway) * dt
            particles[k].pos.y += particles[k].vel.y * dt
            if !particles[k].isNote {
                particles[k].vel = particles[k].vel * 0.96
            }
            k += 1
        }
        var r = 0
        while r < rings.count {
            rings[r].age += dt * 1.4
            if rings[r].age >= 1 {
                rings.remove(at: r)
                continue
            }
            r += 1
        }
    }

    // MARK: Dancing

    private func stepDance(_ dt: CGFloat) {
        beatGlow *= 0.92
        // Once the child has tapped a steady beat, the garden keeps it going for a few more beats.
        if tempo > 0 && grooveBeats > 0 && time >= nextBeat {
            grooveBeats -= 1
            nextBeat += tempo
            let fade: CGFloat = CGFloat(grooveBeats + 1) / 7
            sendBeat(fromX: size.width * 0.5, strength: 0.55 * fade)
        }
        if grooveBeats <= 0 { tempo = 0 }
        let k: CGFloat = 0.16
        let damp: CGFloat = 0.82
        for i in plants.indices {
            if plants[i].hopDelay >= 0 {
                plants[i].hopDelay -= dt
                if plants[i].hopDelay < 0 {
                    plants[i].hopVel += plants[i].hopAmp * 0.12
                }
            }
            plants[i].hopVel = plants[i].hopVel * damp - plants[i].hop * k
            plants[i].hop += plants[i].hopVel
        }
    }

    /// A beat ripples out from `x`: nearer plants hop first.
    private func sendBeat(fromX x: CGFloat, strength: CGFloat) {
        let w: CGFloat = max(size.width, 1)
        let amp: CGFloat = motion > 0 ? strength : strength * 0.3
        beatGlow = max(beatGlow, strength)
        for i in plants.indices {
            let d: CGFloat = abs(plants[i].base.x - x) / w
            plants[i].hopDelay = d * 0.28
            plants[i].hopAmp = amp
        }
    }

    /// Every tap counts toward the rhythm. Three or more evenly spaced taps set a tempo.
    private func registerBeat(x: CGFloat) {
        tapTimes.append(time)
        if tapTimes.count > 5 { tapTimes.removeFirst(tapTimes.count - 5) }
        sendBeat(fromX: x, strength: 1)
        guard tapTimes.count >= 3 else { return }
        var gaps: [CGFloat] = []
        for j in 1..<tapTimes.count {
            gaps.append(tapTimes[j] - tapTimes[j - 1])
        }
        let recent = Array(gaps.suffix(3))
        var sum: CGFloat = 0
        for g in recent { sum += g }
        let mean: CGFloat = sum / CGFloat(recent.count)
        guard mean > 0.22 && mean < 1.3 else { return }
        var steady = true
        for g in recent where abs(g - mean) > mean * 0.3 { steady = false }
        if steady && motion > 0 {
            tempo = mean
            nextBeat = time + mean
            grooveBeats = 6
        }
    }

    // MARK: Ground taps

    /// Tapping the grass grows a little flower and plays the next note of a gentle phrase;
    /// tapping the sky scatters a twinkle. Quick taps climb and fall like a tune.
    private func tapGround(_ pt: CGPoint) {
        let w: CGFloat = max(size.width, 1)
        let h: CGFloat = max(size.height, 1)
        let n: Int = groundStreak.hit()
        let contour = GardenSim.contour
        let heightStep: Int = Int((1 - clamp(pt.y / h, 0, 1)) * 4)
        let lift: Int = (n / contour.count) % 2 == 0 ? 0 : 2
        let step: Int = heightStep + contour[n % contour.count] + lift
        let midi: Int = Music.pentatonicStep(step, base: 60)
        let pan: CGFloat = panFor(pt.x)
        let engine = SoundEngine.shared
        let gy: CGFloat = groundY(pt.x)
        let onGround: Bool = pt.y > gy - 12
        switch collection {
        case "rain":
            engine.play(.plink, freq: Music.freq(midi + 12), gain: 0.24, pan: pan)
            engine.play(.drop, freq: Music.freq(midi), gain: 0.12, pan: pan)
        case "nature":
            engine.play(.marimba, freq: Music.freq(midi), gain: 0.3, pan: pan)
            engine.play(.sparkle, freq: Music.freq(midi + 24), gain: 0.05, pan: -pan * 0.5)
        default:
            engine.play(.kalimba, freq: Music.freq(midi), gain: 0.28, pan: pan)
            engine.play(.bell, freq: Music.freq(midi + 12), gain: 0.06, pan: -pan * 0.5)
        }
        if n > 0 && n % 8 == 7 {
            engine.playLater(0.12, .shimmer, freq: Music.freq(midi + 12), gain: 0.1, pan: -pan)
        }
        Haptics.tap()
        let hue: Double = Double(GardenSim.wrap(CGFloat(step) * 0.13 + 0.9, 1))
        if onGround {
            let depth: CGFloat = max(h - gy, 1)
            let sy: CGFloat = clamp(pt.y, gy + 4, gy + depth * 0.8)
            let s: CGFloat = clamp(min(w, h) * 0.07, 26, 60)
            let sp = GardenSprout(pos: CGPoint(x: pt.x, y: sy), age: 0, life: motion > 0 ? 9 : 6, hue: hue,
                                  size: s * CGFloat.random(in: 0.8...1.15), petals: Int.random(in: 5...8),
                                  phase: rand(0, 6.28))
            sprouts.append(sp)
            if sprouts.count > 14 { sprouts.removeFirst(sprouts.count - 14) }
        }
        let count = motion > 0 ? 8 : 3
        for _ in 0..<count {
            if particles.count >= 160 { break }
            let a: CGFloat = rand(0, .pi * 2)
            let spd: CGFloat = rand(50, 150)
            let v = CGPoint(x: cos(a) * spd, y: sin(a) * spd - 40)
            particles.append(GardenParticle(pos: pt, vel: v, life: 1.0, maxLife: 1.0, hue: hue,
                                            size: rand(2.5, 5), isNote: false, seed: rand(0, 6)))
        }
        if particles.count < 160 {
            let nv = CGPoint(x: rand(-14, 14), y: rand(-60, -40))
            particles.append(GardenParticle(pos: pt, vel: nv, life: 2.4, maxLife: 2.4, hue: hue,
                                            size: clamp(min(w, h) * 0.018, 8, 14), isNote: true, seed: rand(0, 6)))
        }
        if rings.count < 12 {
            rings.append(GardenRing(center: pt, age: 0, hue: hue, radius: 10))
        }
    }

    private func emitNote(_ i: Int) {
        guard particles.count < 140 else { return }
        let p = plants[i]
        let head = headPoint(p)
        let start = CGPoint(x: head.x + rand(-p.size * 0.2, p.size * 0.2), y: head.y + rand(-10, 10))
        let v = CGPoint(x: rand(-18, 18), y: rand(-62, -38))
        let noteSize: CGFloat = max(8, p.size * 0.085)
        particles.append(GardenParticle(pos: start, vel: v, life: 3.4, maxLife: 3.4,
                                        hue: p.hue + Double(rand(-0.08, 0.08)),
                                        size: noteSize, isNote: true, seed: rand(0, 6)))
        let sv = CGPoint(x: rand(-25, 25), y: rand(-50, -20))
        particles.append(GardenParticle(pos: head, vel: sv, life: 1.6, maxLife: 1.6,
                                        hue: p.hue, size: rand(2.5, 4.5), isNote: false, seed: rand(0, 6)))
    }

    /// Each plant answers with its own little voice when it wakes, and a soft wooden "tok" when it rests.
    private func playPlantVoice(_ p: GardenPlant, pan: CGFloat, on: Bool) {
        let engine = SoundEngine.shared
        if !on {
            engine.play(.tok, freq: Music.freq(p.midi - 12), gain: 0.12, pan: pan)
            return
        }
        switch p.kind {
        case .flower:
            engine.play(.kalimba, freq: Music.freq(p.midi), gain: 0.26, pan: pan)
            engine.playLater(0.12, .shimmer, freq: Music.freq(p.midi + 24), gain: 0.07, pan: -pan * 0.5)
        case .cloudTree:
            for k in 0..<3 {
                let m: Int = Music.pentatonicShift(p.midi, by: k * 2)
                engine.playLater(Double(k) * 0.09, .plink, freq: Music.freq(m), gain: 0.14,
                                 pan: clamp(pan + CGFloat(k - 1) * 0.2, -1, 1))
            }
        case .pinwheel:
            engine.play(.whoosh, freq: 600, gain: 0.12, pan: pan, param: 0.9)
        case .reeds:
            engine.play(.drop, freq: Music.freq(p.midi - 12), gain: 0.22, pan: pan)
            engine.play(.whoosh, freq: 240, gain: 0.07, pan: pan, param: 0.8)
        case .birdhouse:
            engine.play(.sparkle, freq: Music.freq(p.midi + 24), gain: 0.1, pan: pan)
            engine.playLater(0.1, .sparkle, freq: Music.freq(Music.pentatonicShift(p.midi + 24, by: 1)), gain: 0.09, pan: pan)
        case .lily:
            engine.play(.plink, freq: Music.freq(p.midi), gain: 0.2, pan: pan)
        case .fireflyBush:
            engine.play(.shimmer, freq: Music.freq(p.midi + 12), gain: 0.1, pan: pan)
        }
    }

    private func panFor(_ x: CGFloat) -> CGFloat {
        clamp(x / max(size.width, 1) * 2 - 1, -1, 1)
    }

    /// Brushing a finger across plants strums them softly without switching them on or off.
    private func strumPlant(_ i: Int) {
        guard plants.indices.contains(i), throttle.allow("garden.strum", gap: 0.08) else { return }
        let p = plants[i]
        plants[i].wobble = max(plants[i].wobble, 0.6)
        plants[i].hopVel += motion > 0 ? 0.06 : 0.02
        let kind: VoiceKind = p.on ? .kalimba : .harp
        // A sweep across the garden climbs a little higher each time.
        let st: Int = strumStreak.hit()
        let midi: Int = Music.pentatonicShift(p.midi + 12, by: min(st, 4))
        SoundEngine.shared.play(kind, freq: Music.freq(midi), gain: 0.2, pan: panFor(p.base.x))
        SoundEngine.shared.play(.sparkle, freq: Music.freq(midi + 12), gain: 0.05, pan: -panFor(p.base.x))
        Haptics.tap()
        let head = headPoint(plants[i])
        for _ in 0..<(motion > 0 ? 5 : 2) {
            if particles.count >= 160 { break }
            let a: CGFloat = rand(0, .pi * 2)
            let spd: CGFloat = rand(40, 120)
            particles.append(GardenParticle(pos: head, vel: CGPoint(x: cos(a) * spd, y: sin(a) * spd - 30), life: 0.9, maxLife: 0.9,
                                            hue: p.hue, size: rand(2.5, 4.5), isNote: false, seed: rand(0, 6)))
        }
    }

    // MARK: Touch

    func touch(_ e: TouchEvent, ctx: PlayContext) {
        switch e.phase {
        case .began:
            registerBeat(x: e.point.x)
            if let i = hitPlant(e.point) {
                strum[e.id] = i
                toggle(i)
                ctx.bumpTools()
            } else {
                strum[e.id] = -1
                if throttle.allow("garden.ground", gap: 0.09) {
                    tapGround(e.point)
                }
            }
        case .moved:
            guard let last = strum[e.id] else { return }
            let j: Int = hitPlant(e.point) ?? -1
            if j != last {
                strum[e.id] = j
                if j >= 0 { strumPlant(j) }
            }
        case .ended:
            strum[e.id] = nil
        }
    }

    private func hitPlant(_ pt: CGPoint) -> Int? {
        var best: Int? = nil
        var bestD: CGFloat = .greatestFiniteMagnitude
        for i in plants.indices {
            let p = plants[i]
            let minX: CGFloat = p.base.x - p.size * 0.6
            let maxX: CGFloat = p.base.x + p.size * 0.6
            let minY: CGFloat = p.base.y - p.size * 1.25
            let maxY: CGFloat = p.base.y + 56
            if pt.x >= minX && pt.x <= maxX && pt.y >= minY && pt.y <= maxY {
                let c = CGPoint(x: p.base.x, y: p.base.y - p.size * 0.5)
                let d = pt.distance(to: c)
                if d < bestD {
                    bestD = d
                    best = i
                }
            }
        }
        return best
    }

    // MARK: Helpers

    private static func hash(_ i: Int, _ salt: Int) -> CGFloat {
        let x: Double = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return CGFloat(x - floor(x))
    }

    private static func wrap(_ v: CGFloat, _ m: CGFloat) -> CGFloat {
        guard m > 0 else { return 0 }
        let r = v.truncatingRemainder(dividingBy: m)
        return r < 0 ? r + m : r
    }

    private static func leafPath(_ at: CGPoint, _ len: CGFloat, _ angle: CGFloat) -> Path {
        let rect = CGRect(x: 0, y: -len * 0.2, width: len, height: len * 0.4)
        let t = CGAffineTransform(translationX: at.x, y: at.y).rotated(by: angle)
        return Path(ellipseIn: rect).applying(t)
    }

    private static func notePath(_ c: CGPoint, _ s: CGFloat) -> Path {
        var p = Path()
        let headRect = CGRect(x: c.x - s * 0.5, y: c.y - s * 0.36, width: s, height: s * 0.72)
        p.addEllipse(in: headRect)
        let stemX: CGFloat = c.x + s * 0.34
        let stemTop: CGFloat = c.y - s * 1.9
        p.addRect(CGRect(x: stemX, y: stemTop, width: s * 0.16, height: s * 1.9))
        var flag = Path()
        flag.move(to: CGPoint(x: stemX, y: stemTop))
        flag.addQuadCurve(to: CGPoint(x: c.x + s * 1.05, y: c.y - s * 0.95),
                          control: CGPoint(x: c.x + s * 1.15, y: c.y - s * 1.55))
        flag.addQuadCurve(to: CGPoint(x: stemX + s * 0.16, y: stemTop + s * 0.5),
                          control: CGPoint(x: c.x + s * 0.8, y: c.y - s * 1.3))
        flag.closeSubpath()
        p.addPath(flag)
        return p
    }

    // MARK: Drawing

    func draw(_ gc: inout GraphicsContext, size: CGSize) {
        guard size.width > 1, size.height > 1, self.size.width > 1 else { return }
        let th = GardenTheme.make(collection)
        drawSky(&gc, th)
        drawHills(&gc, th)
        if collection == "rain" || collection == "nature" {
            drawWater(&gc, th)
        }
        drawGround(&gc, th)
        drawSprouts(&gc)
        for i in plants.indices {
            drawPlant(&gc, plants[i])
        }
        let slot: CGFloat = plants.isEmpty ? 200 : size.width / CGFloat(plants.count)
        for i in plants.indices {
            drawLabel(&gc, plants[i], slot: slot, index: i, canvasWidth: size.width)
        }
        drawAmbient(&gc)
        drawParticles(&gc)
    }

    private func drawSky(_ gc: inout GraphicsContext, _ th: GardenTheme) {
        let w = size.width
        let h = size.height
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        gc.fill(Path(rect), with: .linearGradient(Gradient(colors: th.sky),
                                                  startPoint: CGPoint(x: w * 0.5, y: 0),
                                                  endPoint: CGPoint(x: w * 0.5, y: h * 0.8)))
        if th.stars {
            for i in 0..<40 {
                let x: CGFloat = GardenSim.hash(i, 20) * w
                let y: CGFloat = GardenSim.hash(i, 21) * h * 0.45
                let r: CGFloat = 0.8 + GardenSim.hash(i, 22) * 1.6
                let tw: CGFloat = 0.5 + 0.5 * sin(animT * 1.4 + CGFloat(i) * 2.1)
                let op: Double = Double(0.25 + 0.55 * tw)
                gc.fill(Shapes.circle(CGPoint(x: x, y: y), r), with: .color(Color.white.opacity(op)))
            }
        }
        let m: CGFloat = min(w, h)
        let oc = CGPoint(x: w * th.orbX, y: h * th.orbY)
        let r: CGFloat = m * th.orbR
        var glow = gc
        glow.blendMode = .plusLighter
        glow.drawLayer { l in
            l.addFilter(.blur(radius: 40))
            l.fill(Shapes.circle(oc, r * 2.3), with: .color(th.orb.opacity(0.5)))
        }
        gc.fill(Shapes.circle(oc, r), with: .radialGradient(Gradient(colors: [Color.white, th.orb]),
                                                           center: oc, startRadius: 0, endRadius: r))
        var rays = gc
        rays.blendMode = .plusLighter
        if collection == "rain" {
            // A slow aurora ribbon in the night sky.
            var ribbon = Path()
            let baseY: CGFloat = h * 0.17
            var rx: CGFloat = 0
            while rx <= w + 20 {
                let u: CGFloat = rx / max(w, 1)
                let y1: CGFloat = sin(u * .pi * 2 + animT * 0.2) * h * 0.04
                let y2: CGFloat = sin(u * .pi * 5 - animT * 0.33) * h * 0.015
                let pt = CGPoint(x: rx, y: baseY + y1 + y2)
                if rx == 0 {
                    ribbon.move(to: pt)
                } else {
                    ribbon.addLine(to: pt)
                }
                rx += 20
            }
            let auroraGrad = Gradient(colors: [Color(hex: 0x3EE6B5).opacity(0.16), Color(hex: 0x4FC3FF).opacity(0.2),
                                               Color(hex: 0xB07CFF).opacity(0.16), Color(hex: 0x3EE6B5).opacity(0.12)])
            let auroraShade = GraphicsContext.Shading.linearGradient(auroraGrad, startPoint: CGPoint(x: 0, y: baseY),
                                                                     endPoint: CGPoint(x: w, y: baseY))
            rays.stroke(ribbon, with: auroraShade, style: StrokeStyle(lineWidth: h * 0.07, lineCap: .round, lineJoin: .round))
            rays.stroke(ribbon, with: auroraShade, style: StrokeStyle(lineWidth: h * 0.025, lineCap: .round, lineJoin: .round))
        } else {
            // Soft sunbeams turn slowly around the sun.
            var rayPath = Path()
            let rayLen: CGFloat = max(w, h) * 0.9
            for k in 0..<7 {
                let a: CGFloat = CGFloat(k) / 7 * .pi * 2 + animT * 0.03
                let half: CGFloat = 0.07 + 0.03 * sin(animT * 0.4 + CGFloat(k))
                rayPath.move(to: oc)
                rayPath.addLine(to: CGPoint(x: oc.x + cos(a - half) * rayLen, y: oc.y + sin(a - half) * rayLen))
                rayPath.addLine(to: CGPoint(x: oc.x + cos(a + half) * rayLen, y: oc.y + sin(a + half) * rayLen))
                rayPath.closeSubpath()
            }
            let rayGrad = Gradient(colors: [th.orb.opacity(0.2), th.orb.opacity(0)])
            rays.fill(rayPath, with: .radialGradient(rayGrad, center: oc, startRadius: r, endRadius: rayLen))
        }
        // Floating motes
        var motes = gc
        motes.blendMode = .plusLighter
        for i in 0..<14 {
            let bx: CGFloat = GardenSim.hash(i, 30) * w
            let x: CGFloat = bx + sin(animT * 0.3 + CGFloat(i)) * 40
            let speed: CGFloat = 7 + GardenSim.hash(i, 31) * 8
            let y: CGFloat = GardenSim.wrap(GardenSim.hash(i, 32) * h - animT * speed, h)
            let rr: CGFloat = 1.5 + GardenSim.hash(i, 33) * 2.5
            let tw: CGFloat = 0.5 + 0.5 * sin(animT * 1.1 + CGFloat(i) * 1.3)
            motes.fill(Shapes.circle(CGPoint(x: x, y: y), rr), with: .color(Color.white.opacity(Double(0.12 + 0.25 * tw))))
        }
    }

    private func hillPath(baseY: CGFloat, amp: CGFloat, freq: CGFloat, phase: CGFloat) -> Path {
        let w = size.width
        let h = size.height
        var p = Path()
        p.move(to: CGPoint(x: 0, y: h))
        var x: CGFloat = 0
        while x <= w + 12 {
            let u: CGFloat = x / max(w, 1)
            let y: CGFloat = baseY + sin(u * freq * .pi * 2 + phase) * amp
            p.addLine(to: CGPoint(x: x, y: y))
            x += 12
        }
        p.addLine(to: CGPoint(x: w + 12, y: h))
        p.closeSubpath()
        return p
    }

    private func drawHills(_ gc: inout GraphicsContext, _ th: GardenTheme) {
        let w = size.width
        let h = size.height
        let far = hillPath(baseY: h * 0.58, amp: h * 0.05, freq: 1.3, phase: 0.4)
        gc.fill(far, with: .linearGradient(Gradient(colors: [th.hillFar, th.hillFar.opacity(0.85)]),
                                           startPoint: CGPoint(x: w * 0.5, y: h * 0.5),
                                           endPoint: CGPoint(x: w * 0.5, y: h)))
        let sunlit = Gradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0)])
        gc.fill(far, with: .linearGradient(sunlit, startPoint: CGPoint(x: w * 0.5, y: h * 0.53),
                                           endPoint: CGPoint(x: w * 0.5, y: h * 0.62)))
        let mid = hillPath(baseY: h * 0.67, amp: h * 0.04, freq: 0.9, phase: 2.2)
        gc.fill(mid, with: .linearGradient(Gradient(colors: [th.hillMid, th.hillMid.opacity(0.9)]),
                                           startPoint: CGPoint(x: w * 0.5, y: h * 0.6),
                                           endPoint: CGPoint(x: w * 0.5, y: h)))
        gc.fill(mid, with: .linearGradient(sunlit, startPoint: CGPoint(x: w * 0.5, y: h * 0.63),
                                           endPoint: CGPoint(x: w * 0.5, y: h * 0.7)))
    }

    private func drawWater(_ gc: inout GraphicsContext, _ th: GardenTheme) {
        let w = size.width
        let h = size.height
        let top: CGFloat = h * 0.705
        let bottom: CGFloat = h * 0.81
        let rect = CGRect(x: 0, y: top, width: w, height: bottom - top)
        let baseOp: Double = Double(0.45 + 0.35 * waterAmt)
        gc.fill(Path(rect), with: .linearGradient(Gradient(colors: [th.water.opacity(baseOp), Color(hex: 0x1D6FA8).opacity(baseOp)]),
                                                  startPoint: CGPoint(x: 0, y: top),
                                                  endPoint: CGPoint(x: 0, y: bottom)))
        // Shimmer highlights
        var sh = gc
        sh.blendMode = .plusLighter
        var path = Path()
        for i in 0..<26 {
            let speed: CGFloat = 12 + GardenSim.hash(i, 40) * 26
            let x: CGFloat = GardenSim.wrap(GardenSim.hash(i, 41) * w + animT * speed, w + 60) - 30
            let y: CGFloat = top + 6 + GardenSim.hash(i, 42) * (bottom - top - 14)
            let len: CGFloat = 14 + GardenSim.hash(i, 43) * 34
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + len, y: y))
        }
        let pulse: CGFloat = 0.5 + 0.5 * sin(animT * 2.2)
        let op: Double = Double(0.12 + 0.45 * waterAmt * (0.6 + 0.4 * pulse))
        sh.stroke(path, with: .color(Color.white.opacity(op)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }

    private func drawGround(_ gc: inout GraphicsContext, _ th: GardenTheme) {
        let w = size.width
        let h = size.height
        var p = Path()
        p.move(to: CGPoint(x: 0, y: h))
        var x: CGFloat = 0
        while x <= w + 10 {
            p.addLine(to: CGPoint(x: x, y: groundY(x)))
            x += 10
        }
        p.addLine(to: CGPoint(x: w + 10, y: h))
        p.closeSubpath()
        gc.fill(p, with: .linearGradient(Gradient(colors: [th.groundTop, th.groundBottom]),
                                         startPoint: CGPoint(x: 0, y: h * 0.76),
                                         endPoint: CGPoint(x: 0, y: h)))
        // The meadow glows softly on each beat.
        if beatGlow > 0.02 {
            var pulse = gc
            pulse.blendMode = .plusLighter
            let op: Double = Double(beatGlow) * 0.16
            pulse.fill(p, with: .linearGradient(Gradient(colors: [Color.white.opacity(op), Color.white.opacity(0)]),
                                                startPoint: CGPoint(x: 0, y: h * 0.77),
                                                endPoint: CGPoint(x: 0, y: h * 0.9)))
        }
        // Grass tufts
        var grass = Path()
        var gx: CGFloat = 4
        var idx = 0
        while gx < w {
            let gy: CGFloat = groundY(gx)
            let tall: CGFloat = 7 + GardenSim.hash(idx, 50) * 9
            let lean: CGFloat = sin(animT * 1.2 + gx * 0.05) * 3 + 2
            grass.move(to: CGPoint(x: gx, y: gy + 3))
            grass.addLine(to: CGPoint(x: gx + lean, y: gy - tall))
            gx += 16
            idx += 1
        }
        gc.stroke(grass, with: .color(th.groundTop.opacity(0.9)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        // Tiny meadow flowers
        for i in 0..<26 {
            let fx: CGFloat = GardenSim.hash(i, 51) * w
            let gy: CGFloat = groundY(fx)
            let depth: CGFloat = max(h - gy - 24, 4)
            let fy: CGFloat = gy + 14 + GardenSim.hash(i, 52) * depth
            let hue: Double = Double(GardenSim.hash(i, 53))
            gc.fill(Shapes.flower(center: CGPoint(x: fx, y: fy), radius: 5, petals: 5, rotation: 0),
                    with: .color(Color.hue(hue, s: 0.45, b: 1, opacity: 0.75)))
        }
    }

    private func drawLabel(_ gc: inout GraphicsContext, _ p: GardenPlant, slot: CGFloat, index: Int, canvasWidth: CGFloat) {
        let text = p.on ? "\u{266A} " + p.label : p.label
        // Fit each pill inside its own slot so neighbours never overlap on narrow screens.
        let room: CGFloat = max(44, slot - 6)
        let natural: CGFloat = CGFloat(text.count) * 10.5 + 30
        let scale: CGFloat = min(1, room / natural)
        let fontSize: CGFloat = max(11, 18 * scale)
        let width: CGFloat = min(natural * max(scale, 11.0 / 18.0), room)
        let height: CGFloat = max(24, 34 * scale)
        // Stagger alternate labels when the slots are tight.
        let tight: Bool = scale < 0.8
        let drop: CGFloat = tight && index % 2 == 1 ? height + 4 : 0
        var cx: CGFloat = p.base.x
        cx = min(max(cx, width / 2 + 4), canvasWidth - width / 2 - 4)
        let center = CGPoint(x: cx, y: p.base.y + 30 + drop)
        let rect = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        let pill = Path(roundedRect: rect, cornerRadius: height / 2)
        gc.fill(pill, with: .color(Color.black.opacity(0.22)))
        if p.bloom > 0.01 {
            gc.fill(pill, with: .color(Color.hue(p.hue, s: 0.75, b: 0.9, opacity: 0.85 * Double(p.bloom))))
        }
        gc.stroke(pill, with: .color(Color.white.opacity(0.5)), lineWidth: 1.5)
        gc.draw(Text(text).font(.system(size: fontSize, weight: .bold, design: .rounded)).foregroundColor(.white), at: center, anchor: .center)
    }

    // MARK: Plants

    private func drawPlant(_ gc: inout GraphicsContext, _ p: GardenPlant) {
        let s = p.size
        let swayBase: CGFloat = sin(animT * 1.3 + p.phase) * (0.02 + 0.05 * p.bloom)
        let wob: CGFloat = p.wobble * sin(time * 14) * 0.12
        let angle: CGFloat = swayBase + wob

        let hop: CGFloat = clamp(p.hop, -0.6, 0.8)
        let stretchY: CGFloat = 1 + hop * 0.35
        let stretchX: CGFloat = 1 - hop * 0.18
        let shadowW: CGFloat = s * 0.84 * (1 - hop * 0.2)
        let shadowRect = CGRect(x: p.base.x - shadowW / 2, y: p.base.y - s * 0.05, width: shadowW, height: s * 0.12)
        gc.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.2)))

        if p.bloom > 0.02 {
            let base = headPoint(p)
            let head = CGPoint(x: base.x, y: p.base.y - (p.base.y - base.y) * stretchY)
            let pulse: CGFloat = 0.06 * sin(animT * 2 + p.phase)
            let glowR: CGFloat = s * (0.75 + pulse)
            let op: Double = 0.5 * Double(p.bloom)
            // A soft radial glow (no blur pass) plus a slow ring of light that breathes outward.
            let glowGrad = Gradient(colors: [Color.hue(p.hue, s: 0.6, b: 1, opacity: op),
                                             Color.hue(p.hue, s: 0.7, b: 1, opacity: op * 0.35),
                                             Color.hue(p.hue, s: 0.7, b: 1, opacity: 0)])
            var lg = gc
            lg.blendMode = .plusLighter
            lg.fill(Shapes.circle(head, glowR), with: .radialGradient(glowGrad, center: head, startRadius: 0, endRadius: glowR))
            let ringPh: CGFloat = GardenSim.wrap(animT * 0.45 + p.phase * 0.1, 1)
            let ringR: CGFloat = s * (0.3 + 0.6 * ringPh)
            let ringOp: Double = Double((1 - ringPh) * 0.4 * p.bloom)
            lg.stroke(Shapes.circle(head, ringR), with: .color(Color.hue(p.hue, s: 0.4, b: 1, opacity: ringOp)), lineWidth: 2)
        }

        var g = gc
        g.translateBy(x: p.base.x, y: p.base.y)
        g.rotate(by: .radians(Double(angle)))
        g.scaleBy(x: stretchX, y: stretchY)
        switch p.kind {
        case .flower: drawFlower(&g, p)
        case .cloudTree: drawCloudTree(&g, p)
        case .pinwheel: drawPinwheel(&g, p)
        case .reeds: drawReeds(&g, p)
        case .birdhouse: drawBirdhouse(&g, p)
        case .lily: drawLily(&g, p)
        case .fireflyBush: drawFireflyBush(&g, p)
        }
    }

    private func drawStem(_ g: inout GraphicsContext, _ s: CGFloat, top: CGFloat, bend: CGFloat) {
        var stem = Path()
        stem.move(to: .zero)
        stem.addQuadCurve(to: CGPoint(x: 0, y: top), control: CGPoint(x: s * bend, y: top * 0.5))
        g.stroke(stem, with: .color(Color(hex: 0x2E9E55)), style: StrokeStyle(lineWidth: max(3, s * 0.055), lineCap: .round))
        let leafA = GardenSim.leafPath(CGPoint(x: s * 0.03, y: top * 0.35), s * 0.3, -0.5)
        let leafB = GardenSim.leafPath(CGPoint(x: -s * 0.01, y: top * 0.55), s * 0.26, .pi + 0.55)
        let leafShade = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(hex: 0x7BE36A), Color(hex: 0x239A4E)]),
                                                                startPoint: CGPoint(x: 0, y: top * 0.6),
                                                                endPoint: CGPoint(x: 0, y: top * 0.2))
        g.fill(leafA, with: leafShade)
        g.fill(leafB, with: leafShade)
    }

    private func drawFlower(_ g: inout GraphicsContext, _ p: GardenPlant) {
        let s = p.size
        let b = p.bloom
        let headY: CGFloat = -s * 0.8
        drawStem(&g, s, top: headY, bend: 0.12)
        let head = CGPoint(x: 0, y: headY)
        let r: CGFloat = s * (0.25 + 0.1 * b)
        let rot: CGFloat = p.spin * 0.15
        let sat: Double = 0.5 + 0.4 * Double(b)
        let bri: Double = 0.85 + 0.15 * Double(b)
        let n = max(p.petals, 3)
        let backRot: CGFloat = rot + .pi / CGFloat(n)
        let back = Shapes.flower(center: head, radius: r * 1.28, petals: n, rotation: backRot)
        g.fill(back, with: .color(Color.hue(p.hue + 0.04, s: sat * 0.8, b: bri * 0.9)))
        let front = Shapes.flower(center: head, radius: r * 1.08, petals: n, rotation: rot)
        let petalGrad = Gradient(colors: [Color.hue(p.hue + 0.06, s: sat * 0.45, b: 1), Color.hue(p.hue, s: sat, b: bri)])
        g.fill(front, with: .radialGradient(petalGrad, center: head, startRadius: 0, endRadius: r * 1.2))
        g.stroke(front, with: .color(Color.white.opacity(0.35)), lineWidth: 1.5)
        let cr: CGFloat = r * 0.34
        let centerGrad = Gradient(colors: [Color(hex: 0xFFF3A8), Color(hex: 0xFFB020)])
        let hl = CGPoint(x: head.x - cr * 0.3, y: head.y - cr * 0.3)
        g.fill(Shapes.circle(head, cr), with: .radialGradient(centerGrad, center: hl, startRadius: 0, endRadius: cr * 1.3))
        for k in 0..<6 {
            let a: CGFloat = CGFloat(k) * .pi / 3 + rot
            let dp = CGPoint(x: head.x + cos(a) * cr * 0.55, y: head.y + sin(a) * cr * 0.55)
            g.fill(Shapes.circle(dp, cr * 0.12), with: .color(Color(hex: 0xC46A10).opacity(0.8)))
        }
    }

    private func drawCloudTree(_ g: inout GraphicsContext, _ p: GardenPlant) {
        let s = p.size
        let b = p.bloom
        let trunk = Path(roundedRect: CGRect(x: -s * 0.06, y: -s * 0.6, width: s * 0.12, height: s * 0.6), cornerRadius: s * 0.04)
        g.fill(trunk, with: .linearGradient(Gradient(colors: [Color(hex: 0x9A6A4E), Color(hex: 0x5E3A2A)]),
                                            startPoint: CGPoint(x: -s * 0.06, y: 0), endPoint: CGPoint(x: s * 0.06, y: 0)))
        var branch = Path()
        branch.move(to: CGPoint(x: 0, y: -s * 0.4))
        branch.addLine(to: CGPoint(x: s * 0.16, y: -s * 0.6))
        branch.move(to: CGPoint(x: 0, y: -s * 0.48))
        branch.addLine(to: CGPoint(x: -s * 0.15, y: -s * 0.64))
        g.stroke(branch, with: .color(Color(hex: 0x6E4632)), style: StrokeStyle(lineWidth: s * 0.04, lineCap: .round))

        let cy: CGFloat = -s * 0.8
        let blobs: [(CGFloat, CGFloat, CGFloat)] = [(-0.24, 0.03, 0.2), (0, -0.09, 0.27), (0.24, 0.03, 0.2), (-0.11, 0.09, 0.19), (0.12, 0.1, 0.19)]
        var cloud = Path()
        for bl in blobs {
            let c = CGPoint(x: bl.0 * s, y: cy + bl.1 * s)
            cloud.addPath(Shapes.circle(c, bl.2 * s))
        }
        // Rain falling from the cloud when on
        if b > 0.02 {
            var drops = Path()
            for k in 0..<9 {
                let dx: CGFloat = (CGFloat(k) - 4) * s * 0.07
                let speed: CGFloat = s * 1.6
                let span: CGFloat = s * 0.62
                let off: CGFloat = GardenSim.wrap(animT * speed + CGFloat(k) * s * 0.23, span)
                let y0: CGFloat = cy + s * 0.18 + off
                drops.move(to: CGPoint(x: dx, y: y0))
                drops.addLine(to: CGPoint(x: dx - 2, y: y0 + s * 0.07))
            }
            g.stroke(drops, with: .color(Color(hex: 0x9FDBFF).opacity(0.85 * Double(b))),
                     style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        let top = CGPoint(x: 0, y: cy - s * 0.3)
        let bottom = CGPoint(x: 0, y: cy + s * 0.3)
        g.fill(cloud, with: .linearGradient(Gradient(colors: [Color(hex: 0xD9E0EA), Color(hex: 0x8C9AB2)]),
                                            startPoint: top, endPoint: bottom))
        var on = g
        on.opacity = Double(b)
        on.fill(cloud, with: .linearGradient(Gradient(colors: [Color(hex: 0xF2FAFF), Color(hex: 0x6FA8F0)]),
                                             startPoint: top, endPoint: bottom))
        g.stroke(cloud, with: .color(Color.white.opacity(0.35)), lineWidth: 1.5)
        // Cheeky highlight
        let hl = CGRect(x: -s * 0.12, y: cy - s * 0.3, width: s * 0.14, height: s * 0.07)
        g.fill(Path(ellipseIn: hl), with: .color(Color.white.opacity(0.6)))
    }

    private func drawPinwheel(_ g: inout GraphicsContext, _ p: GardenPlant) {
        let s = p.size
        let b = p.bloom
        let headY: CGFloat = -s * 0.85
        drawStem(&g, s, top: headY, bend: -0.08)
        let c = CGPoint(x: 0, y: headY)
        let R: CGFloat = s * (0.3 + 0.04 * b)
        let colors: [Color] = [Color(hex: 0xFF5C7A), Color(hex: 0xFFC83D), Color(hex: 0x4FC3FF), Color(hex: 0x3EE6B5)]
        for k in 0..<4 {
            let a: CGFloat = p.spin + CGFloat(k) * .pi / 2
            let tip = CGPoint(x: c.x + cos(a) * R, y: c.y + sin(a) * R)
            let a2: CGFloat = a + 0.95
            let side = CGPoint(x: c.x + cos(a2) * R * 0.62, y: c.y + sin(a2) * R * 0.62)
            var blade = Path()
            blade.move(to: c)
            blade.addLine(to: tip)
            blade.addQuadCurve(to: side, control: CGPoint(x: c.x + cos(a + 0.5) * R * 0.95, y: c.y + sin(a + 0.5) * R * 0.95))
            blade.closeSubpath()
            g.fill(blade, with: .linearGradient(Gradient(colors: [colors[k].opacity(0.7), colors[k]]),
                                                startPoint: c, endPoint: tip))
            g.stroke(blade, with: .color(Color.white.opacity(0.45)), lineWidth: 1.2)
        }
        let pin: CGFloat = s * 0.05
        g.fill(Shapes.circle(c, pin), with: .radialGradient(Gradient(colors: [Color.white, Color(hex: 0xFFC83D)]),
                                                            center: CGPoint(x: c.x - pin * 0.3, y: c.y - pin * 0.3),
                                                            startRadius: 0, endRadius: pin * 1.2))
        // Wind swirls around the pinwheel when on
        if b > 0.02 {
            var swirl = Path()
            for k in 0..<3 {
                let a0: CGFloat = p.spin * 0.5 + CGFloat(k) * 2.1
                let rr: CGFloat = R * (1.25 + 0.12 * CGFloat(k))
                swirl.move(to: CGPoint(x: c.x + cos(a0) * rr, y: c.y + sin(a0) * rr))
                swirl.addArc(center: c, radius: rr, startAngle: .radians(Double(a0)), endAngle: .radians(Double(a0 + 1.0)), clockwise: false)
            }
            g.stroke(swirl, with: .color(Color.white.opacity(0.6 * Double(b))), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
    }

    private func drawReeds(_ g: inout GraphicsContext, _ p: GardenPlant) {
        let s = p.size
        let b = p.bloom
        let pool = CGRect(x: -s * 0.45, y: -s * 0.07, width: s * 0.9, height: s * 0.16)
        g.fill(Path(ellipseIn: pool), with: .linearGradient(Gradient(colors: [Color(hex: 0x7FE3F5), Color(hex: 0x2C7FC0)]),
                                                            startPoint: CGPoint(x: 0, y: pool.minY),
                                                            endPoint: CGPoint(x: 0, y: pool.maxY)))
        if b > 0.02 {
            for k in 0..<3 {
                let ph: CGFloat = GardenSim.wrap(animT * 0.6 + CGFloat(k) / 3, 1)
                let rw: CGFloat = s * (0.1 + 0.35 * ph)
                let rect = CGRect(x: -rw, y: -rw * 0.18, width: rw * 2, height: rw * 0.36)
                let op: Double = Double((1 - ph) * 0.7 * b)
                g.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(op)), lineWidth: 1.5)
            }
        }
        let xs: [CGFloat] = [-0.22, -0.11, 0, 0.1, 0.21]
        let hs: [CGFloat] = [0.72, 0.98, 1.08, 0.88, 0.66]
        for k in 0..<5 {
            let x0: CGFloat = xs[k] * s
            let height: CGFloat = hs[k] * s
            let lean: CGFloat = sin(animT * 1.6 + CGFloat(k) * 1.1) * s * 0.05 * (0.4 + b)
            var reed = Path()
            reed.move(to: CGPoint(x: x0, y: 0))
            let tip = CGPoint(x: x0 + lean + xs[k] * s * 0.3, y: -height)
            reed.addQuadCurve(to: tip, control: CGPoint(x: x0, y: -height * 0.5))
            let green = k % 2 == 0 ? Color(hex: 0x3DBA6A) : Color(hex: 0x2A9A58)
            g.stroke(reed, with: .color(green), style: StrokeStyle(lineWidth: max(2.5, s * 0.03), lineCap: .round))
            if k % 2 == 0 {
                let cat = CGRect(x: tip.x - s * 0.028, y: tip.y + s * 0.03, width: s * 0.056, height: s * 0.17)
                g.fill(Path(roundedRect: cat, cornerRadius: s * 0.028),
                       with: .linearGradient(Gradient(colors: [Color(hex: 0xB0703E), Color(hex: 0x6B3E22)]),
                                             startPoint: CGPoint(x: cat.minX, y: 0), endPoint: CGPoint(x: cat.maxX, y: 0)))
            } else {
                let leaf = GardenSim.leafPath(CGPoint(x: x0 + lean * 0.5, y: -height * 0.45), s * 0.22, -1.2 + CGFloat(k) * 0.2)
                g.fill(leaf, with: .color(Color(hex: 0x5FD07A)))
            }
        }
        // Little sparkle on the water when on
        if b > 0.02 {
            let tw: CGFloat = 0.5 + 0.5 * sin(animT * 3)
            let sp = Shapes.sparkle(center: CGPoint(x: s * 0.28, y: -s * 0.02), size: s * 0.05 * (0.6 + 0.4 * tw))
            g.fill(sp, with: .color(Color.white.opacity(Double(b))))
        }
    }

    private func drawBirdhouse(_ g: inout GraphicsContext, _ p: GardenPlant) {
        let s = p.size
        let b = p.bloom
        let trunk = Path(roundedRect: CGRect(x: -s * 0.065, y: -s * 0.75, width: s * 0.13, height: s * 0.75), cornerRadius: s * 0.04)
        g.fill(trunk, with: .linearGradient(Gradient(colors: [Color(hex: 0xA0704F), Color(hex: 0x5C3A28)]),
                                            startPoint: CGPoint(x: -s * 0.065, y: 0), endPoint: CGPoint(x: s * 0.065, y: 0)))
        // Canopy
        let cy: CGFloat = -s * 0.92
        let blobs: [(CGFloat, CGFloat, CGFloat)] = [(-0.2, 0.05, 0.22), (0.2, 0.05, 0.22), (0, -0.08, 0.28), (0, 0.1, 0.22)]
        var canopy = Path()
        for bl in blobs {
            canopy.addPath(Shapes.circle(CGPoint(x: bl.0 * s, y: cy + bl.1 * s), bl.2 * s))
        }
        let top = CGPoint(x: 0, y: cy - s * 0.35)
        let bottom = CGPoint(x: 0, y: cy + s * 0.32)
        g.fill(canopy, with: .linearGradient(Gradient(colors: [Color(hex: 0x6FCF5A), Color(hex: 0x2A8A45)]),
                                             startPoint: top, endPoint: bottom))
        var lit = g
        lit.opacity = 0.6 * Double(b)
        lit.fill(canopy, with: .linearGradient(Gradient(colors: [Color(hex: 0xC8F56A), Color(hex: 0x3FB85A)]),
                                               startPoint: top, endPoint: bottom))
        // Little blossoms on the canopy
        for k in 0..<6 {
            let a: CGFloat = CGFloat(k) * 1.05 + 0.3
            let rr: CGFloat = s * 0.2
            let bp = CGPoint(x: cos(a) * rr, y: cy + sin(a) * rr * 0.8)
            g.fill(Shapes.flower(center: bp, radius: s * 0.045, petals: 5, rotation: 0), with: .color(Color(hex: 0xFFD6E8)))
        }
        // Birdhouse
        let hw: CGFloat = s * 0.24
        let hh: CGFloat = s * 0.2
        let hy: CGFloat = -s * 0.5
        let body = CGRect(x: -hw / 2, y: hy - hh / 2, width: hw, height: hh)
        g.fill(Path(roundedRect: body, cornerRadius: s * 0.02), with: .color(Color.hue(p.hue, s: 0.7, b: 0.95)))
        var roof = Path()
        roof.move(to: CGPoint(x: -hw * 0.66, y: body.minY + 2))
        roof.addLine(to: CGPoint(x: 0, y: body.minY - hh * 0.6))
        roof.addLine(to: CGPoint(x: hw * 0.66, y: body.minY + 2))
        roof.closeSubpath()
        g.fill(roof, with: .color(Color(hex: 0x7A3FA0)))
        g.fill(Shapes.circle(CGPoint(x: 0, y: hy - hh * 0.05), hh * 0.2), with: .color(Color(hex: 0x2A1A30)))
        var perch = Path()
        perch.move(to: CGPoint(x: 0, y: hy + hh * 0.25))
        perch.addLine(to: CGPoint(x: 0, y: hy + hh * 0.25 + s * 0.02))
        perch.addLine(to: CGPoint(x: s * 0.05, y: hy + hh * 0.25 + s * 0.02))
        g.stroke(perch, with: .color(Color(hex: 0x5C3A28)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        // A bird on the roof when on
        if b > 0.02 {
            let bob: CGFloat = sin(animT * 5) * s * 0.012
            let bc = CGPoint(x: s * 0.03, y: body.minY - hh * 0.62 - s * 0.045 + bob)
            var bird = g
            bird.opacity = Double(b)
            let bodyR = CGRect(x: bc.x - s * 0.06, y: bc.y - s * 0.035, width: s * 0.12, height: s * 0.075)
            bird.fill(Path(ellipseIn: bodyR), with: .color(Color(hex: 0x4FC3FF)))
            let headC = CGPoint(x: bc.x + s * 0.05, y: bc.y - s * 0.035)
            bird.fill(Shapes.circle(headC, s * 0.032), with: .color(Color(hex: 0x4FC3FF)))
            var beak = Path()
            beak.move(to: CGPoint(x: headC.x + s * 0.028, y: headC.y - s * 0.008))
            beak.addLine(to: CGPoint(x: headC.x + s * 0.06, y: headC.y))
            beak.addLine(to: CGPoint(x: headC.x + s * 0.028, y: headC.y + s * 0.01))
            beak.closeSubpath()
            bird.fill(beak, with: .color(Color(hex: 0xFFB020)))
            bird.fill(Shapes.circle(CGPoint(x: headC.x + s * 0.01, y: headC.y - s * 0.008), s * 0.007), with: .color(Color(hex: 0x1A1030)))
            let wing = GardenSim.leafPath(CGPoint(x: bc.x - s * 0.03, y: bc.y - s * 0.005), s * 0.07, -0.3 + sin(animT * 9) * 0.25)
            bird.fill(wing, with: .color(Color(hex: 0x2E8FD8)))
        }
    }

    private func drawLily(_ g: inout GraphicsContext, _ p: GardenPlant) {
        let s = p.size
        let b = p.bloom
        // Bluebell arch behind
        var arch = Path()
        arch.move(to: CGPoint(x: -s * 0.22, y: 0))
        let archTop = CGPoint(x: s * 0.02, y: -s * 0.95)
        arch.addQuadCurve(to: archTop, control: CGPoint(x: -s * 0.3, y: -s * 0.8))
        g.stroke(arch, with: .color(Color(hex: 0x2E9E55)), style: StrokeStyle(lineWidth: max(3, s * 0.035), lineCap: .round))
        let bells: [CGPoint] = [CGPoint(x: s * 0.06, y: -s * 0.86), CGPoint(x: -s * 0.12, y: -s * 0.78), CGPoint(x: -s * 0.22, y: -s * 0.6)]
        for (k, bp) in bells.enumerated() {
            let swing: CGFloat = sin(animT * 2 + CGFloat(k)) * s * 0.01
            var bell = Path()
            let bw: CGFloat = s * 0.055
            let top = CGPoint(x: bp.x + swing, y: bp.y)
            bell.move(to: CGPoint(x: top.x - bw * 0.6, y: top.y))
            bell.addQuadCurve(to: CGPoint(x: top.x + bw * 0.6, y: top.y), control: CGPoint(x: top.x, y: top.y - bw * 1.1))
            bell.addLine(to: CGPoint(x: top.x + bw, y: top.y + bw * 0.9))
            bell.addQuadCurve(to: CGPoint(x: top.x - bw, y: top.y + bw * 0.9), control: CGPoint(x: top.x, y: top.y + bw * 0.5))
            bell.closeSubpath()
            g.fill(bell, with: .color(Color.hue(0.62, s: 0.45 + 0.3 * Double(b), b: 1)))
        }
        // Pool
        let pool = CGRect(x: -s * 0.48, y: -s * 0.08, width: s * 0.96, height: s * 0.2)
        g.fill(Path(ellipseIn: pool), with: .linearGradient(Gradient(colors: [Color(hex: 0x8AE8F5), Color(hex: 0x2A86C8)]),
                                                            startPoint: CGPoint(x: 0, y: pool.minY), endPoint: CGPoint(x: 0, y: pool.maxY)))
        // Flowing brook lines
        var flow = Path()
        for k in 0..<3 {
            let ph: CGFloat = GardenSim.wrap(animT * 0.5 + CGFloat(k) * 0.33, 1)
            let x: CGFloat = -s * 0.4 + ph * s * 0.7
            let y: CGFloat = -s * 0.02 + CGFloat(k) * s * 0.035
            flow.move(to: CGPoint(x: x, y: y))
            flow.addLine(to: CGPoint(x: x + s * 0.12, y: y))
        }
        g.stroke(flow, with: .color(Color.white.opacity(0.35 + 0.45 * Double(b))), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        // Lily pad with notch
        let padC = CGPoint(x: -s * 0.14, y: -s * 0.01)
        let padR: CGFloat = s * 0.16
        var pad = Path()
        pad.move(to: padC)
        pad.addArc(center: padC, radius: padR, startAngle: .degrees(-60), endAngle: .degrees(-100), clockwise: false)
        pad.closeSubpath()
        let padT = CGAffineTransform(translationX: padC.x, y: padC.y).scaledBy(x: 1, y: 0.45).translatedBy(x: -padC.x, y: -padC.y)
        g.fill(pad.applying(padT), with: .color(Color(hex: 0x3FBF5A)))
        // Lotus
        let lc = CGPoint(x: s * 0.12, y: -s * 0.05)
        let spread: CGFloat = 0.28 + 0.2 * b
        let len: CGFloat = s * (0.2 + 0.06 * b)
        for k in 0..<5 {
            let a: CGFloat = -.pi / 2 + (CGFloat(k) - 2) * spread
            let rect = CGRect(x: 0, y: -len * 0.2, width: len, height: len * 0.4)
            let t = CGAffineTransform(translationX: lc.x, y: lc.y).rotated(by: a)
            let petal = Path(ellipseIn: rect).applying(t)
            let grad = Gradient(colors: [Color.white, Color.hue(p.hue, s: 0.45 + 0.35 * Double(b), b: 1)])
            g.fill(petal, with: .linearGradient(grad, startPoint: lc, endPoint: CGPoint(x: lc.x, y: lc.y - len)))
        }
        g.fill(Shapes.circle(CGPoint(x: lc.x, y: lc.y - s * 0.02), s * 0.025), with: .color(Color(hex: 0xFFD23F)))
    }

    private func drawFireflyBush(_ g: inout GraphicsContext, _ p: GardenPlant) {
        let s = p.size
        let b = p.bloom
        let c = CGPoint(x: 0, y: -s * 0.4)
        var pts: [CGPoint] = []
        for k in 0..<14 {
            let a: CGFloat = CGFloat(k) / 14 * .pi * 2
            let wobble: CGFloat = 1 + 0.12 * sin(a * 5 + p.phase)
            let rx: CGFloat = s * 0.48 * wobble
            let ry: CGFloat = s * 0.42 * wobble
            var y: CGFloat = c.y + sin(a) * ry
            if y > -s * 0.02 { y = -s * 0.02 }
            pts.append(CGPoint(x: c.x + cos(a) * rx, y: y))
        }
        let bush = Shapes.smoothClosed(pts)
        let top = CGPoint(x: 0, y: c.y - s * 0.45)
        let bottom = CGPoint(x: 0, y: 0)
        g.fill(bush, with: .linearGradient(Gradient(colors: [Color(hex: 0x3E9A5A), Color(hex: 0x1A5A3A)]),
                                           startPoint: top, endPoint: bottom))
        var lit = g
        lit.opacity = 0.5 * Double(b)
        lit.fill(bush, with: .radialGradient(Gradient(colors: [Color(hex: 0xD8FF7A), Color(hex: 0x2F8A4A).opacity(0)]),
                                             center: c, startRadius: 0, endRadius: s * 0.5))
        // Leaf texture
        for k in 0..<9 {
            let hx: CGFloat = (GardenSim.hash(k, 60) - 0.5) * s * 0.7
            let hy: CGFloat = c.y + (GardenSim.hash(k, 61) - 0.5) * s * 0.5
            let leaf = GardenSim.leafPath(CGPoint(x: hx, y: hy), s * 0.1, GardenSim.hash(k, 62) * 6)
            g.fill(leaf, with: .color(Color(hex: 0x5FC46A).opacity(0.7)))
        }
        // Fireflies around the bush when on
        if b > 0.02 {
            var dots: [CGPoint] = []
            for k in 0..<8 {
                let a: CGFloat = animT * (0.4 + GardenSim.hash(k, 63) * 0.4) + CGFloat(k) * 0.8
                let rx: CGFloat = s * (0.3 + GardenSim.hash(k, 64) * 0.3)
                let ry: CGFloat = s * (0.25 + GardenSim.hash(k, 65) * 0.2)
                dots.append(CGPoint(x: cos(a) * rx, y: c.y + sin(a * 1.3) * ry))
            }
            var glow = g
            glow.blendMode = .plusLighter
            let op: Double = Double(b)
            glow.drawLayer { l in
                l.addFilter(.blur(radius: 6))
                for d in dots {
                    l.fill(Shapes.circle(d, 8), with: .color(Color(hex: 0xE8FF6A).opacity(0.8 * op)))
                }
            }
            for d in dots {
                g.fill(Shapes.circle(d, 2.4), with: .color(Color(hex: 0xFFFFD0).opacity(op)))
            }
        }
    }

    // MARK: Sprouts

    private func drawSprouts(_ gc: inout GraphicsContext) {
        guard !sprouts.isEmpty else { return }
        var glow = gc
        glow.blendMode = .plusLighter
        for sp in sprouts {
            let grow: CGFloat = clamp(sp.age / 0.7, 0, 1)
            let inv: CGFloat = 1 - grow
            let pop: CGFloat = 1 - inv * inv * inv + sin(grow * .pi) * 0.14
            let fadeOut: CGFloat = clamp((sp.life - sp.age) / 1.2, 0, 1)
            let k: CGFloat = pop * fadeOut
            if k < 0.01 { continue }
            let s: CGFloat = sp.size
            let sway: CGFloat = sin(animT * 1.6 + sp.phase) * 0.12
            var g = gc
            g.translateBy(x: sp.pos.x, y: sp.pos.y)
            g.rotate(by: .radians(Double(sway)))
            g.scaleBy(x: k * (1 - beatGlow * 0.08), y: k * (1 + beatGlow * 0.16))
            var stem = Path()
            stem.move(to: .zero)
            stem.addQuadCurve(to: CGPoint(x: 0, y: -s), control: CGPoint(x: s * 0.18, y: -s * 0.5))
            g.stroke(stem, with: .color(Color(hex: 0x2E9E55)), style: StrokeStyle(lineWidth: max(2, s * 0.07), lineCap: .round))
            g.fill(GardenSim.leafPath(CGPoint(x: s * 0.04, y: -s * 0.38), s * 0.34, -0.6), with: .color(Color(hex: 0x5FD07A)))
            let head = CGPoint(x: 0, y: -s)
            let petalR: CGFloat = s * 0.36
            let rot: CGFloat = animT * 0.3 + sp.phase
            let petalGrad = Gradient(colors: [Color.hue(sp.hue + 0.05, s: 0.3, b: 1), Color.hue(sp.hue, s: 0.85, b: 1)])
            g.fill(Shapes.flower(center: head, radius: petalR, petals: sp.petals, rotation: rot),
                   with: .radialGradient(petalGrad, center: head, startRadius: 0, endRadius: petalR))
            g.fill(Shapes.circle(head, petalR * 0.3), with: .color(Color(hex: 0xFFE27A)))
            let headW = CGPoint(x: sp.pos.x, y: sp.pos.y - s * k)
            let gr: CGFloat = s * 0.7 * k
            let gOp: Double = Double(0.3 * k)
            let gGrad = Gradient(colors: [Color.hue(sp.hue, s: 0.6, b: 1, opacity: gOp), Color.hue(sp.hue, s: 0.6, b: 1, opacity: 0)])
            glow.fill(Shapes.circle(headW, gr), with: .radialGradient(gGrad, center: headW, startRadius: 0, endRadius: gr))
        }
    }

    // MARK: Ambient world

    private func drawAmbient(_ gc: inout GraphicsContext) {
        let w = size.width
        let h = size.height

        // A few soft glow-motes always drift low over the meadow, so the garden is alive when idle.
        var drift = gc
        drift.blendMode = .plusLighter
        for i in 0..<8 {
            let bx: CGFloat = GardenSim.hash(i, 110) * w
            let x: CGFloat = bx + sin(animT * 0.25 + CGFloat(i) * 1.3) * w * 0.06
            let y: CGFloat = h * (0.62 + GardenSim.hash(i, 111) * 0.2) + cos(animT * 0.35 + CGFloat(i)) * h * 0.03
            let tw: CGFloat = 0.5 + 0.5 * sin(animT * 1.3 + CGFloat(i) * 2.3)
            let rr: CGFloat = 10 + 8 * tw
            let op: Double = Double(0.1 + 0.18 * tw)
            let c = CGPoint(x: x, y: y)
            let mg = Gradient(colors: [Color(hex: 0xFFF6B0).opacity(op), Color(hex: 0xFFF6B0).opacity(0)])
            drift.fill(Shapes.circle(c, rr), with: .radialGradient(mg, center: c, startRadius: 0, endRadius: rr))
        }

        if toneAmt > 0.01 {
            let count = Int(10 * toneAmt + 0.5)
            for i in 0..<count {
                let speed: CGFloat = 16 + GardenSim.hash(i, 70) * 14
                let span: CGFloat = h * 0.7
                let y: CGFloat = GardenSim.wrap(GardenSim.hash(i, 71) * span - animT * speed, span)
                let x: CGFloat = GardenSim.hash(i, 72) * w + sin(animT * 0.5 + CGFloat(i)) * 30
                let fade: CGFloat = min(1, y / (h * 0.15))
                let op: Double = Double(0.6 * toneAmt * fade)
                let hue: Double = Double(GardenSim.hash(i, 73))
                let ns: CGFloat = 9 + GardenSim.hash(i, 74) * 7
                gc.fill(GardenSim.notePath(CGPoint(x: x, y: y), ns), with: .color(Color.hue(hue, s: 0.6, b: 1, opacity: op)))
            }
        }

        if birdAmt > 0.01 {
            let count = Int(6 * birdAmt + 0.5)
            for i in 0..<count {
                let speed: CGFloat = 45 + GardenSim.hash(i, 80) * 40
                let dir: CGFloat = i % 2 == 0 ? 1 : -1
                let x: CGFloat = GardenSim.wrap(GardenSim.hash(i, 81) * (w + 100) + dir * animT * speed, w + 100) - 50
                let y: CGFloat = h * (0.1 + GardenSim.hash(i, 82) * 0.3) + sin(animT * 1.8 + CGFloat(i) * 2) * 16
                let flap: CGFloat = sin(animT * (8 + GardenSim.hash(i, 83) * 3) + CGFloat(i))
                let span: CGFloat = 12 + GardenSim.hash(i, 84) * 8
                let tipY: CGFloat = y - flap * span * 0.5
                let ctrlY: CGFloat = y - span * 0.35 - flap * span * 0.2
                var bird = Path()
                bird.move(to: CGPoint(x: x - span, y: tipY))
                bird.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - span * 0.5, y: ctrlY))
                bird.addQuadCurve(to: CGPoint(x: x + span, y: tipY), control: CGPoint(x: x + span * 0.5, y: ctrlY))
                gc.stroke(bird, with: .color(Color(hex: 0x24304A).opacity(0.8 * Double(birdAmt))),
                          style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }

        if windAmt > 0.01 {
            var swirls = Path()
            for i in 0..<4 {
                let speed: CGFloat = 90 + GardenSim.hash(i, 90) * 50
                let x: CGFloat = GardenSim.wrap(GardenSim.hash(i, 91) * (w + 300) + animT * speed, w + 300) - 150
                let y: CGFloat = h * (0.15 + GardenSim.hash(i, 92) * 0.4)
                swirls.move(to: CGPoint(x: x, y: y))
                swirls.addCurve(to: CGPoint(x: x + 140, y: y),
                                control1: CGPoint(x: x + 45, y: y - 22),
                                control2: CGPoint(x: x + 95, y: y + 22))
            }
            gc.stroke(swirls, with: .color(Color.white.opacity(0.3 * Double(windAmt))),
                      style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            let count = Int(16 * windAmt + 0.5)
            for i in 0..<count {
                let speed: CGFloat = 70 + GardenSim.hash(i, 93) * 80
                let x: CGFloat = GardenSim.wrap(GardenSim.hash(i, 94) * (w + 80) + animT * speed, w + 80) - 40
                let y: CGFloat = h * (0.12 + GardenSim.hash(i, 95) * 0.6) + sin(animT * 1.5 + CGFloat(i)) * 26
                let rot: CGFloat = animT * (1.5 + GardenSim.hash(i, 96) * 2) + CGFloat(i)
                let len: CGFloat = 15 + GardenSim.hash(i, 97) * 10
                let hue: Double = 0.06 + Double(GardenSim.hash(i, 98)) * 0.24
                gc.fill(GardenSim.leafPath(CGPoint(x: x, y: y), len, rot),
                        with: .color(Color.hue(hue, s: 0.8, b: 0.95, opacity: 0.9 * Double(windAmt))))
            }
        }

        if cricketAmt > 0.01 {
            let count = Int(26 * cricketAmt + 0.5)
            var pts: [CGPoint] = []
            var ops: [Double] = []
            for i in 0..<count {
                let bx: CGFloat = GardenSim.hash(i, 100) * w
                let by: CGFloat = h * (0.4 + GardenSim.hash(i, 101) * 0.45)
                let x: CGFloat = bx + sin(animT * 0.4 + CGFloat(i)) * 40
                let y: CGFloat = by + cos(animT * 0.5 + CGFloat(i) * 1.7) * 25
                let pulse: CGFloat = 0.5 + 0.5 * sin(animT * 2 + CGFloat(i) * 3)
                pts.append(CGPoint(x: x, y: y))
                ops.append(Double(cricketAmt * (0.25 + 0.75 * pulse)))
            }
            var glow = gc
            glow.blendMode = .plusLighter
            glow.drawLayer { l in
                l.addFilter(.blur(radius: 7))
                for k in pts.indices {
                    l.fill(Shapes.circle(pts[k], 9), with: .color(Color(hex: 0xE0FF60).opacity(0.75 * ops[k])))
                }
            }
            for k in pts.indices {
                glow.fill(Shapes.circle(pts[k], 2.5), with: .color(Color(hex: 0xFFFFD8).opacity(ops[k])))
            }
        }

        if rainAmt > 0.01 {
            let count = Int(110 * rainAmt)
            var path = Path()
            for i in 0..<count {
                let hs: CGFloat = GardenSim.hash(i, 3)
                let speed: CGFloat = 520 + hs * 300
                let y: CGFloat = GardenSim.wrap(GardenSim.hash(i, 2) * (h + 60) + animT * speed, h + 60) - 30
                let x: CGFloat = GardenSim.wrap(GardenSim.hash(i, 1) * (w + 60) - y * 0.22, w + 60) - 30
                let len: CGFloat = 14 + hs * 14
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x - len * 0.22, y: y + len))
            }
            gc.stroke(path, with: .color(Color(hex: 0xCDEBFF).opacity(0.55 * Double(rainAmt))),
                      style: StrokeStyle(lineWidth: 2, lineCap: .round))
            // Splash rings on the ground
            for i in 0..<10 {
                let ph: CGFloat = GardenSim.wrap(animT * 1.2 + GardenSim.hash(i, 4), 1)
                let cycle: CGFloat = (animT * 1.2 + GardenSim.hash(i, 4)).rounded(.down)
                let sx: CGFloat = GardenSim.wrap(GardenSim.hash(i, 5) * w + cycle * 137, w)
                let sy: CGFloat = groundY(sx) + 10 + GardenSim.hash(i, 6) * 30
                let rw: CGFloat = 4 + ph * 16
                let rect = CGRect(x: sx - rw, y: sy - rw * 0.3, width: rw * 2, height: rw * 0.6)
                gc.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(Double((1 - ph) * 0.5 * rainAmt))), lineWidth: 1.5)
            }
        }
    }

    private func drawParticles(_ gc: inout GraphicsContext) {
        if !rings.isEmpty {
            for r in rings {
                let rad: CGFloat = r.radius + r.age * r.radius * 1.6
                let op: Double = Double((1 - r.age) * 0.8)
                let lw: CGFloat = 1.5 + (1 - r.age) * 4
                gc.stroke(Shapes.circle(r.center, rad), with: .color(Color.hue(r.hue, s: 0.5, b: 1, opacity: op)), lineWidth: lw)
            }
        }
        guard !particles.isEmpty else { return }
        var glow = gc
        glow.blendMode = .plusLighter
        let parts = particles
        glow.drawLayer { l in
            l.addFilter(.blur(radius: 8))
            for p in parts {
                let a: CGFloat = particleAlpha(p)
                let r: CGFloat = p.isNote ? p.size * 1.4 : p.size * 2.2
                l.fill(Shapes.circle(p.pos, r), with: .color(Color.hue(p.hue, s: 0.7, b: 1, opacity: Double(a * 0.7))))
            }
        }
        for p in parts {
            let a: CGFloat = particleAlpha(p)
            if p.isNote {
                gc.fill(GardenSim.notePath(p.pos, p.size), with: .color(Color.hue(p.hue, s: 0.55, b: 1, opacity: Double(a))))
            } else {
                let sp = Shapes.sparkle(center: p.pos, size: p.size * 1.6, rotation: p.seed)
                glow.fill(sp, with: .color(Color.white.opacity(Double(a))))
            }
        }
    }

    private func particleAlpha(_ p: GardenParticle) -> CGFloat {
        let t: CGFloat = p.life / max(p.maxLife, 0.01)
        let age: CGFloat = p.maxLife - p.life
        let fadeIn: CGFloat = min(1, age / 0.25)
        return clamp(t * fadeIn, 0, 1)
    }
}
