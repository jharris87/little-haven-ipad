import SwiftUI

// MARK: - Ripple Pond (spec 4.1)
//
// Up to five fingers make luminous rainbow ripples. Koi follow the latest touch and otherwise
// wander. Lotus flowers bloom when touched; lily pads bob when ripples pass under them.

struct RipplePondView: View {
    let ctx: PlayContext
    @State private var sim = PondSim()

    var body: some View {
        TimelineView(.animation(paused: ctx.paused)) { timeline in
            Canvas { gc, size in
                let now: TimeInterval = timeline.date.timeIntervalSinceReferenceDate
                sim.update(now: now, size: size, ctx: ctx)
                sim.draw(&gc, size: size, now: now)
            }
        }
        .overlay(MultiTouchLayer { e in
            if !ctx.paused { sim.touch(e, ctx: ctx) }
        })
        .onAppear {
            registerTools()
            sim.applyAmbience()
        }
        .onChange(of: ctx.choice) { _, _ in
            sim.reset()
            registerTools()
        }
        .onDisappear { sim.releaseTouches() }
    }

    private func registerTools() {
        let s: PondSim = sim
        let c: PlayContext = ctx
        ctx.tools = [
            ToolItem(id: "pond.clear", title: "Clear", symbol: "sparkles", action: { s.reset() }),
            ToolItem(id: "pond.ripple", title: "+ Ripple", symbol: "drop.circle.fill", action: { s.randomRipple() }),
            ToolItem(id: "pond.rain", title: "Gentle rain", symbol: "cloud.rain.fill",
                     isOn: { s.raining },
                     action: {
                         s.setRain(!s.raining)
                         c.bumpTools()
                     }),
            ToolItem(id: "pond.feed", title: "Feed the koi", symbol: "fish.fill", action: { s.feedFromTool() }),
        ]
    }
}

// MARK: - Model types (file private)

private struct PondRipple {
    var center: CGPoint
    var age: CGFloat = 0
    var life: CGFloat
    var speed: CGFloat
    var strength: CGFloat
    var hue: Double
    var rings: Int
    var spacing: CGFloat
}

private struct PondSpot {
    var u: CGFloat      // 0 head ... 1 tail
    var v: CGFloat      // -1 ... 1 across the body
    var r: CGFloat      // radius as a fraction of fish length
}

private struct PondFish {
    var pos: CGPoint
    var heading: CGFloat
    var speed: CGFloat = 0
    var length: CGFloat
    var phase: CGFloat
    var swim: CGFloat = 0.4
    var palette: Int
    var wander: CGPoint
    var offset: CGPoint
    var spots: [PondSpot]
}

private struct PondPad {
    var pos: CGPoint
    var radius: CGFloat
    var notch: CGFloat
    var bob: CGFloat = 0
    var bobV: CGFloat = 0
    var pushDir: CGFloat = 0
    var spin: CGFloat = 0
    var hasFlower: Bool
    var flowerHue: Double
    var flowerSat: Double
    var open: CGFloat = 0
    var openUntil: CGFloat = -100
}

private struct PondMote {
    var pos: CGPoint
    var vel: CGPoint
    var phase: CGFloat
    var size: CGFloat
    var hue: Double
}

private struct PondSpark {
    var pos: CGPoint
    var vel: CGPoint
    var age: CGFloat = 0
    var life: CGFloat
    var hue: Double
    var size: CGFloat
    var spin: CGFloat
}

private struct PondTouch {
    var last: CGPoint
    var travel: CGFloat
    var lastTime: TimeInterval = 0
    var speed: CGFloat = 0
    var origin: CGPoint = .zero     // where the finger last settled (for hold-to-feed)
    var nextFeed: CGFloat = 0       // sim time when a resting finger next sprinkles food
}

/// A glowing food pellet floating on the surface; koi swim over and nibble it.
private struct PondPellet {
    var pos: CGPoint
    var age: CGFloat = 0
    var life: CGFloat
    var hue: Double
    var bob: CGFloat
}

/// A blossom petal floating on the water; ripples push it gently.
private struct PondPetal {
    var pos: CGPoint
    var vel: CGPoint
    var rot: CGFloat
    var spin: CGFloat
    var size: CGFloat
    var hue: Double
    var phase: CGFloat
}

/// A raindrop on its way down; it lands on `target` after `fall` seconds.
private struct PondRainDrop {
    var target: CGPoint
    var age: CGFloat = 0
    var fall: CGFloat
    var hue: Double
}

// MARK: - Simulation

private final class PondSim {
    private var clock = SimClock()
    private var size: CGSize = .zero
    private var t: CGFloat = 0
    private var amb: CGFloat = 0
    private var motion: CGFloat = 1
    private var gentle: Bool = false
    private var haptics: Bool = true

    private var ripples: [PondRipple] = []
    private var fish: [PondFish] = []
    private var pads: [PondPad] = []
    private var motes: [PondMote] = []
    private var sparks: [PondSpark] = []
    private var touches: [Int: PondTouch] = [:]
    private var lastTouchPoint: CGPoint? = nil
    private var lastTouchTime: CGFloat = -100
    private var hueCursor: Double = 0.48
    private let throttle = Throttle()
    private let bloomStreak = SoundStreak(window: 6)
    private let tapStreak = SoundStreak(window: 0.9)
    private let eatStreak = SoundStreak(window: 2.5)

    // Rain and feeding
    private(set) var raining: Bool = false
    private var rainTimer: CGFloat = 0.4
    private var rainDrops: [PondRainDrop] = []
    private var rainStep: Int = 4
    private var rainCount: Int = 0
    private var pellets: [PondPellet] = []
    private var petals: [PondPetal] = []

    private let maxRipples: Int = 42
    private let maxSparks: Int = 140
    private let maxPellets: Int = 14
    private let maxRainDrops: Int = 8
    private let tau: CGFloat = CGFloat.pi * 2

    // MARK: Lifecycle

    func reset() {
        ripples.removeAll()
        sparks.removeAll()
        touches.removeAll()
        pellets.removeAll()
        rainDrops.removeAll()
        lastTouchPoint = nil
        lastTouchTime = -100
        for i in pads.indices {
            pads[i].openUntil = -100
            pads[i].bobV += 1.5
        }
    }

    func releaseTouches() {
        touches.removeAll()
    }

    /// Pond water bed, with soft rain on top while it is raining.
    func applyAmbience() {
        var beds: [AmbienceKind: Float] = [.pond: 0.6, .brook: 0.16]
        if raining {
            beds[.pond] = 0.5
            beds[.rain] = 0.3
        }
        SoundEngine.shared.setActivityAmbience(beds)
    }

    func setRain(_ on: Bool) {
        raining = on
        rainTimer = 0.25
        applyAmbience()
        let engine = SoundEngine.shared
        if on {
            engine.play(.shimmer, freq: Music.freq(79), gain: 0.08, pan: 0)
            engine.playLater(0.10, .plink, freq: Music.freq(84), gain: 0.12, pan: -0.4)
            engine.playLater(0.22, .plink, freq: Music.freq(88), gain: 0.10, pan: 0.4)
            engine.playLater(0.34, .plink, freq: Music.freq(91), gain: 0.08, pan: 0)
        } else {
            engine.play(.glass, freq: Music.freq(76), gain: 0.08, pan: 0)
            engine.playLater(0.12, .glass, freq: Music.freq(72), gain: 0.06, pan: 0)
        }
    }

    /// Sprinkles food somewhere near the middle of the pond.
    func feedFromTool() {
        guard size.width > 1 else { return }
        let p = CGPoint(x: rand(size.width * 0.3, size.width * 0.7),
                        y: rand(size.height * 0.3, size.height * 0.7))
        dropFood(at: p, count: 5)
    }

    // MARK: Layout

    private func layout(_ newSize: CGSize) {
        let old: CGSize = size
        size = newSize
        guard newSize.width > 1, newSize.height > 1 else { return }
        if old.width > 1 && old.height > 1 && !fish.isEmpty {
            let sx: CGFloat = newSize.width / old.width
            let sy: CGFloat = newSize.height / old.height
            for i in fish.indices {
                fish[i].pos = CGPoint(x: fish[i].pos.x * sx, y: fish[i].pos.y * sy)
                fish[i].wander = CGPoint(x: fish[i].wander.x * sx, y: fish[i].wander.y * sy)
            }
            for i in pads.indices {
                pads[i].pos = CGPoint(x: pads[i].pos.x * sx, y: pads[i].pos.y * sy)
            }
            for i in motes.indices {
                motes[i].pos = CGPoint(x: motes[i].pos.x * sx, y: motes[i].pos.y * sy)
            }
            for i in petals.indices {
                petals[i].pos = CGPoint(x: petals[i].pos.x * sx, y: petals[i].pos.y * sy)
            }
            for i in pellets.indices {
                pellets[i].pos = CGPoint(x: pellets[i].pos.x * sx, y: pellets[i].pos.y * sy)
            }
            rainDrops.removeAll()
            ripples.removeAll()
            if let p = lastTouchPoint { lastTouchPoint = CGPoint(x: p.x * sx, y: p.y * sy) }
            return
        }
        buildScene()
    }

