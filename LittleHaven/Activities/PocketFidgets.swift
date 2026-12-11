import SwiftUI

// MARK: - Pocket Fidgets (spec 4.7)
//
// Fidgets (ctx.choice): "pops", "wheel", "bands", "balls", "patterns".

struct PocketFidgetsView: View {
    let ctx: PlayContext
    @State private var sim = FidgetSim()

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
            sim.reset(ctx.choice)
            registerTools()
            SoundEngine.shared.setActivityAmbience([.night: 0.25])
        }
        .onChange(of: ctx.choice) { _, _ in
            sim.reset(ctx.choice)
            registerTools()
        }
        .onChange(of: ctx.paused) { _, isPaused in
            if isPaused { sim.releaseAllTouches() }
        }
        .onDisappear {
            sim.releaseAllTouches()
        }
    }

    private func registerTools() {
        let s = sim
        let c = ctx
        var items: [ToolItem] = []
        items.append(ToolItem(id: "fidget.fresh", title: "Start fresh", symbol: "arrow.counterclockwise", action: {
            s.startFresh()
            c.bumpTools()
        }))
        switch ctx.choice {
        case "wheel":
            items.append(ToolItem(id: "fidget.spin", title: "Spin wheel", symbol: "arrow.clockwise.circle.fill", action: {
                s.spinWheel()
            }))
        case "bands":
            items.append(ToolItem(id: "fidget.stretch", title: "Stretch band", symbol: "alternatingcurrent", action: {
                s.pluckNextBand()
            }))
        case "balls":
            items.append(ToolItem(id: "fidget.lift", title: "Lift next ball", symbol: "arrow.up.circle.fill", action: {
                s.liftNextBall()
                c.bumpTools()
            }))
            items.append(ToolItem(id: "fidget.release", title: "Release ball", symbol: "arrow.down.circle.fill",
                                  isEnabled: { s.hasLiftedBall },
                                  action: {
                                      s.releaseLiftedBall()
                                      c.bumpTools()
                                  }))
        case "patterns":
            items.append(ToolItem(id: "fidget.surprise", title: "Change a tile", symbol: "sparkles", action: {
                s.changeRandomTile()
            }))
        default:
            items.append(ToolItem(id: "fidget.flipall", title: "Flip all domes", symbol: "circle.grid.3x3.fill", action: {
                s.flipAllDomes()
            }))
        }
        ctx.tools = items
        ctx.bumpTools()
    }
}

// MARK: - Model types

private enum FidgetMode {
    case pops, wheel, bands, balls, patterns

    static func from(_ s: String) -> FidgetMode {
        switch s {
        case "wheel": return .wheel
        case "bands": return .bands
        case "balls": return .balls
        case "patterns": return .patterns
        default: return .pops
        }
    }
}

private struct FidgetFinger {
    var last: CGPoint
    var lastTime: TimeInterval
    var dome: Int = -1
    var tile: Int = -1
    var band: Int = -1
    var ball: Int = -1
    var wheel: Bool = false
    var lastAngle: CGFloat = 0
    var grabOffset: CGPoint = .zero
    var level: Int = 0               // band stretch level last heard (for tension clicks)
}

private struct FidgetDome {
    var center: CGPoint
    var radius: CGFloat
    var row: Int
    var col: Int
    var pressed: Bool
    var anim: CGFloat
}

private struct FidgetBand {
    var a: CGPoint
    var b: CGPoint
    var disp: CGPoint = .zero
    var vel: CGPoint = .zero
    var held: Int? = nil
}

private struct FidgetBall {
    var pos: CGPoint
    var vel: CGPoint = .zero
    var r: CGFloat
    var hue: Double
    var held: Int? = nil
    var lifted: Bool = false
    var liftTarget: CGPoint = .zero
    var squash: CGFloat = 0
}

private struct FidgetTile {
    var col: Int
    var row: Int
    var pattern: Int
    var hue: Double
    var flash: CGFloat
    var rot: CGFloat
}

private struct FidgetRipple {
    var col: Int
    var row: Int
    var age: CGFloat
    var hue: Double
}

private struct FidgetSpark {
    var pos: CGPoint
    var vel: CGPoint
    var life: CGFloat
    var maxLife: CGFloat
    var hue: Double
    var size: CGFloat
}

private struct FidgetRing {
    var center: CGPoint
    var age: CGFloat
    var hue: Double
    var radius: CGFloat
}

// MARK: - Simulation

private final class FidgetSim {
    private var clock = SimClock()
    private var size: CGSize = .zero
    private var choice: String = ""
    private var mode: FidgetMode = .pops
    private var needsLayout = true
    private var motion: CGFloat = 1
    private var time: CGFloat = 0
    private var animT: CGFloat = 0
    private let throttle = Throttle()
    private let domeStreak = SoundStreak(window: 0.9)
    private var boardDone = true          // every dome the same way up (no cheer until it changes)
    private var wheelWasSpinning = false
    private var patternMatched = false
    private var fingers: [Int: FidgetFinger] = [:]
    private var sparks: [FidgetSpark] = []
    private var rings: [FidgetRing] = []

    // Pops
    private var domes: [FidgetDome] = []
    private var popRows = 6
    private var popCols = 8
    private var popCell: CGFloat = 60
    private var popBoard: CGRect = .zero
    private static let popHues: [Double] = [0.97, 0.06, 0.13, 0.33, 0.55, 0.76]

    // Wheel
    private var wheelCenter: CGPoint = .zero
    private var wheelR: CGFloat = 200
    private var wheelAngle: CGFloat = 0
    private var wheelVel: CGFloat = 0
    private var wheelHeldBy: Int? = nil
    private var wheelHeldVel: CGFloat = 0
    private var wheelSegment: Int = 0
    private var pointerKick: CGFloat = 0
    private static let wheelColors: [UInt32] = [0xFF5C7A, 0xFFC83D, 0x3EE6B5, 0x4FC3FF, 0xB07CFF, 0xFF9E7A, 0x9BEA4A, 0xE0409A]

    // Bands
    private var bands: [FidgetBand] = []
    private var bandMax: CGFloat = 100
    private var nextBand = 0
    private static let bandHues: [Double] = [0.93, 0.07, 0.42, 0.70]
    private static let bandMidis: [Int] = [76, 72, 69, 67]

    // Balls
    private var balls: [FidgetBall] = []
    private var floorY: CGFloat = 0
    private var nextLift = 0
    private var liftedOrder: [Int] = []

    // Patterns
    private var tiles: [FidgetTile] = []
    private var tileCols = 6
    private var tileRows = 4
    private var tileSize: CGFloat = 100
    private var tileBoard: CGRect = .zero
    private var ripples: [FidgetRipple] = []

    // MARK: Public API

    var hasLiftedBall: Bool { !liftedOrder.isEmpty }

    func reset(_ c: String) {
        choice = c
        mode = FidgetMode.from(c)
        fingers.removeAll()
        sparks.removeAll()
        rings.removeAll()
        domes.removeAll()
        bands.removeAll()
        balls.removeAll()
        tiles.removeAll()
        ripples.removeAll()
        wheelAngle = 0
        wheelVel = 0
        wheelHeldBy = nil
        wheelHeldVel = 0
        wheelSegment = 0
        pointerKick = 0
        nextBand = 0
        nextLift = 0
        liftedOrder.removeAll()
        boardDone = true
        wheelWasSpinning = false
        patternMatched = false
        domeStreak.reset()
        needsLayout = true
    }

    func startFresh() {
        reset(choice)
        SoundEngine.shared.play(.glass, freq: Music.freq(79), gain: 0.2, pan: 0)
        SoundEngine.shared.play(.whoosh, freq: 600, gain: 0.07, pan: 0, param: 0.5)
    }

    func releaseAllTouches() {
        fingers.removeAll()
        wheelHeldBy = nil
        wheelVel = 0
        wheelHeldVel = 0
        for i in bands.indices { bands[i].held = nil }
        for i in balls.indices {
            if balls[i].held != nil {
                balls[i].held = nil
                balls[i].vel = .zero
            }
        }
    }

    func spinWheel() {
        guard mode == .wheel else { return }
        let push: CGFloat = motion > 0 ? 10 : 5
        let dir: CGFloat = wheelVel < 0 ? -1 : 1
        wheelVel += push * dir
        wheelVel = clamp(wheelVel, -24, 24)
        SoundEngine.shared.play(.whoosh, freq: 500, gain: 0.1, pan: 0, param: 0.6)
        if rings.count < 16 {
            rings.append(FidgetRing(center: wheelCenter, age: 0, hue: 0.12, radius: wheelR * 0.2))
        }
    }

    func pluckNextBand() {
        guard mode == .bands, !bands.isEmpty else { return }
        var tries = 0
        while tries < bands.count {
            let i = nextBand % bands.count
            nextBand += 1
            tries += 1
            if bands[i].held == nil {
                bands[i].disp = CGPoint(x: 0, y: bandMax * 0.85)
                bands[i].vel = .zero
                releaseBand(i, at: bands[i].a.lerp(to: bands[i].b, 0.5))
                return
            }
        }
    }

