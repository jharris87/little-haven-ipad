import SwiftUI

// MARK: - Bubble Garden (spec 4.2)
//
// Modes (ctx.choice): "grow" hold to grow a bubble, release to float, tap to pop;
// "gentle" bubbles drift up from the bottom, tap to pop;
// "giant" big slow bubbles that pop after a ~0.7 s hold (with a progress ring).

struct BubbleGardenView: View {
    let ctx: PlayContext
    @State private var sim = BubbleSim()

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
            SoundEngine.shared.setActivityAmbience([.birds: 0.4, .wind: 0.18])
        }
        .onChange(of: ctx.choice) { _, _ in
            sim.reset()
            registerTools()
        }
        .onDisappear { sim.releaseTouches() }
    }

    private func registerTools() {
        let s: BubbleSim = sim
        ctx.tools = [
            ToolItem(id: "bubbles.clear", title: "Clear", symbol: "sparkles", action: { s.clearAll() }),
            ToolItem(id: "bubbles.add", title: "+ Bubble", symbol: "plus.circle.fill", action: { s.addBubbleFromTool() }),
            ToolItem(id: "bubbles.pop", title: "Pop a bubble", symbol: "burst.fill", action: { s.popOne() }),
            ToolItem(id: "bubbles.chain", title: "Bubble chain", symbol: "link", action: { s.chainFromTool() }),
        ]
    }
}

// MARK: - Model types (file private)

private enum BubbleMode {
    case grow, gentle, giant

    static func from(_ choice: String) -> BubbleMode {
        if choice == "gentle" { return .gentle }
        if choice == "giant" { return .giant }
        return .grow
    }
}

private struct BubbleItem {
    var id: Int
    var pos: CGPoint
    var vel: CGPoint = .zero
    var radius: CGFloat
    var hue: Double
    var phase: CGFloat
    var spin: CGFloat
    var appear: CGFloat = 0
    var attachedTo: Int? = nil     // touch id growing this bubble
    var holdProgress: CGFloat = 0  // 0...1 for giant hold-to-pop
    var heldBy: Int? = nil
    var chain: Int = 0             // 0 = not part of a bubble chain
    var chainIndex: Int = 0        // order along its chain
    var jiggleAt: CGFloat = -100   // sim time of the last squash-and-stretch kick
}

private enum BubbleTouchKind {
    case none, grow, hold
}

private struct BubbleTouch {
    var kind: BubbleTouchKind
    var bubbleID: Int
    var point: CGPoint
    var start: CGFloat
    var toneStep: Int = 0
    var travel: CGFloat = 0        // distance since the last chain bubble
    var chain: Int = 0             // chain this finger is blowing (0 = none yet)
    var chainCount: Int = 0
}

/// A chain bubble waiting to pop in a cascade.
private struct BubblePending {
    var id: Int
    var at: CGFloat
    var step: Int
    var last: Bool
}

private struct BubbleDrop {
    var pos: CGPoint
    var vel: CGPoint
    var age: CGFloat = 0
    var life: CGFloat
    var hue: Double
    var size: CGFloat
}

private struct BubbleFlash {
    var pos: CGPoint
    var radius: CGFloat
    var age: CGFloat = 0
    var life: CGFloat
    var hue: Double
}

private struct BubbleBlade {
    var x: CGFloat
    var height: CGFloat
    var width: CGFloat
    var lean: CGFloat
    var phase: CGFloat
    var front: Bool
}

private struct BubbleFlower {
    var x: CGFloat
    var height: CGFloat
    var radius: CGFloat
    var hue: Double
    var petals: Int
    var phase: CGFloat
    var lean: CGFloat
}

private struct BubbleMote {
    var pos: CGPoint
    var speed: CGFloat
    var phase: CGFloat
    var size: CGFloat
}

private struct BubbleCloud {
    var pos: CGPoint
    var scale: CGFloat
    var speed: CGFloat
}

// MARK: - Simulation

private final class BubbleSim {
    private var clock = SimClock()
    private var size: CGSize = .zero
    private var t: CGFloat = 0
    private var amb: CGFloat = 0
    private var motion: CGFloat = 1
    private var gentleColors: Bool = false
    private var mode: BubbleMode = .grow
    private var modeKnown: Bool = false
    private var needsSeed: Bool = true

    private var bubbles: [BubbleItem] = []
    private var drops: [BubbleDrop] = []
    private var flashes: [BubbleFlash] = []
    private var touches: [Int: BubbleTouch] = [:]
    private var nextID: Int = 1
    private var spawnTimer: CGFloat = 0.6
    private var hueCursor: Double = 0

    private var blades: [BubbleBlade] = []
    private var flowers: [BubbleFlower] = []
    private var motes: [BubbleMote] = []
    private var clouds: [BubbleCloud] = []

    private var pending: [BubblePending] = []
    private var nextChain: Int = 1

    private let throttle = Throttle()
    private let popStreak = SoundStreak(window: 1.3)
    private let maxBubbles: Int = 44
    private let maxChainLength: Int = 14
    private let maxDrops: Int = 320
    private let maxFlashes: Int = 24
    private let tau: CGFloat = CGFloat.pi * 2
    private let holdTime: CGFloat = 0.7

    // MARK: Lifecycle

    func reset() {
        bubbles.removeAll()
        drops.removeAll()
        flashes.removeAll()
        touches.removeAll()
        pending.removeAll()
        spawnTimer = 0.6
        needsSeed = true
    }

    func releaseTouches() {
        for i in bubbles.indices {
            bubbles[i].attachedTo = nil
            bubbles[i].heldBy = nil
        }
        touches.removeAll()
    }

    func clearAll() {
        for b in bubbles {
            addFlash(at: b.pos, radius: b.radius * 0.6, hue: b.hue)
        }
        if !bubbles.isEmpty {
            SoundEngine.shared.play(.whoosh, freq: 520, gain: 0.12, pan: 0, param: 0.7)
            SoundEngine.shared.play(.fizz, freq: 1800, gain: 0.16, pan: 0, param: 0.6)
        }
        bubbles.removeAll()
        touches.removeAll()
        pending.removeAll()
        spawnTimer = 1.2
    }

    /// Pushes and nudges still happen with reduced motion, just much smaller.
    private var motionFloor: CGFloat { motion > 0 ? 1 : 0.25 }

    private var maxRadius: CGFloat {
        let unit: CGFloat = min(size.width, size.height)
        return mode == .giant ? unit * 0.24 : unit * 0.2
    }

    // MARK: Layout

    private func layout(_ newSize: CGSize) {
        let old: CGSize = size
        size = newSize
        guard newSize.width > 1, newSize.height > 1 else { return }
        if old.width > 1 && old.height > 1 {
            let sx: CGFloat = newSize.width / old.width
            let sy: CGFloat = newSize.height / old.height
            for i in bubbles.indices {
                bubbles[i].pos = CGPoint(x: bubbles[i].pos.x * sx, y: bubbles[i].pos.y * sy)
            }
        }
        buildGarden()
    }