    private func buildScene() {
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        let unit: CGFloat = min(w, h)

        // Lily pads
        pads.removeAll()
        let spots: [CGPoint] = [
            CGPoint(x: 0.14, y: 0.20), CGPoint(x: 0.84, y: 0.17), CGPoint(x: 0.11, y: 0.76),
            CGPoint(x: 0.87, y: 0.74), CGPoint(x: 0.57, y: 0.88), CGPoint(x: 0.44, y: 0.11),
        ]
        let flowerHues: [Double] = [0.93, 0.80, 0.03, 0.95, 0.88, 0.75]
        let flowerSats: [Double] = [0.55, 0.45, 0.50, 0.12, 0.60, 0.40]
        for (i, s) in spots.enumerated() {
            let jx: CGFloat = rand(-0.03, 0.03)
            let jy: CGFloat = rand(-0.03, 0.03)
            let pos = CGPoint(x: (s.x + jx) * w, y: (s.y + jy) * h)
            let r: CGFloat = unit * 0.072 * rand(0.85, 1.2)
            let pad = PondPad(pos: pos, radius: r, notch: rand(0, tau),
                              spin: rand(0, tau),
                              hasFlower: i != 2 && i != 5,
                              flowerHue: flowerHues[i], flowerSat: flowerSats[i])
            pads.append(pad)
        }

        // Koi
        fish.removeAll()
        let count: Int = unit > 600 ? 6 : 5
        for i in 0..<count {
            let a: CGFloat = CGFloat(i) * tau / CGFloat(count)
            let ring: CGFloat = rand(55, 95)
            let len: CGFloat = unit * rand(0.085, 0.12)
            var sp: [PondSpot] = []
            let nSpots: Int = Int.random(in: 2...4)
            for _ in 0..<nSpots {
                sp.append(PondSpot(u: rand(0.12, 0.8), v: rand(-0.7, 0.7), r: rand(0.07, 0.14)))
            }
            let f = PondFish(pos: CGPoint(x: rand(0.2, 0.8) * w, y: rand(0.25, 0.75) * h),
                             heading: rand(0, tau),
                             length: len,
                             phase: rand(0, tau),
                             palette: i % 3,
                             wander: randomWander(),
                             offset: CGPoint(x: cos(a) * ring, y: sin(a) * ring),
                             spots: sp)
            fish.append(f)
        }

        // Fireflies / motes
        motes.removeAll()
        for _ in 0..<24 {
            let ang: CGFloat = rand(0, tau)
            let spd: CGFloat = rand(4, 12)
            motes.append(PondMote(pos: CGPoint(x: rand(0, w), y: rand(0, h)),
                                  vel: CGPoint(x: cos(ang) * spd, y: sin(ang) * spd),
                                  phase: rand(0, tau),
                                  size: rand(1.4, 3.0),
                                  hue: Double(rand(0.12, 0.2))))
        }

        // Blossom petals floating on the surface
        petals.removeAll()
        let petalCount: Int = unit > 600 ? 12 : 9
        let petalHues: [Double] = [0.94, 0.97, 0.90, 0.02, 0.86]
        for i in 0..<petalCount {
            let ang: CGFloat = rand(0, tau)
            let spd: CGFloat = rand(2, 6)
            petals.append(PondPetal(pos: CGPoint(x: rand(0.05, 0.95) * w, y: rand(0.05, 0.95) * h),
                                    vel: CGPoint(x: cos(ang) * spd, y: sin(ang) * spd),
                                    rot: rand(0, tau),
                                    spin: rand(-0.25, 0.25),
                                    size: unit * rand(0.014, 0.022),
                                    hue: petalHues[i % petalHues.count],
                                    phase: rand(0, tau)))
        }
    }

    private func randomWander() -> CGPoint {
        let w: CGFloat = max(size.width, 200)
        let h: CGFloat = max(size.height, 200)
        return CGPoint(x: rand(w * 0.12, w * 0.88), y: rand(h * 0.15, h * 0.85))
    }

    // MARK: Update

    func update(now: TimeInterval, size newSize: CGSize, ctx: PlayContext) {
        let dw: CGFloat = abs(newSize.width - size.width)
        let dh: CGFloat = abs(newSize.height - size.height)
        if dw > 0.5 || dh > 0.5 { layout(newSize) }
        motion = ctx.motion
        gentle = ctx.settings.gentleColors
        haptics = ctx.settings.haptics
        let n: Int = clock.steps(now: now)
        if n <= 0 { return }
        for _ in 0..<n { step(CGFloat(1.0 / 60.0)) }
    }

    private func step(_ dt: CGFloat) {
        guard size.width > 1 else { return }
        t += dt
        amb += dt * motion

        // Ripples
        for i in ripples.indices { ripples[i].age += dt }
        ripples.removeAll { $0.age >= $0.life }

        stepPads(dt)
        stepFeeding()
        stepFish(dt)
        stepMotes(dt)
        stepPetals(dt)
        stepRain(dt)

        // Pellets slowly soften away if nobody eats them.
        for i in pellets.indices {
            pellets[i].age += dt
            pellets[i].bob += dt * 2.2
        }
        pellets.removeAll { $0.age >= $0.life }

        // Sparks
        for i in sparks.indices {
            sparks[i].age += dt
            sparks[i].pos += sparks[i].vel * dt
            sparks[i].vel = sparks[i].vel * (1 - min(1, dt * 1.8))
            sparks[i].spin += dt * 2
        }
        sparks.removeAll { $0.age >= $0.life }
    }

    private func stepPads(_ dt: CGFloat) {
        for i in pads.indices {
            var p = pads[i]
            for r in ripples {
                let d: CGFloat = r.center.distance(to: p.pos)
                let cur: CGFloat = r.age * r.speed
                let prev: CGFloat = (r.age - dt) * r.speed
                if d > prev && d <= cur {
                    let fade: CGFloat = 1 - r.age / r.life
                    p.bobV += 5.0 * r.strength * fade
                    p.pushDir = atan2(p.pos.y - r.center.y, p.pos.x - r.center.x)
                }
            }
            let acc: CGFloat = -p.bob * 38 - p.bobV * 3.0
            p.bobV += acc * dt
            p.bob += p.bobV * dt
            p.bob = clamp(p.bob, -1.5, 1.5)
            p.spin += dt * 0.035 * motion

            let target: CGFloat = t < p.openUntil ? 1 : 0
            let rate: CGFloat = target > p.open ? 1.9 : 0.6
            p.open += (target - p.open) * min(1, dt * rate)
            pads[i] = p
        }
    }

    /// A finger resting in one spot sprinkles food for the koi.
    private func stepFeeding() {
        if touches.isEmpty { return }
        for (id, tr) in touches {
            if t < tr.nextFeed { continue }
            if tr.last.distance(to: tr.origin) > 26 { continue }
            dropFood(at: tr.last, count: 3)
            var updated = tr
            updated.nextFeed = t + 1.1
            touches[id] = updated
        }
    }

    private func stepPetals(_ dt: CGFloat) {
        if petals.isEmpty { return }
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        for i in petals.indices {
            var p = petals[i]
            // Ripples passing under a petal give it a soft push outward.
            for r in ripples {
                let d: CGFloat = r.center.distance(to: p.pos)
                let cur: CGFloat = r.age * r.speed
                let prev: CGFloat = (r.age - dt) * r.speed
                if d > prev && d <= cur && d > 0.5 {
                    let fade: CGFloat = 1 - r.age / r.life
                    let dir: CGPoint = (p.pos - r.center) * (1 / d)
                    p.vel += dir * (34 * r.strength * fade)
                    p.spin += rand(-0.6, 0.6) * fade
                }
            }
            let drift = CGPoint(x: sin(amb * 0.11 + p.phase) * 3, y: cos(amb * 0.09 + p.phase) * 3)
            p.vel = p.vel * (1 - min(1, dt * 0.9))
            p.pos += (p.vel + drift * motion) * dt
            p.spin = p.spin * (1 - min(1, dt * 0.5))
            p.rot += p.spin * dt + 0.05 * dt * motion
            let m: CGFloat = p.size * 2
            if p.pos.x < -m { p.pos.x = w + m }
            if p.pos.x > w + m { p.pos.x = -m }
            if p.pos.y < -m { p.pos.y = h + m }
            if p.pos.y > h + m { p.pos.y = -m }
            petals[i] = p
        }
    }