    func liftNextBall() {
        guard mode == .balls, !balls.isEmpty else { return }
        var tries = 0
        while tries < balls.count {
            let i = nextLift % balls.count
            nextLift += 1
            tries += 1
            if balls[i].held == nil && !balls[i].lifted {
                balls[i].lifted = true
                balls[i].vel = .zero
                let w = size.width
                let tx: CGFloat = clamp(balls[i].pos.x, w * 0.2, w * 0.8)
                let ty: CGFloat = size.height * 0.3
                balls[i].liftTarget = CGPoint(x: tx, y: ty)
                liftedOrder.append(i)
                SoundEngine.shared.play(.whoosh, freq: 500, gain: 0.2, pan: panFor(balls[i].pos.x), param: 0.45)
                let t: CGFloat = clamp(1 - (balls[i].r - 30) / 40, 0, 1)
                let midi = Music.pentatonicNote(t, base: 60, octaves: 2)
                SoundEngine.shared.playLater(0.15, .kalimba, freq: Music.freq(midi), gain: 0.16, pan: panFor(balls[i].pos.x))
                return
            }
        }
    }

    func releaseLiftedBall() {
        guard let i = liftedOrder.popLast(), balls.indices.contains(i) else { return }
        balls[i].lifted = false
        balls[i].vel = .zero
        SoundEngine.shared.play(.pop, freq: Music.freq(67), gain: 0.18, pan: panFor(balls[i].pos.x))
        SoundEngine.shared.play(.whoosh, freq: 300, gain: 0.08, pan: panFor(balls[i].pos.x), param: 0.4)
    }

    func changeRandomTile() {
        guard mode == .patterns, !tiles.isEmpty else { return }
        let i = Int.random(in: 0..<tiles.count)
        advanceTile(i)
    }

    func flipAllDomes() {
        guard mode == .pops, !domes.isEmpty else { return }
        let anyOut = domes.contains { !$0.pressed }
        for i in domes.indices { domes[i].pressed = anyOut }
        boardDone = true
        // A quick ripple of clicks sweeps across the rows.
        let denom: CGFloat = CGFloat(max(popRows - 1, 1))
        for r in 0..<popRows {
            let t: CGFloat = CGFloat(popRows - 1 - r) / denom
            let m = Music.pentatonicNote(t, base: 60, octaves: 2) + (anyOut ? 12 : 0)
            SoundEngine.shared.playLater(Double(r) * 0.045, .click, freq: Music.freq(m), gain: 0.3,
                                         pan: CGFloat(r) / denom - 0.5)
        }
        let midi = anyOut ? 79 : 67
        SoundEngine.shared.playLater(Double(popRows) * 0.045, .pop, freq: Music.freq(midi), gain: 0.16, pan: 0)
        if rings.count < 16 {
            rings.append(FidgetRing(center: CGPoint(x: popBoard.midX, y: popBoard.midY), age: 0, hue: 0.9,
                                    radius: min(popBoard.width, popBoard.height) * 0.3))
        }
    }

    // MARK: Layout

    private func layout() {
        switch mode {
        case .pops: layoutPops()
        case .wheel: layoutWheel()
        case .bands: layoutBands()
        case .balls: layoutBalls()
        case .patterns: layoutTiles()
        }
    }

    private func layoutPops() {
        let w = size.width
        let h = size.height
        let margin: CGFloat = 40
        let availW: CGFloat = max(w - margin * 2, 100)
        let availH: CGFloat = max(h - margin * 2, 100)
        let rows = 6
        let guess: CGFloat = availH / CGFloat(rows)
        let cols = clamp(Int(availW / guess), 5, 10)
        let cell: CGFloat = min(availW / CGFloat(cols), availH / CGFloat(rows))
        let boardW: CGFloat = cell * CGFloat(cols)
        let boardH: CGFloat = cell * CGFloat(rows)
        popBoard = CGRect(x: (w - boardW) / 2, y: (h - boardH) / 2, width: boardW, height: boardH)
        let keep = domes.count == rows * cols
        var out: [FidgetDome] = []
        for r in 0..<rows {
            for c in 0..<cols {
                let cx: CGFloat = popBoard.minX + cell * (CGFloat(c) + 0.5)
                let cy: CGFloat = popBoard.minY + cell * (CGFloat(r) + 0.5)
                let idx = r * cols + c
                let pressed = keep ? domes[idx].pressed : false
                let anim: CGFloat = keep ? domes[idx].anim : 0
                out.append(FidgetDome(center: CGPoint(x: cx, y: cy), radius: cell * 0.4, row: r, col: c, pressed: pressed, anim: anim))
            }
        }
        domes = out
        popRows = rows
        popCols = cols
        popCell = cell
    }

    private func layoutWheel() {
        let w = size.width
        let h = size.height
        wheelCenter = CGPoint(x: w * 0.5, y: h * 0.53)
        wheelR = min(w, h) * 0.36
    }

    private func layoutBands() {
        let w = size.width
        let h = size.height
        let x0: CGFloat = w * 0.14
        let x1: CGFloat = w * 0.86
        bandMax = h * 0.13
        if bands.count != 4 {
            bands = []
            for _ in 0..<4 { bands.append(FidgetBand(a: .zero, b: .zero)) }
        }
        for i in 0..<4 {
            let y: CGFloat = h * (0.22 + 0.19 * CGFloat(i))
            bands[i].a = CGPoint(x: x0, y: y)
            bands[i].b = CGPoint(x: x1, y: y)
        }
    }

    private func layoutBalls() {
        let w = size.width
        let h = size.height
        floorY = h - 28
        let scale: CGFloat = clamp(min(w, h) / 800, 0.7, 1.3)
        if balls.count != 7 {
            let radii: [CGFloat] = [54, 40, 48, 34, 60, 44, 38]
            let hues: [Double] = [0.98, 0.08, 0.15, 0.36, 0.55, 0.72, 0.88]
            balls = []
            for i in 0..<7 {
                let r: CGFloat = radii[i] * scale
                let x: CGFloat = w * (CGFloat(i) + 0.5) / 7
                balls.append(FidgetBall(pos: CGPoint(x: x, y: floorY - r), r: r, hue: hues[i]))
            }
        } else {
            for i in balls.indices {
                let r = balls[i].r
                balls[i].pos.x = clamp(balls[i].pos.x, r, max(r, w - r))
                balls[i].pos.y = clamp(balls[i].pos.y, r, max(r, floorY - r))
            }
        }
    }

    private func layoutTiles() {
        let w = size.width
        let h = size.height
        let availW: CGFloat = max(w - 60, 100)
        let availH: CGFloat = max(h - 60, 100)
        let guess: CGFloat = min(w, h) / 5.2
        let cols = clamp(Int(availW / guess), 4, 9)
        let rows = clamp(Int(availH / guess), 3, 7)
        let t: CGFloat = min(availW / CGFloat(cols), availH / CGFloat(rows))
        let bw: CGFloat = t * CGFloat(cols)
        let bh: CGFloat = t * CGFloat(rows)
        tileBoard = CGRect(x: (w - bw) / 2, y: (h - bh) / 2, width: bw, height: bh)
        tileSize = t
        if tiles.count != rows * cols {
            tiles = []
            for r in 0..<rows {
                for c in 0..<cols {
                    let hue: Double = 0.5 + Double(c + r) * 0.035
                    tiles.append(FidgetTile(col: c, row: r, pattern: 0, hue: hue, flash: 0, rot: 0))
                }
            }
            ripples.removeAll()
        }
        tileCols = cols
        tileRows = rows
    }

    // MARK: Update