    private func buildGarden() {
        let w: CGFloat = size.width
        let h: CGFloat = size.height

        blades.removeAll()
        let bladeCount: Int = min(140, Int(w / 9))
        for i in 0..<bladeCount {
            let x: CGFloat = CGFloat(i) / CGFloat(max(1, bladeCount - 1)) * w + rand(-6, 6)
            let front: Bool = i % 2 == 0
            let hgt: CGFloat = h * (front ? rand(0.05, 0.11) : rand(0.08, 0.16))
            blades.append(BubbleBlade(x: x, height: hgt, width: rand(5, 10), lean: rand(-0.25, 0.25),
                                      phase: rand(0, tau), front: front))
        }

        flowers.removeAll()
        let hues: [Double] = [0.93, 0.14, 0.78, 0.98, 0.55, 0.86, 0.08, 0.70]
        let flowerCount: Int = max(7, min(14, Int(w / 85)))
        for i in 0..<flowerCount {
            let x: CGFloat = (CGFloat(i) + 0.5) / CGFloat(flowerCount) * w + rand(-20, 20)
            flowers.append(BubbleFlower(x: x,
                                        height: h * rand(0.09, 0.19),
                                        radius: min(w, h) * rand(0.022, 0.034),
                                        hue: hues[i % hues.count],
                                        petals: Int.random(in: 5...7),
                                        phase: rand(0, tau),
                                        lean: rand(-0.15, 0.15)))
        }

        motes.removeAll()
        for _ in 0..<22 {
            motes.append(BubbleMote(pos: CGPoint(x: rand(0, w), y: rand(0, h)),
                                    speed: rand(5, 14), phase: rand(0, tau), size: rand(1.2, 2.6)))
        }

        clouds.removeAll()
        for i in 0..<4 {
            let fi: CGFloat = CGFloat(i)
            clouds.append(BubbleCloud(pos: CGPoint(x: w * (0.1 + fi * 0.27), y: h * rand(0.08, 0.3)),
                                      scale: min(w, h) * rand(0.07, 0.11),
                                      speed: rand(3, 7)))
        }
    }

    // MARK: Update

    func update(now: TimeInterval, size newSize: CGSize, ctx: PlayContext) {
        let dw: CGFloat = abs(newSize.width - size.width)
        let dh: CGFloat = abs(newSize.height - size.height)
        if dw > 0.5 || dh > 0.5 { layout(newSize) }
        motion = ctx.motion
        gentleColors = ctx.settings.gentleColors
        let newMode: BubbleMode = BubbleMode.from(ctx.choice)
        if !modeKnown || newMode != mode {
            if modeKnown { reset() }
            mode = newMode
            modeKnown = true
            needsSeed = true
        }
        if needsSeed && size.width > 1 {
            needsSeed = false
            seed()
        }
        let n: Int = clock.steps(now: now)
        if n <= 0 { return }
        for _ in 0..<n { step(CGFloat(1.0 / 60.0)) }
    }

    /// Quietly place a few bubbles so the scene is alive (no sound).
    private func seed() {
        let count: Int
        switch mode {
        case .grow: count = 2
        case .gentle: count = 4
        case .giant: count = 2
        }
        for _ in 0..<count {
            let p = CGPoint(x: rand(size.width * 0.15, size.width * 0.85),
                            y: rand(size.height * 0.3, size.height * 0.75))
            spawnBubble(at: p, radius: randomRadius())
        }
    }

    private func randomRadius() -> CGFloat {
        let unit: CGFloat = min(size.width, size.height)
        switch mode {
        case .grow: return unit * rand(0.035, 0.08)
        case .gentle: return unit * rand(0.03, 0.075)
        case .giant: return unit * rand(0.12, 0.2)
        }
    }

    private func step(_ dt: CGFloat) {
        guard size.width > 1 else { return }
        t += dt
        amb += dt * motion

        stepSpawning(dt)
        stepTouches(dt)
        stepPending()
        stepBubbles(dt)
        stepParticles(dt)
        stepMotes(dt)
    }

    private func stepSpawning(_ dt: CGFloat) {
        if mode == .grow { return }
        spawnTimer -= dt
        if spawnTimer > 0 { return }
        let limit: Int
        if mode == .giant {
            limit = motion > 0 ? 5 : 4
            spawnTimer = rand(3.5, 5.5)
        } else {
            limit = motion > 0 ? 14 : 8
            spawnTimer = rand(1.0, 1.9)
        }
        let freeCount: Int = bubbles.filter { $0.attachedTo == nil }.count
        if freeCount >= limit { return }
        let r: CGFloat = randomRadius()
        let p: CGPoint
        if motion > 0 {
            p = CGPoint(x: rand(r, size.width - r), y: size.height + r + 4)
        } else {
            // Reduced motion: bubbles fade in where they rest instead of rising.
            p = CGPoint(x: rand(r, size.width - r), y: rand(size.height * 0.2, size.height * 0.75))
        }
        spawnBubble(at: p, radius: r)
    }

    private func stepTouches(_ dt: CGFloat) {
        let maxR: CGFloat = maxRadius
        guard maxR > 0 else { return }
        for (tid, tr) in touches {
            guard let i = bubbles.firstIndex(where: { $0.id == tr.bubbleID }) else { continue }
            switch tr.kind {
            case .grow:
                var b = bubbles[i]
                let frac: CGFloat = b.radius / maxR
                let rate: CGFloat = 46 * max(0, 1 - frac) + 4
                b.radius = min(maxR, b.radius + rate * dt)
                let target = CGPoint(x: tr.point.x, y: tr.point.y - b.radius * 0.9)
                b.pos = b.pos.lerp(to: target, min(1, dt * 14))
                bubbles[i] = b
                let stepIndex: Int = Int(clamp(b.radius / maxR, 0, 1) * 8)
                if stepIndex > tr.toneStep {
                    var updated = tr
                    updated.toneStep = stepIndex
                    touches[tid] = updated
                    if throttle.allow("bubbles.grow.\(tid)", gap: 0.35) {
                        let midi: Int = Music.pentatonicNote(CGFloat(stepIndex) / 8, base: 60, octaves: 2)
                        SoundEngine.shared.play(.sparkle, freq: Music.freq(midi), gain: 0.12, pan: panFor(b.pos))
                        // A soft airy swell under each growth step, like breath filling the bubble.
                        SoundEngine.shared.play(.shimmer, freq: Music.freq(midi), gain: 0.05, pan: -panFor(b.pos) * 0.5)
                    }
                }
            case .hold:
                let elapsed: CGFloat = t - tr.start
                let prog: CGFloat = clamp(elapsed / holdTime, 0, 1)
                bubbles[i].holdProgress = prog
                // Holding a giant bubble climbs two gentle notes before it pops.
                let holdStep: Int = Int(prog * 3)
                if holdStep > tr.toneStep && holdStep < 3 {
                    var updated = tr
                    updated.toneStep = holdStep
                    touches[tid] = updated
                    let midi: Int = Music.pentatonicStep(2 + holdStep * 2, base: 72)
                    SoundEngine.shared.play(.sparkle, freq: Music.freq(midi), gain: 0.09, pan: panFor(bubbles[i].pos))
                }
                if prog >= 1 {
                    var updated = tr
                    updated.kind = .none
                    touches[tid] = updated
                    pop(index: i, sound: true)
                }
            case .none:
                break
            }
        }
    }