    private func stepRain(_ dt: CGFloat) {
        // Drops already falling always land, even if the rain was just switched off.
        if !rainDrops.isEmpty {
            for i in rainDrops.indices { rainDrops[i].age += dt }
            var k: Int = 0
            while k < rainDrops.count {
                if rainDrops[k].age >= rainDrops[k].fall {
                    let d: PondRainDrop = rainDrops.remove(at: k)
                    rainImpact(d)
                } else {
                    k += 1
                }
            }
        }
        guard raining else { return }
        rainTimer -= dt
        if rainTimer > 0 || rainDrops.count >= maxRainDrops { return }
        rainTimer = motion == 0 ? rand(0.8, 1.4) : rand(0.2, 0.5)
        let p = CGPoint(x: rand(0.04, 0.96) * size.width, y: rand(0.04, 0.96) * size.height)
        hueCursor += 0.037
        let hue: Double = 0.48 + hueCursor.truncatingRemainder(dividingBy: 0.32)
        rainDrops.append(PondRainDrop(target: p, fall: 0.34, hue: hue))
    }

    private func rainImpact(_ d: PondRainDrop) {
        addRipple(at: d.target, strength: 0.42)
        let sprayCount: Int = motion == 0 ? 2 : 5
        for k in 0..<sprayCount {
            if sparks.count >= maxSparks { break }
            let a: CGFloat = CGFloat(k) * tau / CGFloat(sprayCount) + rand(-0.4, 0.4)
            let s: CGFloat = rand(18, 42)
            sparks.append(PondSpark(pos: d.target,
                                    vel: CGPoint(x: cos(a) * s, y: sin(a) * s),
                                    life: rand(0.35, 0.6),
                                    hue: d.hue,
                                    size: rand(1.5, 2.8),
                                    spin: rand(0, tau)))
        }
        // The rain plays a slow wandering pentatonic melody, one soft drop at a time.
        let moves: [Int] = [-2, -1, -1, 1, 1, 2]
        rainStep = clamp(rainStep + (moves.randomElement() ?? 1), 0, 9)
        rainCount += 1
        let w: CGFloat = max(size.width, 1)
        let pan: CGFloat = clamp(d.target.x / w * 2 - 1, -1, 1)
        let midi: Int = Music.pentatonicStep(rainStep, base: 72)
        let engine = SoundEngine.shared
        let g: Float = Float(rand(0.08, 0.13))
        engine.play(.plink, freq: Music.freq(midi), gain: g, pan: pan)
        if rainCount % 4 == 0 {
            engine.play(.kalimba, freq: Music.freq(midi - 12), gain: 0.07, pan: pan * 0.6)
        }
        if rainCount % 9 == 0 {
            engine.playLater(0.06, .shimmer, freq: Music.freq(midi + 12), gain: 0.04, pan: -pan * 0.5)
        }
    }

    private func stepFish(_ dt: CGFloat) {
        var following: Bool = false
        var focus: CGPoint = .zero
        if let p = lastTouchPoint, (!touches.isEmpty || t - lastTouchTime < 4.5) {
            following = true
            focus = p
        }
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -30, dy: -30)

        for i in fish.indices {
            var f = fish[i]
            var target: CGPoint = f.wander
            var maxSpeed: CGFloat = 34 * motion
            var turnRate: CGFloat = 0.9
            var active: Bool = true

            // Food always wins: each koi heads for the nearest pellet.
            var foodIndex: Int = -1
            if !pellets.isEmpty {
                var bestD: CGFloat = CGFloat.greatestFiniteMagnitude
                for k in pellets.indices {
                    let d: CGFloat = pellets[k].pos.distance(to: f.pos)
                    if d < bestD {
                        bestD = d
                        foodIndex = k
                    }
                }
            }

            if foodIndex >= 0 {
                target = pellets[foodIndex].pos
                maxSpeed = motion > 0 ? 105 : 60
                turnRate = 2.4
            } else if following {
                target = focus + f.offset
                maxSpeed = 115
                turnRate = 2.6
            } else {
                if motion == 0 { active = false }
                if f.pos.distance(to: f.wander) < 40 { f.wander = randomWander() }
                target = f.wander
            }
            let toT: CGPoint = target - f.pos
            let dist: CGFloat = toT.length
            if active && dist > 4 {
                let desired: CGFloat = atan2(toT.y, toT.x)
                var diff: CGFloat = desired - f.heading
                while diff > CGFloat.pi { diff -= tau }
                while diff < -CGFloat.pi { diff += tau }
                let maxTurn: CGFloat = turnRate * dt
                f.heading += clamp(diff, -maxTurn, maxTurn)
                let align: CGFloat = max(0.3, cos(diff))
                var want: CGFloat = min(maxSpeed, dist * 1.2) * align
                if dist < 12 { want = 0 }
                f.speed += (want - f.speed) * min(1, dt * 1.8)
            } else {
                f.speed += (0 - f.speed) * min(1, dt * 1.8)
            }
            let dir = CGPoint(x: cos(f.heading), y: sin(f.heading))
            f.pos += dir * (f.speed * dt)
            f.pos = f.pos.clamped(to: bounds)
            let swimTarget: CGFloat = clamp(0.3 * motion + f.speed / 80, 0, 1)
            f.swim += (swimTarget - f.swim) * min(1, dt * 3)
            f.phase += dt * (1.6 * motion + f.speed * 0.09)

            // Nibble: a koi close enough to its pellet eats it with a little wiggle.
            if foodIndex >= 0 && foodIndex < pellets.count {
                let reach: CGFloat = max(14, f.length * 0.5)
                if f.pos.distance(to: pellets[foodIndex].pos) < reach {
                    let eaten: PondPellet = pellets.remove(at: foodIndex)
                    eat(eaten)
                    f.phase += 1.4
                    f.swim = 1
                }
            }
            fish[i] = f
        }