    func update(now: TimeInterval, size: CGSize, ctx: PlayContext) {
        if choice != ctx.choice { reset(ctx.choice) }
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

    private func step() {
        let dt: CGFloat = 1.0 / 60.0
        time += dt
        animT += dt * motion
        switch mode {
        case .pops: stepPops()
        case .wheel: stepWheel(dt)
        case .bands: stepBands(dt)
        case .balls: stepBalls(dt)
        case .patterns: stepTiles(dt)
        }
        var k = 0
        while k < sparks.count {
            sparks[k].life -= dt
            if sparks[k].life <= 0 {
                sparks.remove(at: k)
                continue
            }
            sparks[k].pos.x += sparks[k].vel.x * dt
            sparks[k].pos.y += sparks[k].vel.y * dt
            sparks[k].vel = sparks[k].vel * 0.94
            k += 1
        }
        var r = 0
        while r < rings.count {
            rings[r].age += dt * 1.8
            if rings[r].age >= 1 {
                rings.remove(at: r)
                continue
            }
            r += 1
        }
    }

    private func stepPops() {
        for i in domes.indices {
            let target: CGFloat = domes[i].pressed ? 1 : 0
            domes[i].anim += (target - domes[i].anim) * 0.3
        }
    }

    private func stepWheel(_ dt: CGFloat) {
        if wheelHeldBy == nil {
            wheelAngle += wheelVel * dt
            let damp: CGFloat = motion > 0 ? 0.988 : 0.9
            wheelVel *= damp
            if abs(wheelVel) < 0.03 { wheelVel = 0 }
            if abs(wheelVel) > 2.5 { wheelWasSpinning = true }
            if wheelVel == 0 && wheelWasSpinning {
                wheelWasSpinning = false
                wheelSettled()
            }
        }
        checkWheelTick()
        pointerKick *= 0.86
    }

    /// The wheel comes to rest: the winning segment sings its note.
    private func wheelSettled() {
        let seg: CGFloat = .pi * 2 / 8
        let s = Int((wheelAngle / seg).rounded(.down))
        let idx = ((s % 8) + 8) % 8
        let midi = Music.pentatonicNote(CGFloat(idx) / 7, base: 72, octaves: 1)
        let pan = panFor(wheelCenter.x)
        SoundEngine.shared.play(.kalimba, freq: Music.freq(midi), gain: 0.3, pan: pan)
        SoundEngine.shared.playLater(0.1, .shimmer, freq: Music.freq(midi + 12), gain: 0.08, pan: -pan)
        if rings.count < 16 {
            rings.append(FidgetRing(center: wheelCenter, age: 0, hue: 0.12, radius: wheelR * 0.25))
        }
    }

    private func checkWheelTick() {
        let seg: CGFloat = .pi * 2 / 8
        let s = Int((wheelAngle / seg).rounded(.down))
        if s != wheelSegment {
            let forward = s > wheelSegment
            wheelSegment = s
            pointerKick = forward ? -1 : 1
            // Ticks follow the wheel's speed: slow clacks are soft and woody, fast spins are lighter and brighter.
            let sp: CGFloat = abs(wheelHeldBy != nil ? wheelHeldVel : wheelVel)
            let fast: CGFloat = clamp(sp / 14, 0, 1)
            if throttle.allow("wheel.tick", gap: 0.04) {
                let idx = ((s % 8) + 8) % 8
                let midi = Music.pentatonicNote(CGFloat(idx) / 7, base: 72, octaves: 1)
                let gain = Float(0.2 + 0.2 * fast)
                SoundEngine.shared.play(.tick, freq: Music.freq(midi), gain: gain, pan: 0)
                if fast < 0.3 {
                    SoundEngine.shared.play(.tok, freq: Music.freq(midi - 12), gain: 0.12, pan: 0)
                }
            }
            if fast > 0.5 && throttle.allow("wheel.whirr", gap: 0.5) {
                SoundEngine.shared.play(.whoosh, freq: Float(300 + 400 * fast), gain: Float(0.03 + 0.05 * fast),
                                        pan: 0, param: 0.6)
            }
        }
    }

    private func stepBands(_ dt: CGFloat) {
        let k: CGFloat = 280
        let damping: CGFloat = motion > 0 ? 3.2 : 33.5
        for i in bands.indices {
            if bands[i].held != nil {
                bands[i].vel = .zero
                continue
            }
            let ax: CGFloat = -k * bands[i].disp.x - damping * bands[i].vel.x
            let ay: CGFloat = -k * bands[i].disp.y - damping * bands[i].vel.y
            bands[i].vel.x += ax * dt
            bands[i].vel.y += ay * dt
            bands[i].disp.x += bands[i].vel.x * dt
            bands[i].disp.y += bands[i].vel.y * dt
            let dSum: CGFloat = abs(bands[i].disp.x) + abs(bands[i].disp.y)
            let vSum: CGFloat = abs(bands[i].vel.x) + abs(bands[i].vel.y)
            if dSum < 0.05 && vSum < 0.5 {
                bands[i].disp = .zero
                bands[i].vel = .zero
            }
        }
    }

    private func stepBalls(_ dt: CGFloat) {
        let w = size.width
        let gravity: CGFloat = 1500
        for i in balls.indices {
            balls[i].squash *= 0.85
            if balls[i].held != nil { continue }
            let r = balls[i].r
            if balls[i].lifted {
                balls[i].pos = balls[i].pos.lerp(to: balls[i].liftTarget, 0.12)
                balls[i].vel = .zero
                continue
            }
            if motion == 0 {
                balls[i].vel = .zero
                continue
            }
            balls[i].vel.y += gravity * dt
            balls[i].vel.x *= 0.999
            balls[i].pos.x += balls[i].vel.x * dt
            balls[i].pos.y += balls[i].vel.y * dt
            if balls[i].pos.x - r < 0 {
                balls[i].pos.x = r
                if balls[i].vel.x < 0 {
                    let sp: CGFloat = -balls[i].vel.x
                    if sp > 90 { thump(i, speed: sp) }
                    balls[i].vel.x = sp * 0.8
                }
            }
            if balls[i].pos.x + r > w {
                balls[i].pos.x = w - r
                if balls[i].vel.x > 0 {
                    let sp: CGFloat = balls[i].vel.x
                    if sp > 90 { thump(i, speed: sp) }
                    balls[i].vel.x = -sp * 0.8
                }
            }
            if balls[i].pos.y - r < 0 {
                balls[i].pos.y = r
                if balls[i].vel.y < 0 { balls[i].vel.y = -balls[i].vel.y * 0.8 }
            }
            if balls[i].pos.y + r > floorY {
                balls[i].pos.y = floorY - r
                if balls[i].vel.y > 0 {
                    let sp: CGFloat = balls[i].vel.y
                    if sp > 90 { thump(i, speed: sp) }
                    balls[i].vel.y = -sp * 0.72
                    if abs(balls[i].vel.y) < 45 { balls[i].vel.y = 0 }
                    balls[i].vel.x *= 0.96
                }
                if abs(balls[i].vel.x) < 2 { balls[i].vel.x = 0 }
            }
        }
        collideBalls()
    }

    private func collideBalls() {
        let n = balls.count
        guard n > 1 else { return }
        for i in 0..<(n - 1) {
            for j in (i + 1)..<n {
                var a = balls[i]
                var b = balls[j]
                let d = b.pos - a.pos
                let dist = d.length
                let minD: CGFloat = a.r + b.r
                if dist >= minD || dist < 0.001 { continue }
                let aFixed = a.held != nil || a.lifted
                let bFixed = b.held != nil || b.lifted
                if aFixed && bFixed { continue }
                let nrm = d * (1 / dist)
                let overlap: CGFloat = minD - dist
                if aFixed {
                    b.pos += nrm * overlap
                } else if bFixed {
                    a.pos -= nrm * overlap
                } else {
                    a.pos -= nrm * (overlap * 0.5)
                    b.pos += nrm * (overlap * 0.5)
                }
                if motion > 0 {
                    let rv = b.vel - a.vel
                    let vn: CGFloat = rv.x * nrm.x + rv.y * nrm.y
                    if vn < 0 {
                        let e: CGFloat = 0.85
                        if aFixed {
                            b.vel -= nrm * ((1 + e) * vn)
                        } else if bFixed {
                            a.vel += nrm * ((1 + e) * vn)
                        } else {
                            let ma: CGFloat = a.r * a.r
                            let mb: CGFloat = b.r * b.r
                            let jImp: CGFloat = -(1 + e) * vn / (1 / ma + 1 / mb)
                            a.vel -= nrm * (jImp / ma)
                            b.vel += nrm * (jImp / mb)
                        }
                        balls[i] = a
                        balls[j] = b
                        if -vn > 80 {
                            thump(i, speed: -vn)
                        }
                        continue
                    }
                }
                balls[i] = a
                balls[j] = b
            }
        }
        // Keep everything inside the room after pushes
        let w = size.width
        for i in balls.indices {
            let r = balls[i].r
            balls[i].pos.x = clamp(balls[i].pos.x, r, max(r, w - r))
            balls[i].pos.y = clamp(balls[i].pos.y, r, max(r, floorY - r))
        }
    }

    private func thump(_ i: Int, speed: CGFloat) {
        guard balls.indices.contains(i) else { return }
        balls[i].squash = max(balls[i].squash, min(1, speed / 900))
        guard throttle.allow("ball.\(i)", gap: 0.09), throttle.allow("ball.any", gap: 0.03) else { return }
        let r = balls[i].r
        let t: CGFloat = clamp(1 - (r - 30) / 40, 0, 1)
        let midi = Music.pentatonicNote(t, base: 48, octaves: 2)
        let gain = Float(clamp(speed / 1400, 0.08, 0.7))
        let pan = panFor(balls[i].pos.x)
        SoundEngine.shared.play(.thump, freq: Music.freq(midi), gain: gain, pan: pan)
        // Harder bounces add a soft rubbery "tok" an octave up, so the size and pitch read on small speakers.
        if speed > 700 {
            SoundEngine.shared.play(.tok, freq: Music.freq(midi + 12), gain: gain * 0.25, pan: pan)
        }
    }

    private func stepTiles(_ dt: CGFloat) {
        for i in tiles.indices {
            tiles[i].flash *= 0.9
        }
        var k = 0
        while k < ripples.count {
            ripples[k].age += dt
            if ripples[k].age > 1.6 {
                ripples.remove(at: k)
                continue
            }
            k += 1
        }
    }

    // MARK: Touch

    func touch(_ e: TouchEvent, ctx: PlayContext) {
        switch e.phase {
        case .began:
            if fingers[e.id] == nil && fingers.count >= 5 { return }
            var f = FidgetFinger(last: e.point, lastTime: e.time)
            switch mode {
            case .pops: popsBegan(e, &f)
            case .wheel: wheelBegan(e, &f)
            case .bands: bandsBegan(e, &f)
            case .balls: ballsBegan(e, &f)
            case .patterns: tilesBegan(e, &f)
            }
            fingers[e.id] = f
        case .moved:
            guard var f = fingers[e.id] else { return }
            switch mode {
            case .pops: popsMoved(e, &f)
            case .wheel: wheelMoved(e, &f)
            case .bands: bandsMoved(e, &f)
            case .balls: ballsMoved(e, &f)
            case .patterns: tilesMoved(e, &f)
            }
            f.last = e.point
            f.lastTime = e.time
            fingers[e.id] = f
        case .ended:
            guard let f = fingers[e.id] else { return }
            switch mode {
            case .wheel: wheelEnded(e, f)
            case .bands: bandsEnded(e, f)
            case .balls: ballsEnded(e, f)
            default: break
            }
            fingers.removeValue(forKey: e.id)
        }
    }

    private func panFor(_ x: CGFloat) -> CGFloat {
        let w: CGFloat = max(size.width, 1)
        return clamp(x / w * 2 - 1, -1, 1)
    }

    // Pops

    private func domeAt(_ p: CGPoint) -> Int {
        guard popCell > 0, popBoard.contains(p) else { return -1 }
        let c = Int((p.x - popBoard.minX) / popCell)
        let r = Int((p.y - popBoard.minY) / popCell)
        guard c >= 0, c < popCols, r >= 0, r < popRows else { return -1 }
        let idx = r * popCols + c
        guard domes.indices.contains(idx) else { return -1 }
        if p.distance(to: domes[idx].center) <= domes[idx].radius * 1.15 { return idx }
        return -1
    }

    private func popsBegan(_ e: TouchEvent, _ f: inout FidgetFinger) {
        let i = domeAt(e.point)
        f.dome = i
        if i >= 0 { toggleDome(i) }
    }

    private func popsMoved(_ e: TouchEvent, _ f: inout FidgetFinger) {
        let from = f.last
        let to = e.point
        let dist = from.distance(to: to)
        let steps = max(1, min(40, Int(dist / max(popCell * 0.3, 4))))
        for s in 1...steps {
            let p = from.lerp(to: to, CGFloat(s) / CGFloat(steps))
            let i = domeAt(p)
            if i != f.dome {
                if i >= 0 { toggleDome(i) }
                f.dome = i
            }
        }
    }

    private func toggleDome(_ i: Int) {
        domes[i].pressed.toggle()
        let d = domes[i]
        let denom: CGFloat = CGFloat(max(popRows - 1, 1))
        let t: CGFloat = CGFloat(popRows - 1 - d.row) / denom
        let baseMidi = Music.pentatonicNote(t, base: 60, octaves: 2)
        let pan = panFor(d.center.x)
        if throttle.allow("dome", gap: 0.025) {
            if d.pressed {
                // Pushing a dome in: a bright click with a little pop of air.
                SoundEngine.shared.play(.click, freq: Music.freq(baseMidi + 12), gain: 0.5, pan: pan)
                SoundEngine.shared.play(.pop, freq: Music.freq(baseMidi + 12), gain: 0.12, pan: pan)
            } else {
                // Popping it back out: a softer, rounder, woody click.
                SoundEngine.shared.play(.click, freq: Music.freq(baseMidi), gain: 0.36, pan: pan)
                SoundEngine.shared.play(.tok, freq: Music.freq(baseMidi), gain: 0.16, pan: pan)
            }
            Haptics.tap()
            // Swiping through many domes climbs a quiet sparkle up the scale.
            let st = domeStreak.hit()
            if st >= 2 && throttle.allow("dome.combo", gap: 0.09) {
                SoundEngine.shared.comboNote(st - 2, base: 84, span: 10, kind: .sparkle, gain: 0.06, pan: pan)
            }
        }
        // Finishing the board (every dome the same way) gets a small cheer.
        if let first = domes.first {
            let allSame: Bool = domes.allSatisfy { $0.pressed == first.pressed }
            if allSame && !boardDone {
                SoundEngine.shared.celebrate(base: 72, pan: 0)
                if rings.count < 16 {
                    rings.append(FidgetRing(center: CGPoint(x: popBoard.midX, y: popBoard.midY), age: 0, hue: 0.15,
                                            radius: min(popBoard.width, popBoard.height) * 0.35))
                }
            }
            boardDone = allSame
        }
        let hue = FidgetSim.popHues[d.row % FidgetSim.popHues.count]
        if rings.count < 16 {
            rings.append(FidgetRing(center: d.center, age: 0, hue: hue, radius: d.radius * 0.8))
        }
        burst(at: d.center, hue: hue, count: d.pressed ? 5 : 3, speed: 120)
    }

    // Wheel

    private func wheelBegan(_ e: TouchEvent, _ f: inout FidgetFinger) {
        guard wheelHeldBy == nil else { return }
        let d = e.point - wheelCenter
        guard d.length <= wheelR * 1.15 else { return }
        wheelHeldBy = e.id
        f.wheel = true
        f.lastAngle = atan2(d.y, d.x)
        if abs(wheelVel) > 2 {
            // Catching a spinning wheel: a soft wooden stop.
            SoundEngine.shared.play(.tok, freq: Music.freq(60), gain: 0.2, pan: panFor(e.point.x))
        } else if throttle.allow("wheel.grab", gap: 0.1) {
            SoundEngine.shared.play(.tok, freq: Music.freq(67), gain: 0.12, pan: panFor(e.point.x))
        }
        wheelVel = 0
        wheelHeldVel = 0
        wheelWasSpinning = false
    }

    private func wheelMoved(_ e: TouchEvent, _ f: inout FidgetFinger) {
        guard f.wheel, wheelHeldBy == e.id else { return }
        let d = e.point - wheelCenter
        guard d.length > 8 else { return }
        let a: CGFloat = atan2(d.y, d.x)
        var delta: CGFloat = a - f.lastAngle
        while delta > .pi { delta -= .pi * 2 }
        while delta < -.pi { delta += .pi * 2 }
        wheelAngle += delta
        let dt: CGFloat = CGFloat(max(e.time - f.lastTime, 1.0 / 240.0))
        let inst: CGFloat = delta / dt
        wheelHeldVel = wheelHeldVel * 0.5 + inst * 0.5
        f.lastAngle = a
        checkWheelTick()
    }

    private func wheelEnded(_ e: TouchEvent, _ f: FidgetFinger) {
        guard f.wheel, wheelHeldBy == e.id else { return }
        wheelHeldBy = nil
        let still = e.time - f.lastTime > 0.12
        wheelVel = still ? 0 : clamp(wheelHeldVel, -24, 24)
        wheelHeldVel = 0
        if abs(wheelVel) > 6 {
            let fast: CGFloat = clamp(abs(wheelVel) / 24, 0, 1)
            SoundEngine.shared.play(.whoosh, freq: Float(400 + 400 * fast), gain: Float(0.06 + 0.06 * fast), pan: 0, param: 0.6)
        }
    }

    // Bands

    private func bandPoint(_ i: Int, _ t: CGFloat) -> CGPoint {
        let bd = bands[i]
        let mid = bd.a.lerp(to: bd.b, 0.5)
        let ctrl = CGPoint(x: mid.x + bd.disp.x * 2, y: mid.y + bd.disp.y * 2)
        let u: CGFloat = 1 - t
        let x: CGFloat = u * u * bd.a.x + 2 * u * t * ctrl.x + t * t * bd.b.x
        let y: CGFloat = u * u * bd.a.y + 2 * u * t * ctrl.y + t * t * bd.b.y
        return CGPoint(x: x, y: y)
    }

    private func clampDisp(_ i: Int, _ raw: CGPoint) -> CGPoint {
        let bd = bands[i]
        let span: CGFloat = (bd.b.x - bd.a.x) * 0.3
        var d = CGPoint(x: clamp(raw.x, -span, span), y: raw.y)
        let l = d.length
        if l > bandMax { d = d * (bandMax / l) }
        return d
    }

    private func bandsBegan(_ e: TouchEvent, _ f: inout FidgetFinger) {
        var best = -1
        var bestD: CGFloat = 46
        for i in bands.indices where bands[i].held == nil {
            for s in 0...16 {
                let p = bandPoint(i, CGFloat(s) / 16)
                let d = p.distance(to: e.point)
                if d < bestD {
                    bestD = d
                    best = i
                }
            }
        }
        guard best >= 0 else { return }
        bands[best].held = e.id
        bands[best].vel = .zero
        f.band = best
        let mid = bands[best].a.lerp(to: bands[best].b, 0.5)
        bands[best].disp = clampDisp(best, e.point - mid)
        if throttle.allow("band.grab", gap: 0.05) {
            SoundEngine.shared.play(.click, freq: Music.freq(FidgetSim.bandMidis[best] - 12), gain: 0.18, pan: panFor(e.point.x))
        }
    }

    private func bandsMoved(_ e: TouchEvent, _ f: inout FidgetFinger) {
        let i = f.band
        guard bands.indices.contains(i), bands[i].held == e.id else { return }
        let mid = bands[i].a.lerp(to: bands[i].b, 0.5)
        bands[i].disp = clampDisp(i, e.point - mid)
        // Stretching further: tiny tension clicks climb the scale.
        let stretch: CGFloat = min(bands[i].disp.length / max(bandMax, 1), 1)
        let lvl: Int = Int(stretch * 4)
        if lvl > f.level && throttle.allow("band.creak", gap: 0.06) {
            let m = Music.pentatonicShift(FidgetSim.bandMidis[i] - 12, by: lvl)
            SoundEngine.shared.play(.click, freq: Music.freq(m), gain: 0.07 + 0.02 * Float(lvl), pan: panFor(e.point.x))
        }
        f.level = lvl
    }

    private func bandsEnded(_ e: TouchEvent, _ f: FidgetFinger) {
        let i = f.band
        guard bands.indices.contains(i), bands[i].held == e.id else { return }
        bands[i].held = nil
        releaseBand(i, at: e.point)
    }

    private func releaseBand(_ i: Int, at p: CGPoint) {
        let stretch: CGFloat = min(bands[i].disp.length / max(bandMax, 1), 1)
        guard stretch > 0.06 else { return }
        let gain = Float(0.2 + 0.5 * stretch)
        // More stretch = a higher note (still in key) and a bigger bend.
        let midi = Music.pentatonicShift(FidgetSim.bandMidis[i], by: Int(stretch * 2.99))
        let pan = panFor(p.x)
        SoundEngine.shared.play(.twang, freq: Music.freq(midi), gain: gain, pan: pan, param: Float(stretch))
        if stretch > 0.6 {
            SoundEngine.shared.play(.thump, freq: Music.freq(midi - 24), gain: Float(0.1 + 0.15 * stretch), pan: pan)
            SoundEngine.shared.playLater(0.05, .sparkle, freq: Music.freq(midi + 12), gain: 0.06, pan: -pan)
        }
        let hue = FidgetSim.bandHues[i]
        let mid = bands[i].a.lerp(to: bands[i].b, 0.5)
        let peak = CGPoint(x: mid.x + bands[i].disp.x, y: mid.y + bands[i].disp.y)
        burst(at: peak, hue: hue, count: Int(4 + 8 * stretch), speed: 160)
        if rings.count < 16 {
            rings.append(FidgetRing(center: peak, age: 0, hue: hue, radius: 18))
        }
    }

    // Balls

    private func ballsBegan(_ e: TouchEvent, _ f: inout FidgetFinger) {
        var i = balls.count - 1
        while i >= 0 {
            let b = balls[i]
            if b.held == nil && e.point.distance(to: b.pos) <= b.r * 1.2 {
                if b.lifted {
                    balls[i].lifted = false
                    liftedOrder.removeAll { $0 == i }
                }
                balls[i].held = e.id
                balls[i].vel = .zero
                f.ball = i
                f.grabOffset = b.pos - e.point
                if throttle.allow("ball.grab", gap: 0.05) {
                    SoundEngine.shared.play(.pop, freq: Music.freq(72), gain: 0.16, pan: panFor(b.pos.x))
                    // A soft squeeze, deeper for bigger balls.
                    let t: CGFloat = clamp(1 - (b.r - 30) / 40, 0, 1)
                    let midi = Music.pentatonicNote(t, base: 48, octaves: 2)
                    SoundEngine.shared.play(.squish, freq: Music.freq(midi + 12), gain: 0.1, pan: panFor(b.pos.x), param: 0.16)
                }
                Haptics.tap()
                if rings.count < 16 {
                    rings.append(FidgetRing(center: b.pos, age: 0, hue: b.hue, radius: b.r))
                }
                return
            }
            i -= 1
        }
    }

    private func ballsMoved(_ e: TouchEvent, _ f: inout FidgetFinger) {
        let i = f.ball
        guard balls.indices.contains(i), balls[i].held == e.id else { return }
        let r = balls[i].r
        let raw = e.point + f.grabOffset
        let w = size.width
        let target = CGPoint(x: clamp(raw.x, r, max(r, w - r)), y: clamp(raw.y, r, max(r, floorY - r)))
        let dt: CGFloat = CGFloat(max(e.time - f.lastTime, 1.0 / 240.0))
        let inst = (target - balls[i].pos) * (1 / dt)
        balls[i].vel = balls[i].vel * 0.6 + inst * 0.4
        balls[i].pos = target
    }

    private func ballsEnded(_ e: TouchEvent, _ f: FidgetFinger) {
        let i = f.ball
        guard balls.indices.contains(i), balls[i].held == e.id else { return }
        balls[i].held = nil
        let still = e.time - f.lastTime > 0.1
        if motion > 0 && !still {
            var v = balls[i].vel
            let l = v.length
            if l > 2600 { v = v * (2600 / l) }
            balls[i].vel = v
            if l > 700 {
                let fast: CGFloat = clamp(l / 2600, 0, 1)
                SoundEngine.shared.play(.whoosh, freq: Float(350 + 450 * fast), gain: Float(0.05 + 0.07 * fast),
                                        pan: panFor(balls[i].pos.x), param: 0.45)
            }
        } else {
            balls[i].vel = .zero
        }
    }

    // Patterns

    private func tileAt(_ p: CGPoint) -> Int {
        guard tileSize > 0, tileBoard.contains(p) else { return -1 }
        let c = Int((p.x - tileBoard.minX) / tileSize)
        let r = Int((p.y - tileBoard.minY) / tileSize)
        guard c >= 0, c < tileCols, r >= 0, r < tileRows else { return -1 }
        let idx = r * tileCols + c
        return tiles.indices.contains(idx) ? idx : -1
    }

    private func tilesBegan(_ e: TouchEvent, _ f: inout FidgetFinger) {
        let i = tileAt(e.point)
        f.tile = i
        if i >= 0 { advanceTile(i) }
    }

    private func tilesMoved(_ e: TouchEvent, _ f: inout FidgetFinger) {
        let from = f.last
        let to = e.point
        let dist = from.distance(to: to)
        let steps = max(1, min(40, Int(dist / max(tileSize * 0.3, 4))))
        for s in 1...steps {
            let p = from.lerp(to: to, CGFloat(s) / CGFloat(steps))
            let i = tileAt(p)
            if i != f.tile {
                if i >= 0 { advanceTile(i) }
                f.tile = i
            }
        }
    }

    private func advanceTile(_ i: Int) {
        guard tiles.indices.contains(i) else { return }
        tiles[i].pattern = tiles[i].pattern % 5 + 1
        var h = tiles[i].hue + 0.17
        h = h - h.rounded(.down)
        tiles[i].hue = h
        tiles[i].flash = 1
        tiles[i].rot = CGFloat.random(in: 0...(CGFloat.pi * 2))
        if ripples.count >= 10 { ripples.removeFirst() }
        ripples.append(FidgetRipple(col: tiles[i].col, row: tiles[i].row, age: 0, hue: h))
        let center = tileCenter(i)
        if throttle.allow("tile", gap: 0.04) {
            let denom: CGFloat = CGFloat(max(tileCols - 1, 1))
            let colMidi = Music.pentatonicNote(CGFloat(tiles[i].col) / denom, base: 60, octaves: 2)
            // Higher rows sit a step higher; each pattern has its own little instrument.
            let midi = Music.pentatonicShift(colMidi, by: max(tileRows - 1 - tiles[i].row, 0))
            let kinds: [VoiceKind] = [.marimba, .kalimba, .glass, .harp, .tok]
            let gains: [Float] = [0.5, 0.4, 0.24, 0.4, 0.34]
            let k = ((tiles[i].pattern - 1) % kinds.count + kinds.count) % kinds.count
            SoundEngine.shared.play(kinds[k], freq: Music.freq(midi), gain: gains[k], pan: panFor(center.x))
        }
        // Every tile showing the same pattern: a small cheer.
        if let first = tiles.first {
            let allSame: Bool = first.pattern != 0 && tiles.allSatisfy { $0.pattern == first.pattern }
            if allSame && !patternMatched {
                SoundEngine.shared.celebrate(base: 72, pan: 0)
            }
            patternMatched = allSame
        }
        burst(at: center, hue: h, count: 4, speed: 110)
    }

    private func tileCenter(_ i: Int) -> CGPoint {
        let t = tiles[i]
        let x: CGFloat = tileBoard.minX + tileSize * (CGFloat(t.col) + 0.5)
        let y: CGFloat = tileBoard.minY + tileSize * (CGFloat(t.row) + 0.5)
        return CGPoint(x: x, y: y)
    }

    // Juice

    private func burst(at p: CGPoint, hue: Double, count: Int, speed: CGFloat) {
        for _ in 0..<count {
            if sparks.count >= 180 { return }
            let a: CGFloat = rand(0, .pi * 2)
            let sp: CGFloat = rand(speed * 0.4, speed)
            let v = CGPoint(x: cos(a) * sp, y: sin(a) * sp)
            sparks.append(FidgetSpark(pos: p, vel: v, life: 0.7, maxLife: 0.7,
                                      hue: hue + Double(rand(-0.05, 0.05)), size: rand(3, 6)))
        }
    }

    // MARK: Helpers

    private static func hash(_ i: Int, _ salt: Int) -> CGFloat {
        let x: Double = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return CGFloat(x - x.rounded(.down))
    }

    private static func wrap(_ v: CGFloat, _ m: CGFloat) -> CGFloat {
        guard m > 0 else { return 0 }
        let r = v.truncatingRemainder(dividingBy: m)
        return r < 0 ? r + m : r
    }

    // MARK: Drawing

    func draw(_ gc: inout GraphicsContext, size: CGSize) {
        guard size.width > 1, size.height > 1, self.size.width > 1 else { return }
        drawBackground(&gc)
        switch mode {
        case .pops: drawPops(&gc)
        case .wheel: drawWheel(&gc)
        case .bands: drawBands(&gc)
        case .balls: drawBalls(&gc)
        case .patterns: drawTiles(&gc)
        }
        drawJuice(&gc)
    }

    private func bgColors() -> [Color] {
        switch mode {
        case .pops: return [Color(hex: 0x2A0E4A), Color(hex: 0x5B1A6E), Color(hex: 0x8E2A6E)]
        case .wheel: return [Color(hex: 0x0B2A4A), Color(hex: 0x0F4C6B), Color(hex: 0x167A7A)]
        case .bands: return [Color(hex: 0x1E0B45), Color(hex: 0x40177A), Color(hex: 0x6A1F8A)]
        case .balls: return [Color(hex: 0x2B0F33), Color(hex: 0x5A1840), Color(hex: 0x8A2A3A)]
        case .patterns: return [Color(hex: 0x0B1E4A), Color(hex: 0x1A3A8A), Color(hex: 0x2E5BD0)]
        }
    }

    private func drawBackground(_ gc: inout GraphicsContext) {
        let w = size.width
        let h = size.height
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        gc.fill(Path(rect), with: .linearGradient(Gradient(colors: bgColors()),
                                                  startPoint: CGPoint(x: 0, y: 0),
                                                  endPoint: CGPoint(x: w, y: h)))
        let spot = CGPoint(x: w * 0.3, y: h * 0.2)
        gc.fill(Path(rect), with: .radialGradient(Gradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0)]),
                                                  center: spot, startRadius: 0, endRadius: max(w, h) * 0.6))
        var motes = gc
        motes.blendMode = .plusLighter
        for i in 0..<16 {
            let bx: CGFloat = FidgetSim.hash(i, 1) * w
            let x: CGFloat = bx + sin(animT * 0.3 + CGFloat(i)) * 36
            let speed: CGFloat = 6 + FidgetSim.hash(i, 2) * 8
            let y: CGFloat = FidgetSim.wrap(FidgetSim.hash(i, 3) * h - animT * speed, h)
            let r: CGFloat = 1.5 + FidgetSim.hash(i, 4) * 2.5
            let tw: CGFloat = 0.5 + 0.5 * sin(animT * 1.2 + CGFloat(i) * 1.7)
            let op: Double = Double(0.1 + 0.22 * tw)
            motes.fill(Shapes.circle(CGPoint(x: x, y: y), r), with: .color(Color.white.opacity(op)))
        }
    }

    private func drawJuice(_ gc: inout GraphicsContext) {
        for r in rings {
            let rad: CGFloat = r.radius + r.age * 50
            let op: Double = Double((1 - r.age) * 0.75)
            let lw: CGFloat = 1.5 + (1 - r.age) * 4
            gc.stroke(Shapes.circle(r.center, rad), with: .color(Color.hue(r.hue, s: 0.4, b: 1, opacity: op)), lineWidth: lw)
        }
        guard !sparks.isEmpty else { return }
        var glow = gc
        glow.blendMode = .plusLighter
        let parts = sparks
        glow.drawLayer { l in
            l.addFilter(.blur(radius: 6))
            for p in parts {
                let a: CGFloat = p.life / max(p.maxLife, 0.01)
                l.fill(Shapes.circle(p.pos, p.size * 2), with: .color(Color.hue(p.hue, s: 0.7, b: 1, opacity: Double(a * 0.8))))
            }
        }
        for p in parts {
            let a: CGFloat = p.life / max(p.maxLife, 0.01)
            let sp = Shapes.sparkle(center: p.pos, size: p.size * 1.4, rotation: p.size)
            glow.fill(sp, with: .color(Color.white.opacity(Double(a))))
        }
    }

    // Pops

    private func drawPops(_ gc: inout GraphicsContext) {
        guard !domes.isEmpty else { return }
        let pad: CGFloat = popCell * 0.18
        let board = popBoard.insetBy(dx: -pad, dy: -pad)
        let boardPath = Path(roundedRect: board, cornerRadius: popCell * 0.45)
        var shadow = gc
        shadow.drawLayer { l in
            l.addFilter(.blur(radius: 22))
            l.fill(boardPath.applying(CGAffineTransform(translationX: 0, y: 14)), with: .color(Color.black.opacity(0.45)))
        }
        var tray = gc
        tray.clip(to: boardPath)
        for r in 0..<popRows {
            let hue = FidgetSim.popHues[r % FidgetSim.popHues.count]
            var y0: CGFloat = popBoard.minY + popCell * CGFloat(r)
            var hgt: CGFloat = popCell
            if r == 0 { y0 -= pad; hgt += pad }
            if r == popRows - 1 { hgt += pad }
            let band = CGRect(x: board.minX, y: y0, width: board.width, height: hgt)
            tray.fill(Path(band), with: .color(Color.hue(hue, s: 0.62, b: 0.98)))
        }
        tray.fill(boardPath, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0), Color.black.opacity(0.12)]),
                                                   startPoint: CGPoint(x: board.minX, y: board.minY),
                                                   endPoint: CGPoint(x: board.maxX, y: board.maxY)))
        gc.stroke(boardPath, with: .color(Color.white.opacity(0.45)), lineWidth: 2)
        for d in domes {
            drawDome(&gc, d)
        }
    }

    private func drawDome(_ gc: inout GraphicsContext, _ d: FidgetDome) {
        let c = d.center
        let r = d.radius
        let hue = FidgetSim.popHues[d.row % FidgetSim.popHues.count]
        let a: CGFloat = clamp(d.anim, 0, 1)
        // Socket
        gc.fill(Shapes.circle(c, r * 1.08), with: .color(Color.hue(hue, s: 0.75, b: 0.62)))
        // Popped-out dome: lit from top-left
        if a < 0.99 {
            var g = gc
            g.opacity = Double(1 - a)
            let shadowC = CGPoint(x: c.x + r * 0.08, y: c.y + r * 0.12)
            g.fill(Shapes.circle(shadowC, r), with: .color(Color.black.opacity(0.22)))
            let light = CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4)
            let grad = Gradient(colors: [Color.hue(hue, s: 0.3, b: 1), Color.hue(hue, s: 0.8, b: 0.98), Color.hue(hue, s: 0.92, b: 0.68)])
            g.fill(Shapes.circle(c, r), with: .radialGradient(grad, center: light, startRadius: 0, endRadius: r * 1.6))
            let hl = CGRect(x: c.x - r * 0.55, y: c.y - r * 0.62, width: r * 0.55, height: r * 0.34)
            g.fill(Path(ellipseIn: hl), with: .color(Color.white.opacity(0.6)))
        }
        // Pressed-in dome: inverted shading
        if a > 0.01 {
            var g = gc
            g.opacity = Double(a)
            let ri: CGFloat = r * 0.92
            let light = CGPoint(x: c.x + r * 0.3, y: c.y + r * 0.35)
            let grad = Gradient(colors: [Color.hue(hue, s: 0.45, b: 0.98), Color.hue(hue, s: 0.85, b: 0.78), Color.hue(hue, s: 0.95, b: 0.5)])
            g.fill(Shapes.circle(c, ri), with: .radialGradient(grad, center: light, startRadius: 0, endRadius: ri * 1.7))
            var crescent = Path()
            crescent.addArc(center: c, radius: ri * 0.86, startAngle: .degrees(180), endAngle: .degrees(290), clockwise: false)
            g.stroke(crescent, with: .color(Color.black.opacity(0.28)), style: StrokeStyle(lineWidth: ri * 0.16, lineCap: .round))
            var rim = Path()
            rim.addArc(center: c, radius: ri * 0.9, startAngle: .degrees(10), endAngle: .degrees(100), clockwise: false)
            g.stroke(rim, with: .color(Color.white.opacity(0.4)), style: StrokeStyle(lineWidth: ri * 0.08, lineCap: .round))
        }
    }

    // Wheel

    private func drawWheel(_ gc: inout GraphicsContext) {
        let c = wheelCenter
        let R = wheelR
        let rimR: CGFloat = R * 1.1
        let seg: CGFloat = .pi * 2 / 8
        let liveVel: CGFloat = wheelHeldBy != nil ? wheelHeldVel : wheelVel
        let speed: CGFloat = min(abs(liveVel) / 18, 1)

        var shadow = gc
        shadow.drawLayer { l in
            l.addFilter(.blur(radius: 26))
            l.fill(Shapes.circle(CGPoint(x: c.x, y: c.y + R * 0.1), rimR), with: .color(Color.black.opacity(0.45)))
        }
        let rimGrad = Gradient(colors: [Color(hex: 0xFFE38A), Color(hex: 0xFF8A3D), Color(hex: 0xE0409A)])
        gc.fill(Shapes.circle(c, rimR), with: .linearGradient(rimGrad,
                                                              startPoint: CGPoint(x: c.x - rimR, y: c.y - rimR),
                                                              endPoint: CGPoint(x: c.x + rimR, y: c.y + rimR)))
        if speed > 0.05 {
            var glow = gc
            glow.blendMode = .plusLighter
            let op: Double = Double(speed * 0.7)
            glow.drawLayer { l in
                l.addFilter(.blur(radius: 18))
                l.stroke(Shapes.circle(c, rimR), with: .color(Color(hex: 0xFFD23F).opacity(op)), lineWidth: R * 0.12)
            }
        }
        for k in 0..<8 {
            let a0: CGFloat = wheelAngle + CGFloat(k) * seg
            var p = Path()
            p.move(to: c)
            p.addArc(center: c, radius: R, startAngle: .radians(Double(a0)), endAngle: .radians(Double(a0 + seg)), clockwise: false)
            p.closeSubpath()
            let col = Color(hex: FidgetSim.wheelColors[k])
            let stops: [Gradient.Stop] = [
                Gradient.Stop(color: Color.white.opacity(0.75), location: 0),
                Gradient.Stop(color: col, location: 0.42),
                Gradient.Stop(color: col, location: 1),
            ]
            gc.fill(p, with: .radialGradient(Gradient(stops: stops), center: c, startRadius: 0, endRadius: R))
            let mid: CGFloat = a0 + seg * 0.5
            let dp = CGPoint(x: c.x + cos(mid) * R * 0.7, y: c.y + sin(mid) * R * 0.7)
            gc.fill(Shapes.circle(dp, R * 0.075), with: .color(Color.white.opacity(0.5)))
            let dp2 = CGPoint(x: c.x + cos(mid) * R * 0.47, y: c.y + sin(mid) * R * 0.47)
            gc.fill(Shapes.circle(dp2, R * 0.04), with: .color(Color.white.opacity(0.4)))
        }
        var sep = Path()
        for k in 0..<8 {
            let a: CGFloat = wheelAngle + CGFloat(k) * seg
            sep.move(to: c)
            sep.addLine(to: CGPoint(x: c.x + cos(a) * R, y: c.y + sin(a) * R))
        }
        gc.stroke(sep, with: .color(Color.white.opacity(0.85)), lineWidth: 3)
        gc.stroke(Shapes.circle(c, R), with: .color(Color.white.opacity(0.7)), lineWidth: 3)

        var lights = gc
        lights.blendMode = .plusLighter
        for k in 0..<16 {
            let a: CGFloat = wheelAngle + CGFloat(k) * .pi / 8 + seg / 4
            let lp = CGPoint(x: c.x + cos(a) * R * 1.05, y: c.y + sin(a) * R * 1.05)
            let tw: CGFloat = 0.5 + 0.5 * sin(animT * 3 + CGFloat(k))
            let op: Double = Double(min(1, 0.45 + 0.4 * speed + 0.15 * tw))
            lights.fill(Shapes.circle(lp, R * 0.026), with: .color(Color(hex: 0xFFF6C8).opacity(op)))
        }
        let glossCenter = CGPoint(x: c.x - R * 0.35, y: c.y - R * 0.45)
        lights.fill(Shapes.circle(c, R), with: .radialGradient(Gradient(colors: [Color.white.opacity(0.3), Color.white.opacity(0)]),
                                                                center: glossCenter, startRadius: 0, endRadius: R * 0.9))
        let hubR: CGFloat = R * 0.17
        let hubLight = CGPoint(x: c.x - hubR * 0.3, y: c.y - hubR * 0.35)
        gc.fill(Shapes.circle(c, hubR), with: .radialGradient(Gradient(colors: [Color.white, Color(hex: 0xFFC83D), Color(hex: 0xE07A10)]),
                                                              center: hubLight, startRadius: 0, endRadius: hubR * 1.3))
        gc.fill(Shapes.star(center: c, outer: hubR * 0.6, inner: hubR * 0.27, points: 5, rotation: wheelAngle),
                with: .color(Color.white.opacity(0.9)))

        // Pointer at the top
        let pivot = CGPoint(x: c.x, y: c.y - rimR - R * 0.04)
        var pg = gc
        pg.translateBy(x: pivot.x, y: pivot.y)
        pg.rotate(by: .radians(Double(pointerKick * 0.35)))
        var tri = Path()
        tri.move(to: CGPoint(x: -R * 0.09, y: -R * 0.06))
        tri.addLine(to: CGPoint(x: R * 0.09, y: -R * 0.06))
        tri.addLine(to: CGPoint(x: 0, y: R * 0.17))
        tri.closeSubpath()
        pg.fill(tri, with: .linearGradient(Gradient(colors: [Color(hex: 0xFF5C7A), Color(hex: 0xC0204A)]),
                                           startPoint: CGPoint(x: 0, y: -R * 0.06), endPoint: CGPoint(x: 0, y: R * 0.17)))
        pg.stroke(tri, with: .color(Color.white), lineWidth: 3)
        pg.fill(Shapes.circle(CGPoint(x: 0, y: -R * 0.02), R * 0.035), with: .color(Color.white))
    }

    // Bands

    private func drawPeg(_ gc: inout GraphicsContext, _ p: CGPoint) {
        let r: CGFloat = 17
        gc.fill(Shapes.circle(CGPoint(x: p.x + 2, y: p.y + 5), r), with: .color(Color.black.opacity(0.3)))
        let light = CGPoint(x: p.x - r * 0.35, y: p.y - r * 0.4)
        gc.fill(Shapes.circle(p, r), with: .radialGradient(Gradient(colors: [Color.white, Color(hex: 0xFFD23F), Color(hex: 0xC07A10)]),
                                                           center: light, startRadius: 0, endRadius: r * 1.4))
        gc.fill(Shapes.circle(p, r * 0.35), with: .color(Color(hex: 0x7A4A10).opacity(0.6)))
    }

    private func drawBands(_ gc: inout GraphicsContext) {
        guard bands.count == 4 else { return }
        let first = bands[0]
        let last = bands[3]
        let board = CGRect(x: first.a.x - 60, y: first.a.y - 70,
                           width: (first.b.x - first.a.x) + 120, height: (last.a.y - first.a.y) + 140)
        let boardPath = Path(roundedRect: board, cornerRadius: 36)
        gc.fill(boardPath, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.04)]),
                                                 startPoint: CGPoint(x: board.minX, y: board.minY),
                                                 endPoint: CGPoint(x: board.maxX, y: board.maxY)))
        gc.stroke(boardPath, with: .color(Color.white.opacity(0.22)), lineWidth: 1.5)
        // Pegboard holes
        var holes = Path()
        var y: CGFloat = board.minY + 30
        while y < board.maxY - 20 {
            var x: CGFloat = board.minX + 30
            while x < board.maxX - 20 {
                holes.addPath(Shapes.circle(CGPoint(x: x, y: y), 3))
                x += 48
            }
            y += 48
        }
        gc.fill(holes, with: .color(Color.black.opacity(0.18)))

        for i in bands.indices {
            let bd = bands[i]
            let mid = bd.a.lerp(to: bd.b, 0.5)
            let ctrl = CGPoint(x: mid.x + bd.disp.x * 2, y: mid.y + bd.disp.y * 2)
            var path = Path()
            path.move(to: bd.a)
            path.addQuadCurve(to: bd.b, control: ctrl)
            let stretch: CGFloat = min(bd.disp.length / max(bandMax, 1), 1.2)
            let thick: CGFloat = max(6, 18 - 8 * stretch)
            let hue = FidgetSim.bandHues[i]
            let energy: CGFloat = min(1, stretch + bd.vel.length / 600)

            var lg = gc
            lg.blendMode = .plusLighter
            let glowOp: Double = Double(0.22 + 0.5 * energy)
            let glowCol = Color.hue(hue, s: 0.8, b: 1, opacity: glowOp)
            lg.drawLayer { l in
                l.addFilter(.blur(radius: 12))
                l.stroke(path, with: .color(glowCol), style: StrokeStyle(lineWidth: thick * 2, lineCap: .round))
            }
            let shadowPath = path.applying(CGAffineTransform(translationX: 0, y: 8))
            gc.stroke(shadowPath, with: .color(Color.black.opacity(0.25)), style: StrokeStyle(lineWidth: thick, lineCap: .round))
            let bodyGrad = Gradient(colors: [Color.hue(hue, s: 0.85, b: 0.9), Color.hue(hue + 0.08, s: 0.7, b: 1), Color.hue(hue, s: 0.85, b: 0.9)])
            gc.stroke(path, with: .linearGradient(bodyGrad, startPoint: bd.a, endPoint: bd.b),
                      style: StrokeStyle(lineWidth: thick, lineCap: .round))
            let hl = path.applying(CGAffineTransform(translationX: 0, y: -thick * 0.22))
            gc.stroke(hl, with: .color(Color.white.opacity(0.45)), style: StrokeStyle(lineWidth: max(1.5, thick * 0.22), lineCap: .round))
            drawPeg(&gc, bd.a)
            drawPeg(&gc, bd.b)
        }
    }

    // Balls

    private func drawBalls(_ gc: inout GraphicsContext) {
        let w = size.width
        let h = size.height
        let floorRect = CGRect(x: 0, y: floorY, width: w, height: h - floorY)
        gc.fill(Path(floorRect), with: .linearGradient(Gradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)]),
                                                       startPoint: CGPoint(x: 0, y: floorY), endPoint: CGPoint(x: 0, y: h)))
        var line = Path()
        line.move(to: CGPoint(x: 0, y: floorY))
        line.addLine(to: CGPoint(x: w, y: floorY))
        gc.stroke(line, with: .color(Color.white.opacity(0.35)), lineWidth: 2)

        // Shadows
        for b in balls {
            let gap: CGFloat = max(0, floorY - (b.pos.y + b.r))
            let close: CGFloat = clamp(1 - gap / max(h * 0.7, 1), 0.15, 1)
            let sw: CGFloat = b.r * 2 * (0.5 + 0.5 * close)
            let rect = CGRect(x: b.pos.x - sw / 2, y: floorY - sw * 0.08, width: sw, height: sw * 0.16)
            gc.fill(Path(ellipseIn: rect), with: .color(Color.black.opacity(Double(0.35 * close))))
        }
        // Resting balls first, then held / lifted ones on top
        for b in balls where b.held == nil && !b.lifted {
            drawBall(&gc, b, raised: false)
        }
        for b in balls where b.held != nil || b.lifted {
            drawBall(&gc, b, raised: true)
        }
    }

    private func drawBall(_ gc: inout GraphicsContext, _ b: FidgetBall, raised: Bool) {
        let r = b.r
        if raised {
            var glow = gc
            glow.blendMode = .plusLighter
            let col = Color.hue(b.hue, s: 0.7, b: 1, opacity: 0.6)
            glow.drawLayer { l in
                l.addFilter(.blur(radius: 16))
                l.fill(Shapes.circle(b.pos, r * 1.25), with: .color(col))
            }
        }
        var g = gc
        g.translateBy(x: b.pos.x, y: b.pos.y)
        let sq: CGFloat = b.squash * 0.14
        let grow: CGFloat = raised ? 1.06 : 1
        g.scaleBy(x: (1 + sq) * grow, y: (1 - sq) * grow)
        let light = CGPoint(x: -r * 0.35, y: -r * 0.4)
        let grad = Gradient(colors: [Color.hue(b.hue, s: 0.22, b: 1), Color.hue(b.hue, s: 0.85, b: 1), Color.hue(b.hue, s: 0.95, b: 0.55)])
        g.fill(Shapes.circle(.zero, r), with: .radialGradient(grad, center: light, startRadius: 0, endRadius: r * 1.6))
        // Candy band
        var band = Path()
        band.addArc(center: .zero, radius: r * 0.78, startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false)
        g.stroke(band, with: .color(Color.white.opacity(0.22)), style: StrokeStyle(lineWidth: r * 0.12, lineCap: .round))
        let spec = CGRect(x: -r * 0.6, y: -r * 0.68, width: r * 0.55, height: r * 0.32)
        g.fill(Path(ellipseIn: spec), with: .color(Color.white.opacity(0.75)))
        g.fill(Shapes.circle(CGPoint(x: r * 0.42, y: r * 0.45), r * 0.07), with: .color(Color.white.opacity(0.35)))
        g.stroke(Shapes.circle(.zero, r), with: .color(Color.white.opacity(0.18)), lineWidth: 1.5)
    }

    // Patterns

    private func drawTiles(_ gc: inout GraphicsContext) {
        guard !tiles.isEmpty else { return }
        let gap: CGFloat = max(4, tileSize * 0.06)
        for i in tiles.indices {
            let t = tiles[i]
            let c = tileCenter(i)
            let scale: CGFloat = 1 + 0.08 * t.flash
            let side: CGFloat = (tileSize - gap) * scale
            let rect = CGRect(x: c.x - side / 2, y: c.y - side / 2, width: side, height: side)
            let path = Path(roundedRect: rect, cornerRadius: side * 0.18)
            gc.fill(path.applying(CGAffineTransform(translationX: 0, y: 5)), with: .color(Color.black.opacity(0.22)))
            if t.pattern == 0 {
                gc.fill(path, with: .linearGradient(Gradient(colors: [Color.hue(t.hue, s: 0.35, b: 0.72), Color.hue(t.hue, s: 0.45, b: 0.55)]),
                                                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                gc.fill(Shapes.circle(c, side * 0.06), with: .color(Color.white.opacity(0.25)))
            } else {
                gc.fill(path, with: .linearGradient(Gradient(colors: [Color.hue(t.hue, s: 0.7, b: 1), Color.hue(t.hue + 0.06, s: 0.9, b: 0.85)]),
                                                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                var pg = gc
                pg.clip(to: path)
                drawPattern(&pg, t, rect)
            }
            // Ripple of colour from nearby taps
            let rip = rippleAt(t)
            if rip.1 > 0.02 {
                var rg = gc
                rg.blendMode = .plusLighter
                rg.fill(path, with: .color(Color.hue(rip.0, s: 0.7, b: 1, opacity: Double(rip.1) * 0.55)))
            }
            // Gloss
            let glossRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.5)
            var gl = gc
            gl.clip(to: path)
            gl.fill(Path(glossRect), with: .linearGradient(Gradient(colors: [Color.white.opacity(0.25), Color.white.opacity(0)]),
                                                           startPoint: CGPoint(x: 0, y: rect.minY),
                                                           endPoint: CGPoint(x: 0, y: rect.midY)))
            gc.stroke(path, with: .color(Color.white.opacity(0.3 + 0.5 * Double(t.flash))), lineWidth: 1.5)
        }
    }

    private func rippleAt(_ t: FidgetTile) -> (Double, CGFloat) {
        var best: CGFloat = 0
        var hue: Double = 0
        for r in ripples {
            let dc = CGFloat(t.col - r.col)
            let dr = CGFloat(t.row - r.row)
            let d: CGFloat = (dc * dc + dr * dr).squareRoot()
            let front: CGFloat = r.age * 5
            let diff: CGFloat = d - front
            let fade: CGFloat = max(0, 1 - r.age / 1.6)
            let inten: CGFloat = CGFloat(exp(Double(-diff * diff * 1.5))) * fade
            if inten > best {
                best = inten
                hue = r.hue
            }
        }
        return (hue, best)
    }

    private func drawPattern(_ g: inout GraphicsContext, _ t: FidgetTile, _ rect: CGRect) {
        let s = rect.width
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let pc = Color.white.opacity(0.88)
        let sc = Color.hue(t.hue + 0.5, s: 0.55, b: 1)
        switch t.pattern {
        case 1:
            for a in 0..<3 {
                for b in 0..<3 {
                    let x: CGFloat = rect.minX + s * (CGFloat(a) + 0.5) / 3
                    let y: CGFloat = rect.minY + s * (CGFloat(b) + 0.5) / 3
                    g.fill(Shapes.circle(CGPoint(x: x, y: y), s * 0.1), with: .color(pc))
                }
            }
            for a in 0..<2 {
                for b in 0..<2 {
                    let x: CGFloat = rect.minX + s * CGFloat(a + 1) / 3
                    let y: CGFloat = rect.minY + s * CGFloat(b + 1) / 3
                    g.fill(Shapes.circle(CGPoint(x: x, y: y), s * 0.05), with: .color(sc))
                }
            }
        case 2:
            for k in -4...4 {
                let off: CGFloat = CGFloat(k) * s * 0.22
                var line = Path()
                line.move(to: CGPoint(x: c.x + off - s, y: c.y + s))
                line.addLine(to: CGPoint(x: c.x + off + s, y: c.y - s))
                let col: Color = k % 2 == 0 ? pc : sc
                g.stroke(line, with: .color(col), lineWidth: s * 0.08)
            }
        case 3:
            g.fill(Shapes.polygon(center: c, radius: s * 0.36, sides: 4), with: .color(pc))
            g.fill(Shapes.polygon(center: c, radius: s * 0.17, sides: 4), with: .color(sc))
            let corners: [CGPoint] = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                                      CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)]
            for p in corners {
                g.fill(Shapes.polygon(center: p, radius: s * 0.16, sides: 4), with: .color(sc))
            }
        case 4:
            g.fill(Shapes.star(center: c, outer: s * 0.34, inner: s * 0.15, points: 5, rotation: t.rot), with: .color(pc))
            let offs: [CGPoint] = [CGPoint(x: -0.32, y: -0.32), CGPoint(x: 0.32, y: -0.32), CGPoint(x: -0.32, y: 0.32), CGPoint(x: 0.32, y: 0.32)]
            for o in offs {
                let p = CGPoint(x: c.x + o.x * s, y: c.y + o.y * s)
                g.fill(Shapes.sparkle(center: p, size: s * 0.08), with: .color(sc))
            }
        default:
            g.fill(Shapes.flower(center: c, radius: s * 0.4, petals: 6, rotation: t.rot), with: .color(pc))
            g.fill(Shapes.circle(c, s * 0.1), with: .color(sc))
            let offs: [CGPoint] = [CGPoint(x: -0.38, y: -0.38), CGPoint(x: 0.38, y: -0.38), CGPoint(x: -0.38, y: 0.38), CGPoint(x: 0.38, y: 0.38)]
            for o in offs {
                let p = CGPoint(x: c.x + o.x * s, y: c.y + o.y * s)
                g.fill(Shapes.circle(p, s * 0.05), with: .color(sc))
            }
        }
    }
}