    /// Pops chain bubbles whose turn in the cascade has come, each one a step higher.
    private func stepPending() {
        if pending.isEmpty { return }
        var k: Int = 0
        while k < pending.count {
            let p: BubblePending = pending[k]
            if p.at > t {
                k += 1
                continue
            }
            pending.remove(at: k)
            guard let i = bubbles.firstIndex(where: { $0.id == p.id }) else { continue }
            let pos: CGPoint = bubbles[i].pos
            pop(index: i, sound: false)
            let pan: CGFloat = panFor(pos)
            let midi: Int = Music.pentatonicStep(min(p.step, 12) + 2, base: 72)
            let engine = SoundEngine.shared
            engine.play(.plink, freq: Music.freq(midi), gain: 0.2, pan: pan)
            engine.play(.sparkle, freq: Music.freq(midi + 12), gain: 0.06, pan: -pan * 0.5)
            if p.last {
                engine.playLater(0.06, .shimmer, freq: Music.freq(midi + 12), gain: 0.09, pan: pan * 0.5)
                engine.playLater(0.1, .kalimba, freq: Music.freq(Music.pentatonicShift(midi, by: 2)), gain: 0.16, pan: -pan * 0.4)
            }
        }
    }

    private func stepBubbles(_ dt: CGFloat) {
        let w: CGFloat = size.width
        for i in bubbles.indices {
            var b = bubbles[i]
            b.appear = min(1, b.appear + dt / 0.6)
            b.spin += dt * 0.35 * motion
            if b.heldBy == nil {
                b.holdProgress = max(0, b.holdProgress - dt * 2.5)
            }
            if b.attachedTo == nil {
                let r: CGFloat = b.radius
                let baseRise: CGFloat = mode == .giant ? (10 + 300 / (r + 20)) : (20 + 900 / (r + 20))
                let rise: CGFloat = -baseRise * motion
                let holdSlow: CGFloat = b.heldBy == nil ? 1 : 0.15
                b.vel.y += (rise * holdSlow - b.vel.y) * min(1, dt * 0.8)
                let swayAmp: CGFloat = mode == .giant ? 8 : 14
                let sway: CGFloat = sin(t * 0.7 + b.phase) * swayAmp * motion
                b.vel.x += (sway - b.vel.x) * min(1, dt * 0.6)
                b.pos += b.vel * dt
                if b.pos.x < r * 0.6 { b.pos.x = r * 0.6 }
                if b.pos.x > w - r * 0.6 { b.pos.x = w - r * 0.6 }
            }
            bubbles[i] = b
        }

        // Soft separation between free bubbles.
        if bubbles.count > 1 {
            for i in 0..<(bubbles.count - 1) {
                for j in (i + 1)..<bubbles.count {
                    let d: CGPoint = bubbles[j].pos - bubbles[i].pos
                    let dist: CGFloat = d.length
                    let minD: CGFloat = (bubbles[i].radius + bubbles[j].radius) * 0.92
                    if dist < minD && dist > 0.01 {
                        let push: CGFloat = (minD - dist) * 0.5 * min(1, dt * 4)
                        let nrm: CGPoint = d.normalized
                        if bubbles[i].attachedTo == nil { bubbles[i].pos -= nrm * push }
                        if bubbles[j].attachedTo == nil { bubbles[j].pos += nrm * push }
                    }
                }
            }
        }

        // Bubbles that floated away leave quietly.
        bubbles.removeAll { $0.attachedTo == nil && $0.heldBy == nil && $0.pos.y + $0.radius < -20 }
    }

    private func stepParticles(_ dt: CGFloat) {
        for i in drops.indices {
            drops[i].age += dt
            drops[i].vel.y += 260 * dt
            drops[i].vel = drops[i].vel * (1 - min(1, dt * 0.8))
            drops[i].pos += drops[i].vel * dt
        }
        drops.removeAll { $0.age >= $0.life }
        for i in flashes.indices { flashes[i].age += dt }
        flashes.removeAll { $0.age >= $0.life }
    }

    private func stepMotes(_ dt: CGFloat) {
        if motion == 0 { return }
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        for i in motes.indices {
            motes[i].pos.y -= motes[i].speed * dt
            motes[i].pos.x += sin(amb * 0.5 + motes[i].phase) * 8 * dt
            if motes[i].pos.y < -10 {
                motes[i].pos.y = h + 10
                motes[i].pos.x = rand(0, w)
            }
        }
        for i in clouds.indices {
            clouds[i].pos.x += clouds[i].speed * dt
            if clouds[i].pos.x - clouds[i].scale * 3 > w {
                clouds[i].pos.x = -clouds[i].scale * 3
            }
        }
    }

    // MARK: Bubbles

    @discardableResult
    private func spawnBubble(at p: CGPoint, radius: CGFloat) -> Int {
        hueCursor += 0.137
        let hue: Double = hueCursor.truncatingRemainder(dividingBy: 1)
        let b = BubbleItem(id: nextID, pos: p, radius: radius, hue: hue,
                           phase: rand(0, tau), spin: rand(0, tau))
        nextID += 1
        bubbles.append(b)
        trimBubbles()
        return b.id
    }

    private func trimBubbles() {
        while bubbles.count > maxBubbles {
            guard let i = bubbles.firstIndex(where: { $0.attachedTo == nil && $0.heldBy == nil }) else { break }
            bubbles.remove(at: i)
        }
    }

    private func hitBubble(_ p: CGPoint) -> Int? {
        var best: Int? = nil
        var bestD: CGFloat = .greatestFiniteMagnitude
        for i in bubbles.indices {
            let b = bubbles[i]
            if b.attachedTo != nil { continue }
            let d: CGFloat = b.pos.distance(to: p)
            let reach: CGFloat = max(b.radius * 1.05, 30)
            if d <= reach && d < bestD {
                best = i
                bestD = d
            }
        }
        return best
    }

    private func panFor(_ p: CGPoint) -> CGFloat {
        let w: CGFloat = max(size.width, 1)
        return clamp(p.x / w * 2 - 1, -1, 1)
    }

    private func addFlash(at p: CGPoint, radius: CGFloat, hue: Double) {
        if flashes.count >= maxFlashes { flashes.removeFirst() }
        flashes.append(BubbleFlash(pos: p, radius: radius, life: 0.5, hue: hue))
    }

