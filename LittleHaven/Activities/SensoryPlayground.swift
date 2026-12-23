import SwiftUI
import UIKit
import QuartzCore

// MARK: - Sensory Playground (spec 4.5)
// Six materials chosen with ctx.choice: sand, water, slime, bubbles, paint, floaters.
// Changing material starts a fresh scene.

struct SensoryPlaygroundView: View {
    let ctx: PlayContext
    @State private var sim = SPGSim()

    var body: some View {
        TimelineView(.animation(paused: ctx.paused)) { timeline in
            Canvas { gc, size in
                let now: TimeInterval = timeline.date.timeIntervalSinceReferenceDate
                sim.update(now: now, size: size, ctx: ctx)
                sim.draw(&gc, size: size, now: now)
            }
        }
        .overlay(MultiTouchLayer { e in handleTouch(e) })
        .onAppear { registerTools() }
        .onChange(of: ctx.choice) { _, _ in
            sim.reset()
            registerTools()
        }
        .onDisappear { sim.releaseAllFingers() }
    }

    private func handleTouch(_ e: TouchEvent) {
        if ctx.paused {
            // Still forget lifted fingers so nothing stays "stuck" after resuming.
            if e.phase == .ended { sim.forget(e.id) }
            return
        }
        sim.touch(e, ctx: ctx)
    }

    private func registerTools() {
        let s = sim
        let c = ctx
        let mat: SPGMaterial = SPGMaterial(rawValue: ctx.choice) ?? .sand
        var items: [ToolItem] = []
        items.append(ToolItem(id: "playground.fresh", title: "Start fresh", symbol: "arrow.counterclockwise",
                              action: { s.reset() }))

        switch mat {
        case .sand:
            items.append(ToolItem(id: "playground.rake", title: "Rake a wave", symbol: "water.waves",
                                  action: { s.gesture() }))
        case .water:
            items.append(ToolItem(id: "playground.stir", title: "Stir the water", symbol: "tornado",
                                  action: { s.gesture() }))
        case .slime:
            items.append(ToolItem(id: "playground.wobble", title: "Squish the slime", symbol: "hand.point.up.fill",
                                  action: { s.gesture() }))
        case .bubbles:
            items.append(ToolItem(id: "playground.pop", title: "Pop a bubble", symbol: "bubbles.and.sparkles.fill",
                                  action: { s.gesture() }))
        case .paint:
            items.append(ToolItem(id: "playground.swirl", title: "Paint a swirl", symbol: "hurricane",
                                  action: { s.gesture() }))
        case .floaters:
            items.append(ToolItem(id: "playground.toss", title: "Toss the shapes", symbol: "wind",
                                  action: { s.gesture() }))
        }

        if mat == .paint || mat == .floaters {
            items.append(ToolItem(id: "playground.glow", title: "Glow in the dark", symbol: "moon.stars.fill",
                                  isOn: { s.glow },
                                  action: {
                                      s.glow.toggle()
                                      c.bumpTools()
                                  }))
        }

        if mat == .paint {
            items.append(ToolItem(id: "playground.paint.rainbow", title: "Rainbow", symbol: "rainbow",
                                  color: nil,
                                  isOn: { s.paintIndex < 0 },
                                  group: "Paint colors",
                                  action: {
                                      s.paintIndex = -1
                                      c.bumpTools()
                                  }))
            let count: Int = min(Palette.rainbow.count, SPGSim.paintNames.count)
            for i in 0..<count {
                let idx: Int = i
                items.append(ToolItem(id: "playground.paint.\(idx)", title: SPGSim.paintNames[idx], symbol: "circle.fill",
                                      color: Palette.rainbow[idx],
                                      isOn: { s.paintIndex == idx },
                                      group: "Paint colors",
                                      action: {
                                          s.paintIndex = idx
                                          c.bumpTools()
                                      }))
            }
        }
        ctx.tools = items
        ctx.bumpTools()
    }
}

// MARK: - Model types

fileprivate enum SPGMaterial: String {
    case sand, water, slime, bubbles, paint, floaters
}

fileprivate struct SPGGrab {
    var index: Int
    var weight: CGFloat
    var offset: CGPoint
}

fileprivate struct SPGFinger {
    var pos: CGPoint
    var prev: CGPoint
    var mark: CGPoint
    var vel: CGPoint = .zero          // points per second
    var time: TimeInterval
    var travel: CGFloat = 0
    var hue: Double = 0
    var grabs: [SPGGrab] = []
    var born: CGFloat = 0             // sim time when the finger landed
    var origin: CGPoint = .zero       // where the finger landed
    var scoop: CGFloat = 0            // sand: seconds spent gathering a heap
    var wand: Bool = false            // bubbles: blowing a new bubble
    var blow: CGFloat = 0             // bubbles: radius of the bubble being blown
    var blowStep: Int = 0             // bubbles: notes played so far while blowing
    var level: Int = 0                // slime: stretch level last felt
}

fileprivate struct SPGRing {
    var pos: CGPoint
    var age: CGFloat
    var life: CGFloat
    var maxR: CGFloat
    var color: Color
    var width: CGFloat
}

fileprivate struct SPGSpark {
    var pos: CGPoint
    var vel: CGPoint
    var age: CGFloat
    var life: CGFloat
    var size: CGFloat
    var color: Color
    var gravity: CGFloat
}

fileprivate struct SPGMote {
    var pos: CGPoint
    var r: CGFloat
    var phase: CGFloat
    var speed: CGFloat
}

fileprivate struct SPGGrain {
    var pos: CGPoint
    var vel: CGPoint
    var r: CGFloat
    var color: Int
}

fileprivate struct SPGGroove {
    var a: CGPoint
    var b: CGPoint
    var age: CGFloat
}

fileprivate struct SPGDrop {
    var pos: CGPoint
    var vel: CGPoint
    var r: CGFloat
    var bucket: Int
    var phase: CGFloat
}

fileprivate struct SPGSlimeBubble {
    var rel: CGPoint
    var r: CGFloat
    var phase: CGFloat
}

fileprivate struct SPGBubble {
    var pos: CGPoint
    var baseX: CGFloat
    var r: CGFloat
    var speed: CGFloat
    var phase: CGFloat
    var appear: CGFloat
    var tint: Int
}

fileprivate struct SPGDab {
    var pos: CGPoint
    var r: CGFloat
    var color: Color
}

fileprivate struct SPGFloater {
    var id: Int
    var kind: Int
    var pos: CGPoint
    var vel: CGPoint
    var r: CGFloat
    var rot: CGFloat
    var spin: CGFloat
    var phase: CGFloat
    var heldBy: Int?
    var grabOffset: CGPoint
    var colorIndex: Int
    var squash: CGFloat = 0
    var squashX: Bool = false
}

// MARK: - Simulation

