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
}

// MARK: - Simulation

fileprivate final class SPGSim {
    static let paintNames: [String] = ["Cherry", "Orange", "Sunshine", "Leaf", "Sky", "Blue", "Violet", "Pink"]

    static let sandColors: [Color] = [
        Color(hex: 0xFFB3C7), Color(hex: 0xFFC9A3), Color(hex: 0xCDB8FF), Color(hex: 0xA9EFD0), Color(hex: 0xFFE79A),
    ]
    static let sandDeep: [Color] = [
        Color(hex: 0xF08AA6), Color(hex: 0xF4A57A), Color(hex: 0xA996F0), Color(hex: 0x74D9AE), Color(hex: 0xF2CB5E),
    ]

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
        for k in Array(fingers.keys) { fingers[k]?.grabs = [] }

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
        makeSpecks(160, rMin: 0.6, rMax: 1.8)
        let count = 220
        let inset: CGFloat = 26
        for i in 0..<count {
            let p = CGPoint(x: rnd(inset, w - inset), y: rnd(inset, h - inset))
            grains.append(SPGGrain(pos: p, vel: .zero, r: rnd(8, 14), color: i % 5))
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
        let r = rnd(34, 72)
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
        for k in 0..<count {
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
        switch mat {
        case .sand:
            addRing(p, maxR: 52, life: 0.7, color: Color(hex: 0xFFFFFF).opacity(0.7), width: 3)
            SoundEngine.shared.play(.grain, freq: Float(rnd(2500, 5000)), gain: 0.35, pan: pan(p.x))
            // A soft, longer "pff" underneath: the hand pressing into the sand.
            SoundEngine.shared.play(.grain, freq: Float(rnd(1100, 1600)), gain: 0.18, pan: pan(p.x), param: 0.22)
        case .water:
            addRing(p, maxR: 120, life: 1.5, color: Color(hex: 0x9FF2FF), width: 3)
            addRing(p, maxR: 70, life: 1.1, color: Color(hex: 0xC9B6FF), width: 2)
            let tt: CGFloat = 1 - p.y / max(size.height, 1)
            SoundEngine.shared.play(.drop, freq: midiFreq(tt, base: 67), gain: 0.5, pan: pan(p.x))
            SoundEngine.shared.play(.plink, freq: midiFreq(tt, base: 79, octaves: 1), gain: 0.16, pan: pan(p.x))
            SoundEngine.shared.play(.fizz, freq: 1500, gain: 0.06, pan: pan(p.x), param: 0.35)
        case .slime:
            slimeGrab(id: id, p: p)
        case .bubbles:
            if !popBubble(at: p) {
                addRing(p, maxR: 40, life: 0.6, color: Color.white.opacity(0.6), width: 2)
                let tt: CGFloat = 1 - p.y / max(size.height, 1)
                SoundEngine.shared.play(.plink, freq: midiFreq(tt, base: 72, octaves: 1), gain: 0.12, pan: pan(p.x))
            }
        case .paint:
            guard var f = fingers[id] else { return }
            addDab(p, r: 28, finger: &f)
            f.travel = 0
            fingers[id] = f
            addRing(p, maxR: 46, life: 0.6, color: currentPaintColor(f.hue).opacity(0.6), width: 3)
            let tt: CGFloat = p.x / max(size.width, 1)
            SoundEngine.shared.play(.pad, freq: midiFreq(tt, base: 60), gain: 0.22, pan: pan(p.x))
            // A small wet "dab" of paint on the page.
            SoundEngine.shared.play(.squish, freq: midiFreq(tt, base: 60, octaves: 1), gain: 0.1, pan: pan(p.x), param: 0.16)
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
            let touched = sandRake(from: from, to: to)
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
            _ = popBubble(at: to)
        case .paint:
            if len > 0.01 {
                let speed = f.vel.length
                let radius: CGFloat = clamp(30 - speed * 0.008, 14, 30)
                let spacing: CGFloat = max(5, radius * 0.38)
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
            }
        case .sand:
            if throttle.allow("sand.lift", gap: 0.12) {
                SoundEngine.shared.play(.grain, freq: Float(rnd(3000, 4500)), gain: 0.12, pan: pan(f.pos.x), param: 0.2)
            }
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
        default:
            break
        }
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
        let R: CGFloat = 45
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
                let kick: CGPoint = dir * (along * fall) + perp * (side * 90 * fall)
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
        let R: CGFloat = 150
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
            spawnBurst(at: p, colors: [Color(hex: 0xE6FF9A), Color(hex: 0x7CF5C8), Color.white], count: 8,
                       speed: 140, gravity: 0, size: 4)
            SoundEngine.shared.play(.squish, freq: midiFreq(rnd(0.3, 0.8), base: 55), gain: 0.45, pan: pan(p.x), param: 0.35)
            SoundEngine.shared.play(.drop, freq: midiFreq(rnd(0, 0.5), base: 48, octaves: 1), gain: 0.14, pan: pan(p.x))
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
        for i in bubbles.indices {
            var b = bubbles[i]
            b.appear = min(1, b.appear + dt * 1.2)
            if motion > 0 {
                b.pos.y -= b.speed * dt
                let sway: CGFloat = sin(t * 0.6 + b.phase) * 16
                b.pos.x = b.baseX + sway
            }
            bubbles[i] = b
            if b.pos.y < -b.r - 4 {
                bubbles[i] = makeBubble(initial: false)
            }
        }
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
        let tt: CGFloat = 1 - (b.r - 34) / 40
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
                spawnBurst(at: p, colors: cols + [Color.white], count: 10, speed: 160, gravity: 0, size: 4)
                let pickMidi: Int = Music.randomPentatonic(base: 79)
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
                if hit > 70 && throttle.allow("floater.thump.\(o.id)", gap: 0.12) {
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

    private func drawRings(_ gc: inout GraphicsContext) {
        for r in rings {
            let k: CGFloat = clamp(r.age / max(r.life, 0.01), 0, 1)
            let ease: CGFloat = 1 - (1 - k) * (1 - k)
            let rad: CGFloat = 6 + (r.maxR - 6) * ease
            let a: Double = Double(1 - k) * 0.8
            gc.stroke(Shapes.circle(r.pos, rad), with: .color(r.color.opacity(a)), lineWidth: r.width * (1 - k * 0.5))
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
        for (_, f) in fingers {
            gc.fill(Shapes.circle(f.pos, radius), with: .radialGradient(
                Gradient(colors: [color.opacity(0.28), color.opacity(0)]),
                center: f.pos, startRadius: 0, endRadius: radius))
        }
    }

    // MARK: Sand drawing

    private func drawSand(_ gc: inout GraphicsContext, _ rect: CGRect) {
        let bg = Gradient(colors: [Color(hex: 0xF9E8CC), Color(hex: 0xF2D4AA), Color(hex: 0xE7BF90)])
        gc.fill(Path(rect), with: .linearGradient(bg, startPoint: CGPoint(x: rect.midX, y: 0),
                                                   endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0)]),
            center: CGPoint(x: rect.width * 0.3, y: rect.height * 0.2), startRadius: 0,
            endRadius: max(rect.width, rect.height) * 0.7))

        var dark = Path()
        var light = Path()
        for (i, s) in specks.enumerated() {
            let c = Shapes.circle(s.pos, s.r)
            if i % 2 == 0 { dark.addPath(c) } else { light.addPath(c) }
        }
        gc.fill(dark, with: .color(Color(hex: 0xB98A5A).opacity(0.25)))
        gc.fill(light, with: .color(Color.white.opacity(0.4)))

        drawGrooves(&gc)
        drawFingerHalos(&gc, radius: 50, color: Color.white)

        var shadow = Path()
        var hl = Path()
        var body: [Path] = Array(repeating: Path(), count: 5)
        var under: [Path] = Array(repeating: Path(), count: 5)
        for g in grains {
            let ci = clamp(g.color, 0, 4)
            shadow.addPath(Shapes.circle(CGPoint(x: g.pos.x + 1.5, y: g.pos.y + 3), g.r))
            under[ci].addPath(Shapes.circle(g.pos, g.r))
            body[ci].addPath(Shapes.circle(CGPoint(x: g.pos.x - g.r * 0.08, y: g.pos.y - g.r * 0.1), g.r * 0.86))
            hl.addPath(Shapes.circle(CGPoint(x: g.pos.x - g.r * 0.34, y: g.pos.y - g.r * 0.36), g.r * 0.28))
        }
        gc.fill(shadow, with: .color(Color(hex: 0xA8763F).opacity(0.28)))
        for i in 0..<5 {
            gc.fill(under[i], with: .color(SPGSim.sandDeep[i]))
            gc.fill(body[i], with: .color(SPGSim.sandColors[i]))
        }
        gc.fill(hl, with: .color(Color.white.opacity(0.55)))

        // Gentle shimmer on a few grains.
        if motion > 0 && !grains.isEmpty {
            var tw = gc
            tw.blendMode = .plusLighter
            let n = grains.count
            for k in 0..<6 {
                let base: Int = Int(t * 0.4) * 7 + k * 37
                let gi = base % n
                let g = grains[gi]
                let ph: CGFloat = sin(t * 2.2 + CGFloat(k))
                let a: Double = Double(max(0, ph)) * 0.8
                let sp = Shapes.sparkle(center: CGPoint(x: g.pos.x - g.r * 0.3, y: g.pos.y - g.r * 0.4), size: 6, rotation: t * 0.3)
                tw.fill(sp, with: .color(Color.white.opacity(a)))
            }
        }

        drawRings(&gc)
        drawSparks(&gc)
    }

    private func drawGrooves(_ gc: inout GraphicsContext) {
        if grooves.isEmpty { return }
        let buckets = 5
        var wide = [Path](repeating: Path(), count: buckets)
        var tines = [Path](repeating: Path(), count: buckets)
        var lights = [Path](repeating: Path(), count: buckets)
        let offsets: [CGFloat] = [-18, -6, 6, 18]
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
                let offL = perp * (o + 2.5)
                lights[k].move(to: g.a + offL)
                lights[k].addLine(to: g.b + offL)
            }
        }
        for k in 0..<buckets {
            let a: Double = 1.0 - Double(k) / Double(buckets)
            gc.stroke(wide[k], with: .color(Color(hex: 0xDDA672).opacity(0.3 * a)),
                      style: StrokeStyle(lineWidth: 56, lineCap: .round, lineJoin: .round))
            gc.stroke(tines[k], with: .color(Color(hex: 0xB47E4A).opacity(0.5 * a)),
                      style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            gc.stroke(lights[k], with: .color(Color.white.opacity(0.45 * a)),
                      style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: Water drawing

    private func drawWater(_ gc: inout GraphicsContext, _ rect: CGRect) {
        let bg = Gradient(colors: [Color(hex: 0x0B4A9E), Color(hex: 0x0A2468), Color(hex: 0x170C4E)])
        gc.fill(Path(rect), with: .linearGradient(bg, startPoint: CGPoint(x: rect.midX, y: 0),
                                                   endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color(hex: 0x3AA8FF).opacity(0.35), Color(hex: 0x3AA8FF).opacity(0)]),
            center: CGPoint(x: rect.midX, y: -rect.height * 0.1), startRadius: 0, endRadius: rect.height * 0.95))

        // Slow caustic light patches.
        let tt: CGFloat = t * motion
        let w = rect.width
        let h = rect.height
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 34))
            l.blendMode = .plusLighter
            for i in 0..<6 {
                let fi = CGFloat(i)
                let cx: CGFloat = w * (0.12 + 0.16 * fi) + sin(tt * 0.13 + fi * 1.7) * 60
                let cy: CGFloat = h * (0.25 + 0.1 * CGFloat(i % 3)) + cos(tt * 0.11 + fi) * 50
                let er = CGRect(x: cx - 140, y: cy - 60, width: 280, height: 120)
                l.fill(Path(ellipseIn: er), with: .color(Color(hex: 0x6FE3FF).opacity(0.07)))
            }
        }

        drawMotes(&gc, color: Color(hex: 0xBFF4FF))
        drawFingerHalos(&gc, radius: 90, color: Color(hex: 0x7FE8FF))

        var lit = gc
        lit.blendMode = .plusLighter
        drawRings(&lit)

        var glow = [Path](repeating: Path(), count: 6)
        var core = [Path](repeating: Path(), count: 6)
        var white = Path()
        for d in drops {
            let tw: CGFloat = 1 + 0.25 * sin(t * 1.6 + d.phase) * motion
            let r: CGFloat = d.r * tw
            let b = clamp(d.bucket, 0, 5)
            glow[b].addPath(Shapes.circle(d.pos, r * 2.6))
            core[b].addPath(Shapes.circle(d.pos, r))
            white.addPath(Shapes.circle(d.pos, r * 0.42))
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
            lit.fill(core[k], with: .color(SPGSim.waterColors[k]))
        }
        lit.fill(white, with: .color(Color.white.opacity(0.75)))
        drawSparks(&lit)
    }

    // MARK: Slime drawing

    private func drawSlime(_ gc: inout GraphicsContext, _ rect: CGRect) {
        let bg = Gradient(colors: [Color(hex: 0x1B5C5C), Color(hex: 0x0E3040), Color(hex: 0x0A1A2E)])
        gc.fill(Path(rect), with: .radialGradient(bg, center: CGPoint(x: rect.midX, y: rect.midY * 0.9),
                                                   startRadius: 0, endRadius: max(rect.width, rect.height) * 0.75))
        drawMotes(&gc, color: Color(hex: 0xC8FFB0))

        guard slimePts.count > 2 else { return }
        let path = Shapes.smoothClosed(slimePts)
        let box = path.boundingRect

        // Soft drop shadow
        let shadowPath = path.offsetBy(dx: 0, dy: 26)
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 22))
            l.fill(shadowPath, with: .color(Color.black.opacity(0.4)))
        }
        // Glow
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 26))
            l.blendMode = .plusLighter
            l.fill(path, with: .color(Color(hex: 0x9BEA4A).opacity(0.35)))
        }
        // Body
        let bodyGrad = Gradient(colors: [Color(hex: 0xDDFF66), Color(hex: 0x98F04C), Color(hex: 0x2BD3A6), Color(hex: 0x129C9C)])
        gc.fill(path, with: .linearGradient(bodyGrad, startPoint: CGPoint(x: box.minX, y: box.minY),
                                             endPoint: CGPoint(x: box.maxX, y: box.maxY)))

        // Inner rim shade
        var inner = gc
        inner.clip(to: path)
        inner.drawLayer { l in
            l.addFilter(.blur(radius: 10))
            l.stroke(path, with: .color(Color(hex: 0x0B6E6E).opacity(0.55)), lineWidth: 26)
        }

        // Bubbles inside
        var cx: CGFloat = 0
        var cy: CGFloat = 0
        for p in slimePts { cx += p.x; cy += p.y }
        let cnt = CGFloat(slimePts.count)
        let centroid = CGPoint(x: cx / cnt, y: cy / cnt)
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
        inner.fill(bubbleShine, with: .color(Color.white.opacity(0.8)))

        // Glossy highlights
        let hlRect = CGRect(x: box.minX + box.width * 0.18, y: box.minY + box.height * 0.09,
                            width: box.width * 0.34, height: box.height * 0.16)
        inner.fill(Path(ellipseIn: hlRect), with: .linearGradient(
            Gradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0)]),
            startPoint: CGPoint(x: hlRect.midX, y: hlRect.minY), endPoint: CGPoint(x: hlRect.midX, y: hlRect.maxY)))
        let dot = CGPoint(x: box.minX + box.width * 0.6, y: box.minY + box.height * 0.14)
        inner.fill(Shapes.circle(dot, max(4, box.width * 0.025)), with: .color(Color.white.opacity(0.7)))
        let lowRect = CGRect(x: box.minX + box.width * 0.55, y: box.minY + box.height * 0.74,
                             width: box.width * 0.25, height: box.height * 0.08)
        inner.fill(Path(ellipseIn: lowRect), with: .color(Color.white.opacity(0.18)))

        gc.stroke(path, with: .color(Color.white.opacity(0.32)), lineWidth: 2)

        drawFingerHalos(&gc, radius: 46, color: Color(hex: 0xE6FF9A))
        drawRings(&gc)
        var lit = gc
        lit.blendMode = .plusLighter
        drawSparks(&lit)
    }

    // MARK: Bubbles drawing

    private func drawBubbles(_ gc: inout GraphicsContext, _ rect: CGRect) {
        let bg = Gradient(colors: [Color(hex: 0x2B1E6E), Color(hex: 0x6A3BB8), Color(hex: 0xE88BC4)])
        gc.fill(Path(rect), with: .linearGradient(bg, startPoint: CGPoint(x: rect.midX, y: 0),
                                                   endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xFFC7F0).opacity(0.35), Color(hex: 0xFFC7F0).opacity(0)]),
            center: CGPoint(x: rect.width * 0.7, y: rect.height * 0.85), startRadius: 0, endRadius: rect.width * 0.6))
        drawMotes(&gc, color: Color.white)

        let iris = Gradient(colors: [Color(hex: 0xFF8AD8), Color(hex: 0xFFE38A), Color(hex: 0x8CFFD8),
                                     Color(hex: 0x8CD8FF), Color(hex: 0xC4A4FF), Color(hex: 0xFF8AD8)])
        for b in bubbles {
            let wob: CGFloat = 0.03 * sin(t * 2 + b.phase) * motion
            let rx: CGFloat = b.r * (1 + wob)
            let ry: CGFloat = b.r * (1 - wob)
            let er = CGRect(x: b.pos.x - rx, y: b.pos.y - ry, width: rx * 2, height: ry * 2)
            let shape = Path(ellipseIn: er)
            let tint = SPGSim.bubbleTints[clamp(b.tint, 0, SPGSim.bubbleTints.count - 1)]
            var bc = gc
            bc.opacity = Double(clamp(b.appear, 0, 1))
            let fillGrad = Gradient(stops: [
                Gradient.Stop(color: Color.white.opacity(0.03), location: 0),
                Gradient.Stop(color: tint.opacity(0.08), location: 0.65),
                Gradient.Stop(color: tint.opacity(0.4), location: 1),
            ])
            bc.fill(shape, with: .radialGradient(fillGrad, center: b.pos, startRadius: 0, endRadius: b.r))
            let ang = Angle(radians: Double(t * 0.4 * motion + b.phase))
            bc.stroke(shape, with: .conicGradient(iris, center: b.pos, angle: ang), lineWidth: 2.5)
            let hl = CGRect(x: b.pos.x - b.r * 0.62, y: b.pos.y - b.r * 0.68, width: b.r * 0.55, height: b.r * 0.32)
            bc.fill(Path(ellipseIn: hl), with: .color(Color.white.opacity(0.6)))
            bc.fill(Shapes.circle(CGPoint(x: b.pos.x + b.r * 0.45, y: b.pos.y + b.r * 0.4), b.r * 0.07),
                    with: .color(Color.white.opacity(0.55)))
        }

        var lit = gc
        lit.blendMode = .plusLighter
        drawRings(&lit)
        drawSparks(&lit)
    }

    // MARK: Paint drawing

    private func drawPaint(_ gc: inout GraphicsContext, _ rect: CGRect) {
        gc.fill(Path(rect), with: .color(Palette.cream))
        gc.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xE9D9BF).opacity(0), Color(hex: 0xE9D9BF).opacity(0.6)]),
            center: CGPoint(x: rect.midX, y: rect.midY),
            startRadius: min(rect.width, rect.height) * 0.35, endRadius: max(rect.width, rect.height) * 0.75))
        var fibers = Path()
        for s in specks { fibers.addPath(Shapes.circle(s.pos, s.r)) }
        gc.fill(fibers, with: .color(Color(hex: 0xBFA67E).opacity(0.18)))

        let all = dabs
        let count = all.count
        let cap = SPGSim.paintCap
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 2.5))
            for (i, d) in all.enumerated() {
                let ageIndex: Int = i + cap - count
                let fade: CGFloat = min(1, CGFloat(ageIndex) / 40)
                let alpha: Double = Double(0.42 * fade)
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
            gc.fill(sheen, with: .color(Color.white.opacity(0.08)))
        }

        for (_, f) in fingers {
            let c = currentPaintColor(f.hue)
            gc.stroke(Shapes.circle(f.pos, 34), with: .color(c.opacity(0.45)), lineWidth: 3)
        }
        drawRings(&gc)
        drawSparks(&gc)
    }

    // MARK: Floaters drawing

    private func drawFloaters(_ gc: inout GraphicsContext, _ rect: CGRect) {
        let bg = Gradient(colors: [Color(hex: 0xB9E2FF), Color(hex: 0xE2DAFF), Color(hex: 0xFFE2EF)])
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
            l.fill(cloudsCopy, with: .color(Color.white.opacity(0.6)))
        }

        // Precompute transformed paths
        var shapes: [Path] = []
        var lifts: [CGFloat] = []
        for o in floaters {
            let held = o.heldBy != nil
            let speed = o.vel.length
            var bob: CGFloat = 0
            if !held && speed < 20 { bob = sin(t * 1.1 + o.phase) * 5 * motion }
            let s: CGFloat = held ? 1.08 : 1
            let tr = CGAffineTransform(translationX: o.pos.x, y: o.pos.y + bob).rotated(by: o.rot).scaledBy(x: s, y: s)
            shapes.append(floaterPath(kind: o.kind, r: o.r).applying(tr))
            lifts.append(held ? 28 : 12)
        }

        let shapesCopy = shapes
        let liftsCopy = lifts
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 10))
            for i in 0..<shapesCopy.count {
                let sp = shapesCopy[i].offsetBy(dx: 0, dy: liftsCopy[i])
                l.fill(sp, with: .color(Color(hex: 0x5B4A8A).opacity(0.22)))
            }
        }

        for i in 0..<floaters.count {
            let o = floaters[i]
            let p = shapes[i]
            let cols = SPGSim.floaterColors[clamp(o.colorIndex, 0, SPGSim.floaterColors.count - 1)]
            let box = p.boundingRect
            gc.fill(p, with: .linearGradient(Gradient(colors: cols),
                                             startPoint: CGPoint(x: box.minX, y: box.minY),
                                             endPoint: CGPoint(x: box.maxX, y: box.maxY)))
            if o.kind == 4 {
                gc.fill(Shapes.circle(CGPoint(x: box.midX, y: box.midY), o.r * 0.32), with: .color(Color(hex: 0xFFF3B0)))
            }
            gc.stroke(p, with: .color(Color.white.opacity(0.55)), lineWidth: 3)
            let shine = CGRect(x: box.minX + box.width * 0.22, y: box.minY + box.height * 0.18,
                               width: box.width * 0.22, height: box.height * 0.12)
            gc.fill(Path(ellipseIn: shine), with: .color(Color.white.opacity(0.55)))
        }

        drawRings(&gc)
        drawSparks(&gc)
    }
}