    private func pop(index i: Int, sound: Bool) {
        guard i >= 0 && i < bubbles.count else { return }
        let b = bubbles[i]
        bubbles.remove(at: i)
        // Any touch tied to this bubble is released.
        for (tid, tr) in touches where tr.bubbleID == b.id {
            var updated = tr
            updated.kind = .none
            updated.bubbleID = -1
            touches[tid] = updated
        }

        // Popping one bubble of a chain sets off the whole chain, outward from here, like a rising scale.
        if b.chain != 0 {
            var order: [(id: Int, gap: Int)] = []
            for j in bubbles.indices where bubbles[j].chain == b.chain {
                let gap: Int = abs(bubbles[j].chainIndex - b.chainIndex)
                order.append((id: bubbles[j].id, gap: gap))
                bubbles[j].chain = 0
            }
            order.sort { $0.gap < $1.gap }
            for (k, item) in order.enumerated() {
                let delay: CGFloat = 0.07 * CGFloat(item.gap)
                pending.append(BubblePending(id: item.id, at: t + delay, step: k + 1,
                                             last: k == order.count - 1))
            }
        }

        // A soft shock wave nudges neighbours, which squash and stretch.
        for j in bubbles.indices {
            if bubbles[j].attachedTo != nil { continue }
            let d: CGPoint = bubbles[j].pos - b.pos
            let dist: CGFloat = d.length
            let range: CGFloat = (b.radius + bubbles[j].radius) * 1.8
            if dist < range && dist > 0.5 {
                let k: CGFloat = 1 - dist / range
                bubbles[j].vel += d * (1 / dist) * (90 * k * motionFloor)
                bubbles[j].jiggleAt = t
            }
        }

        addFlash(at: b.pos, radius: b.radius, hue: b.hue)
        let count: Int = clamp(Int(b.radius / 3), 10, 30)
        let speedScale: CGFloat = (b.radius / 60).squareRoot()
        for k in 0..<count {
            if drops.count >= maxDrops { drops.removeFirst() }
            let a: CGFloat = CGFloat(k) * tau / CGFloat(count) + rand(-0.15, 0.15)
            let rim = CGPoint(x: b.pos.x + cos(a) * b.radius * 0.9, y: b.pos.y + sin(a) * b.radius * 0.9)
            let s: CGFloat = rand(80, 200) * speedScale
            drops.append(BubbleDrop(pos: rim,
                                    vel: CGPoint(x: cos(a) * s, y: sin(a) * s - 40),
                                    life: rand(0.55, 1.0),
                                    hue: b.hue + Double(k) * 0.03,
                                    size: rand(2, 4.5)))
        }

        if sound {
            let frac: CGFloat = clamp(b.radius / max(maxRadius, 1), 0, 1)
            let midi: Int = Music.pentatonicNote(1 - frac, base: 48, octaves: 3)
            let pan: CGFloat = panFor(b.pos)
            let engine = SoundEngine.shared
            engine.play(.pop, freq: Music.freq(midi), gain: 0.55, pan: pan)
            // Wet spray: a short fizz, longer for bigger bubbles.
            engine.play(.fizz, freq: Music.freq(midi + 24), gain: Float(0.08 + 0.1 * frac), pan: pan,
                        param: Float(0.2 + 0.35 * frac))
            // Quick pops in a row climb the scale; every fifth in a row gets a little cheer.
            let streak: Int = popStreak.hit()
            engine.comboNote(streak, base: 72, span: 10, kind: .sparkle, gain: 0.13, pan: pan)
            if streak > 0 && streak % 5 == 0 {
                engine.playLater(0.08, .kalimba, freq: Music.freq(Music.pentatonicStep(min(streak, 10) + 2, base: 72)),
                                 gain: 0.22, pan: -pan * 0.5)
                engine.playLater(0.16, .shimmer, freq: Music.freq(Music.pentatonicStep(min(streak, 10) + 5, base: 72)),
                                 gain: 0.1, pan: pan * 0.5)
            }
            if mode == .giant || frac > 0.75 {
                // Big bubbles land with a soft, round boom.
                engine.play(.boom, freq: Music.freq(midi - 12), gain: Float(0.18 + 0.12 * frac), pan: pan * 0.5)
            }
        }
    }

    // MARK: Tools

    func addBubbleFromTool() {
        guard size.width > 1 else { return }
        let r: CGFloat = randomRadius()
        let p: CGPoint
        if motion > 0 {
            p = CGPoint(x: rand(r, size.width - r), y: size.height * 0.85)
        } else {
            p = CGPoint(x: rand(r, size.width - r), y: rand(size.height * 0.25, size.height * 0.7))
        }
        spawnBubble(at: p, radius: r)
        let midi: Int = Music.randomPentatonic(base: 79, octaves: 1)
        SoundEngine.shared.play(.sparkle, freq: Music.freq(midi), gain: 0.1, pan: panFor(p))
        SoundEngine.shared.play(.plink, freq: Music.freq(midi - 12), gain: 0.16, pan: panFor(p))
    }

    /// Blows a gentle arc of linked bubbles across the middle, for anyone who prefers not to drag.
    func chainFromTool() {
        guard size.width > 1 else { return }
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        let count: Int = 9
        var tr = BubbleTouch(kind: .none, bubbleID: -1, point: .zero, start: t)
        let y0: CGFloat = h * rand(0.45, 0.6)
        for k in 0..<count {
            let u: CGFloat = CGFloat(k) / CGFloat(count - 1)
            let x: CGFloat = w * (0.15 + 0.7 * u)
            let y: CGFloat = y0 - sin(u * CGFloat.pi) * h * 0.12
            let p = CGPoint(x: x, y: y)
            // The bubbles appear together; their notes are spread out like a rising run.
            blowChainBubbleQuiet(&tr, at: p, delay: Double(k) * 0.07)
        }
    }

    private func blowChainBubbleQuiet(_ tr: inout BubbleTouch, at p: CGPoint, delay: Double) {
        if tr.chain == 0 {
            tr.chain = nextChain
            nextChain += 1
        }
        let unit: CGFloat = min(size.width, size.height)
        let r: CGFloat = unit * rand(0.024, 0.034)
        let id: Int = spawnBubble(at: p, radius: r)
        if let i = bubbles.firstIndex(where: { $0.id == id }) {
            bubbles[i].chain = tr.chain
            bubbles[i].chainIndex = tr.chainCount
            bubbles[i].appear = 0
            bubbles[i].jiggleAt = t + CGFloat(delay)
        }
        tr.chainCount += 1
        let midi: Int = Music.pentatonicStep(min(tr.chainCount, 12), base: 67)
        SoundEngine.shared.playLater(delay, .plink, freq: Music.freq(midi), gain: 0.13, pan: panFor(p))
    }

    func popOne() {
        var candidates: [Int] = []
        for i in bubbles.indices {
            let b = bubbles[i]
            if b.attachedTo != nil { continue }
            if b.pos.y < -b.radius || b.pos.y > size.height + b.radius { continue }
            candidates.append(i)
        }
        guard let pick = candidates.randomElement() else { return }
        pop(index: pick, sound: true)
    }

    /// Adds the next bubble of the chain a finger is blowing, with a note that climbs as the chain grows.
    private func blowChainBubble(_ tr: inout BubbleTouch, at p: CGPoint) {
        if tr.chain == 0 {
            tr.chain = nextChain
            nextChain += 1
        }
        let unit: CGFloat = min(size.width, size.height)
        let r: CGFloat = unit * rand(0.022, 0.032)
        let id: Int = spawnBubble(at: CGPoint(x: p.x, y: p.y - r), radius: r)
        if let i = bubbles.firstIndex(where: { $0.id == id }) {
            bubbles[i].chain = tr.chain
            bubbles[i].chainIndex = tr.chainCount
            bubbles[i].vel = CGPoint(x: rand(-10, 10), y: -12 * motion)
            bubbles[i].jiggleAt = t
        }
        tr.chainCount += 1
        let pan: CGFloat = panFor(p)
        let midi: Int = Music.pentatonicStep(min(tr.chainCount, 12), base: 67)
        let engine = SoundEngine.shared
        engine.play(.plink, freq: Music.freq(midi), gain: 0.14, pan: pan)
        if tr.chainCount % 3 == 0 {
            engine.play(.sparkle, freq: Music.freq(midi + 12), gain: 0.05, pan: -pan * 0.5)
        }
    }

    // MARK: Touch