fileprivate final class SPGSim {
    static let paintNames: [String] = ["Cherry", "Orange", "Sunshine", "Leaf", "Sky", "Blue", "Violet", "Pink"]

    static let sandColors: [Color] = [
        Color(hex: 0xFFA6C1), Color(hex: 0xFFBE8F), Color(hex: 0xC4ADFF), Color(hex: 0x95EFC8), Color(hex: 0xFFE27A),
    ]
    static let sandDeep: [Color] = [
        Color(hex: 0xEC7499), Color(hex: 0xF09460), Color(hex: 0x9A82F0), Color(hex: 0x5ED6A0), Color(hex: 0xF0C24A),
    ]
    /// The little tune that repeated touches walk along (pentatonic steps).
    static let contour: [Int] = [0, 2, 1, 3, 2, 4, 3, 5, 4, 7]

    static let waterColors: [Color] = [
        Color.hue(0.50, s: 0.75, b: 1), Color.hue(0.55, s: 0.75, b: 1), Color.hue(0.60, s: 0.75, b: 1),
        Color.hue(0.65, s: 0.72, b: 1), Color.hue(0.71, s: 0.65, b: 1), Color.hue(0.77, s: 0.6, b: 1),
    ]

    static let bubbleTints: [Color] = [
        Color(hex: 0xFF9AE0), Color(hex: 0x8CE8FF), Color(hex: 0xFFE38A), Color(hex: 0xB7A4FF), Color(hex: 0x9CFFD0),
    ]

    static let floaterColors: [[Color]] = [
        [Color(hex: 0xFFE066), Color(hex: 0xFF9F1C)],
        [Color(hex: 0xFF8FB8), Color(hex: 0xE0409A)],
        [Color(hex: 0x7FE3FF), Color(hex: 0x2F7BFF)],
        [Color(hex: 0xB8F56A), Color(hex: 0x1FC8A0)],
        [Color(hex: 0xFFC2EC), Color(hex: 0xB07CFF)],
        [Color(hex: 0xFFB59A), Color(hex: 0xFF5C7A)],
        [Color(hex: 0xA9A0FF), Color(hex: 0x5B3BFF)],
    ]

    static let paintCap: Int = 360
    static let grooveLife: CGFloat = 6
    static let maxFingers: Int = 5

    var choice: String = ""
    var mat: SPGMaterial = .sand
    var needsLayout: Bool = true
    var size: CGSize = .zero
    var clock = SimClock()
    var t: CGFloat = 0
    var motion: CGFloat = 1
    let throttle = Throttle()
    let popStreak = SoundStreak(window: 1.3)
    let tapStreak = SoundStreak(window: 1.5)
    var unit: CGFloat = 1             // size scale from the canvas (1 = a typical iPad)
    var glow: Bool = false            // glow-in-the-dark look for paint and floaters
    var slimeHue: Double = 0.24
    var risers: [SPGSpark] = []       // water: little air bubbles rising

    var fingers: [Int: SPGFinger] = [:]
    var rings: [SPGRing] = []
    var sparks: [SPGSpark] = []
    var specks: [SPGMote] = []
    var motes: [SPGMote] = []

    // Sand
    var grains: [SPGGrain] = []
    var grooves: [SPGGroove] = []

    // Water
    var drops: [SPGDrop] = []

    // Slime
    var slimePts: [CGPoint] = []
    var slimeVel: [CGPoint] = []
    var slimeAngles: [CGFloat] = []
    var slimeRestR: [CGFloat] = []
    var slimeCenter: CGPoint = .zero
    var slimeR: CGFloat = 100
    var slimeBubbles: [SPGSlimeBubble] = []

    // Bubbles
    var bubbles: [SPGBubble] = []

    // Paint
    var dabs: [SPGDab] = []
    var paintIndex: Int = -1          // -1 = rainbow auto-hue

    // Floaters
    var floaters: [SPGFloater] = []

    // MARK: Helpers

    private func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        if a >= b { return a }
        return CGFloat.random(in: a...b)
    }

    private func pan(_ x: CGFloat) -> CGFloat {
        if size.width < 1 { return 0 }
        let v: CGFloat = x / size.width * 2 - 1
        return clamp(v, -1, 1)
    }

    private func midiFreq(_ t01: CGFloat, base: Int, octaves: Int = 2) -> Float {
        return Music.freq(Music.pentatonicNote(t01, base: base, octaves: octaves))
    }

    /// The next note of a gentle phrase. Quick repeated touches walk up and down a little tune;
    /// a pause starts it again from the bottom, so it never becomes a runaway climb.
    private func phraseMidi(base: Int) -> Int {
        let n: Int = tapStreak.hit()
        let c = SPGSim.contour
        let lift: Int = (n / c.count) % 2 == 0 ? 0 : 2
        return Music.pentatonicStep(c[n % c.count] + lift, base: base)
    }

    private func feel(_ key: String, gap: TimeInterval) {
        if throttle.allow("haptic." + key, gap: gap) { Haptics.tap() }
    }

    /// A background bed that suits each material.
    private func applyAmbience() {
        let beds: [AmbienceKind: Float]
        switch mat {
        case .sand: beds = [.wind: 0.22, .birds: 0.12]
        case .water: beds = [.brook: 0.42, .pond: 0.2]
        case .slime: beds = [.pond: 0.3]
        case .bubbles: beds = [.pond: 0.22, .birds: 0.14]
        case .paint: beds = [.birds: 0.25, .wind: 0.1]
        case .floaters: beds = [.night: 0.45]
        }
        SoundEngine.shared.setActivityAmbience(beds)
    }

    // MARK: Lifecycle

    func reset() {
        fingers.removeAll()
        rings.removeAll()
        sparks.removeAll()
        risers.removeAll()
        needsLayout = true
    }

    func releaseAllFingers() {
        for i in floaters.indices { floaters[i].heldBy = nil }
        fingers.removeAll()
    }

    func forget(_ id: Int) {
        for i in floaters.indices where floaters[i].heldBy == id {
            floaters[i].heldBy = nil
        }
        fingers[id] = nil
    }

    func update(now: TimeInterval, size newSize: CGSize, ctx: PlayContext) {
        motion = ctx.motion
        if ctx.choice != choice {
            choice = ctx.choice
            mat = SPGMaterial(rawValue: ctx.choice) ?? .sand
            fingers.removeAll()
            rings.removeAll()
            sparks.removeAll()
            needsLayout = true
            applyAmbience()
        }
        guard newSize.width > 4, newSize.height > 4 else { return }
        if newSize != size {
            let old = size
            size = newSize
            if !needsLayout && old.width > 4 && old.height > 4 {
                rescale(sx: newSize.width / old.width, sy: newSize.height / old.height)
            } else {
                needsLayout = true
            }
        }
        if needsLayout {
            layout()
            needsLayout = false
        }
        let n = clock.steps(now: now)
        if n > 0 {
            for _ in 0..<n { step(1.0 / 60.0) }
        }
    }

    // MARK: Layout

    private func layout() {
        grains.removeAll()
        grooves.removeAll()
        drops.removeAll()
        slimePts.removeAll()
        slimeVel.removeAll()
        slimeBubbles.removeAll()
        bubbles.removeAll()
        dabs.removeAll()
        floaters.removeAll()
        specks.removeAll()
        motes.removeAll()
        rings.removeAll()
        sparks.removeAll()
        risers.removeAll()
        for k in Array(fingers.keys) { fingers[k]?.grabs = [] }
        unit = clamp(min(size.width, size.height) / 720, 0.6, 1.4)

        switch mat {
        case .sand: layoutSand()
        case .water: layoutWater()
        case .slime: layoutSlime()
        case .bubbles: layoutBubbles()
        case .paint: layoutPaint()
        case .floaters: layoutFloaters()
        }
    }

    private func makeSpecks(_ count: Int, rMin: CGFloat, rMax: CGFloat) {
        let w = size.width
        let h = size.height
        for _ in 0..<count {
            specks.append(SPGMote(pos: CGPoint(x: rnd(0, w), y: rnd(0, h)), r: rnd(rMin, rMax),
                                  phase: rnd(0, 6.28), speed: 0))
        }
    }

    private func makeMotes(_ count: Int) {
        let w = size.width
        let h = size.height
        for _ in 0..<count {
            motes.append(SPGMote(pos: CGPoint(x: rnd(0, w), y: rnd(0, h)), r: rnd(1.2, 3.2),
                                 phase: rnd(0, 6.28), speed: rnd(6, 16)))
        }
    }

    private func layoutSand() {
        let w = size.width
        let h = size.height
        makeSpecks(260, rMin: 0.6, rMax: 1.9)
        // Fill the tray at about the same density on every screen.
        let area: CGFloat = w * h / (3000 * unit * unit)
        let count: Int = clamp(Int(area), 120, 260)
        let inset: CGFloat = 26 * unit
        for i in 0..<count {
            let p = CGPoint(x: rnd(inset, w - inset), y: rnd(inset, h - inset))
            grains.append(SPGGrain(pos: p, vel: .zero, r: rnd(8, 14) * unit, color: i % 5))
        }
        for _ in 0..<24 { separateGrains() }
    }

    private func layoutWater() {
        let w = size.width
        let h = size.height
        for _ in 0..<180 {
            let p = CGPoint(x: rnd(0, w), y: rnd(0, h))
            drops.append(SPGDrop(pos: p, vel: .zero, r: rnd(2.6, 6.5), bucket: Int.random(in: 0..<6), phase: rnd(0, 6.28)))
        }
        makeMotes(18)
    }

    private func layoutSlime() {
        slimeCenter = CGPoint(x: size.width / 2, y: size.height / 2 + 10)
        slimeR = min(size.width, size.height) * 0.27
        slimePts.removeAll()
        slimeVel.removeAll()
        slimeAngles.removeAll()
        slimeRestR.removeAll()
        slimeBubbles.removeAll()
        let n = 44
        for i in 0..<n {
            let a: CGFloat = CGFloat(i) / CGFloat(n) * CGFloat.pi * 2
            let wobble: CGFloat = 0.035 * sin(3 * a + 0.6) + 0.02 * sin(5 * a)
            let rr: CGFloat = slimeR * (1 + wobble)
            slimeAngles.append(a)
            slimeRestR.append(rr)
            slimePts.append(CGPoint(x: slimeCenter.x + cos(a) * rr, y: slimeCenter.y + sin(a) * rr))
            slimeVel.append(.zero)
        }
        for _ in 0..<10 {
            let a = rnd(0, CGFloat.pi * 2)
            let d = rnd(0.08, 0.68) * slimeR
            slimeBubbles.append(SPGSlimeBubble(rel: CGPoint(x: cos(a) * d, y: sin(a) * d),
                                               r: rnd(3, 11), phase: rnd(0, 6.28)))
        }
        for k in Array(fingers.keys) { fingers[k]?.grabs = [] }
        if motes.isEmpty { makeMotes(16) }
    }

    private func makeBubble(initial: Bool) -> SPGBubble {
        let w = size.width
        let h = size.height
        let r = rnd(34, 72) * unit
        let x = rnd(r, max(r, w - r))
        var y: CGFloat
        var appear: CGFloat = 1
        if motion > 0 {
            y = initial ? rnd(r, h + r) : h + r + rnd(10, 90)
        } else {
            y = rnd(r, max(r, h - r))
            appear = initial ? 1 : 0
        }
        return SPGBubble(pos: CGPoint(x: x, y: y), baseX: x, r: r, speed: rnd(22, 42),
                         phase: rnd(0, 6.28), appear: appear, tint: Int.random(in: 0..<SPGSim.bubbleTints.count))
    }

    private func layoutBubbles() {
        for _ in 0..<9 { bubbles.append(makeBubble(initial: true)) }
        makeMotes(22)
    }

    private func layoutPaint() {
        makeSpecks(140, rMin: 0.5, rMax: 1.4)
    }

    private func layoutFloaters() {
        let w = size.width
        let h = size.height
        let r: CGFloat = clamp(min(w, h) * 0.075, 44, 82)
        let kinds: [Int] = [0, 1, 2, 3, 4, 5, 6, 0, 1]
        for i in 0..<9 {
            let col = i % 3
            let row = i / 3
            let cx: CGFloat = w * (CGFloat(col) + 0.5) / 3 + rnd(-20, 20)
            let cy: CGFloat = h * (CGFloat(row) + 0.5) / 3 + rnd(-16, 16)
            floaters.append(SPGFloater(id: i, kind: kinds[i], pos: CGPoint(x: cx, y: cy), vel: .zero,
                                       r: r * rnd(0.85, 1.1), rot: rnd(-0.3, 0.3), spin: 0, phase: rnd(0, 6.28),
                                       heldBy: nil, grabOffset: .zero, colorIndex: i % SPGSim.floaterColors.count))
        }
        // Soft clouds
        for _ in 0..<5 {
            motes.append(SPGMote(pos: CGPoint(x: rnd(0, w), y: rnd(h * 0.05, h * 0.8)), r: rnd(40, 80),
                                 phase: rnd(0, 6.28), speed: rnd(4, 10)))
        }
    }

    private func rescale(sx: CGFloat, sy: CGFloat) {
        func sc(_ p: CGPoint) -> CGPoint { return CGPoint(x: p.x * sx, y: p.y * sy) }
        for i in grains.indices { grains[i].pos = sc(grains[i].pos) }
        for i in grooves.indices {
            grooves[i].a = sc(grooves[i].a)
            grooves[i].b = sc(grooves[i].b)
        }
        for i in drops.indices { drops[i].pos = sc(drops[i].pos) }
        for i in bubbles.indices {
            bubbles[i].pos = sc(bubbles[i].pos)
            bubbles[i].baseX = bubbles[i].baseX * sx
        }
        for i in dabs.indices { dabs[i].pos = sc(dabs[i].pos) }
        for i in floaters.indices { floaters[i].pos = sc(floaters[i].pos) }
        for i in specks.indices { specks[i].pos = sc(specks[i].pos) }
        for i in motes.indices { motes[i].pos = sc(motes[i].pos) }
        rings.removeAll()
        if mat == .slime { layoutSlime() }
    }

    // MARK: Stepping

    private func step(_ dt: CGFloat) {
        t += dt
        let nowT: TimeInterval = CACurrentMediaTime()
        for (k, f) in fingers {
            if nowT - f.time > 0.04 {
                var g = f
                g.vel = g.vel * 0.8
                fingers[k] = g
            }
        }
        switch mat {
        case .sand: stepSand(dt)
        case .water: stepWater(dt)
        case .slime: stepSlime(dt)
        case .bubbles: stepBubbles(dt)
        case .paint: break
        case .floaters: stepFloaters(dt)
        }
        stepEffects(dt)
        stepMotes(dt)
    }

    private func stepEffects(_ dt: CGFloat) {
        for i in rings.indices { rings[i].age += dt }
        rings.removeAll { $0.age >= $0.life }
        for i in sparks.indices {
            var s = sparks[i]
            s.age += dt
            s.vel.y += s.gravity * dt
            s.vel = s.vel * 0.985
            s.pos = s.pos + s.vel * dt
            sparks[i] = s
        }
        sparks.removeAll { $0.age >= $0.life }
    }

    private func capEffects() {
        if rings.count > 40 { rings.removeFirst(rings.count - 40) }
        if sparks.count > 220 { sparks.removeFirst(sparks.count - 220) }
    }

    private func stepMotes(_ dt: CGFloat) {
        if motion <= 0 { return }
        let w = size.width
        let h = size.height
        for i in motes.indices {
            var m = motes[i]
            if mat == .floaters {
                m.pos.x += m.speed * dt
                if m.pos.x - m.r * 2.5 > w { m.pos.x = -m.r * 2.5 }
            } else {
                m.pos.y -= m.speed * dt
                m.pos.x += sin(t * 0.5 + m.phase) * 0.15
                if m.pos.y < -10 {
                    m.pos.y = h + 10
                    m.pos.x = rnd(0, w)
                }
            }
            motes[i] = m
        }
    }

    private func spawnBurst(at p: CGPoint, colors: [Color], count: Int, speed: CGFloat, gravity: CGFloat, size s: CGFloat) {
        guard !colors.isEmpty else { return }
        let n: Int = motion > 0 ? count : max(1, count / 3)
        for k in 0..<n {
            let a = rnd(0, CGFloat.pi * 2)
            let v = rnd(speed * 0.45, speed)
            let dir = CGPoint(x: cos(a), y: sin(a))
            sparks.append(SPGSpark(pos: p + dir * 4, vel: dir * v, age: 0, life: rnd(0.55, 1.0),
                                   size: rnd(s * 0.6, s), color: colors[k % colors.count], gravity: gravity))
        }
        capEffects()
    }

    private func addRing(_ p: CGPoint, maxR: CGFloat, life: CGFloat, color: Color, width: CGFloat) {
        rings.append(SPGRing(pos: p, age: 0, life: life, maxR: maxR, color: color, width: width))
        capEffects()
    }

    // MARK: Touch

    func touch(_ e: TouchEvent, ctx: PlayContext) {
        guard !needsLayout, size.width > 4 else { return }
        switch e.phase {
        case .began:
            if fingers[e.id] != nil { return }
            if fingers.count >= SPGSim.maxFingers { return }
            var f = SPGFinger(pos: e.point, prev: e.point, mark: e.point, time: e.time)
            f.hue = Double.random(in: 0..<1)
            f.born = t
            f.origin = e.point
            fingers[e.id] = f
            began(id: e.id, p: e.point)
        case .moved:
            guard var f = fingers[e.id] else { return }
            let from = f.pos
            let dtT: TimeInterval = e.time - f.time
            f.prev = from
            f.pos = e.point
            if dtT > 0.0005 {
                let inv = CGFloat(1.0 / dtT)
                var inst = CGPoint(x: (e.point.x - from.x) * inv, y: (e.point.y - from.y) * inv)
                let l = inst.length
                if l > 3000 { inst = inst * (3000 / l) }
                f.vel = f.vel.lerp(to: inst, 0.35)
                f.time = e.time
            }
            fingers[e.id] = f
            moved(id: e.id, from: from, to: e.point)
        case .ended:
            guard fingers[e.id] != nil else { return }
            ended(id: e.id)
            fingers[e.id] = nil
        }
    }

    private func began(id: Int, p: CGPoint) {
        let px: CGFloat = pan(p.x)
        let tt: CGFloat = 1 - p.y / max(size.height, 1)
        switch mat {
        case .sand:
            addRing(p, maxR: 52 * unit, life: 0.7, color: Color(hex: 0xFFFFFF).opacity(0.7), width: 3)
            spawnBurst(at: p, colors: [SPGSim.sandColors[Int.random(in: 0..<5)], Color.white], count: 6,
                       speed: 120 * unit, gravity: 220, size: 3 * unit)
            SoundEngine.shared.play(.grain, freq: Float(rnd(2500, 5000)), gain: 0.35, pan: px)
            // A soft, longer "pff" underneath: the hand pressing into the sand.
            SoundEngine.shared.play(.grain, freq: Float(rnd(1100, 1600)), gain: 0.18, pan: px, param: 0.22)
            // ...and a quiet wooden note that walks along a little tune.
            SoundEngine.shared.play(.marimba, freq: Music.freq(phraseMidi(base: 60)), gain: 0.12, pan: px)
            feel("sand", gap: 0.08)
        case .water:
            addRing(p, maxR: 120 * unit, life: 1.5, color: Color(hex: 0x9FF2FF), width: 3)
            addRing(p, maxR: 70 * unit, life: 1.1, color: Color(hex: 0xC9B6FF), width: 2)
            spawnRisers(at: p, count: 7)
            SoundEngine.shared.play(.drop, freq: midiFreq(tt, base: 67), gain: 0.5, pan: px)
            SoundEngine.shared.play(.plink, freq: Music.freq(phraseMidi(base: 79)), gain: 0.16, pan: px)
            SoundEngine.shared.play(.fizz, freq: 1500, gain: 0.06, pan: px, param: 0.35)
            feel("water", gap: 0.1)
        case .slime:
            slimeGrab(id: id, p: p)
        case .bubbles:
            if !popBubble(at: p) {
                // Empty space: hold to blow a brand new bubble.
                if var f = fingers[id] {
                    f.wand = true
                    f.blow = 0
                    f.blowStep = 0
                    fingers[id] = f
                }
                addRing(p, maxR: 40 * unit, life: 0.6, color: Color.white.opacity(0.6), width: 2)
                SoundEngine.shared.play(.plink, freq: midiFreq(tt, base: 72, octaves: 1), gain: 0.12, pan: px)
            }
        case .paint:
            guard var f = fingers[id] else { return }
            addDab(p, r: 28 * unit, finger: &f)
            f.travel = 0
            fingers[id] = f
            let col = currentPaintColor(f.hue)
            addRing(p, maxR: 46 * unit, life: 0.6, color: col.opacity(0.6), width: 3)
            spawnBurst(at: p, colors: [col, Color.white], count: 6, speed: 110 * unit, gravity: 0, size: 3 * unit)
            let xt: CGFloat = p.x / max(size.width, 1)
            SoundEngine.shared.play(.pad, freq: midiFreq(xt, base: 60), gain: 0.2, pan: px)
            SoundEngine.shared.play(.kalimba, freq: Music.freq(phraseMidi(base: 72)), gain: 0.14, pan: px)
            // A small wet "dab" of paint on the page.
            SoundEngine.shared.play(.squish, freq: midiFreq(xt, base: 60, octaves: 1), gain: 0.1, pan: px, param: 0.16)
            feel("paint", gap: 0.1)
        case .floaters:
            floaterPick(id: id, p: p)
        }
    }

    private func moved(id: Int, from: CGPoint, to: CGPoint) {
        guard var f = fingers[id] else { return }
        let seg = to - from
        let len = seg.length
        switch mat {
        case .sand:
            // While a heap is being gathered, tiny finger wobbles should not rake it apart.
            let gathering: Bool = f.scoop > 0.05 && len < 3
            let touched: Int = gathering ? 0 : sandRake(from: from, to: to)
            f.travel += len
            if f.mark.distance(to: to) > 8 {
                grooves.append(SPGGroove(a: f.mark, b: to, age: 0))
                if grooves.count > 600 { grooves.removeFirst(grooves.count - 600) }
                f.mark = to
            }
            fingers[id] = f
            if touched > 0 && len > 0.5 && throttle.allow("sand.grain", gap: 0.06) {
                let g: Float = Float(min(0.45, 0.14 + CGFloat(touched) * 0.015))
                SoundEngine.shared.play(.grain, freq: Float(rnd(2500, 5000)), gain: g, pan: pan(to.x))
            }
            // Raking through grains is felt as a soft, even rhythm.
            if touched > 3 && len > 0.5 { feel("sand.rake", gap: 0.11) }
            // Fast strokes kick up a little sparkling dust.
            if f.vel.length > 400 && throttle.allow("sand.dust", gap: 0.05) {
                let dustCol: Color = SPGSim.sandColors[Int.random(in: 0..<5)]
                spawnBurst(at: to, colors: [dustCol, Color.white], count: 3, speed: 90 * unit, gravity: 160, size: 2.4 * unit)
            }
            // The rake's soft swish follows finger speed.
            let sandSpeed: CGFloat = f.vel.length
            if sandSpeed > 180 && throttle.allow("sand.swish", gap: 0.4) {
                let fast: CGFloat = clamp(sandSpeed / 1500, 0, 1)
                SoundEngine.shared.play(.whoosh, freq: Float(160 + 160 * fast), gain: Float(0.04 + 0.07 * fast),
                                        pan: pan(to.x), param: 0.45)
                SoundEngine.shared.play(.grain, freq: Float(rnd(1200, 1800)), gain: Float(0.08 + 0.1 * fast),
                                        pan: pan(to.x), param: 0.3)
            }
        case .water:
            f.travel += len
            if f.travel > 60 {
                f.travel = 0
                addRing(to, maxR: 60, life: 1.1, color: Color(hex: 0x8FE9FF), width: 2)
            }
            fingers[id] = f
            let speed = f.vel.length
            if speed > 160 && throttle.allow("water.bubbles", gap: 0.09) {
                spawnRisers(at: to, count: 2)
            }
            if speed > 220 { feel("water.swirl", gap: 0.24) }
            if speed > 280 && throttle.allow("water.whoosh", gap: 0.7) {
                SoundEngine.shared.play(.whoosh, freq: 320, gain: 0.14, pan: pan(to.x), param: 0.9)
            }
            if speed > 120 && throttle.allow("water.drop", gap: 0.35) {
                let tt: CGFloat = 1 - to.y / max(size.height, 1)
                SoundEngine.shared.play(.drop, freq: midiFreq(tt, base: 72, octaves: 1), gain: 0.2, pan: pan(to.x))
            } else if speed > 50 && throttle.allow("water.plink", gap: 0.22) {
                // Slow swirls get tiny plinks; a little louder as the finger speeds up.
                let tt: CGFloat = 1 - to.y / max(size.height, 1)
                let g = Float(0.08 + 0.1 * clamp(speed / 600, 0, 1))
                SoundEngine.shared.play(.plink, freq: midiFreq(tt, base: 72, octaves: 2), gain: g, pan: pan(to.x))
            }
        case .slime:
            if !f.grabs.isEmpty {
                // Each new level of stretch is felt and heard as a soft creak, a little higher each time.
                let lvl: Int = Int(min(slimeStretch(f.grabs), 1.2) * 5)
                if lvl > f.level {
                    feel("slime.stretch", gap: 0.08)
                    if throttle.allow("slime.creak", gap: 0.09) {
                        let m: Int = Music.pentatonicStep(lvl, base: 55)
                        SoundEngine.shared.play(.squish, freq: Music.freq(m), gain: 0.08, pan: pan(to.x), param: 0.14)
                    }
                }
                f.level = lvl
            }
            fingers[id] = f
            if !f.grabs.isEmpty && throttle.allow("slime.move", gap: 0.45) {
                let st = slimeStretch(f.grabs)
                if st > 0.22 {
                    let tt: CGFloat = 1 - min(st, 1)
                    SoundEngine.shared.play(.squish, freq: midiFreq(tt, base: 52), gain: 0.2, pan: pan(to.x), param: 0.3)
                    // Wet little bubbles inside the stretching slime.
                    SoundEngine.shared.play(.fizz, freq: 700, gain: Float(0.04 + 0.05 * min(st, 1)), pan: pan(to.x), param: 0.4)
                }
            }
        case .bubbles:
            fingers[id] = f
            if !f.wand { _ = popBubble(at: to) }
        case .paint:
            if len > 0.01 {
                let speed = f.vel.length
                let radius: CGFloat = clamp(30 - speed * 0.008, 14, 30) * unit
                let spacing: CGFloat = max(4, radius * 0.38)
                var dist: CGFloat = spacing - f.travel
                var guardCount = 0
                while dist <= len && guardCount < 200 {
                    let p = from + seg * (dist / len)
                    addDab(p, r: radius, finger: &f)
                    dist += spacing
                    guardCount += 1
                }
                f.travel = len - (dist - spacing)
            }
            fingers[id] = f
            if len > 1 && throttle.allow("paint.sound", gap: 0.3) {
                let tt: CGFloat = 1 - to.y / max(size.height, 1)
                SoundEngine.shared.play(.sparkle, freq: midiFreq(tt, base: 72), gain: 0.12, pan: pan(to.x))
            }
            let brushSpeed: CGFloat = f.vel.length
            if brushSpeed > 150 && throttle.allow("paint.brush", gap: 0.45) {
                // The brush whispers across the page.
                let fast: CGFloat = clamp(brushSpeed / 1400, 0, 1)
                SoundEngine.shared.play(.whoosh, freq: Float(260 + 240 * fast), gain: Float(0.03 + 0.05 * fast),
                                        pan: pan(to.x), param: 0.4)
            }
        case .floaters:
            fingers[id] = f
            let carry: CGFloat = f.vel.length
            if carry > 500 && floaters.contains(where: { $0.heldBy == id }) && throttle.allow("floater.carry", gap: 0.45) {
                let fast: CGFloat = clamp(carry / 2000, 0, 1)
                SoundEngine.shared.play(.whoosh, freq: Float(400 + 400 * fast), gain: Float(0.04 + 0.06 * fast),
                                        pan: pan(to.x), param: 0.35)
            }
        }
    }

    private func ended(id: Int) {
        guard let f = fingers[id] else { return }
        switch mat {
        case .slime:
            if !f.grabs.isEmpty {
                let st = slimeStretch(f.grabs)
                let s1: CGFloat = min(st, 1)
                let g: Float = Float(0.3 + 0.3 * s1)
                let d: Float = Float(0.3 + 0.4 * s1)
                SoundEngine.shared.play(.squish, freq: midiFreq(1 - s1, base: 48), gain: g, pan: pan(f.pos.x), param: d)
                // ...and it settles back with a soft plop.
                SoundEngine.shared.playLater(Double(d) * 0.7, .drop, freq: midiFreq(0.3, base: 48, octaves: 1),
                                             gain: Float(0.12 + 0.12 * s1), pan: pan(f.pos.x))
                Haptics.tap()
                slimeHue += 0.015
                // A quick poke (no real stretch) leaves a new little air bubble inside.
                if st < 0.12 && t - f.born < 0.35 {
                    slimePoke(at: f.pos)
                }
            }
        case .sand:
            if f.scoop > 0.4 {
                sandBurst(at: f.pos, strength: min(f.scoop, 2.5))
            } else if throttle.allow("sand.lift", gap: 0.12) {
                SoundEngine.shared.play(.grain, freq: Float(rnd(3000, 4500)), gain: 0.12, pan: pan(f.pos.x), param: 0.2)
            }
        case .bubbles:
            if f.wand { releaseWand(id: id) }
        case .water:
            if throttle.allow("water.lift", gap: 0.12) {
                let tt: CGFloat = 1 - f.pos.y / max(size.height, 1)
                SoundEngine.shared.play(.plink, freq: midiFreq(tt, base: 84, octaves: 1), gain: 0.1, pan: pan(f.pos.x))
            }
        case .paint:
            if throttle.allow("paint.lift", gap: 0.12) {
                let tt: CGFloat = 1 - f.pos.y / max(size.height, 1)
                SoundEngine.shared.play(.kalimba, freq: midiFreq(tt, base: 72), gain: 0.12, pan: pan(f.pos.x))
            }
        case .floaters:
            let throwSpeed: CGFloat = f.vel.length
            if floaters.contains(where: { $0.heldBy == id }) {
                if throwSpeed > 600 {
                    let fast: CGFloat = clamp(throwSpeed / 1600, 0, 1)
                    SoundEngine.shared.play(.whoosh, freq: Float(500 + 500 * fast), gain: Float(0.06 + 0.08 * fast),
                                            pan: pan(f.pos.x), param: 0.5)
                } else {
                    SoundEngine.shared.play(.tok, freq: midiFreq(0.5, base: 60, octaves: 1), gain: 0.12, pan: pan(f.pos.x))
                }
            }
            for i in floaters.indices where floaters[i].heldBy == id {
                var v = f.vel
                let l = v.length
                if l > 1600 { v = v * (1600 / l) }
                floaters[i].vel = v
                floaters[i].spin = clamp(v.x * 0.004, -4, 4)
                floaters[i].heldBy = nil
            }
        }
    }

    /// Letting go of a heap of gathered sand: it bursts outward in a sparkling puff.
    private func sandBurst(at p: CGPoint, strength: CGFloat) {
        let reach: CGFloat = 150 * unit
        let power: CGFloat = 380 + 120 * strength
        for i in grains.indices {
            let off = grains[i].pos - p
            let d: CGFloat = off.length
            if d < reach && d > 0.5 {
                let fall: CGFloat = 1 - d / reach
                grains[i].vel = grains[i].vel + off * (power * fall / d)
            }
        }
        let cols: [Color] = SPGSim.sandColors + [Color.white]
        spawnBurst(at: p, colors: cols, count: 18, speed: 260 * unit, gravity: 120, size: 4 * unit)
        addRing(p, maxR: 130 * unit, life: 0.8, color: Color.white.opacity(0.85), width: 3)
        addRing(p, maxR: 80 * unit, life: 0.6, color: SPGSim.sandColors[Int.random(in: 0..<5)], width: 4)
        let px: CGFloat = pan(p.x)
        SoundEngine.shared.play(.grain, freq: 2400, gain: 0.4, pan: px, param: 0.5)
        SoundEngine.shared.play(.whoosh, freq: 260, gain: 0.1, pan: px, param: 0.6)
        SoundEngine.shared.play(.thump, freq: Music.freq(43), gain: 0.18, pan: px)
        let m: Int = phraseMidi(base: 72)
        SoundEngine.shared.playLater(0.06, .kalimba, freq: Music.freq(m), gain: 0.18, pan: px)
        SoundEngine.shared.playLater(0.16, .sparkle, freq: Music.freq(m + 12), gain: 0.07, pan: -px)
        Haptics.tap()
    }

    /// Finishes blowing a bubble and lets it float away.
    private func releaseWand(id: Int) {
        guard var f = fingers[id], f.wand else { return }
        let r: CGFloat = f.blow
        f.wand = false
        f.blow = 0
        f.blowStep = 0
        fingers[id] = f
        guard r > 16 * unit else { return }
        var b = makeBubble(initial: false)
        b.pos = f.pos
        b.baseX = f.pos.x
        b.r = r
        b.appear = 1
        b.speed = rnd(26, 46)
        if bubbles.count >= 16 { bubbles.removeFirst() }
        bubbles.append(b)
        addRing(f.pos, maxR: r * 1.35, life: 0.6, color: Color.white.opacity(0.75), width: 2)
        let px: CGFloat = pan(f.pos.x)
        let small: CGFloat = clamp(1 - r / (100 * unit), 0, 1)
        SoundEngine.shared.play(.plink, freq: midiFreq(small, base: 72, octaves: 1), gain: 0.2, pan: px)
        SoundEngine.shared.play(.whoosh, freq: 700, gain: 0.05, pan: px, param: 0.4)
        Haptics.tap()
    }

    private func stepWands(_ dt: CGFloat) {
        let maxR: CGFloat = 92 * unit
        for (k, f) in fingers where f.wand {
            if t - f.born < 0.12 { continue }
            var g = f
            g.blow = min(maxR, g.blow + dt * 40 * unit * (1 + g.blow / maxR))
            let stepSize: CGFloat = 12 * unit
            let stepNow: Int = Int(g.blow / stepSize)
            if stepNow > g.blowStep {
                // The bubble sings its way up the scale as it grows.
                g.blowStep = stepNow
                let m: Int = Music.pentatonicStep(stepNow, base: 72)
                SoundEngine.shared.play(.kalimba, freq: Music.freq(m), gain: 0.1, pan: pan(g.pos.x))
                SoundEngine.shared.play(.shimmer, freq: Music.freq(m + 12), gain: 0.03, pan: -pan(g.pos.x))
                feel("wand", gap: 0.1)
            }
            fingers[k] = g
            if g.blow >= maxR { releaseWand(id: k) }
        }
    }

    /// A tiny poke into the slime leaves a fresh air bubble and a bubbly blip.
    private func slimePoke(at p: CGPoint) {
        guard slimePts.count > 2 else { return }
        var cx: CGFloat = 0
        var cy: CGFloat = 0
        for q in slimePts { cx += q.x; cy += q.y }
        let cnt = CGFloat(slimePts.count)
        let centroid = CGPoint(x: cx / cnt, y: cy / cnt)
        var rel = p - centroid
        let l: CGFloat = rel.length
        let lim: CGFloat = slimeR * 0.7
        if l > lim { rel = rel * (lim / l) }
        slimeBubbles.append(SPGSlimeBubble(rel: rel, r: rnd(4, 10) * unit, phase: rnd(0, 6.28)))
        if slimeBubbles.count > 18 { slimeBubbles.removeFirst(slimeBubbles.count - 18) }
        let px: CGFloat = pan(p.x)
        SoundEngine.shared.play(.plink, freq: Music.freq(phraseMidi(base: 67)), gain: 0.16, pan: px)
        SoundEngine.shared.play(.fizz, freq: 900, gain: 0.05, pan: px, param: 0.3)
    }

    // MARK: Tool gesture alternatives

    func gesture() {
        guard !needsLayout, size.width > 4 else { return }
        let w = size.width
        let h = size.height
        switch mat {
        case .sand:
            let y0: CGFloat = h * rnd(0.3, 0.7)
            let amp: CGFloat = h * 0.12
            var prev = CGPoint(x: 10, y: y0)
            let steps = 48
            for i in 1...steps {
                let u: CGFloat = CGFloat(i) / CGFloat(steps)
                let x: CGFloat = 10 + (w - 20) * u
                let y: CGFloat = y0 + sin(u * CGFloat.pi * 3) * amp
                let p = CGPoint(x: x, y: y)
                _ = sandRake(from: prev, to: p)
                grooves.append(SPGGroove(a: prev, b: p, age: 0))
                prev = p
            }
            if grooves.count > 600 { grooves.removeFirst(grooves.count - 600) }
            SoundEngine.shared.play(.grain, freq: 3600, gain: 0.4, pan: 0)
            SoundEngine.shared.play(.whoosh, freq: 220, gain: 0.12, pan: -0.6, param: 1.1)
            SoundEngine.shared.playLater(0.5, .grain, freq: 1500, gain: 0.2, pan: 0.6, param: 0.4)
        case .water:
            let c = CGPoint(x: w / 2, y: h / 2)
            let R: CGFloat = min(w, h) * 0.42
            for i in drops.indices {
                let off = drops[i].pos - c
                let d = off.length
                if d < R && d > 1 {
                    let fall: CGFloat = 1 - d / R
                    let tang = CGPoint(x: -off.y / d, y: off.x / d)
                    drops[i].vel = drops[i].vel + tang * (260 * fall)
                }
            }
            addRing(c, maxR: R, life: 1.8, color: Color(hex: 0x9FF2FF), width: 3)
            SoundEngine.shared.play(.whoosh, freq: 320, gain: 0.2, pan: 0, param: 1.0)
            SoundEngine.shared.play(.drop, freq: midiFreq(0.5, base: 67), gain: 0.4, pan: 0)
            // A swirl of plinks spins around the stir.
            for k in 0..<5 {
                let a: CGFloat = CGFloat(k) * 1.3
                SoundEngine.shared.playLater(0.12 + Double(k) * 0.11, .plink,
                                             freq: Music.freq(Music.pentatonicStep(k + 3, base: 72)),
                                             gain: 0.12, pan: sin(a) * 0.8)
            }
        case .slime:
            let n = slimePts.count
            for i in 0..<n {
                let a = slimeAngles[i]
                let dir = CGPoint(x: cos(a), y: sin(a))
                let k: CGFloat = cos(2 * a) * 7
                slimeVel[i] = slimeVel[i] + dir * k
            }
            SoundEngine.shared.play(.squish, freq: midiFreq(0.4, base: 52), gain: 0.45, pan: 0, param: 0.45)
            SoundEngine.shared.play(.fizz, freq: 800, gain: 0.08, pan: 0, param: 0.5)
            SoundEngine.shared.playLater(0.35, .drop, freq: midiFreq(0.3, base: 48, octaves: 1), gain: 0.2, pan: 0)
        case .bubbles:
            var best = -1
            var bestY: CGFloat = .greatestFiniteMagnitude
            for i in bubbles.indices {
                let b = bubbles[i]
                if b.appear > 0.5 && b.pos.y > b.r && b.pos.y < h - b.r && b.pos.y < bestY {
                    best = i
                    bestY = b.pos.y
                }
            }
            if best < 0 && !bubbles.isEmpty { best = Int.random(in: 0..<bubbles.count) }
            if best >= 0 { popBubble(index: best) }
        case .paint:
            var f = SPGFinger(pos: .zero, prev: .zero, mark: .zero, time: 0)
            f.hue = Double.random(in: 0..<1)
            let c = CGPoint(x: w / 2, y: h / 2)
            let maxR: CGFloat = min(w, h) * 0.36
            let count = 150
            for i in 0..<count {
                let u: CGFloat = CGFloat(i) / CGFloat(count)
                let a: CGFloat = u * CGFloat.pi * 6
                let r: CGFloat = 12 + maxR * u
                let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                addDab(p, r: 22, finger: &f)
            }
            SoundEngine.shared.play(.pad, freq: midiFreq(0.5, base: 60), gain: 0.22, pan: 0)
            SoundEngine.shared.play(.sparkle, freq: midiFreq(0.6, base: 72), gain: 0.15, pan: 0)
            SoundEngine.shared.play(.whoosh, freq: 420, gain: 0.08, pan: 0, param: 1.2)
            SoundEngine.shared.playLater(0.6, .shimmer, freq: Music.freq(84), gain: 0.1, pan: 0)
        case .floaters:
            for i in floaters.indices where floaters[i].heldBy == nil {
                let a = rnd(0, CGFloat.pi * 2)
                let v = rnd(450, 900)
                floaters[i].vel = CGPoint(x: cos(a) * v, y: sin(a) * v)
                floaters[i].spin = rnd(-2.5, 2.5)
            }
            SoundEngine.shared.play(.whoosh, freq: 360, gain: 0.2, pan: 0, param: 0.7)
            SoundEngine.shared.playLater(0.1, .sparkle, freq: Music.freq(84), gain: 0.08, pan: -0.5)
            SoundEngine.shared.playLater(0.2, .sparkle, freq: Music.freq(88), gain: 0.07, pan: 0.5)
        }
    }

    // MARK: Sand

    private func sandRake(from: CGPoint, to: CGPoint) -> Int {
        let d = to - from
        let len = d.length
        if len < 0.1 { return 0 }
        let dir = d * (1 / len)
        let perp = CGPoint(x: -dir.y, y: dir.x)
        let R: CGFloat = 45 * unit
        let along: CGFloat = min(len, 40) * 6
        var touched = 0
        let len2: CGFloat = len * len
        for i in grains.indices {
            var g = grains[i]
            let ap = g.pos - from
            var u: CGFloat = (ap.x * d.x + ap.y * d.y) / len2
            u = clamp(u, 0, 1)
            let closest = from + d * u
            let off = g.pos - closest
            let dist = off.length
            let reach: CGFloat = R + g.r
            if dist < reach {
                let fall: CGFloat = 1 - dist / reach
                let sideDot: CGFloat = off.x * perp.x + off.y * perp.y
                let side: CGFloat = sideDot >= 0 ? 1 : -1
                let sidePush: CGFloat = max(0, R * 0.75 - dist) * 0.35
                g.pos = g.pos + perp * (side * sidePush)
                let kick: CGPoint = dir * (along * fall) + perp * (side * 90 * unit * fall)
                g.vel = g.vel + kick
                grains[i] = g
                touched += 1
            }
        }
        return touched
    }

    private func separateGrains() {
        let n = grains.count
        if n < 2 { return }
        for i in 0..<(n - 1) {
            for j in (i + 1)..<n {
                let dx: CGFloat = grains[j].pos.x - grains[i].pos.x
                let dy: CGFloat = grains[j].pos.y - grains[i].pos.y
                let minD: CGFloat = (grains[i].r + grains[j].r) * 0.8
                if abs(dx) > minD || abs(dy) > minD { continue }
                let d2: CGFloat = dx * dx + dy * dy
                if d2 < minD * minD && d2 > 0.0001 {
                    let d: CGFloat = d2.squareRoot()
                    let push: CGFloat = (minD - d) / d * 0.25
                    let px: CGFloat = dx * push
                    let py: CGFloat = dy * push
                    grains[i].pos.x -= px
                    grains[i].pos.y -= py
                    grains[j].pos.x += px
                    grains[j].pos.y += py
                }
            }
        }
    }

    private func stepSand(_ dt: CGFloat) {
        let w = size.width
        let h = size.height
        // Holding a finger still gathers the sand into a little heap under it.
        for (k, f) in fingers {
            if t - f.born < 0.35 || f.vel.length > 80 { continue }
            if f.pos.distance(to: f.origin) > 22 * unit { continue }
            var held = f
            held.scoop += dt
            fingers[k] = held
            let reach: CGFloat = 130 * unit
            let core: CGFloat = 16 * unit
            for i in grains.indices {
                let off = f.pos - grains[i].pos
                let d: CGFloat = off.length
                if d < reach && d > core {
                    let fall: CGFloat = 1 - d / reach
                    grains[i].vel = grains[i].vel + off * (9 * fall / d)
                }
            }
            if throttle.allow("sand.gather", gap: 0.22) {
                SoundEngine.shared.play(.grain, freq: Float(rnd(1400, 2200)), gain: 0.1, pan: pan(f.pos.x), param: 0.25)
                Haptics.tap()
            }
        }
        for i in grains.indices {
            var g = grains[i]
            g.pos = g.pos + g.vel * dt
            g.vel = g.vel * 0.86
            g.pos.x = clamp(g.pos.x, g.r, w - g.r)
            g.pos.y = clamp(g.pos.y, g.r, h - g.r)
            grains[i] = g
        }
        separateGrains()
        for i in grooves.indices { grooves[i].age += dt }
        grooves.removeAll { $0.age >= SPGSim.grooveLife }
    }

    // MARK: Water

    private func stepWater(_ dt: CGFloat) {
        let w = size.width
        let h = size.height
        let fs: [SPGFinger] = Array(fingers.values)
        let R: CGFloat = 150 * unit
        for i in drops.indices {
            var d = drops[i]
            if motion > 0 {
                let fx: CGFloat = sin(d.pos.y * 0.008 + t * 0.35 + d.phase) * 10
                let fy: CGFloat = cos(d.pos.x * 0.008 + t * 0.3) * 8
                d.vel.x += (fx - d.vel.x) * 0.01
                d.vel.y += (fy - d.vel.y) * 0.01
            }
            for f in fs {
                let off = d.pos - f.pos
                let dist = off.length
                if dist < R {
                    let fall: CGFloat = 1 - dist / R
                    let wgt: CGFloat = fall * fall
                    d.vel = d.vel + (f.vel - d.vel) * (0.05 * wgt)
                    if dist > 1 {
                        let speed: CGFloat = min(f.vel.length, 1500)
                        let tang = CGPoint(x: -off.y / dist, y: off.x / dist)
                        d.vel = d.vel + tang * (speed * 0.012 * wgt)
                    }
                }
            }
            d.vel = d.vel * 0.985
            d.pos = d.pos + d.vel * dt
            if d.pos.x < -20 { d.pos.x += w + 40 }
            if d.pos.x > w + 20 { d.pos.x -= w + 40 }
            if d.pos.y < -20 { d.pos.y += h + 40 }
            if d.pos.y > h + 20 { d.pos.y -= h + 40 }
            drops[i] = d
        }
        stepRisers(dt)
    }

    private func stepRisers(_ dt: CGFloat) {
        if risers.isEmpty { return }
        for i in risers.indices {
            var b = risers[i]
            b.age += dt
            b.vel.y += b.gravity * dt
            b.vel.x = b.vel.x * 0.96 + sin(t * 3 + b.size * 7) * 4
            b.pos = b.pos + b.vel * dt
            risers[i] = b
        }
        risers.removeAll { $0.age >= $0.life || $0.pos.y < -20 }
    }

    private func spawnRisers(at p: CGPoint, count: Int) {
        let n: Int = motion > 0 ? count : max(1, count / 3)
        for _ in 0..<n {
            if risers.count >= 70 { return }
            let v = CGPoint(x: rnd(-30, 30), y: rnd(-90, -40))
            risers.append(SPGSpark(pos: p + CGPoint(x: rnd(-14, 14) * unit, y: rnd(-8, 8) * unit), vel: v, age: 0,
                                   life: rnd(1.2, 2.4), size: rnd(2, 6.5) * unit, color: Color.white, gravity: -70))
        }
    }

    // MARK: Slime

    private func slimeRest(_ i: Int, breathe: CGFloat) -> CGPoint {
        let a = slimeAngles[i]
        let rr: CGFloat = slimeRestR[i] * breathe
        return CGPoint(x: slimeCenter.x + cos(a) * rr, y: slimeCenter.y + sin(a) * rr)
    }

    private func slimeGrab(id: Int, p: CGPoint) {
        guard var f = fingers[id] else { return }
        let gr: CGFloat = slimeR * 1.2
        var grabs: [SPGGrab] = []
        for i in slimePts.indices {
            let d = slimePts[i].distance(to: p)
            if d < gr {
                let u: CGFloat = 1 - d / gr
                let wgt: CGFloat = u * u * (3 - 2 * u)
                if wgt > 0.02 {
                    grabs.append(SPGGrab(index: i, weight: wgt, offset: slimePts[i] - p))
                }
            }
        }
        f.grabs = grabs
        fingers[id] = f
        if grabs.isEmpty {
            addRing(p, maxR: 50, life: 0.7, color: Color(hex: 0xC8FF7A).opacity(0.7), width: 2)
            if throttle.allow("slime.miss", gap: 0.12) {
                SoundEngine.shared.play(.plink, freq: midiFreq(rnd(0, 1), base: 60, octaves: 1), gain: 0.1, pan: pan(p.x))
            }
        } else {
            let c1 = Color.hue(slimeHue + 0.06, s: 0.45, b: 1)
            let c2 = Color.hue(slimeHue - 0.1, s: 0.6, b: 1)
            spawnBurst(at: p, colors: [c1, c2, Color.white], count: 8,
                       speed: 140 * unit, gravity: 0, size: 4 * unit)
            SoundEngine.shared.play(.squish, freq: midiFreq(rnd(0.3, 0.8), base: 55), gain: 0.45, pan: pan(p.x), param: 0.35)
            SoundEngine.shared.play(.drop, freq: midiFreq(rnd(0, 0.5), base: 48, octaves: 1), gain: 0.14, pan: pan(p.x))
            Haptics.tap()
        }
    }

    private func slimeStretch(_ grabs: [SPGGrab]) -> CGFloat {
        var m: CGFloat = 0
        for g in grabs where g.index < slimePts.count {
            let rest = slimeRest(g.index, breathe: 1)
            let d = slimePts[g.index].distance(to: rest) * g.weight
            if d > m { m = d }
        }
        return m / max(slimeR, 1)
    }

    private func stepSlime(_ dt: CGFloat) {
        let n = slimePts.count
        if n < 3 { return }
        // The slime's colour drifts very slowly around the rainbow.
        slimeHue += Double(0.004 * dt * motion)
        if slimeHue > 10 { slimeHue -= 10 }
        let breathe: CGFloat = 1 + 0.018 * sin(t * 1.3) * motion
        var pin = [CGFloat](repeating: 0, count: n)
        var target = [CGPoint](repeating: .zero, count: n)
        for (_, f) in fingers {
            for g in f.grabs where g.index < n {
                if g.weight > pin[g.index] {
                    pin[g.index] = g.weight
                    target[g.index] = f.pos + g.offset
                }
            }
        }
        var newVel = slimeVel
        for i in 0..<n {
            let p = slimePts[i]
            let rest = slimeRest(i, breathe: breathe)
            let prevP = slimePts[(i + n - 1) % n]
            let nextP = slimePts[(i + 1) % n]
            let mid = prevP.lerp(to: nextP, 0.5)
            var v = slimeVel[i]
            v = v + (rest - p) * 0.035
            v = v + (mid - p) * 0.18
            v = v * 0.955
            newVel[i] = v
        }
        let maxDist: CGFloat = slimeR * 1.6
        for i in 0..<n {
            let old = slimePts[i]
            var p = old + newVel[i]
            if pin[i] > 0 {
                let k: CGFloat = pin[i] * 0.6
                p = p.lerp(to: target[i], k)
                newVel[i] = (p - old) * 0.6
            }
            // Keep the slime from tearing apart.
            let rest = slimeRest(i, breathe: 1)
            let off = p - rest
            let ol = off.length
            if ol > maxDist {
                p = rest + off * (maxDist / ol)
            }
            slimePts[i] = p
        }
        slimeVel = newVel
        if motion > 0 {
            let ang: CGFloat = 0.06 * dt
            let ca = cos(ang)
            let sa = sin(ang)
            for i in slimeBubbles.indices {
                let r = slimeBubbles[i].rel
                slimeBubbles[i].rel = CGPoint(x: r.x * ca - r.y * sa, y: r.x * sa + r.y * ca)
            }
        }
    }

    // MARK: Bubbles

    private func stepBubbles(_ dt: CGFloat) {
        stepWands(dt)
        var extra: Int = bubbles.count - 9
        for i in bubbles.indices {
            var b = bubbles[i]
            b.appear = min(1, b.appear + dt * 1.2)
            if motion > 0 {
                b.pos.y -= b.speed * dt
                let sway: CGFloat = sin(t * 0.6 + b.phase) * 16 * unit
                b.pos.x = b.baseX + sway
            }
            bubbles[i] = b
            if b.pos.y < -b.r - 4 {
                if extra > 0 {
                    // Blown bubbles float away for good once there are more than usual.
                    bubbles[i].appear = -1
                    extra -= 1
                } else {
                    bubbles[i] = makeBubble(initial: false)
                }
            }
        }
        bubbles.removeAll { $0.appear < 0 }
    }

    @discardableResult
    private func popBubble(at p: CGPoint) -> Bool {
        var i = bubbles.count - 1
        while i >= 0 {
            let b = bubbles[i]
            if b.appear > 0.5 && b.pos.distance(to: p) < b.r {
                popBubble(index: i)
                return true
            }
            i -= 1
        }
        return false
    }

    private func popBubble(index i: Int) {
        guard i >= 0 && i < bubbles.count else { return }
        let b = bubbles[i]
        let count = 14
        for k in 0..<count {
            let a: CGFloat = CGFloat(k) / CGFloat(count) * CGFloat.pi * 2 + rnd(-0.2, 0.2)
            let dir = CGPoint(x: cos(a), y: sin(a))
            let speed = rnd(110, 250)
            let tint = SPGSim.bubbleTints[(b.tint + k) % SPGSim.bubbleTints.count]
            sparks.append(SPGSpark(pos: b.pos + dir * (b.r * 0.85), vel: dir * speed, age: 0, life: rnd(0.6, 1.0),
                                   size: rnd(2.5, 5), color: tint, gravity: 280))
        }
        addRing(b.pos, maxR: b.r * 1.6, life: 0.6, color: Color.white.opacity(0.85), width: 3)
        capEffects()
        let tt: CGFloat = clamp(1 - (b.r / max(unit, 0.1) - 34) / 50, 0, 1)
        SoundEngine.shared.play(.pop, freq: midiFreq(tt, base: 67), gain: 0.5, pan: pan(b.pos.x))
        SoundEngine.shared.play(.fizz, freq: midiFreq(tt, base: 84, octaves: 1), gain: 0.08, pan: pan(b.pos.x), param: 0.3)
        // Pops in quick succession climb the scale.
        let streak: Int = popStreak.hit()
        SoundEngine.shared.comboNote(streak, base: 72, span: 10, kind: .sparkle, gain: 0.12, pan: pan(b.pos.x))
        if streak > 0 && streak % 6 == 0 {
            SoundEngine.shared.playLater(0.1, .shimmer, freq: Music.freq(Music.pentatonicStep(min(streak, 10) + 5, base: 72)),
                                         gain: 0.1, pan: -pan(b.pos.x))
        }
        bubbles[i] = makeBubble(initial: false)
    }

    // MARK: Paint

    private func currentPaintColor(_ hue: Double) -> Color {
        if paintIndex >= 0 && paintIndex < Palette.rainbow.count { return Palette.rainbow[paintIndex] }
        return Color.hue(hue, s: 0.72, b: 1)
    }

    private func addDab(_ p: CGPoint, r: CGFloat, finger f: inout SPGFinger) {
        if paintIndex < 0 { f.hue += 0.005 }
        dabs.append(SPGDab(pos: p, r: r, color: currentPaintColor(f.hue)))
        if dabs.count > SPGSim.paintCap { dabs.removeFirst(dabs.count - SPGSim.paintCap) }
    }

    // MARK: Floaters

    private func floaterPick(id: Int, p: CGPoint) {
        var i = floaters.count - 1
        while i >= 0 {
            let o = floaters[i]
            if o.heldBy == nil && o.pos.distance(to: p) < o.r * 1.15 {
                var item = floaters.remove(at: i)
                item.heldBy = id
                item.grabOffset = item.pos - p
                item.vel = .zero
                item.spin = 0
                floaters.append(item)
                let cols = SPGSim.floaterColors[item.colorIndex]
                spawnBurst(at: p, colors: cols + [Color.white], count: 10, speed: 160 * unit, gravity: 0, size: 4 * unit)
                Haptics.tap()
                let pickMidi: Int = phraseMidi(base: 79)
                SoundEngine.shared.play(.glass, freq: Music.freq(pickMidi), gain: 0.26, pan: pan(p.x))
                SoundEngine.shared.play(.kalimba, freq: Music.freq(pickMidi - 12), gain: 0.16, pan: pan(p.x))
                return
            }
            i -= 1
        }
        addRing(p, maxR: 44, life: 0.6, color: Color.white.opacity(0.8), width: 2)
        if throttle.allow("floater.miss", gap: 0.12) {
            SoundEngine.shared.play(.sparkle, freq: Music.freq(Music.randomPentatonic(base: 84)), gain: 0.07, pan: pan(p.x))
        }
    }

    private func stepFloaters(_ dt: CGFloat) {
        let w = size.width
        let h = size.height
        for i in floaters.indices {
            var o = floaters[i]
            if let fid = o.heldBy {
                if let f = fingers[fid] {
                    let target = f.pos + o.grabOffset
                    o.pos = o.pos.lerp(to: target, 0.5)
                    o.vel = f.vel
                } else {
                    o.heldBy = nil
                }
            } else {
                o.pos = o.pos + o.vel * dt
                o.vel = o.vel * 0.988
                o.rot += o.spin * dt
                o.squash *= 0.84
                // Fast shapes leave a short trail of sparkles.
                let fly: CGFloat = o.vel.length
                if fly > 650 && motion > 0 && sparks.count < 160 && Int.random(in: 0..<3) == 0 {
                    let cols = SPGSim.floaterColors[clamp(o.colorIndex, 0, SPGSim.floaterColors.count - 1)]
                    sparks.append(SPGSpark(pos: o.pos, vel: o.vel * -0.1, age: 0, life: 0.5,
                                           size: rnd(2, 4) * unit, color: cols[Int.random(in: 0..<cols.count)], gravity: 0))
                }
                o.spin = o.spin * 0.985
                var hit: CGFloat = 0
                if o.pos.x < o.r {
                    o.pos.x = o.r
                    if o.vel.x < 0 { hit = max(hit, -o.vel.x); o.vel.x = -o.vel.x * 0.72 }
                }
                if o.pos.x > w - o.r {
                    o.pos.x = w - o.r
                    if o.vel.x > 0 { hit = max(hit, o.vel.x); o.vel.x = -o.vel.x * 0.72 }
                }
                if o.pos.y < o.r {
                    o.pos.y = o.r
                    if o.vel.y < 0 { hit = max(hit, -o.vel.y); o.vel.y = -o.vel.y * 0.72 }
                }
                if o.pos.y > h - o.r {
                    o.pos.y = h - o.r
                    if o.vel.y > 0 { hit = max(hit, o.vel.y); o.vel.y = -o.vel.y * 0.72 }
                }
                if hit > 70 {
                    // Squash flat against whichever wall it hit.
                    let xHit: Bool = o.pos.x <= o.r + 0.5 || o.pos.x >= w - o.r - 0.5
                    o.squash = max(o.squash, min(1, hit / 900))
                    o.squashX = xHit
                }
                if hit > 70 && throttle.allow("floater.thump.\(o.id)", gap: 0.12) {
                    if hit > 400 { feel("floater.bounce", gap: 0.08) }
                    let g: Float = Float(clamp(hit / 1200, 0.15, 0.6))
                    // Bigger shapes bounce lower; harder hits add a soft rubbery "tok".
                    let sizeT: CGFloat = clamp(1 - (o.r - 37) / 53, 0, 1)
                    SoundEngine.shared.play(.thump, freq: midiFreq(sizeT, base: 43), gain: g, pan: pan(o.pos.x))
                    if hit > 500 {
                        SoundEngine.shared.play(.tok, freq: midiFreq(sizeT, base: 60, octaves: 1), gain: g * 0.3, pan: pan(o.pos.x))
                    }
                    addRing(o.pos, maxR: o.r * 1.5, life: 0.5, color: Color.white.opacity(0.7), width: 2)
                    o.spin += clamp(hit * 0.002, 0, 1.5) * (Bool.random() ? 1 : -1)
                }
            }
            floaters[i] = o
        }
        // Gentle separation so shapes don't overlap.
        let n = floaters.count
        if n < 2 { return }
        for i in 0..<(n - 1) {
            for j in (i + 1)..<n {
                var a = floaters[i]
                var b = floaters[j]
                let aHeld = a.heldBy != nil
                let bHeld = b.heldBy != nil
                if aHeld && bHeld { continue }
                let d = b.pos - a.pos
                let dist = d.length
                let minD: CGFloat = (a.r + b.r) * 0.85
                if dist < minD && dist > 0.01 {
                    let push: CGFloat = (minD - dist) / dist
                    let wa: CGFloat = aHeld ? 0 : (bHeld ? 1 : 0.5)
                    let wb: CGFloat = bHeld ? 0 : (aHeld ? 1 : 0.5)
                    let nrm = d * (1 / dist)
                    a.pos = a.pos - d * (push * wa)
                    b.pos = b.pos + d * (push * wb)
                    a.vel = a.vel - nrm * (30 * wa)
                    b.vel = b.vel + nrm * (30 * wb)
                    floaters[i] = a
                    floaters[j] = b
                }
            }
        }
    }

    private func floaterPath(kind: Int, r: CGFloat) -> Path {
        switch kind {
        case 0: return Shapes.star(center: .zero, outer: r * 1.12, inner: r * 0.56)
        case 1: return Shapes.heart(center: CGPoint(x: 0, y: -r * 0.05), size: r * 0.92)
        case 2: return Shapes.circle(.zero, r * 0.92)
        case 3: return Shapes.polygon(center: CGPoint(x: 0, y: r * 0.15), radius: r * 1.1, sides: 3)
        case 4: return Shapes.flower(center: .zero, radius: r * 1.1, petals: 6)
        case 5: return Shapes.polygon(center: .zero, radius: r, sides: 6)
        default:
            let rect = CGRect(x: -r * 0.85, y: -r * 0.85, width: r * 1.7, height: r * 1.7)
            return Path(roundedRect: rect, cornerRadius: r * 0.42)
        }
    }

    // MARK: - Drawing

    private static func hash(_ i: Int, _ salt: Int) -> CGFloat {
        let x: Double = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return CGFloat(x - x.rounded(.down))
    }

    private static func wrap(_ v: CGFloat, _ m: CGFloat) -> CGFloat {
        guard m > 0 else { return 0 }
        let r = v.truncatingRemainder(dividingBy: m)
        return r < 0 ? r + m : r
    }

    func draw(_ gc: inout GraphicsContext, size: CGSize, now: TimeInterval) {
        let rect = CGRect(origin: .zero, size: size)
        if needsLayout || self.size.width < 4 {
            gc.fill(Path(rect), with: .color(Palette.night))
            return
        }
        switch mat {
        case .sand: drawSand(&gc, rect)
        case .water: drawWater(&gc, rect)
        case .slime: drawSlime(&gc, rect)
        case .bubbles: drawBubbles(&gc, rect)
        case .paint: drawPaint(&gc, rect)
        case .floaters: drawFloaters(&gc, rect)
        }
    }

    private func drawRings(_ gc: inout GraphicsContext, echo: Bool = false) {
        for r in rings {
            let k: CGFloat = clamp(r.age / max(r.life, 0.01), 0, 1)
            let ease: CGFloat = 1 - (1 - k) * (1 - k)
            let rad: CGFloat = 6 + (r.maxR - 6) * ease
            let a: Double = Double(1 - k) * 0.8
            gc.stroke(Shapes.circle(r.pos, rad), with: .color(r.color.opacity(a)), lineWidth: r.width * (1 - k * 0.5))
            if echo {
                // A second, softer ring trails inside, like light bending through a ripple.
                let inner: CGFloat = max(2, rad * 0.72)
                gc.stroke(Shapes.circle(r.pos, inner), with: .color(Color.white.opacity(a * 0.35)), lineWidth: r.width * 0.6)
            }
        }
    }

    private func drawSparks(_ gc: inout GraphicsContext) {
        for s in sparks {
            let k: CGFloat = clamp(s.age / max(s.life, 0.01), 0, 1)
            let rad: CGFloat = s.size * (1 - k * 0.5)
            gc.fill(Shapes.circle(s.pos, rad), with: .color(s.color.opacity(Double(1 - k))))
        }
    }

    private func drawMotes(_ gc: inout GraphicsContext, color: Color) {
        var lit = gc
        lit.blendMode = .plusLighter
        for m in motes {
            let tw: CGFloat = 0.5 + 0.5 * sin(t * 1.4 + m.phase)
            let a: Double = Double(0.25 + 0.45 * tw)
            lit.fill(Shapes.circle(m.pos, m.r), with: .color(color.opacity(a)))
        }
    }

    private func drawFingerHalos(_ gc: inout GraphicsContext, radius: CGFloat, color: Color) {
        let rr: CGFloat = radius * unit
        for (_, f) in fingers {
            gc.fill(Shapes.circle(f.pos, rr), with: .radialGradient(
                Gradient(colors: [color.opacity(0.3), color.opacity(0)]),
                center: f.pos, startRadius: 0, endRadius: rr))
        }
    }

    /// A slow diagonal band of light that glides across the scene when nobody is touching it.
    private func drawSweep(_ gc: inout GraphicsContext, _ rect: CGRect, opacity: Double, speed: CGFloat) {
        guard motion > 0 else { return }
        let span: CGFloat = rect.width * 2.6
        let sx: CGFloat = rect.minX - rect.width * 0.8 + SPGSim.wrap(t * rect.width * speed, span)
        let stops: [Gradient.Stop] = [
            Gradient.Stop(color: Color.white.opacity(0), location: 0),
            Gradient.Stop(color: Color.white.opacity(opacity), location: 0.5),
            Gradient.Stop(color: Color.white.opacity(0), location: 1),
        ]
        var lit = gc
        lit.blendMode = .plusLighter
        lit.fill(Path(rect), with: .linearGradient(Gradient(stops: stops),
                                                   startPoint: CGPoint(x: sx, y: rect.minY),
                                                   endPoint: CGPoint(x: sx + rect.width * 0.35, y: rect.maxY)))
    }

    // MARK: Sand drawing

    private func drawSand(_ gc: inout GraphicsContext, _ rect: CGRect) {
        let bg = Gradient(colors: [Color(hex: 0xFFEAD6), Color(hex: 0xFFD6B8), Color(hex: 0xF7BC98)])
        gc.fill(Path(rect), with: .linearGradient(bg, startPoint: CGPoint(x: rect.midX, y: 0),
                                                   endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        // Soft pastel tints pooled across the tray.
        let big: CGFloat = max(rect.width, rect.height)
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xFF9EC8).opacity(0.28), Color(hex: 0xFF9EC8).opacity(0)]),
            center: CGPoint(x: rect.width * 0.15, y: rect.height * 0.2), startRadius: 0, endRadius: big * 0.55))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xB9A4FF).opacity(0.24), Color(hex: 0xB9A4FF).opacity(0)]),
            center: CGPoint(x: rect.width * 0.85, y: rect.height * 0.85), startRadius: 0, endRadius: big * 0.55))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0)]),
            center: CGPoint(x: rect.width * 0.35, y: rect.height * 0.25), startRadius: 0,
            endRadius: big * 0.6))

        // Fine grain texture in three tones.
        var dark = Path()
        var light = Path()
        var tint = Path()
        for (i, s) in specks.enumerated() {
            let c = Shapes.circle(s.pos, s.r)
            switch i % 3 {
            case 0: dark.addPath(c)
            case 1: light.addPath(c)
            default: tint.addPath(c)
            }
        }
        gc.fill(dark, with: .color(Color(hex: 0xB07A50).opacity(0.25)))
        gc.fill(light, with: .color(Color.white.opacity(0.45)))
        gc.fill(tint, with: .color(Color(hex: 0xFF7FA8).opacity(0.22)))

        drawGrooves(&gc)
        drawFingerHalos(&gc, radius: 56, color: Color.white)

        var shadow = Path()
        var hl = Path()
        var body: [Path] = Array(repeating: Path(), count: 5)
        var under: [Path] = Array(repeating: Path(), count: 5)
        let drop: CGFloat = 3 * unit
        for g in grains {
            let ci = clamp(g.color, 0, 4)
            shadow.addPath(Shapes.circle(CGPoint(x: g.pos.x + drop * 0.5, y: g.pos.y + drop), g.r))
            under[ci].addPath(Shapes.circle(g.pos, g.r))
            body[ci].addPath(Shapes.circle(CGPoint(x: g.pos.x - g.r * 0.08, y: g.pos.y - g.r * 0.1), g.r * 0.86))
            hl.addPath(Shapes.circle(CGPoint(x: g.pos.x - g.r * 0.34, y: g.pos.y - g.r * 0.36), g.r * 0.28))
        }
        gc.fill(shadow, with: .color(Color(hex: 0xA8663F).opacity(0.26)))
        for i in 0..<5 {
            gc.fill(under[i], with: .color(SPGSim.sandDeep[i]))
            gc.fill(body[i], with: .color(SPGSim.sandColors[i]))
        }
        gc.fill(hl, with: .color(Color.white.opacity(0.6)))

        // Gentle glints that wander from grain to grain.
        if motion > 0 && !grains.isEmpty {
            var tw = gc
            tw.blendMode = .plusLighter
            let n = grains.count
            for k in 0..<8 {
                let base: Int = Int(t * 0.4) * 7 + k * 37
                let gi = base % n
                let g = grains[gi]
                let ph: CGFloat = sin(t * 2.2 + CGFloat(k))
                let a: Double = Double(max(0, ph)) * 0.85
                let c = CGPoint(x: g.pos.x - g.r * 0.3, y: g.pos.y - g.r * 0.4)
                let sp = Shapes.sparkle(center: c, size: 7 * unit, rotation: t * 0.3)
                tw.fill(sp, with: .color(Color.white.opacity(a)))
            }
        }
        // Heaps being gathered get a warm glow underneath the finger.
        for (_, f) in fingers where f.scoop > 0.05 {
            let k: CGFloat = min(f.scoop / 1.2, 1)
            let rr: CGFloat = 90 * unit
            var lit = gc
            lit.blendMode = .plusLighter
            let grad = Gradient(colors: [Color(hex: 0xFFD6A0).opacity(0.35 * Double(k)), Color(hex: 0xFFD6A0).opacity(0)])
            lit.fill(Shapes.circle(f.pos, rr), with: .radialGradient(grad, center: f.pos, startRadius: 0, endRadius: rr))
        }
        drawSweep(&gc, rect, opacity: 0.1, speed: 0.05)

        drawRings(&gc)
        drawSparks(&gc)
    }

    private func drawGrooves(_ gc: inout GraphicsContext) {
        if grooves.isEmpty { return }
        let buckets = 5
        var wide = [Path](repeating: Path(), count: buckets)
        var tines = [Path](repeating: Path(), count: buckets)
        var lights = [Path](repeating: Path(), count: buckets)
        let offsets: [CGFloat] = [-18 * unit, -6 * unit, 6 * unit, 18 * unit]
        let lightOff: CGFloat = 2.5 * unit
        for g in grooves {
            let raw: Int = Int(g.age / SPGSim.grooveLife * CGFloat(buckets))
            let k = clamp(raw, 0, buckets - 1)
            let d = g.b - g.a
            let len = d.length
            if len < 0.01 { continue }
            let perp = CGPoint(x: -d.y / len, y: d.x / len)
            wide[k].move(to: g.a)
            wide[k].addLine(to: g.b)
            for o in offsets {
                let off = perp * o
                tines[k].move(to: g.a + off)
                tines[k].addLine(to: g.b + off)
                let offL = perp * (o + lightOff)
                lights[k].move(to: g.a + offL)
                lights[k].addLine(to: g.b + offL)
            }
        }
        let wideW: CGFloat = 56 * unit
        let tineW: CGFloat = max(2, 4 * unit)
        let lightW: CGFloat = max(1, 2 * unit)
        for k in 0..<buckets {
            let a: Double = 1.0 - Double(k) / Double(buckets)
            gc.stroke(wide[k], with: .color(Color(hex: 0xE59A76).opacity(0.3 * a)),
                      style: StrokeStyle(lineWidth: wideW, lineCap: .round, lineJoin: .round))
            gc.stroke(tines[k], with: .color(Color(hex: 0xB0684A).opacity(0.5 * a)),
                      style: StrokeStyle(lineWidth: tineW, lineCap: .round, lineJoin: .round))
            gc.stroke(lights[k], with: .color(Color.white.opacity(0.5 * a)),
                      style: StrokeStyle(lineWidth: lightW, lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: Water drawing

    private func drawWater(_ gc: inout GraphicsContext, _ rect: CGRect) {
        let bg = Gradient(colors: [Color(hex: 0x0A6FC8), Color(hex: 0x0A2F86), Color(hex: 0x1C0C5E)])
        gc.fill(Path(rect), with: .linearGradient(bg, startPoint: CGPoint(x: rect.midX, y: 0),
                                                   endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color(hex: 0x3AD8FF).opacity(0.38), Color(hex: 0x3AD8FF).opacity(0)]),
            center: CGPoint(x: rect.midX, y: -rect.height * 0.1), startRadius: 0, endRadius: rect.height * 0.95))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xB07CFF).opacity(0.25), Color(hex: 0xB07CFF).opacity(0)]),
            center: CGPoint(x: rect.width * 0.85, y: rect.height * 1.05), startRadius: 0, endRadius: rect.height * 0.7))

        let tt: CGFloat = t * motion
        let w = rect.width
        let h = rect.height

        // Light shafts slanting down from the surface.
        var shafts = gc
        shafts.blendMode = .plusLighter
        for i in 0..<4 {
            let fi = CGFloat(i)
            let x0: CGFloat = w * (0.12 + 0.24 * fi) + sin(tt * 0.12 + fi * 1.9) * w * 0.05
            let topW: CGFloat = w * 0.05
            let botW: CGFloat = w * 0.13
            var q = Path()
            q.move(to: CGPoint(x: x0 - topW, y: 0))
            q.addLine(to: CGPoint(x: x0 + topW, y: 0))
            q.addLine(to: CGPoint(x: x0 + botW + w * 0.12, y: h))
            q.addLine(to: CGPoint(x: x0 - botW + w * 0.12, y: h))
            q.closeSubpath()
            let op: Double = 0.07 + 0.04 * Double(sin(tt * 0.3 + fi * 2))
            let grad = Gradient(colors: [Color(hex: 0xBFF4FF).opacity(op), Color(hex: 0xBFF4FF).opacity(0)])
            shafts.fill(q, with: .linearGradient(grad, startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x0, y: h * 0.85)))
        }

        // Slow caustic light patches.
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 34))
            l.blendMode = .plusLighter
            for i in 0..<6 {
                let fi = CGFloat(i)
                let cx: CGFloat = w * (0.12 + 0.16 * fi) + sin(tt * 0.13 + fi * 1.7) * 60
                let cy: CGFloat = h * (0.25 + 0.1 * CGFloat(i % 3)) + cos(tt * 0.11 + fi) * 50
                let er = CGRect(x: cx - 140, y: cy - 60, width: 280, height: 120)
                l.fill(Path(ellipseIn: er), with: .color(Color(hex: 0x6FE3FF).opacity(0.08)))
            }
        }
        // A shimmering caustic net, like sunlight on the bottom of a pool.
        var net = Path()
        let lines = 7
        let segs = 22
        for j in 0..<lines {
            let fj = CGFloat(j)
            let baseY: CGFloat = h * (fj + 0.5) / CGFloat(lines)
            for sIdx in 0...segs {
                let u: CGFloat = CGFloat(sIdx) / CGFloat(segs)
                let x: CGFloat = u * w
                let wave1: CGFloat = sin(u * 9 + tt * 0.8 + fj * 1.3) * h * 0.025
                let wave2: CGFloat = sin(u * 23 - tt * 1.1 + fj) * h * 0.008
                let y: CGFloat = baseY + wave1 + wave2
                if sIdx == 0 { net.move(to: CGPoint(x: x, y: y)) } else { net.addLine(to: CGPoint(x: x, y: y)) }
            }
            let baseX: CGFloat = w * (fj + 0.5) / CGFloat(lines)
            for sIdx in 0...segs {
                let u: CGFloat = CGFloat(sIdx) / CGFloat(segs)
                let y: CGFloat = u * h
                let wave1: CGFloat = sin(u * 8 - tt * 0.7 + fj * 1.7) * w * 0.025
                let wave2: CGFloat = sin(u * 19 + tt * 0.9 + fj) * w * 0.008
                let x: CGFloat = baseX + wave1 + wave2
                if sIdx == 0 { net.move(to: CGPoint(x: x, y: y)) } else { net.addLine(to: CGPoint(x: x, y: y)) }
            }
        }
        var lit = gc
        lit.blendMode = .plusLighter
        let netPulse: Double = 0.06 + 0.03 * Double(sin(tt * 0.9))
        lit.stroke(net, with: .color(Color(hex: 0x9FF2FF).opacity(netPulse)), style: StrokeStyle(lineWidth: 2.5 * unit, lineJoin: .round))

        drawMotes(&gc, color: Color(hex: 0xBFF4FF))
        drawFingerHalos(&gc, radius: 100, color: Color(hex: 0x7FE8FF))
        drawRings(&lit, echo: true)

        var glow = [Path](repeating: Path(), count: 6)
        var core = [Path](repeating: Path(), count: 6)
        var streak = [Path](repeating: Path(), count: 6)
        var white = Path()
        for d in drops {
            let tw: CGFloat = 1 + 0.25 * sin(t * 1.6 + d.phase) * motion
            let r: CGFloat = d.r * tw * unit
            let b = clamp(d.bucket, 0, 5)
            glow[b].addPath(Shapes.circle(d.pos, r * 2.6))
            core[b].addPath(Shapes.circle(d.pos, r))
            white.addPath(Shapes.circle(CGPoint(x: d.pos.x - r * 0.2, y: d.pos.y - r * 0.2), r * 0.42))
            let sp: CGFloat = d.vel.length
            if sp > 40 {
                streak[b].move(to: d.pos)
                streak[b].addLine(to: d.pos - d.vel * 0.06)
            }
        }
        let glowCopy = glow
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 9))
            l.blendMode = .plusLighter
            for k in 0..<6 {
                l.fill(glowCopy[k], with: .color(SPGSim.waterColors[k].opacity(0.55)))
            }
        }
        for k in 0..<6 {
            lit.stroke(streak[k], with: .color(SPGSim.waterColors[k].opacity(0.45)),
                       style: StrokeStyle(lineWidth: 3.5 * unit, lineCap: .round))
            lit.fill(core[k], with: .color(SPGSim.waterColors[k]))
        }
        lit.fill(white, with: .color(Color.white.opacity(0.75)))

        // Little air bubbles rising to the surface.
        if !risers.isEmpty {
            var rims = Path()
            var shines = Path()
            for b in risers {
                let k: CGFloat = clamp(b.age / max(b.life, 0.01), 0, 1)
                if k > 0.98 { continue }
                rims.addPath(Shapes.circle(b.pos, b.size))
                shines.addPath(Shapes.circle(CGPoint(x: b.pos.x - b.size * 0.35, y: b.pos.y - b.size * 0.35), b.size * 0.3))
            }
            lit.stroke(rims, with: .color(Color.white.opacity(0.55)), lineWidth: 1.4)
            lit.fill(shines, with: .color(Color.white.opacity(0.8)))
        }
        drawSparks(&lit)
    }

    // MARK: Slime drawing

    private func drawSlime(_ gc: inout GraphicsContext, _ rect: CGRect) {
        let h0: Double = slimeHue
        let bg = Gradient(colors: [Color.hue(h0 + 0.3, s: 0.62, b: 0.4), Color.hue(h0 + 0.38, s: 0.7, b: 0.22),
                                   Color.hue(h0 + 0.45, s: 0.7, b: 0.12)])
        gc.fill(Path(rect), with: .radialGradient(bg, center: CGPoint(x: rect.midX, y: rect.midY * 0.9),
                                                   startRadius: 0, endRadius: max(rect.width, rect.height) * 0.75))
        drawMotes(&gc, color: Color.hue(h0 + 0.02, s: 0.35, b: 1))

        guard slimePts.count > 2 else { return }
        let path = Shapes.smoothClosed(slimePts)
        let box = path.boundingRect

        // Soft drop shadow
        let shadowPath = path.offsetBy(dx: 0, dy: 26 * unit)
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 22))
            l.fill(shadowPath, with: .color(Color.black.opacity(0.42)))
        }
        // Glow
        let glowCol = Color.hue(h0 + 0.03, s: 0.7, b: 1, opacity: 0.38)
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 28))
            l.blendMode = .plusLighter
            l.fill(path, with: .color(glowCol))
        }
        // Body
        let bodyGrad = Gradient(colors: [Color.hue(h0 - 0.03, s: 0.6, b: 1), Color.hue(h0 + 0.03, s: 0.72, b: 0.96),
                                         Color.hue(h0 + 0.2, s: 0.8, b: 0.84), Color.hue(h0 + 0.26, s: 0.88, b: 0.62)])
        gc.fill(path, with: .linearGradient(bodyGrad, startPoint: CGPoint(x: box.minX, y: box.minY),
                                             endPoint: CGPoint(x: box.maxX, y: box.maxY)))

        var cx: CGFloat = 0
        var cy: CGFloat = 0
        for p in slimePts { cx += p.x; cy += p.y }
        let cnt = CGFloat(slimePts.count)
        let centroid = CGPoint(x: cx / cnt, y: cy / cnt)

        // Inner rim shade
        var inner = gc
        inner.clip(to: path)
        let rimCol = Color.hue(h0 + 0.28, s: 0.9, b: 0.45, opacity: 0.55)
        inner.drawLayer { l in
            l.addFilter(.blur(radius: 10))
            l.stroke(path, with: .color(rimCol), lineWidth: 26 * unit)
        }
        // A faint rainbow sheen that turns slowly, like light on glossy slime.
        let iris = Gradient(colors: [Color(hex: 0xFF8AD8).opacity(0.5), Color(hex: 0xFFE38A).opacity(0.5),
                                     Color(hex: 0x8CFFD8).opacity(0.5), Color(hex: 0x8CD8FF).opacity(0.5),
                                     Color(hex: 0xC4A4FF).opacity(0.5), Color(hex: 0xFF8AD8).opacity(0.5)])
        var sheen = inner
        sheen.blendMode = .screen
        sheen.opacity = 0.32
        sheen.fill(path, with: .conicGradient(iris, center: centroid, angle: .radians(Double(t * 0.15))))

        // Bubbles inside
        let sx: CGFloat = box.width / max(slimeR * 2, 1)
        let sy: CGFloat = box.height / max(slimeR * 2, 1)
        var bubbleFill = Path()
        var bubbleRim = Path()
        var bubbleShine = Path()
        for b in slimeBubbles {
            let wob: CGFloat = sin(t * 0.8 + b.phase) * 4 * motion
            let bx: CGFloat = centroid.x + b.rel.x * sx + wob
            let by: CGFloat = centroid.y + b.rel.y * sy + cos(t * 0.7 + b.phase) * 3 * motion
            let c = CGPoint(x: bx, y: by)
            bubbleFill.addPath(Shapes.circle(c, b.r))
            bubbleRim.addPath(Shapes.circle(c, b.r))
            bubbleShine.addPath(Shapes.circle(CGPoint(x: bx - b.r * 0.35, y: by - b.r * 0.35), b.r * 0.3))
        }
        inner.fill(bubbleFill, with: .color(Color.white.opacity(0.14)))
        inner.stroke(bubbleRim, with: .color(Color.white.opacity(0.5)), lineWidth: 1.5)
        inner.fill(bubbleShine, with: .color(Color.white.opacity(0.85)))

        // Glossy highlights
        let hlRect = CGRect(x: box.minX + box.width * 0.18, y: box.minY + box.height * 0.09,
                            width: box.width * 0.34, height: box.height * 0.16)
        inner.fill(Path(ellipseIn: hlRect), with: .linearGradient(
            Gradient(colors: [Color.white.opacity(0.8), Color.white.opacity(0)]),
            startPoint: CGPoint(x: hlRect.midX, y: hlRect.minY), endPoint: CGPoint(x: hlRect.midX, y: hlRect.maxY)))
        let dot = CGPoint(x: box.minX + box.width * 0.6, y: box.minY + box.height * 0.14)
        inner.fill(Shapes.circle(dot, max(4, box.width * 0.025)), with: .color(Color.white.opacity(0.75)))
        let lowRect = CGRect(x: box.minX + box.width * 0.55, y: box.minY + box.height * 0.74,
                             width: box.width * 0.25, height: box.height * 0.08)
        inner.fill(Path(ellipseIn: lowRect), with: .color(Color.white.opacity(0.2)))
        // Top rim light.
        let rimLight = Gradient(colors: [Color.white.opacity(0.6), Color.white.opacity(0)])
        inner.stroke(path, with: .linearGradient(rimLight, startPoint: CGPoint(x: box.midX, y: box.minY),
                                                 endPoint: CGPoint(x: box.midX, y: box.minY + box.height * 0.4)),
                     lineWidth: 5 * unit)

        gc.stroke(path, with: .color(Color.white.opacity(0.3)), lineWidth: 2)

        // Wet, glossy fingertip contact where the slime is held.
        var wet = gc
        wet.blendMode = .plusLighter
        for (_, f) in fingers where !f.grabs.isEmpty {
            let rr: CGFloat = 34 * unit
            let grad = Gradient(colors: [Color.white.opacity(0.32), Color.hue(h0, s: 0.5, b: 1, opacity: 0.12),
                                         Color.hue(h0, s: 0.5, b: 1, opacity: 0)])
            wet.fill(Shapes.circle(f.pos, rr), with: .radialGradient(grad, center: f.pos, startRadius: 0, endRadius: rr))
            let glint = Shapes.circle(CGPoint(x: f.pos.x - rr * 0.3, y: f.pos.y - rr * 0.35), rr * 0.12)
            wet.fill(glint, with: .color(Color.white.opacity(0.7)))
        }

        drawFingerHalos(&gc, radius: 46, color: Color.hue(h0, s: 0.4, b: 1))
        drawRings(&gc)
        var lit = gc
        lit.blendMode = .plusLighter
        drawSparks(&lit)
    }

    // MARK: Bubbles drawing

    private static let iris = Gradient(colors: [Color(hex: 0xFF8AD8), Color(hex: 0xFFE38A), Color(hex: 0x8CFFD8),
                                                Color(hex: 0x8CD8FF), Color(hex: 0xC4A4FF), Color(hex: 0xFF8AD8)])

    private func drawOneBubble(_ gc: inout GraphicsContext, c: CGPoint, r: CGFloat, tint: Color, phase: CGFloat, appear: CGFloat) {
        let wob: CGFloat = 0.03 * sin(t * 2 + phase) * motion
        let rx: CGFloat = r * (1 + wob)
        let ry: CGFloat = r * (1 - wob)
        let er = CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2)
        let shape = Path(ellipseIn: er)
        var bc = gc
        bc.opacity = Double(clamp(appear, 0, 1))
        let fillGrad = Gradient(stops: [
            Gradient.Stop(color: Color.white.opacity(0.03), location: 0),
            Gradient.Stop(color: tint.opacity(0.08), location: 0.62),
            Gradient.Stop(color: tint.opacity(0.42), location: 1),
        ])
        bc.fill(shape, with: .radialGradient(fillGrad, center: c, startRadius: 0, endRadius: r))
        // Thin-film rainbow swirling just inside the edge.
        let ang = Angle(radians: Double(t * 0.4 * motion + phase))
        var film = bc
        film.clip(to: shape)
        film.blendMode = .screen
        film.opacity = 0.45 * Double(clamp(appear, 0, 1))
        film.stroke(shape, with: .conicGradient(SPGSim.iris, center: c, angle: ang), lineWidth: r * 0.45)
        bc.stroke(shape, with: .conicGradient(SPGSim.iris, center: c, angle: ang), lineWidth: max(1.5, 2.5 * unit))
        // Window reflection and a soft bounce light on the far side.
        let hl = CGRect(x: c.x - r * 0.62, y: c.y - r * 0.68, width: r * 0.55, height: r * 0.32)
        bc.fill(Path(ellipseIn: hl), with: .linearGradient(Gradient(colors: [Color.white.opacity(0.8), Color.white.opacity(0.1)]),
                                                           startPoint: CGPoint(x: hl.midX, y: hl.minY),
                                                           endPoint: CGPoint(x: hl.midX, y: hl.maxY)))
        bc.fill(Shapes.circle(CGPoint(x: c.x - r * 0.18, y: c.y - r * 0.62), r * 0.06), with: .color(Color.white.opacity(0.85)))
        var arc = Path()
        let a0: CGFloat = 0.35
        arc.move(to: CGPoint(x: c.x + cos(a0) * r * 0.82, y: c.y + sin(a0) * r * 0.82))
        arc.addArc(center: c, radius: r * 0.82, startAngle: .radians(Double(a0)), endAngle: .radians(1.6), clockwise: false)
        bc.stroke(arc, with: .color(Color.white.opacity(0.35)), style: StrokeStyle(lineWidth: max(1.5, r * 0.06), lineCap: .round))
    }

    private func drawBubbles(_ gc: inout GraphicsContext, _ rect: CGRect) {
        let bg = Gradient(colors: [Color(hex: 0x241A78), Color(hex: 0x7A3BD0), Color(hex: 0xFF8CC8)])
        gc.fill(Path(rect), with: .linearGradient(bg, startPoint: CGPoint(x: rect.midX, y: 0),
                                                   endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xFFC7F0).opacity(0.38), Color(hex: 0xFFC7F0).opacity(0)]),
            center: CGPoint(x: rect.width * 0.7, y: rect.height * 0.85), startRadius: 0, endRadius: rect.width * 0.6))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color(hex: 0x6FE3FF).opacity(0.22), Color(hex: 0x6FE3FF).opacity(0)]),
            center: CGPoint(x: rect.width * 0.15, y: rect.height * 0.2), startRadius: 0, endRadius: rect.width * 0.55))
        drawMotes(&gc, color: Color.white)
        drawSweep(&gc, rect, opacity: 0.06, speed: 0.04)

        for b in bubbles {
            let tint = SPGSim.bubbleTints[clamp(b.tint, 0, SPGSim.bubbleTints.count - 1)]
            drawOneBubble(&gc, c: b.pos, r: b.r, tint: tint, phase: b.phase, appear: b.appear)
        }
        // Bubbles being blown under a finger.
        for (_, f) in fingers where f.wand && f.blow > 2 {
            let tint = SPGSim.bubbleTints[Int(f.hue * 5) % SPGSim.bubbleTints.count]
            drawOneBubble(&gc, c: f.pos, r: f.blow, tint: tint, phase: CGFloat(f.hue * 6), appear: 1)
        }

        var lit = gc
        lit.blendMode = .plusLighter
        drawRings(&lit)
        drawSparks(&lit)
    }

    // MARK: Paint drawing

    private func drawPaint(_ gc: inout GraphicsContext, _ rect: CGRect) {
        if glow {
            let bg = Gradient(colors: [Color(hex: 0x1A0E44), Color(hex: 0x0B0624)])
            gc.fill(Path(rect), with: .radialGradient(bg, center: CGPoint(x: rect.midX, y: rect.midY),
                                                       startRadius: 0, endRadius: max(rect.width, rect.height) * 0.75))
            var stars = Path()
            for s in specks { stars.addPath(Shapes.circle(s.pos, s.r * 0.8)) }
            gc.fill(stars, with: .color(Color.white.opacity(0.22)))
        } else {
            gc.fill(Path(rect), with: .color(Palette.cream))
            gc.fill(Path(rect), with: .radialGradient(
                Gradient(colors: [Color(hex: 0xE9D9BF).opacity(0), Color(hex: 0xE9D9BF).opacity(0.6)]),
                center: CGPoint(x: rect.midX, y: rect.midY),
                startRadius: min(rect.width, rect.height) * 0.35, endRadius: max(rect.width, rect.height) * 0.75))
            var fibers = Path()
            for s in specks { fibers.addPath(Shapes.circle(s.pos, s.r)) }
            gc.fill(fibers, with: .color(Color(hex: 0xBFA67E).opacity(0.18)))
        }

        let all = dabs
        let count = all.count
        let cap = SPGSim.paintCap
        let neon: Bool = glow
        gc.drawLayer { l in
            l.addFilter(.blur(radius: neon ? 4 : 2.5))
            if neon { l.blendMode = .plusLighter }
            for (i, d) in all.enumerated() {
                let ageIndex: Int = i + cap - count
                let fade: CGFloat = min(1, CGFloat(ageIndex) / 40)
                let alpha: Double = Double((neon ? 0.32 : 0.5) * fade)
                l.fill(Shapes.circle(d.pos, d.r), with: .color(d.color.opacity(alpha)))
            }
        }
        // Wet sheen along the freshest dabs.
        let start = max(0, count - 60)
        if start < count {
            var sheen = Path()
            for i in start..<count {
                let d = all[i]
                sheen.addPath(Shapes.circle(CGPoint(x: d.pos.x - d.r * 0.25, y: d.pos.y - d.r * 0.3), d.r * 0.22))
            }
            gc.fill(sheen, with: .color(Color.white.opacity(neon ? 0.12 : 0.1)))
        }
        // Glitter twinkles in the paint.
        if motion > 0 && count > 0 {
            var glitter = Path()
            let gStart = max(0, count - 160)
            var i = gStart
            while i < count {
                let d = all[i]
                let tw: CGFloat = sin(t * 2.6 + CGFloat(i) * 1.37)
                if tw > 0.7 {
                    let gx: CGFloat = d.pos.x + (SPGSim.hash(i, 3) - 0.5) * d.r
                    let gy: CGFloat = d.pos.y + (SPGSim.hash(i, 4) - 0.5) * d.r
                    glitter.addPath(Shapes.sparkle(center: CGPoint(x: gx, y: gy), size: 5 * unit * (tw - 0.6) * 3, rotation: CGFloat(i)))
                }
                i += 3
            }
            var gl = gc
            gl.blendMode = .plusLighter
            gl.fill(glitter, with: .color(Color.white.opacity(neon ? 0.9 : 0.75)))
        }

        for (_, f) in fingers {
            let c = currentPaintColor(f.hue)
            let rr: CGFloat = 34 * unit
            var tip = gc
            tip.blendMode = neon ? .plusLighter : .normal
            tip.fill(Shapes.circle(f.pos, rr * 1.3), with: .radialGradient(Gradient(colors: [c.opacity(0.35), c.opacity(0)]),
                                                                         center: f.pos, startRadius: 0, endRadius: rr * 1.3))
            gc.stroke(Shapes.circle(f.pos, rr), with: .color(c.opacity(0.55)), lineWidth: 3)
        }
        if neon {
            var lit = gc
            lit.blendMode = .plusLighter
            drawRings(&lit)
            drawSparks(&lit)
        } else {
            drawRings(&gc)
            drawSparks(&gc)
        }
    }

    // MARK: Floaters drawing

    private func drawFloaters(_ gc: inout GraphicsContext, _ rect: CGRect) {
        if glow {
            let bg = Gradient(colors: [Color(hex: 0x0B0A2E), Color(hex: 0x1A0F4A), Color(hex: 0x2A1458)])
            gc.fill(Path(rect), with: .linearGradient(bg, startPoint: CGPoint(x: rect.midX, y: 0),
                                                       endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
            var stars = Path()
            var bright = Path()
            for i in 0..<60 {
                let x: CGFloat = SPGSim.hash(i, 11) * rect.width
                let y: CGFloat = SPGSim.hash(i, 12) * rect.height
                let r: CGFloat = 0.8 + SPGSim.hash(i, 13) * 1.6
                let tw: CGFloat = sin(t * 1.3 + CGFloat(i) * 2.1)
                if tw > 0.5 {
                    bright.addPath(Shapes.circle(CGPoint(x: x, y: y), r * 1.3))
                } else {
                    stars.addPath(Shapes.circle(CGPoint(x: x, y: y), r))
                }
            }
            gc.fill(stars, with: .color(Color.white.opacity(0.4)))
            gc.fill(bright, with: .color(Color.white.opacity(0.9)))
        } else {
            let bg = Gradient(colors: [Color(hex: 0xA8DCFF), Color(hex: 0xDCD2FF), Color(hex: 0xFFD8EA)])
            gc.fill(Path(rect), with: .linearGradient(bg, startPoint: CGPoint(x: rect.midX, y: 0),
                                                       endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
            gc.fill(Path(rect), with: .radialGradient(
                Gradient(colors: [Color(hex: 0xFFF6C8).opacity(0.9), Color(hex: 0xFFF6C8).opacity(0)]),
                center: CGPoint(x: rect.width * 0.85, y: rect.height * 0.08), startRadius: 0, endRadius: rect.width * 0.45))
            // Clouds
            var clouds = Path()
            for m in motes {
                let r = m.r
                clouds.addPath(Path(ellipseIn: CGRect(x: m.pos.x - r * 1.6, y: m.pos.y - r * 0.45, width: r * 3.2, height: r * 0.9)))
                clouds.addPath(Shapes.circle(CGPoint(x: m.pos.x - r * 0.5, y: m.pos.y - r * 0.3), r * 0.6))
                clouds.addPath(Shapes.circle(CGPoint(x: m.pos.x + r * 0.35, y: m.pos.y - r * 0.4), r * 0.75))
            }
            let cloudsCopy = clouds
            gc.drawLayer { l in
                l.addFilter(.blur(radius: 6))
                l.fill(cloudsCopy, with: .color(Color.white.opacity(0.65)))
            }
        }

        // Precompute transformed paths
        var shapes: [Path] = []
        var lifts: [CGFloat] = []
        shapes.reserveCapacity(floaters.count)
        for o in floaters {
            let held = o.heldBy != nil
            let speed = o.vel.length
            var bob: CGFloat = 0
            if !held && speed < 20 { bob = sin(t * 1.1 + o.phase) * 5 * motion * unit }
            let s: CGFloat = held ? 1.1 : 1
            let sq: CGFloat = clamp(o.squash, 0, 1) * 0.24
            let sx: CGFloat = o.squashX ? 1 - sq : 1 + sq
            let sy: CGFloat = o.squashX ? 1 + sq : 1 - sq
            let tr = CGAffineTransform(translationX: o.pos.x, y: o.pos.y + bob)
                .scaledBy(x: sx, y: sy)
                .rotated(by: o.rot)
                .scaledBy(x: s, y: s)
            shapes.append(floaterPath(kind: o.kind, r: o.r).applying(tr))
            lifts.append(held ? 28 * unit : 12 * unit)
        }

        let shapesCopy = shapes
        let liftsCopy = lifts
        let night: Bool = glow
        if !night {
            gc.drawLayer { l in
                l.addFilter(.blur(radius: 10))
                for i in 0..<shapesCopy.count {
                    let sp = shapesCopy[i].offsetBy(dx: 0, dy: liftsCopy[i])
                    l.fill(sp, with: .color(Color(hex: 0x5B4A8A).opacity(0.22)))
                }
            }
        }

        var lit = gc
        lit.blendMode = .plusLighter
        for i in 0..<floaters.count {
            let o = floaters[i]
            let p = shapes[i]
            let cols = SPGSim.floaterColors[clamp(o.colorIndex, 0, SPGSim.floaterColors.count - 1)]
            let box = p.boundingRect
            let held: Bool = o.heldBy != nil
            // A coloured halo: always in the dark, and around a shape while it is held.
            if night || held {
                let hr: CGFloat = o.r * (night ? 2.0 : 1.6)
                let hc = CGPoint(x: box.midX, y: box.midY)
                let hOp: Double = night ? 0.5 : 0.35
                let haloGrad = Gradient(colors: [cols[0].opacity(hOp), cols[1].opacity(hOp * 0.4), cols[1].opacity(0)])
                lit.fill(Shapes.circle(hc, hr), with: .radialGradient(haloGrad, center: hc, startRadius: o.r * 0.4, endRadius: hr))
            }
            gc.fill(p, with: .linearGradient(Gradient(colors: cols),
                                             startPoint: CGPoint(x: box.minX, y: box.minY),
                                             endPoint: CGPoint(x: box.maxX, y: box.maxY)))
            if o.kind == 4 {
                gc.fill(Shapes.circle(CGPoint(x: box.midX, y: box.midY), o.r * 0.32), with: .color(Color(hex: 0xFFF3B0)))
            }
            if night {
                lit.fill(p, with: .color(cols[0].opacity(0.25)))
                lit.stroke(p, with: .color(Color.white.opacity(0.75)), lineWidth: 2.5)
            } else {
                gc.stroke(p, with: .color(Color.white.opacity(0.6)), lineWidth: 3)
            }
            let shine = CGRect(x: box.minX + box.width * 0.2, y: box.minY + box.height * 0.16,
                               width: box.width * 0.26, height: box.height * 0.14)
            gc.fill(Path(ellipseIn: shine), with: .linearGradient(Gradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0.05)]),
                                                                  startPoint: CGPoint(x: shine.midX, y: shine.minY),
                                                                  endPoint: CGPoint(x: shine.midX, y: shine.maxY)))
        }

        if night {
            drawRings(&lit)
            drawSparks(&lit)
        } else {
            drawRings(&gc)
            drawSparks(&gc)
        }
    }
}