        // Gentle separation so koi never stack on top of each other.
        if fish.count > 1 {
            for i in 0..<(fish.count - 1) {
                for j in (i + 1)..<fish.count {
                    let d: CGPoint = fish[j].pos - fish[i].pos
                    let dist: CGFloat = d.length
                    let minD: CGFloat = (fish[i].length + fish[j].length) * 0.42
                    if dist < minD && dist > 0.01 {
                        let push: CGFloat = (minD - dist) * 0.5 * min(1, dt * 6)
                        let n: CGPoint = d.normalized
                        fish[i].pos -= n * push
                        fish[j].pos += n * push
                    }
                }
            }
        }
    }

    private func stepMotes(_ dt: CGFloat) {
        if motion == 0 { return }
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        for i in motes.indices {
            var m = motes[i]
            let turn: CGFloat = sin(amb * 0.3 + m.phase) * 0.5 * dt
            let c: CGFloat = cos(turn)
            let s: CGFloat = sin(turn)
            m.vel = CGPoint(x: m.vel.x * c - m.vel.y * s, y: m.vel.x * s + m.vel.y * c)
            m.pos += m.vel * dt
            if m.pos.x < -10 { m.pos.x = w + 10 }
            if m.pos.x > w + 10 { m.pos.x = -10 }
            if m.pos.y < -10 { m.pos.y = h + 10 }
            if m.pos.y > h + 10 { m.pos.y = -10 }
            motes[i] = m
        }
    }

    // MARK: Actions

    private func addRipple(at p: CGPoint, strength: CGFloat) {
        let xFrac: Double = Double(p.x / max(size.width, 1))
        hueCursor += 0.061
        let hue: Double = 0.42 + xFrac * 0.35 + hueCursor.truncatingRemainder(dividingBy: 0.25)
        let unit: CGFloat = min(size.width, size.height)
        let ripple = PondRipple(center: p,
                                life: 2.6 + strength * 0.9,
                                speed: unit * 0.13 + 30,
                                strength: strength,
                                hue: hue,
                                rings: strength > 0.8 ? 4 : 3,
                                spacing: 15 + strength * 4)
        ripples.append(ripple)
        if ripples.count > maxRipples { ripples.removeFirst(ripples.count - maxRipples) }
    }

    private func playDrop(at p: CGPoint, gain: Float) {
        let h: CGFloat = max(size.height, 1)
        let w: CGFloat = max(size.width, 1)
        let midi: Int = Music.pentatonicNote(1 - p.y / h, base: 60, octaves: 2)
        let pan: CGFloat = p.x / w * 2 - 1
        SoundEngine.shared.play(.drop, freq: Music.freq(midi), gain: gain, pan: pan)
        // A tiny bright plink an octave up makes each drop sparkle on the water.
        SoundEngine.shared.play(.plink, freq: Music.freq(midi + 12), gain: gain * 0.3, pan: pan * 0.8)
    }

    /// Soft water sound while a finger glides: brighter and a little louder when the finger moves faster.
    private func playGlide(at p: CGPoint, speed: CGFloat) {
        let h: CGFloat = max(size.height, 1)
        let w: CGFloat = max(size.width, 1)
        let pan: CGFloat = clamp(p.x / w * 2 - 1, -1, 1)
        let fast: CGFloat = clamp(speed / 1400, 0, 1)
        let midi: Int = Music.pentatonicNote(1 - p.y / h, base: 67, octaves: 2)
        let gain = Float(0.14 + 0.14 * fast)
        SoundEngine.shared.play(.plink, freq: Music.freq(midi), gain: gain, pan: pan)
        if fast > 0.45 && throttle.allow("pond.swish", gap: 0.6) {
            SoundEngine.shared.play(.whoosh, freq: 260, gain: Float(0.05 + 0.07 * fast), pan: pan, param: 0.55)
        }
    }

    func randomRipple() {
        guard size.width > 1 else { return }
        let p = CGPoint(x: rand(size.width * 0.15, size.width * 0.85),
                        y: rand(size.height * 0.15, size.height * 0.85))
        addRipple(at: p, strength: 1)
        playDrop(at: p, gain: 0.55)
        lastTouchPoint = p
        lastTouchTime = t
    }

    /// Scatters a few glowing pellets around `p`, with a tiny sprinkle of notes.
    private func dropFood(at p: CGPoint, count: Int) {
        let unit: CGFloat = min(size.width, size.height)
        for _ in 0..<count {
            if pellets.count >= maxPellets { pellets.removeFirst() }
            let a: CGFloat = rand(0, tau)
            let r: CGFloat = rand(4, max(6, unit * 0.045))
            let pos = CGPoint(x: p.x + cos(a) * r, y: p.y + sin(a) * r)
            pellets.append(PondPellet(pos: pos, life: 10,
                                      hue: Double(rand(0.07, 0.15)), bob: rand(0, tau)))
        }
        addRipple(at: p, strength: 0.35)
        let w: CGFloat = max(size.width, 1)
        let pan: CGFloat = clamp(p.x / w * 2 - 1, -1, 1)
        let engine = SoundEngine.shared
        let n: Int = min(count, 4)
        for k in 0..<n {
            let midi: Int = Music.pentatonicStep(5 + k * 2, base: 72)
            engine.playLater(Double(k) * 0.06, .tok, freq: Music.freq(midi), gain: 0.09, pan: pan)
        }
        engine.play(.fizz, freq: 2400, gain: 0.04, pan: pan, param: 0.3)
    }

    /// A koi ate a pellet: a soft gulp, a ring, golden sparkles and a note that climbs
    /// while the koi keep feeding.
    private func eat(_ pel: PondPellet) {
        addRipple(at: pel.pos, strength: 0.55)
        for k in 0..<7 {
            if sparks.count >= maxSparks { break }
            let a: CGFloat = CGFloat(k) * tau / 7 + rand(-0.3, 0.3)
            let s: CGFloat = rand(30, 70)
            sparks.append(PondSpark(pos: pel.pos,
                                    vel: CGPoint(x: cos(a) * s, y: sin(a) * s),
                                    life: rand(0.6, 1.0),
                                    hue: pel.hue + Double(rand(-0.03, 0.05)),
                                    size: rand(2.5, 4.5),
                                    spin: rand(0, tau)))
        }
        let w: CGFloat = max(size.width, 1)
        let pan: CGFloat = clamp(pel.pos.x / w * 2 - 1, -1, 1)
        let n: Int = eatStreak.hit()
        let engine = SoundEngine.shared
        engine.play(.drop, freq: Music.freq(Music.pentatonicStep(min(n, 8), base: 60)), gain: 0.2, pan: pan)
        engine.comboNote(n, base: 72, span: 10, kind: .plink, gain: 0.18, pan: pan)
        if n > 0 && n % 6 == 0 {
            let top: Int = Music.pentatonicStep(min(n, 10) + 3, base: 72)
            engine.playLater(0.08, .kalimba, freq: Music.freq(top), gain: 0.16, pan: -pan * 0.5)
            engine.playLater(0.16, .shimmer, freq: Music.freq(top + 12), gain: 0.07, pan: pan * 0.5)
        }
        if haptics { Haptics.tap() }
    }

    /// Bobs touched pads and blooms their lotus flowers.
    private func touchPads(at p: CGPoint) {
        for i in pads.indices {
            let d: CGFloat = pads[i].pos.distance(to: p)
            if d > pads[i].radius * 1.1 { continue }
            pads[i].bobV += 3.5
            pads[i].pushDir = atan2(pads[i].pos.y - p.y, pads[i].pos.x - p.x)
            if throttle.allow("pond.pad.\(i)", gap: 0.25) {
                // The lily pad bobs with a soft, low wooden "tok" on the water.
                let w: CGFloat = max(size.width, 1)
                let pan: CGFloat = clamp(pads[i].pos.x / w * 2 - 1, -1, 1)
                let midi: Int = Music.pentatonicNote(rand(0, 1), base: 48, octaves: 1)
                SoundEngine.shared.play(.tok, freq: Music.freq(midi), gain: 0.2, pan: pan)
            }
            if pads[i].hasFlower {
                let wasOpen: Bool = t < pads[i].openUntil
                pads[i].openUntil = t + 8
                if !wasOpen { bloom(i) }
            }
        }
    }

    private func bloom(_ i: Int) {
        let pad = pads[i]
        let center: CGPoint = flowerCenter(pad)
        for k in 0..<14 {
            if sparks.count >= maxSparks { break }
            let a: CGFloat = CGFloat(k) * tau / 14 + rand(-0.2, 0.2)
            let s: CGFloat = rand(40, 95)
            sparks.append(PondSpark(pos: center,
                                    vel: CGPoint(x: cos(a) * s, y: sin(a) * s),
                                    life: rand(0.9, 1.5),
                                    hue: pad.flowerHue + Double(rand(-0.05, 0.12)),
                                    size: rand(3, 6),
                                    spin: rand(0, tau)))
        }
        let w: CGFloat = max(size.width, 1)
        let pan: CGFloat = center.x / w * 2 - 1
        let chords: [[Int]] = [[72, 76, 79], [67, 72, 76], [69, 72, 76], [74, 79, 81]]
        let chord: [Int] = chords[Int.random(in: 0..<chords.count)]
        // Blooming several flowers in a row lifts the whole chord along the scale (up to an octave).
        let lift: Int = min(bloomStreak.hit(), 5)
        let engine = SoundEngine.shared
        engine.play(.pad, freq: Music.freq(Music.pentatonicShift(chord[0], by: lift) - 12), gain: 0.14, pan: pan)
        for (k, m) in chord.enumerated() {
            let note: Int = Music.pentatonicShift(m, by: lift)
            let delay: Double = Double(k) * 0.08
            engine.playLater(delay, .bell, freq: Music.freq(note), gain: 0.26, pan: pan)
            engine.playLater(delay + 0.01, .kalimba, freq: Music.freq(note), gain: 0.12, pan: -pan * 0.5)
        }
        let top: Int = Music.pentatonicShift(chord[chord.count - 1], by: lift) + 12
        engine.playLater(0.28, .sparkle, freq: Music.freq(top), gain: 0.15, pan: pan)
        engine.playLater(0.36, .shimmer, freq: Music.freq(top), gain: 0.1, pan: -pan)
    }

    // MARK: Touch

    func touch(_ e: TouchEvent, ctx: PlayContext) {
        guard size.width > 1 else { return }
        switch e.phase {
        case .began:
            if touches.count >= 5 { return }
            touches[e.id] = PondTouch(last: e.point, travel: 0, lastTime: e.time, speed: 0,
                                      origin: e.point, nextFeed: t + 0.6)
            addRipple(at: e.point, strength: 1)
            playDrop(at: e.point, gain: 0.6)
            // Quick taps in a row add a soft kalimba line that climbs the scale.
            let tapN: Int = tapStreak.hit()
            if tapN > 0 {
                let w: CGFloat = max(size.width, 1)
                let pan: CGFloat = clamp(e.point.x / w * 2 - 1, -1, 1)
                SoundEngine.shared.comboNote(tapN, base: 72, span: 8, kind: .kalimba, gain: 0.08, pan: -pan * 0.5)
            }
            lastTouchPoint = e.point
            lastTouchTime = t
            touchPads(at: e.point)
            if ctx.settings.haptics { Haptics.tap() }
        case .moved:
            guard var tr = touches[e.id] else { return }
            let d: CGFloat = e.point.distance(to: tr.last)
            let dtT: TimeInterval = e.time - tr.lastTime
            if dtT > 0.0005 {
                let inst: CGFloat = min(d / CGFloat(dtT), 4000)
                tr.speed = tr.speed * 0.7 + inst * 0.3
                tr.lastTime = e.time
            }
            tr.travel += d
            tr.last = e.point
            if e.point.distance(to: tr.origin) > 26 {
                // The finger moved on: feeding starts again once it rests somewhere new.
                tr.origin = e.point
                tr.nextFeed = t + 0.6
            }
            lastTouchPoint = e.point
            lastTouchTime = t
            if tr.travel > 36 && throttle.allow("pond.drag.\(e.id)", gap: 0.07) {
                tr.travel = 0
                addRipple(at: e.point, strength: 0.6)
                // Faster fingers ripple a little more often, but never faster than ~8 sounds a second.
                let gap: TimeInterval = tr.speed > 900 ? 0.12 : 0.17
                if throttle.allow("pond.dragSound", gap: gap) {
                    playGlide(at: e.point, speed: tr.speed)
                }
            }
            touches[e.id] = tr
        case .ended:
            if let tr = touches[e.id], throttle.allow("pond.lift", gap: 0.12) {
                // Lifting the finger leaves one last soft droplet.
                let h: CGFloat = max(size.height, 1)
                let w: CGFloat = max(size.width, 1)
                let midi: Int = Music.pentatonicNote(1 - tr.last.y / h, base: 72, octaves: 2)
                let pan: CGFloat = clamp(tr.last.x / w * 2 - 1, -1, 1)
                SoundEngine.shared.play(.plink, freq: Music.freq(midi), gain: 0.12, pan: pan)
                addRipple(at: tr.last, strength: 0.4)
            }
            touches[e.id] = nil
        }
    }

    // MARK: - Drawing

    func draw(_ gc: inout GraphicsContext, size: CGSize, now: TimeInterval) {
        drawWater(&gc, size: size)
        drawLightShafts(&gc, size: size)
        drawCaustics(&gc, size: size)
        drawFishShadows(&gc)
        drawFishGlow(&gc)
        for f in fish { drawFish(&gc, f) }
        drawRippleTroughs(&gc)
        drawRipples(&gc)
        drawPellets(&gc)
        drawPadShadows(&gc)
        for p in pads { drawPad(&gc, p) }
        for p in pads where p.hasFlower { drawFlower(&gc, p) }
        drawPetals(&gc)
        drawRain(&gc)
        drawMotes(&gc)
        drawSparks(&gc)
    }

    /// Slow, soft beams of sunlight slanting down through the water.
    private func drawLightShafts(_ gc: inout GraphicsContext, size: CGSize) {
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        var g = gc
        g.blendMode = .plusLighter
        let beams: Int = 5
        let op: Double = gentle ? 0.035 : 0.06
        for k in 0..<beams {
            let fk: CGFloat = CGFloat(k)
            let sway: CGFloat = sin(amb * 0.07 + fk * 1.9) * w * 0.04
            let x0: CGFloat = w * (-0.1 + fk * 0.26) + sway
            let bw: CGFloat = w * (0.06 + 0.03 * CGFloat(k % 2))
            let slant: CGFloat = h * 0.45
            var p = Path()
            p.move(to: CGPoint(x: x0, y: 0))
            p.addLine(to: CGPoint(x: x0 + bw, y: 0))
            p.addLine(to: CGPoint(x: x0 + bw + slant, y: h))
            p.addLine(to: CGPoint(x: x0 + slant, y: h))
            p.closeSubpath()
            let pulse: Double = 0.7 + 0.3 * Double(sin(amb * 0.23 + fk * 2.3))
            let beam = Gradient(colors: [Color(hex: 0xC8FFF6, opacity: op * pulse), Color(hex: 0xC8FFF6, opacity: 0)])
            g.fill(p, with: .linearGradient(beam, startPoint: CGPoint(x: x0, y: 0),
                                            endPoint: CGPoint(x: x0 + slant * 0.6, y: h * 0.85)))
        }
    }

    private func drawWater(_ gc: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        let water = Gradient(colors: [
            Color(hex: 0x10C4B8), Color(hex: 0x0A86B0), Color(hex: 0x2349BE), Color(hex: 0x3A1F8E),
        ])
        gc.fill(Path(rect), with: .linearGradient(water,
                                                  startPoint: CGPoint(x: size.width * 0.3, y: 0),
                                                  endPoint: CGPoint(x: size.width * 0.7, y: size.height)))
        let pool = Gradient(colors: [Color(hex: 0x7FFFF0, opacity: 0.22), Color(hex: 0x7FFFF0, opacity: 0)])
        let big: CGFloat = max(size.width, size.height)
        let lx: CGFloat = size.width * 0.34 + sin(amb * 0.05) * 30
        gc.fill(Path(rect), with: .radialGradient(pool,
                                                  center: CGPoint(x: lx, y: size.height * 0.24),
                                                  startRadius: 0, endRadius: big * 0.6))
        let deep = Gradient(colors: [Color(hex: 0x14093F, opacity: 0), Color(hex: 0x14093F, opacity: 0.45)])
        gc.fill(Path(rect), with: .radialGradient(deep,
                                                  center: CGPoint(x: size.width * 0.5, y: size.height * 0.45),
                                                  startRadius: big * 0.35, endRadius: big * 0.85))
        if gentle {
            gc.fill(Path(rect), with: .color(Color(hex: 0x203050, opacity: 0.18)))
        }
    }

    private func drawCaustics(_ gc: inout GraphicsContext, size: CGSize) {
        var g = gc
        g.blendMode = .plusLighter
        let a: CGFloat = amb
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        g.drawLayer { l in
            l.addFilter(.blur(radius: 5))
            let rows: Int = 9
            for i in 0..<rows {
                let fi: CGFloat = CGFloat(i)
                let y0: CGFloat = h * (fi + 0.5) / CGFloat(rows)
                var p = Path()
                var x: CGFloat = -24
                var first: Bool = true
                while x <= w + 24 {
                    let w1: CGFloat = sin(x * 0.011 + a * 0.45 + fi * 1.7) * 22
                    let w2: CGFloat = sin(x * 0.027 - a * 0.31 + fi * 0.9) * 9
                    let pt = CGPoint(x: x, y: y0 + w1 + w2)
                    if first { p.move(to: pt); first = false } else { p.addLine(to: pt) }
                    x += 24
                }
                let op: Double = 0.07 + 0.035 * Double(sin(a * 0.4 + fi))
                l.stroke(p, with: .color(Color(hex: 0x8FFFF4, opacity: op)), lineWidth: 4)
            }
            let cols: Int = 12
            for i in 0..<cols {
                let fi: CGFloat = CGFloat(i)
                let x0: CGFloat = w * (fi + 0.5) / CGFloat(cols)
                var p = Path()
                var y: CGFloat = -24
                var first: Bool = true
                while y <= h + 24 {
                    let w1: CGFloat = sin(y * 0.012 - a * 0.38 + fi * 1.3) * 20
                    let w2: CGFloat = sin(y * 0.031 + a * 0.27 + fi * 2.1) * 8
                    let pt = CGPoint(x: x0 + w1 + w2, y: y)
                    if first { p.move(to: pt); first = false } else { p.addLine(to: pt) }
                    y += 24
                }
                let op: Double = 0.06 + 0.03 * Double(sin(a * 0.35 + fi * 0.7))
                l.stroke(p, with: .color(Color(hex: 0x9CF6FF, opacity: op)), lineWidth: 3)
            }
        }
    }

    // MARK: Fish drawing

    private func fishProfile(_ u: CGFloat) -> CGFloat {
        if u < 0.28 { return 0.6 + u * (0.4 / 0.28) }
        return max(0.14, 1 - (u - 0.28) * 1.2)
    }

    private func fishBend(_ u: CGFloat, _ f: PondFish) -> CGFloat {
        let amp: CGFloat = f.length * 0.10 * f.swim
        return sin(f.phase - u * 2.2) * amp * u * u
    }

    private func fishTransform(_ f: PondFish) -> CGAffineTransform {
        CGAffineTransform(translationX: f.pos.x, y: f.pos.y).rotated(by: f.heading)
    }

    /// Body outline in local fish space (head toward +x).
    private func fishBodyLocal(_ f: PondFish) -> Path {
        let L: CGFloat = f.length
        let W: CGFloat = L * 0.30
        var top: [CGPoint] = []
        var bottom: [CGPoint] = []
        for k in 0...8 {
            let u: CGFloat = CGFloat(k) / 8
            let x: CGFloat = L * 0.5 - u * L * 0.82
            let y: CGFloat = fishBend(u, f)
            let hw: CGFloat = W * 0.5 * fishProfile(u)
            top.append(CGPoint(x: x, y: y - hw))
            bottom.append(CGPoint(x: x, y: y + hw))
        }
        var pts: [CGPoint] = [CGPoint(x: L * 0.57, y: fishBend(0, f))]
        pts.append(contentsOf: top)
        pts.append(contentsOf: bottom.reversed())
        return Shapes.smoothClosed(pts)
    }

    private func fishTailLocal(_ f: PondFish) -> Path {
        let L: CGFloat = f.length
        let tailX: CGFloat = L * 0.5 - L * 0.82
        let tailY: CGFloat = fishBend(1, f)
        let prevY: CGFloat = fishBend(0.88, f)
        let slope: CGFloat = atan2(tailY - prevY, L * 0.82 * 0.12)
        let swish: CGFloat = sin(f.phase - 2.6) * 0.35 * f.swim
        var fin = Path()
        fin.move(to: .zero)
        fin.addQuadCurve(to: CGPoint(x: -L * 0.30, y: -L * 0.17), control: CGPoint(x: -L * 0.10, y: -L * 0.03))
        fin.addQuadCurve(to: CGPoint(x: -L * 0.20, y: 0), control: CGPoint(x: -L * 0.20, y: -L * 0.07))
        fin.addQuadCurve(to: CGPoint(x: -L * 0.30, y: L * 0.17), control: CGPoint(x: -L * 0.20, y: L * 0.07))
        fin.addQuadCurve(to: .zero, control: CGPoint(x: -L * 0.10, y: L * 0.03))
        fin.closeSubpath()
        let tf = CGAffineTransform(translationX: tailX, y: tailY).rotated(by: slope + swish)
        return fin.applying(tf)
    }

    private func fishSideFinsLocal(_ f: PondFish) -> Path {
        let L: CGFloat = f.length
        let W: CGFloat = L * 0.30
        let flap: CGFloat = sin(f.phase * 0.7) * 0.25
        var out = Path()
        let finRect = CGRect(x: -L * 0.17, y: -L * 0.035, width: L * 0.17, height: L * 0.07)
        let fin = Path(ellipseIn: finRect)
        let baseX: CGFloat = L * 0.24
        let y0: CGFloat = fishBend(0.3, f)
        let top = CGAffineTransform(translationX: baseX, y: y0 - W * 0.4).rotated(by: 0.75 + flap)
        let bot = CGAffineTransform(translationX: baseX, y: y0 + W * 0.4).rotated(by: -0.75 - flap)
        out.addPath(fin, transform: top)
        out.addPath(fin, transform: bot)
        return out
    }

    private func fishColors(_ palette: Int) -> (body: Color, spot: Color, fin: Color, edge: Color) {
        switch palette {
        case 1:
            return (Color(hex: 0xFF7B22), Color(hex: 0xFFF3E0), Color(hex: 0xFFB070, opacity: 0.7), Color(hex: 0xC2410C))
        case 2:
            return (Color(hex: 0xFFC53A), Color(hex: 0xFF6A1A), Color(hex: 0xFFE48A, opacity: 0.7), Color(hex: 0xC27C0E))
        default:
            return (Color(hex: 0xFFF6EC), Color(hex: 0xFF4F1F), Color(hex: 0xFFFFFF, opacity: 0.6), Color(hex: 0xC9A88E))
        }
    }

    private func drawFishShadows(_ gc: inout GraphicsContext) {
        if fish.isEmpty { return }
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 7))
            for f in self.fish {
                let tf: CGAffineTransform = self.fishTransform(f).concatenating(CGAffineTransform(translationX: 10, y: 15))
                var shape = self.fishBodyLocal(f)
                shape.addPath(self.fishTailLocal(f))
                l.fill(shape.applying(tf), with: .color(Color(hex: 0x05102A, opacity: 0.32)))
            }
        }
    }

    /// A warm luminous halo under each koi, so they glow like lanterns in the water.
    private func drawFishGlow(_ gc: inout GraphicsContext) {
        if fish.isEmpty { return }
        var g = gc
        g.blendMode = .plusLighter
        let op: Double = gentle ? 0.14 : 0.26
        g.drawLayer { l in
            l.addFilter(.blur(radius: 12))
            for f in self.fish {
                let tf: CGAffineTransform = self.fishTransform(f)
                let body: Path = self.fishBodyLocal(f).applying(tf)
                let col: Color = self.fishColors(f.palette).body
                l.fill(body, with: .color(col.opacity(op)))
            }
        }
    }

    private func drawFish(_ gc: inout GraphicsContext, _ f: PondFish) {
        let tf: CGAffineTransform = fishTransform(f)
        let colors = fishColors(f.palette)
        let L: CGFloat = f.length
        let W: CGFloat = L * 0.30
        let body: Path = fishBodyLocal(f).applying(tf)
        let tail: Path = fishTailLocal(f).applying(tf)
        let sideFins: Path = fishSideFinsLocal(f).applying(tf)

        gc.fill(tail, with: .color(colors.fin))
        gc.stroke(tail, with: .color(Color.white.opacity(0.35)), lineWidth: 0.8)
        gc.fill(sideFins, with: .color(colors.fin))
        gc.fill(body, with: .color(colors.body))

        // Spots and shading clipped to the body.
        var inside = gc
        inside.clip(to: body)
        for s in f.spots {
            let x: CGFloat = L * 0.5 - s.u * L * 0.82
            let y: CGFloat = fishBend(s.u, f) + s.v * W * 0.5 * fishProfile(s.u)
            let r: CGFloat = s.r * L
            let spot = Path(ellipseIn: CGRect(x: x - r * 1.3, y: y - r, width: r * 2.6, height: r * 2))
            inside.fill(spot.applying(tf), with: .color(colors.spot))
        }
        let shade = Gradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0)])
        let hl: CGPoint = CGPoint(x: L * 0.18, y: fishBend(0.3, f) - W * 0.12).applying(tf)
        inside.fill(body, with: .radialGradient(shade, center: hl, startRadius: 0, endRadius: L * 0.45))

        // Back highlight along the spine.
        var spine = Path()
        for k in 1...6 {
            let u: CGFloat = CGFloat(k) / 9
            let pt = CGPoint(x: L * 0.5 - u * L * 0.82, y: fishBend(u, f))
            if k == 1 { spine.move(to: pt) } else { spine.addLine(to: pt) }
        }
        inside.stroke(spine.applying(tf), with: .color(Color.white.opacity(0.28)),
                      style: StrokeStyle(lineWidth: W * 0.16, lineCap: .round))

        gc.stroke(body, with: .color(colors.edge.opacity(0.35)), lineWidth: 1.2)

        // Eyes
        let eyeX: CGFloat = L * 0.42
        let eyeY: CGFloat = fishBend(0.05, f)
        let er: CGFloat = max(1.6, L * 0.025)
        for side in [CGFloat(-1), CGFloat(1)] {
            let ep = CGPoint(x: eyeX, y: eyeY + side * W * 0.27).applying(tf)
            gc.fill(Shapes.circle(ep, er), with: .color(Color(hex: 0x1A1030)))
        }
    }

    // MARK: Ripple drawing

    private func drawRipples(_ gc: inout GraphicsContext) {
        if ripples.isEmpty { return }
        var g = gc
        g.blendMode = .plusLighter
        g.drawLayer { l in
            l.addFilter(.blur(radius: 9))
            for r in self.ripples { self.strokeRipple(&l, r, glow: true) }
        }
        for r in ripples { strokeRipple(&g, r, glow: false) }
    }

    private func strokeRipple(_ g: inout GraphicsContext, _ r: PondRipple, glow: Bool) {
        let life: CGFloat = r.age / r.life
        if life >= 1 { return }
        let fade: CGFloat = (1 - life) * (1 - life)
        let radius: CGFloat = r.age * r.speed
        let sat: Double = gentle ? 0.35 : 0.82
        for i in 0..<r.rings {
            let fi: CGFloat = CGFloat(i)
            let rr: CGFloat = radius - fi * r.spacing
            if rr <= 2 { continue }
            let ringFade: CGFloat = fade * r.strength * (1 - fi * 0.2)
            if ringFade <= 0.01 { continue }
            let hue: Double = r.hue + Double(fi) * 0.09 + Double(life) * 0.15
            let baseW: CGFloat = glow ? (11 - fi * 1.6) : max(1.2, 3.4 - fi * 0.6)
            let width: CGFloat = baseW * (1 - life * 0.5)
            let alpha: Double = Double(ringFade) * (glow ? 0.5 : 0.85)
            let color: Color = Color.hue(hue, s: sat, b: 1, opacity: alpha)
            let circle: Path = Shapes.circle(r.center, rr)
            g.stroke(circle, with: .color(color), lineWidth: width)
            if !glow && i == 0 {
                g.stroke(circle, with: .color(Color.white.opacity(alpha * 0.45)), lineWidth: 1)
            }
        }
        if !glow && r.age < 0.4 {
            let k: CGFloat = 1 - r.age / 0.4
            let sr: CGFloat = 14 + r.age * 70
            let splash = Gradient(colors: [Color.white.opacity(Double(k) * 0.55 * Double(r.strength)),
                                           Color.hue(r.hue, s: 0.5, b: 1, opacity: 0)])
            g.fill(Shapes.circle(r.center, sr),
                   with: .radialGradient(splash, center: r.center, startRadius: 0, endRadius: sr))
        }
    }

    /// A soft dark band just inside each leading ring, so ripples read as real waves with depth.
    private func drawRippleTroughs(_ gc: inout GraphicsContext) {
        if ripples.isEmpty { return }
        let trough: Color = Color(hex: 0x061A48)
        for r in ripples {
            let life: CGFloat = r.age / r.life
            if life >= 1 { continue }
            let radius: CGFloat = r.age * r.speed - r.spacing * 0.5
            if radius <= 4 { continue }
            let fade: CGFloat = (1 - life) * (1 - life) * r.strength
            let alpha: Double = Double(fade) * 0.22
            if alpha < 0.01 { continue }
            let width: CGFloat = max(2, r.spacing * 0.7) * (1 - life * 0.4)
            gc.stroke(Shapes.circle(r.center, radius), with: .color(trough.opacity(alpha)), lineWidth: width)
        }
    }

    // MARK: Food, petals and rain

    private func drawPellets(_ gc: inout GraphicsContext) {
        if pellets.isEmpty { return }
        let unit: CGFloat = min(size.width, size.height)
        let pr: CGFloat = max(2.5, unit * 0.0075)
        var g = gc
        g.blendMode = .plusLighter
        for pel in pellets {
            let fadeIn: CGFloat = clamp(pel.age / 0.25, 0, 1)
            let fadeOut: CGFloat = clamp((pel.life - pel.age) / 1.5, 0, 1)
            let k: CGFloat = min(fadeIn, fadeOut)
            if k < 0.01 { continue }
            let bob: CGFloat = 1 + 0.12 * sin(pel.bob) * motion
            let r: CGFloat = pr * bob
            let haloR: CGFloat = r * 4.2
            let halo = Gradient(colors: [Color.hue(pel.hue, s: 0.8, b: 1, opacity: Double(k) * 0.55),
                                         Color.hue(pel.hue, s: 0.8, b: 1, opacity: 0)])
            g.fill(Shapes.circle(pel.pos, haloR),
                   with: .radialGradient(halo, center: pel.pos, startRadius: 0, endRadius: haloR))
            g.fill(Shapes.circle(pel.pos, r), with: .color(Color.hue(pel.hue, s: 0.45, b: 1, opacity: Double(k))))
            let hl = CGPoint(x: pel.pos.x - r * 0.3, y: pel.pos.y - r * 0.3)
            g.fill(Shapes.circle(hl, r * 0.35), with: .color(Color.white.opacity(Double(k) * 0.9)))
        }
    }

    private func petalShape(_ p: PondPetal) -> Path {
        let s: CGFloat = p.size
        var path = Path()
        path.move(to: CGPoint(x: -s, y: 0))
        path.addQuadCurve(to: CGPoint(x: s * 0.85, y: -s * 0.12), control: CGPoint(x: -s * 0.1, y: -s * 0.95))
        path.addLine(to: CGPoint(x: s * 0.62, y: 0))
        path.addLine(to: CGPoint(x: s * 0.85, y: s * 0.12))
        path.addQuadCurve(to: CGPoint(x: -s, y: 0), control: CGPoint(x: -s * 0.1, y: s * 0.95))
        path.closeSubpath()
        let tf = CGAffineTransform(translationX: p.pos.x, y: p.pos.y).rotated(by: p.rot)
        return path.applying(tf)
    }

    private func drawPetals(_ gc: inout GraphicsContext) {
        if petals.isEmpty { return }
        // Soft shadows on the water below (no blur layer, to keep the frame light).
        let shadowColor: Color = Color(hex: 0x03122A, opacity: 0.2)
        for p in petals {
            var shadow = p
            shadow.pos = CGPoint(x: p.pos.x + 3, y: p.pos.y + 5)
            gc.fill(petalShape(shadow), with: .color(shadowColor))
        }
        let sat: Double = gentle ? 0.22 : 0.42
        for p in petals {
            let shape: Path = petalShape(p)
            let tip = CGPoint(x: p.pos.x + cos(p.rot) * p.size, y: p.pos.y + sin(p.rot) * p.size)
            let root = CGPoint(x: p.pos.x - cos(p.rot) * p.size, y: p.pos.y - sin(p.rot) * p.size)
            let grad = Gradient(colors: [Color.hue(p.hue, s: sat, b: 1), Color(hex: 0xFFF6FA)])
            gc.fill(shape, with: .linearGradient(grad, startPoint: root, endPoint: tip))
            gc.stroke(shape, with: .color(Color.white.opacity(0.5)), lineWidth: 0.7)
        }
    }

    /// Falling drops: each one shrinks onto its landing spot with a short bright streak.
    private func drawRain(_ gc: inout GraphicsContext) {
        if rainDrops.isEmpty { return }
        let unit: CGFloat = min(size.width, size.height)
        var g = gc
        g.blendMode = .plusLighter
        for d in rainDrops {
            let k: CGFloat = clamp(d.age / max(d.fall, 0.01), 0, 1)
            let lift: CGFloat = (1 - k) * unit * 0.07
            let c = CGPoint(x: d.target.x - lift * 0.25, y: d.target.y - lift)
            let r: CGFloat = max(1.5, unit * 0.006) * (1.8 - k * 0.8)
            let op: Double = Double(0.35 + 0.55 * k)
            var streak = Path()
            streak.move(to: CGPoint(x: c.x - lift * 0.12, y: c.y - lift * 0.5))
            streak.addLine(to: c)
            g.stroke(streak, with: .color(Color.hue(d.hue, s: 0.3, b: 1, opacity: op * 0.5)),
                     style: StrokeStyle(lineWidth: r * 0.8, lineCap: .round))
            g.fill(Shapes.circle(c, r), with: .color(Color.hue(d.hue, s: 0.25, b: 1, opacity: op)))
            // The landing spot brightens just before the drop hits.
            if k > 0.6 {
                let kk: Double = Double((k - 0.6) / 0.4)
                g.stroke(Shapes.circle(d.target, r * 1.6), with: .color(Color.white.opacity(kk * 0.35)), lineWidth: 1)
            }
        }
    }

    // MARK: Lily pads and lotus

    private func padPath(center: CGPoint, radius: CGFloat, notch: CGFloat) -> Path {
        var p = Path()
        p.move(to: center)
        let n: Int = 30
        let gap: CGFloat = 0.34
        for k in 0...n {
            let a: CGFloat = notch + gap * 0.5 + (tau - gap) * CGFloat(k) / CGFloat(n)
            let wob: CGFloat = 1 + 0.025 * sin(CGFloat(k) * 1.7)
            p.addLine(to: CGPoint(x: center.x + cos(a) * radius * wob, y: center.y + sin(a) * radius * wob))
        }
        p.closeSubpath()
        return p
    }

    private func padGeometry(_ p: PondPad) -> (center: CGPoint, radius: CGFloat, notch: CGFloat) {
        let off: CGFloat = p.bob * 5
        let c = CGPoint(x: p.pos.x + cos(p.pushDir) * off, y: p.pos.y + sin(p.pushDir) * off)
        let r: CGFloat = p.radius * (1 + p.bob * 0.06)
        let n: CGFloat = p.notch + p.spin + p.bob * 0.08
        return (c, r, n)
    }

    private func flowerCenter(_ p: PondPad) -> CGPoint {
        let g = padGeometry(p)
        return CGPoint(x: g.center.x - g.radius * 0.08, y: g.center.y - g.radius * 0.1)
    }

    private func drawPadShadows(_ gc: inout GraphicsContext) {
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 6))
            for p in self.pads {
                let g = self.padGeometry(p)
                let c = CGPoint(x: g.center.x + 6, y: g.center.y + 9)
                l.fill(self.padPath(center: c, radius: g.radius, notch: g.notch),
                       with: .color(Color(hex: 0x03122A, opacity: 0.35)))
            }
        }
    }

    private func drawPad(_ gc: inout GraphicsContext, _ p: PondPad) {
        let g = padGeometry(p)
        let shape: Path = padPath(center: g.center, radius: g.radius, notch: g.notch)
        let leaf = Gradient(stops: [
            .init(color: Color(hex: 0x7BE07A), location: 0),
            .init(color: Color(hex: 0x2FA552), location: 0.55),
            .init(color: Color(hex: 0x16703F), location: 1),
        ])
        let lc = CGPoint(x: g.center.x - g.radius * 0.25, y: g.center.y - g.radius * 0.25)
        gc.fill(shape, with: .radialGradient(leaf, center: lc, startRadius: 0, endRadius: g.radius * 1.3))

        var veins = Path()
        let nV: Int = 8
        for k in 0..<nV {
            let a: CGFloat = g.notch + 0.5 + (tau - 1.0) * CGFloat(k) / CGFloat(nV - 1)
            veins.move(to: g.center)
            veins.addLine(to: CGPoint(x: g.center.x + cos(a) * g.radius * 0.88,
                                      y: g.center.y + sin(a) * g.radius * 0.88))
        }
        gc.stroke(veins, with: .color(Color(hex: 0xB8FFB0, opacity: 0.28)), lineWidth: 1.2)
        gc.stroke(shape, with: .color(Color(hex: 0xC8FFB8, opacity: 0.4)), lineWidth: 1.5)

        var g2 = gc
        g2.blendMode = .plusLighter
        let sheen = Gradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0)])
        g2.fill(shape, with: .radialGradient(sheen, center: lc, startRadius: 0, endRadius: g.radius * 0.7))
    }

    private func petalPath(center: CGPoint, angle: CGFloat, length: CGFloat, width: CGFloat) -> Path {
        var p = Path()
        p.move(to: .zero)
        p.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.55, y: -width))
        p.addQuadCurve(to: .zero, control: CGPoint(x: length * 0.55, y: width))
        p.closeSubpath()
        let tf = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle)
        return p.applying(tf)
    }

    private func drawFlower(_ gc: inout GraphicsContext, _ p: PondPad) {
        let g = padGeometry(p)
        let c: CGPoint = flowerCenter(p)
        let fr: CGFloat = g.radius * 0.66
        let o: CGFloat = clamp(p.open, 0, 1)
        let e: CGFloat = o * o * (3 - 2 * o)
        let sat: Double = gentle ? p.flowerSat * 0.7 : p.flowerSat
        let tip: Color = Color.hue(p.flowerHue, s: sat, b: 1)
        let base: Color = Color(hex: 0xFFF8F0)
        let spin: CGFloat = p.spin * 1.4

        // Glow when open
        if e > 0.02 {
            var gl = gc
            gl.blendMode = .plusLighter
            gl.drawLayer { l in
                l.addFilter(.blur(radius: 14))
                l.fill(Shapes.circle(c, fr * 1.15),
                       with: .color(Color.hue(p.flowerHue, s: 0.6, b: 1, opacity: Double(e) * 0.45)))
            }
        }

        // Outer petals
        let outerN: Int = 8
        for k in 0..<outerN {
            let a: CGFloat = spin + CGFloat(k) * tau / CGFloat(outerN)
            let len: CGFloat = fr * (0.36 + 0.64 * e)
            let wid: CGFloat = fr * (0.13 + 0.2 * e)
            let petal: Path = petalPath(center: c, angle: a, length: len, width: wid)
            let tipPt = CGPoint(x: c.x + cos(a) * len, y: c.y + sin(a) * len)
            gc.fill(petal, with: .linearGradient(Gradient(colors: [base, tip]), startPoint: c, endPoint: tipPt))
            gc.stroke(petal, with: .color(Color.white.opacity(0.35)), lineWidth: 0.8)
        }
        // Inner petals
        let innerN: Int = 6
        for k in 0..<innerN {
            let a: CGFloat = spin * 1.2 + CGFloat.pi / 6 + CGFloat(k) * tau / CGFloat(innerN)
            let len: CGFloat = fr * (0.3 + 0.36 * e)
            let wid: CGFloat = fr * (0.12 + 0.14 * e)
            let petal: Path = petalPath(center: c, angle: a, length: len, width: wid)
            let tipPt = CGPoint(x: c.x + cos(a) * len, y: c.y + sin(a) * len)
            let innerTip: Color = Color.hue(p.flowerHue, s: sat * 0.8, b: 1)
            gc.fill(petal, with: .linearGradient(Gradient(colors: [Color.white, innerTip]), startPoint: c, endPoint: tipPt))
        }
        // Bud core / golden heart
        let coreR: CGFloat = fr * (0.16 + 0.06 * e)
        let heart = Gradient(colors: [Color(hex: 0xFFF6B0), Color(hex: 0xFFB300)])
        let budCol = Gradient(colors: [Color.white, tip])
        let coreShade: GraphicsContext.Shading = e > 0.35
            ? .radialGradient(heart, center: c, startRadius: 0, endRadius: coreR)
            : .radialGradient(budCol, center: c, startRadius: 0, endRadius: coreR)
        gc.fill(Shapes.circle(c, coreR), with: coreShade)
        if e > 0.3 {
            let dotCount: Int = 10
            let dotR: CGFloat = fr * 0.028
            for k in 0..<dotCount {
                let a: CGFloat = spin + CGFloat(k) * tau / CGFloat(dotCount)
                let d: CGFloat = coreR * 1.15
                let dp = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
                gc.fill(Shapes.circle(dp, dotR), with: .color(Color(hex: 0xFFD54A, opacity: Double(e))))
            }
        }
    }

    // MARK: Motes and sparks

    private func drawMotes(_ gc: inout GraphicsContext) {
        var g = gc
        g.blendMode = .plusLighter
        let a: CGFloat = amb
        g.drawLayer { l in
            l.addFilter(.blur(radius: 6))
            for m in self.motes {
                let tw: CGFloat = 0.5 + 0.5 * sin(a * 1.3 + m.phase)
                l.fill(Shapes.circle(m.pos, m.size * 3.2),
                       with: .color(Color.hue(m.hue, s: 0.7, b: 1, opacity: Double(tw) * 0.6)))
            }
        }
        for m in motes {
            let tw: CGFloat = 0.5 + 0.5 * sin(a * 1.3 + m.phase)
            g.fill(Shapes.circle(m.pos, m.size),
                   with: .color(Color.hue(m.hue, s: 0.25, b: 1, opacity: 0.25 + Double(tw) * 0.65)))
        }
    }

    private func drawSparks(_ gc: inout GraphicsContext) {
        if sparks.isEmpty { return }
        var g = gc
        g.blendMode = .plusLighter
        for s in sparks {
            let k: CGFloat = 1 - s.age / s.life
            let size: CGFloat = s.size * (0.5 + 0.5 * k)
            let col: Color = Color.hue(s.hue, s: 0.5, b: 1, opacity: Double(k) * 0.9)
            g.fill(Shapes.sparkle(center: s.pos, size: size * 1.6, rotation: s.spin), with: .color(col))
            g.fill(Shapes.circle(s.pos, size * 0.45), with: .color(Color.white.opacity(Double(k) * 0.8)))
        }
    }
}