    func touch(_ e: TouchEvent, ctx: PlayContext) {
        guard size.width > 1 else { return }
        switch e.phase {
        case .began:
            if touches.count >= 5 { return }
            if ctx.settings.haptics { Haptics.tap() }
            if let i = hitBubble(e.point) {
                if mode == .giant {
                    bubbles[i].heldBy = e.id
                    bubbles[i].jiggleAt = t
                    touches[e.id] = BubbleTouch(kind: .hold, bubbleID: bubbles[i].id, point: e.point, start: t)
                    addFlash(at: e.point, radius: 18, hue: bubbles[i].hue)
                    if throttle.allow("bubbles.holdStart", gap: 0.15) {
                        let midi: Int = Music.pentatonicNote(0.4, base: 72, octaves: 1)
                        SoundEngine.shared.play(.sparkle, freq: Music.freq(midi), gain: 0.08, pan: panFor(e.point))
                    }
                } else {
                    pop(index: i, sound: true)
                    touches[e.id] = BubbleTouch(kind: .none, bubbleID: -1, point: e.point, start: t)
                }
                return
            }
            switch mode {
            case .grow:
                let r0: CGFloat = 12
                let p = CGPoint(x: e.point.x, y: e.point.y - r0 * 0.9)
                let id: Int = spawnBubble(at: p, radius: r0)
                if let i = bubbles.firstIndex(where: { $0.id == id }) {
                    bubbles[i].attachedTo = e.id
                    bubbles[i].appear = 0.5
                }
                touches[e.id] = BubbleTouch(kind: .grow, bubbleID: id, point: e.point, start: t)
                // A little "bloop" as a new bubble starts on the wand.
                if throttle.allow("bubbles.start", gap: 0.08) {
                    SoundEngine.shared.play(.plink, freq: Music.freq(Music.randomPentatonic(base: 60, octaves: 1)),
                                            gain: 0.18, pan: panFor(e.point))
                }
            case .gentle:
                let r: CGFloat = min(size.width, size.height) * rand(0.022, 0.035)
                spawnBubble(at: CGPoint(x: e.point.x, y: e.point.y - r), radius: r)
                addFlash(at: e.point, radius: 14, hue: hueCursor)
                touches[e.id] = BubbleTouch(kind: .none, bubbleID: -1, point: e.point, start: t)
                if throttle.allow("bubbles.start", gap: 0.08) {
                    let tt: CGFloat = 1 - clamp(e.point.y / max(size.height, 1), 0, 1)
                    let midi: Int = Music.pentatonicNote(tt, base: 72, octaves: 1)
                    SoundEngine.shared.play(.plink, freq: Music.freq(midi), gain: 0.16, pan: panFor(e.point))
                }
            case .giant:
                addFlash(at: e.point, radius: 22, hue: hueCursor + 0.3)
                touches[e.id] = BubbleTouch(kind: .none, bubbleID: -1, point: e.point, start: t)
                if throttle.allow("bubbles.start", gap: 0.08) {
                    SoundEngine.shared.play(.plink, freq: Music.freq(Music.randomPentatonic(base: 60, octaves: 1)),
                                            gain: 0.13, pan: panFor(e.point))
                }
            }
        case .moved:
            guard var tr = touches[e.id] else { return }
            let moved: CGFloat = e.point.distance(to: tr.point)
            tr.point = e.point
            if tr.kind == .none && tr.chainCount < maxChainLength {
                // Dragging through open air blows a linked chain of little bubbles.
                tr.travel += moved
                let spacing: CGFloat = max(22, min(size.width, size.height) * 0.055)
                if tr.travel >= spacing {
                    tr.travel = 0
                    blowChainBubble(&tr, at: e.point)
                }
            }
            if tr.kind == .hold {
                if let i = bubbles.firstIndex(where: { $0.id == tr.bubbleID }) {
                    let d: CGFloat = bubbles[i].pos.distance(to: e.point)
                    if d > max(bubbles[i].radius * 1.2, 40) {
                        bubbles[i].heldBy = nil
                        tr.kind = .none
                        // Slipping off a giant bubble lets it go with a soft, falling tone.
                        if throttle.allow("bubbles.slip", gap: 0.2) {
                            SoundEngine.shared.play(.glass, freq: Music.freq(67), gain: 0.08, pan: panFor(e.point))
                        }
                    }
                } else {
                    tr.kind = .none
                }
            }
            touches[e.id] = tr
        case .ended:
            guard let tr = touches[e.id] else { return }
            if let i = bubbles.firstIndex(where: { $0.id == tr.bubbleID }) {
                if tr.kind == .grow {
                    bubbles[i].attachedTo = nil
                    bubbles[i].vel = CGPoint(x: rand(-8, 8), y: -25 * motion)
                    // Letting go: the bubble floats off with an airy lift and a high note sized to the bubble.
                    let frac: CGFloat = clamp(bubbles[i].radius / max(maxRadius, 1), 0, 1)
                    let pan: CGFloat = panFor(bubbles[i].pos)
                    let midi: Int = Music.pentatonicNote(1 - frac, base: 72, octaves: 2)
                    SoundEngine.shared.play(.whoosh, freq: 700, gain: Float(0.05 + 0.06 * frac), pan: pan, param: 0.6)
                    SoundEngine.shared.play(.kalimba, freq: Music.freq(midi), gain: 0.2, pan: pan)
                }
                if bubbles[i].heldBy == e.id { bubbles[i].heldBy = nil }
            }
            touches[e.id] = nil
        }
    }

    // MARK: - Drawing

    func draw(_ gc: inout GraphicsContext, size: CGSize, now: TimeInterval) {
        drawSky(&gc, size: size)
        drawClouds(&gc)
        drawHills(&gc, size: size)
        drawBlades(&gc, size: size, front: false)
        drawFlowers(&gc, size: size)
        drawBlades(&gc, size: size, front: true)
        drawMotes(&gc)
        drawBubbleGlow(&gc)
        drawChainThreads(&gc)
        for b in bubbles { drawBubble(&gc, b) }
        drawHoldRings(&gc)
        drawWands(&gc)
        drawFlashes(&gc)
        drawDrops(&gc)
    }

    // MARK: Background

    private func drawSky(_ gc: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        let sky = Gradient(stops: [
            .init(color: Color(hex: 0x6CBEFF), location: 0),
            .init(color: Color(hex: 0xA7A0FF), location: 0.38),
            .init(color: Color(hex: 0xFFA6DD), location: 0.72),
            .init(color: Color(hex: 0xFFD6E6), location: 1),
        ])
        gc.fill(Path(rect), with: .linearGradient(sky, startPoint: .zero,
                                                  endPoint: CGPoint(x: size.width * 0.2, y: size.height)))

        // A soft rainbow arcing behind the hills, breathing very slowly.
        let arcC = CGPoint(x: size.width * 0.42, y: size.height * 0.95)
        let arcR: CGFloat = max(size.width, size.height) * 0.62
        let bands: [Double] = [0.98, 0.07, 0.15, 0.33, 0.55, 0.72]
        let bandW: CGFloat = arcR * 0.028
        let breathe: Double = 0.75 + 0.25 * Double(sin(amb * 0.2))
        let arcOp: Double = (gentleColors ? 0.07 : 0.13) * breathe
        var rb = gc
        rb.blendMode = .plusLighter
        rb.drawLayer { l in
            l.addFilter(.blur(radius: 6))
            for (k, hue) in bands.enumerated() {
                let rr: CGFloat = arcR - CGFloat(k) * bandW
                var arc = Path()
                arc.addArc(center: arcC, radius: rr, startAngle: .degrees(195), endAngle: .degrees(345), clockwise: false)
                l.stroke(arc, with: .color(Color.hue(hue, s: 0.8, b: 1, opacity: arcOp)), lineWidth: bandW * 1.1)
            }
        }

        let sun = CGPoint(x: size.width * 0.8, y: size.height * 0.17)
        let big: CGFloat = max(size.width, size.height)
        let glow = Gradient(stops: [
            .init(color: Color(hex: 0xFFF7D0, opacity: 0.95), location: 0),
            .init(color: Color(hex: 0xFFE0A8, opacity: 0.55), location: 0.18),
            .init(color: Color(hex: 0xFFC6D8, opacity: 0.0), location: 1),
        ])
        gc.fill(Path(rect), with: .radialGradient(glow, center: sun, startRadius: 0, endRadius: big * 0.45))

        // Slow soft rays
        var g = gc
        g.blendMode = .plusLighter
        let rays: Int = 12
        let len: CGFloat = big * 0.42
        for k in 0..<rays {
            let a: CGFloat = amb * 0.03 + CGFloat(k) * tau / CGFloat(rays)
            var p = Path()
            p.move(to: sun)
            p.addLine(to: CGPoint(x: sun.x + cos(a - 0.05) * len, y: sun.y + sin(a - 0.05) * len))
            p.addLine(to: CGPoint(x: sun.x + cos(a + 0.05) * len, y: sun.y + sin(a + 0.05) * len))
            p.closeSubpath()
            let rayGrad = Gradient(colors: [Color(hex: 0xFFF4C8, opacity: 0.16), Color(hex: 0xFFF4C8, opacity: 0)])
            g.fill(p, with: .radialGradient(rayGrad, center: sun, startRadius: 0, endRadius: len))
        }
        let coreR: CGFloat = min(size.width, size.height) * 0.06
        g.fill(Shapes.circle(sun, coreR), with: .color(Color(hex: 0xFFF8DC, opacity: 0.85)))

        if gentleColors {
            gc.fill(Path(rect), with: .color(Color.white.opacity(0.15)))
        }
    }

    private func drawClouds(_ gc: inout GraphicsContext) {
        if clouds.isEmpty { return }
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 10))
            for c in self.clouds {
                let s: CGFloat = c.scale
                var p = Path()
                p.addEllipse(in: CGRect(x: c.pos.x - s * 1.6, y: c.pos.y - s * 0.45, width: s * 3.2, height: s * 0.9))
                p.addEllipse(in: CGRect(x: c.pos.x - s * 0.9, y: c.pos.y - s * 0.85, width: s * 1.3, height: s * 1.1))
                p.addEllipse(in: CGRect(x: c.pos.x - s * 0.1, y: c.pos.y - s * 0.7, width: s * 1.2, height: s * 1.0))
                l.fill(p, with: .color(Color.white.opacity(0.55)))
            }
        }
    }

    private func hillPath(size: CGSize, baseY: CGFloat, amp: CGFloat, freq: CGFloat, offset: CGFloat) -> Path {
        var p = Path()
        let w: CGFloat = size.width
        p.move(to: CGPoint(x: 0, y: size.height))
        var x: CGFloat = 0
        while x <= w + 20 {
            let y: CGFloat = baseY + sin(x * freq + offset) * amp + sin(x * freq * 2.3 + offset * 1.7) * amp * 0.35
            p.addLine(to: CGPoint(x: x, y: y))
            x += 20
        }
        p.addLine(to: CGPoint(x: w + 20, y: size.height))
        p.closeSubpath()
        return p
    }

    private func drawHills(_ gc: inout GraphicsContext, size: CGSize) {
        let h: CGFloat = size.height
        let back: Path = hillPath(size: size, baseY: h * 0.80, amp: h * 0.03, freq: 0.006, offset: 1.2)
        gc.fill(back, with: .linearGradient(Gradient(colors: [Color(hex: 0xD6A9F2), Color(hex: 0xC795EA)]),
                                            startPoint: CGPoint(x: 0, y: h * 0.76), endPoint: CGPoint(x: 0, y: h)))
        let front: Path = hillPath(size: size, baseY: h * 0.87, amp: h * 0.022, freq: 0.009, offset: 3.4)
        gc.fill(front, with: .linearGradient(Gradient(colors: [Color(hex: 0x9FD9B8), Color(hex: 0x6FBFA0)]),
                                             startPoint: CGPoint(x: 0, y: h * 0.84), endPoint: CGPoint(x: 0, y: h)))
    }

    private func drawBlades(_ gc: inout GraphicsContext, size: CGSize, front: Bool) {
        let h: CGFloat = size.height
        var path = Path()
        for b in blades where b.front == front {
            let sway: CGFloat = sin(amb * 1.1 + b.phase + b.x * 0.01) * 0.12 * motion
            let ang: CGFloat = b.lean + sway
            let baseL = CGPoint(x: b.x - b.width * 0.5, y: h + 2)
            let baseR = CGPoint(x: b.x + b.width * 0.5, y: h + 2)
            let tip = CGPoint(x: b.x + sin(ang) * b.height, y: h - cos(ang) * b.height)
            let ctrl = CGPoint(x: b.x + sin(ang) * b.height * 0.3, y: h - b.height * 0.55)
            path.move(to: baseL)
            path.addQuadCurve(to: tip, control: ctrl)
            path.addQuadCurve(to: baseR, control: CGPoint(x: ctrl.x + b.width * 0.4, y: ctrl.y))
            path.closeSubpath()
        }
        let top: CGFloat = h * (front ? 0.88 : 0.82)
        let colors: [Color] = front
            ? [Color(hex: 0x4FB58C), Color(hex: 0x2E7F78)]
            : [Color(hex: 0x86D4A6), Color(hex: 0x58A99A)]
        gc.fill(path, with: .linearGradient(Gradient(colors: colors),
                                            startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: h)))
    }

    private func drawFlowers(_ gc: inout GraphicsContext, size: CGSize) {
        let h: CGFloat = size.height
        for f in flowers {
            let sway: CGFloat = sin(amb * 0.9 + f.phase) * 0.08 * motion
            let ang: CGFloat = f.lean + sway
            let base = CGPoint(x: f.x, y: h + 2)
            let head = CGPoint(x: f.x + sin(ang) * f.height, y: h - cos(ang) * f.height)
            var stem = Path()
            stem.move(to: base)
            stem.addQuadCurve(to: head, control: CGPoint(x: f.x + sin(ang) * f.height * 0.2, y: h - f.height * 0.5))
            gc.stroke(stem, with: .color(Color(hex: 0x3E9C78)), style: StrokeStyle(lineWidth: 3, lineCap: .round))

            // Small leaf on the stem
            let leafC = CGPoint(x: f.x + sin(ang) * f.height * 0.15 + 6, y: h - f.height * 0.35)
            let leaf = Path(ellipseIn: CGRect(x: -f.radius * 0.7, y: -f.radius * 0.25, width: f.radius * 1.4, height: f.radius * 0.5))
            let leafTf = CGAffineTransform(translationX: leafC.x, y: leafC.y).rotated(by: -0.6)
            gc.fill(leaf.applying(leafTf), with: .color(Color(hex: 0x56B88A)))

            let sat: Double = gentleColors ? 0.35 : 0.7
            let petalColor: Color = Color.hue(f.hue, s: sat, b: 1)
            let rot: CGFloat = f.phase + amb * 0.05
            let petals: Path = Shapes.flower(center: head, radius: f.radius, petals: f.petals, rotation: rot)
            let petalGrad = Gradient(colors: [Color.white, petalColor])
            gc.fill(petals, with: .radialGradient(petalGrad, center: head, startRadius: 0, endRadius: f.radius))
            gc.stroke(petals, with: .color(Color.white.opacity(0.4)), lineWidth: 0.8)
            gc.fill(Shapes.circle(head, f.radius * 0.28), with: .color(Color(hex: 0xFFD45A)))
        }
    }

    private func drawMotes(_ gc: inout GraphicsContext) {
        var g = gc
        g.blendMode = .plusLighter
        for m in motes {
            let tw: CGFloat = 0.5 + 0.5 * sin(amb * 1.5 + m.phase)
            g.fill(Shapes.circle(m.pos, m.size * 2.6), with: .color(Color(hex: 0xFFF0C8, opacity: Double(tw) * 0.18)))
            g.fill(Shapes.circle(m.pos, m.size), with: .color(Color.white.opacity(0.3 + Double(tw) * 0.5)))
        }
    }

    // MARK: Bubbles

    private func bubbleWobble(_ b: BubbleItem) -> (sx: CGFloat, sy: CGFloat) {
        var w: CGFloat = 0.035 * sin(t * 2.6 + b.phase) * motion
        if b.attachedTo != nil { w += 0.025 * sin(t * 6 + b.phase) }
        // Squash and stretch after a kick (a nearby pop, a hold, a new chain bubble), settling quickly.
        let jt: CGFloat = t - b.jiggleAt
        if jt >= 0 && jt < 1.2 {
            let decay: CGFloat = CGFloat(exp(Double(-jt) * 4.5))
            let amp: CGFloat = motion > 0 ? 0.11 : 0.03
            w += amp * decay * sin(jt * 21)
        }
        // A held giant bubble trembles a little more as it gets ready to pop.
        if b.holdProgress > 0.01 {
            w += 0.04 * b.holdProgress * sin(t * 17 + b.phase)
        }
        return (1 + w, 1 - w)
    }

    private func bubbleScale(_ b: BubbleItem) -> CGFloat {
        if motion == 0 { return 1 }
        let a: CGFloat = clamp(b.appear, 0, 1)
        // Elastic arrival: grows in, overshoots a touch, then settles.
        let inv: CGFloat = 1 - a
        let wobble: CGFloat = cos(a * 9.5)
        return 1 - 0.4 * inv * inv * wobble
    }

    private func bubbleShape(_ b: BubbleItem) -> Path {
        let wob = bubbleWobble(b)
        let r: CGFloat = b.radius * bubbleScale(b)
        let rx: CGFloat = r * wob.sx
        let ry: CGFloat = r * wob.sy
        return Path(ellipseIn: CGRect(x: b.pos.x - rx, y: b.pos.y - ry, width: rx * 2, height: ry * 2))
    }

    private func rainbow(_ base: Double, sat: Double, opacity: Double) -> Gradient {
        var cols: [Color] = []
        for k in 0...6 {
            let h: Double = base + Double(k) / 6.0
            cols.append(Color.hue(h, s: sat, b: 1, opacity: opacity))
        }
        return Gradient(colors: cols)
    }

    private func drawBubbleGlow(_ gc: inout GraphicsContext) {
        if bubbles.isEmpty { return }
        var g = gc
        g.blendMode = .plusLighter
        let sat: Double = gentleColors ? 0.4 : 0.75
        g.drawLayer { l in
            l.addFilter(.blur(radius: 8))
            for b in self.bubbles {
                let shape: Path = self.bubbleShape(b)
                let op: Double = 0.5 * Double(b.appear)
                let grad: Gradient = self.rainbow(b.hue, sat: sat, opacity: op)
                let width: CGFloat = max(6, b.radius * 0.14)
                l.stroke(shape, with: .conicGradient(grad, center: b.pos, angle: .radians(Double(b.spin))), lineWidth: width)
            }
        }
    }

    /// Shimmering threads of light linking the bubbles of each chain.
    private func drawChainThreads(_ gc: inout GraphicsContext) {
        let n: Int = bubbles.count
        if n < 2 { return }
        var g = gc
        g.blendMode = .plusLighter
        for i in 0..<(n - 1) {
            let a = bubbles[i]
            if a.chain == 0 { continue }
            var j: Int = i + 1
            while j < n && bubbles[j].chain != a.chain { j += 1 }
            if j >= n { continue }
            let b = bubbles[j]
            let mid = CGPoint(x: (a.pos.x + b.pos.x) * 0.5, y: (a.pos.y + b.pos.y) * 0.5)
            let sag: CGFloat = sin(t * 1.7 + CGFloat(a.chainIndex)) * 6 * motion + 4
            var path = Path()
            path.move(to: a.pos)
            path.addQuadCurve(to: b.pos, control: CGPoint(x: mid.x, y: mid.y + sag))
            let op: Double = 0.4 * Double(min(a.appear, b.appear))
            let grad = Gradient(colors: [Color.hue(a.hue, s: 0.6, b: 1, opacity: op),
                                         Color.hue(b.hue, s: 0.6, b: 1, opacity: op)])
            g.stroke(path, with: .linearGradient(grad, startPoint: a.pos, endPoint: b.pos),
                     style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 6]))
        }
    }

    private func drawBubble(_ gc: inout GraphicsContext, _ b: BubbleItem) {
        let shape: Path = bubbleShape(b)
        let r: CGFloat = b.radius * bubbleScale(b)
        let alpha: Double = Double(clamp(b.appear, 0, 1))
        let sat: Double = gentleColors ? 0.35 : 0.6

        // Soft tinted body, clearer in the middle, tinted toward the rim.
        let inner: Color = Color.hue(b.hue, s: sat * 0.6, b: 1, opacity: 0.06 * alpha)
        let outer: Color = Color.hue(b.hue + 0.12, s: sat, b: 1, opacity: 0.32 * alpha)
        let body = Gradient(stops: [
            .init(color: inner, location: 0),
            .init(color: inner, location: 0.55),
            .init(color: outer, location: 1),
        ])
        gc.fill(shape, with: .radialGradient(body, center: b.pos, startRadius: 0, endRadius: r))

        // Rainbow soap film: a swirl of colour that slowly flows around inside the bubble.
        var film = gc
        film.blendMode = .screen
        film.clip(to: shape)
        let swirlA: CGFloat = t * 0.45 * motion + b.phase
        let swirlC = CGPoint(x: b.pos.x + cos(swirlA) * r * 0.32, y: b.pos.y + sin(swirlA * 0.8) * r * 0.26)
        let filmOp: Double = (gentleColors ? 0.12 : 0.22) * alpha
        let filmGrad: Gradient = rainbow(b.hue + Double(t) * 0.02, sat: sat + 0.15, opacity: filmOp)
        let filmAngle: Angle = .radians(Double(b.spin * -1.6))
        film.fill(shape, with: .conicGradient(filmGrad, center: swirlC, angle: filmAngle))
        // A brighter oily band near the bottom, where real soap film pools and thickens.
        let bandRect = CGRect(x: b.pos.x - r, y: b.pos.y + r * 0.25, width: r * 2, height: r * 0.9)
        let band = Gradient(colors: [Color.hue(b.hue + 0.5, s: sat + 0.2, b: 1, opacity: 0),
                                     Color.hue(b.hue + 0.6, s: sat + 0.2, b: 1, opacity: 0.22 * alpha)])
        film.fill(Path(ellipseIn: bandRect), with: .linearGradient(band,
                                                                   startPoint: CGPoint(x: b.pos.x, y: b.pos.y + r * 0.25),
                                                                   endPoint: CGPoint(x: b.pos.x, y: b.pos.y + r)))

        // Iridescent rim.
        let rimGrad: Gradient = rainbow(b.hue, sat: sat + 0.2, opacity: 0.85 * alpha)
        let rimW: CGFloat = max(2, r * 0.055)
        gc.stroke(shape, with: .conicGradient(rimGrad, center: b.pos, angle: .radians(Double(b.spin))), lineWidth: rimW)
        gc.stroke(shape, with: .color(Color.white.opacity(0.35 * alpha)), lineWidth: 1)

        var g = gc
        g.blendMode = .plusLighter

        // Glossy window highlight (upper left).
        let hlW: CGFloat = r * 0.62
        let hlH: CGFloat = r * 0.34
        let hl = Path(ellipseIn: CGRect(x: -hlW * 0.5, y: -hlH * 0.5, width: hlW, height: hlH))
        let hlCenter = CGPoint(x: b.pos.x - r * 0.38, y: b.pos.y - r * 0.44)
        let hlTf = CGAffineTransform(translationX: hlCenter.x, y: hlCenter.y).rotated(by: -0.65)
        let hlGrad = Gradient(colors: [Color.white.opacity(0.85 * alpha), Color.white.opacity(0.0)])
        let hlStart = CGPoint(x: hlCenter.x - r * 0.1, y: hlCenter.y - r * 0.12)
        let hlEnd = CGPoint(x: hlCenter.x + r * 0.12, y: hlCenter.y + r * 0.16)
        g.fill(hl.applying(hlTf), with: .linearGradient(hlGrad, startPoint: hlStart, endPoint: hlEnd))

        // Small sparkle dot.
        let dot = CGPoint(x: b.pos.x - r * 0.12, y: b.pos.y - r * 0.62)
        g.fill(Shapes.circle(dot, max(1.5, r * 0.05)), with: .color(Color.white.opacity(0.8 * alpha)))

        // Lower-right reflection arc.
        var arc = Path()
        let arcR: CGFloat = r * 0.8
        let a0: CGFloat = 0.15 * CGFloat.pi
        let a1: CGFloat = 0.62 * CGFloat.pi
        let segs: Int = 12
        for k in 0...segs {
            let a: CGFloat = a0 + (a1 - a0) * CGFloat(k) / CGFloat(segs)
            let pt = CGPoint(x: b.pos.x + cos(a) * arcR, y: b.pos.y + sin(a) * arcR)
            if k == 0 { arc.move(to: pt) } else { arc.addLine(to: pt) }
        }
        g.stroke(arc, with: .color(Color.white.opacity(0.4 * alpha)),
                 style: StrokeStyle(lineWidth: max(1.5, r * 0.05), lineCap: .round))
    }

    private func drawHoldRings(_ gc: inout GraphicsContext) {
        for b in bubbles where b.holdProgress > 0.01 {
            let r: CGFloat = b.radius * bubbleScale(b) + 12
            let prog: CGFloat = clamp(b.holdProgress, 0, 1)
            var track = Path()
            track.addEllipse(in: CGRect(x: b.pos.x - r, y: b.pos.y - r, width: r * 2, height: r * 2))
            gc.stroke(track, with: .color(Color.white.opacity(0.25)), lineWidth: 6)

            var arc = Path()
            let start: CGFloat = -CGFloat.pi / 2
            let segs: Int = max(2, Int(prog * 60))
            for k in 0...segs {
                let a: CGFloat = start + tau * prog * CGFloat(k) / CGFloat(segs)
                let pt = CGPoint(x: b.pos.x + cos(a) * r, y: b.pos.y + sin(a) * r)
                if k == 0 { arc.move(to: pt) } else { arc.addLine(to: pt) }
            }
            var g = gc
            g.blendMode = .plusLighter
            g.drawLayer { l in
                l.addFilter(.blur(radius: 6))
                l.stroke(arc, with: .color(Color.hue(b.hue, s: 0.6, b: 1, opacity: 0.8)), lineWidth: 12)
            }
            gc.stroke(arc, with: .color(Color.white.opacity(0.95)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        }
    }

    /// Little glowing wand ring under a finger that is growing a bubble.
    private func drawWands(_ gc: inout GraphicsContext) {
        var g = gc
        g.blendMode = .plusLighter
        for (_, tr) in touches where tr.kind == .grow {
            let p: CGPoint = tr.point
            g.stroke(Shapes.circle(p, 16), with: .color(Color.white.opacity(0.55)), lineWidth: 3)
            g.fill(Shapes.circle(p, 22), with: .radialGradient(
                Gradient(colors: [Color(hex: 0xFFE6F6, opacity: 0.35), Color(hex: 0xFFE6F6, opacity: 0)]),
                center: p, startRadius: 0, endRadius: 22))
        }
    }

    private func drawFlashes(_ gc: inout GraphicsContext) {
        if flashes.isEmpty { return }
        var g = gc
        g.blendMode = .plusLighter
        for f in flashes {
            let k: CGFloat = f.age / f.life
            let ease: CGFloat = 1 - (1 - k) * (1 - k)
            let r: CGFloat = f.radius * (1 + 0.6 * ease)
            let op: Double = Double(1 - k)
            g.stroke(Shapes.circle(f.pos, r), with: .color(Color.hue(f.hue, s: 0.5, b: 1, opacity: op * 0.85)),
                     lineWidth: max(1.5, 5 * (1 - k)))
            g.stroke(Shapes.circle(f.pos, r * 0.82), with: .color(Color.white.opacity(op * 0.5)), lineWidth: 1.5)
            if k < 0.35 {
                let fk: Double = Double(1 - k / 0.35)
                let flashGrad = Gradient(colors: [Color.white.opacity(0.5 * fk), Color.white.opacity(0)])
                g.fill(Shapes.circle(f.pos, f.radius), with: .radialGradient(flashGrad, center: f.pos,
                                                                             startRadius: 0, endRadius: f.radius))
            }
        }
    }

    private func drawDrops(_ gc: inout GraphicsContext) {
        if drops.isEmpty { return }
        var g = gc
        g.blendMode = .plusLighter
        for d in drops {
            let k: CGFloat = 1 - d.age / d.life
            let s: CGFloat = d.size * (0.4 + 0.6 * k)
            g.fill(Shapes.circle(d.pos, s * 2.2), with: .color(Color.hue(d.hue, s: 0.6, b: 1, opacity: Double(k) * 0.25)))
            g.fill(Shapes.circle(d.pos, s), with: .color(Color.hue(d.hue, s: 0.25, b: 1, opacity: Double(k) * 0.9)))
        }
    }
}
