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
    var vel: CGFloat = 0             // spring velocity of the press animation
    var squeeze: CGFloat = 0         // a quick flash and wobble right after a pop
}

private struct FidgetBand {
    var a: CGPoint
    var b: CGPoint
    var disp: CGPoint = .zero
    var vel: CGPoint = .zero
    var held: Int? = nil
    var buzz: CGFloat = 0            // visible string vibration after a pluck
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
    var glow: CGFloat = 0            // brightens on a bounce or a grab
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

    // Wheel
    private var wheelCenter: CGPoint = .zero
    private var wheelR: CGFloat = 200
    private var wheelAngle: CGFloat = 0
    private var wheelVel: CGFloat = 0
    private var wheelHeldBy: Int? = nil
    private var wheelHeldVel: CGFloat = 0
    private var wheelSegment: Int = 0
    private var pointerKick: CGFloat = 0
    private var wheelFlash: CGFloat = 0
    private var wheelWin: Int = -1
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
    private let puffStreak = SoundStreak(window: 1.4)
    private let strumStreak = SoundStreak(window: 1.0)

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
        wheelFlash = 0
        wheelWin = -1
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

    /// A rainbow down the board, one hue for each row.
    private func popHue(_ row: Int) -> Double {
        let rows: Double = Double(max(popRows, 1))
        return 0.97 + Double(row) / rows * 0.8
    }

    private func layoutPops() {
        let w = size.width
        let h = size.height
        let margin: CGFloat = max(16, min(w, h) * 0.06)
        let availW: CGFloat = max(w - margin * 2, 100)
        let availH: CGFloat = max(h - margin * 2, 100)
        // Pick rows and columns from the shape of the canvas so the domes stay round and finger-sized.
        let target: CGFloat = Device.isPhone ? 40 : 54
        let aspect: CGFloat = availW / availH
        let colGuess: CGFloat = (target * aspect).squareRoot()
        let cols: Int = clamp(Int(colGuess.rounded()), 4, 10)
        let rowGuess: CGFloat = target / CGFloat(cols)
        let rows: Int = clamp(Int(rowGuess.rounded()), 4, 10)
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
        // A springy press: the dome pushes past its rest point and settles, like real silicone.
        let k: CGFloat = motion > 0 ? 0.25 : 0.5
        let damp: CGFloat = motion > 0 ? 0.55 : 0.25
        for i in domes.indices {
            let target: CGFloat = domes[i].pressed ? 1 : 0
            let pull: CGFloat = (target - domes[i].anim) * k
            domes[i].vel = domes[i].vel * damp + pull
            domes[i].anim += domes[i].vel
            if abs(domes[i].vel) < 0.0005 && abs(target - domes[i].anim) < 0.001 {
                domes[i].anim = target
                domes[i].vel = 0
            }
            domes[i].squeeze *= 0.88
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
        wheelFlash *= 0.965
    }

    /// The wheel comes to rest: the winning segment sings its note.
    /// The segment under the pointer at the top of the wheel.
    private func segmentUnderPointer() -> Int {
        let seg: CGFloat = .pi * 2 / 8
        let rel: CGFloat = -CGFloat.pi / 2 - wheelAngle
        let s = Int((rel / seg).rounded(.down))
        return ((s % 8) + 8) % 8
    }

    /// The wheel comes to rest: the segment under the pointer lights up and sings a little phrase.
    private func wheelSettled() {
        let idx = segmentUnderPointer()
        wheelWin = idx
        wheelFlash = 1
        let midi = Music.pentatonicNote(CGFloat(idx) / 7, base: 72, octaves: 1)
        let pan = panFor(wheelCenter.x)
        let engine = SoundEngine.shared
        engine.play(.kalimba, freq: Music.freq(midi), gain: 0.3, pan: pan)
        engine.playLater(0.11, .kalimba, freq: Music.freq(Music.pentatonicShift(midi, by: 2)), gain: 0.22, pan: pan + 0.2)
        engine.playLater(0.22, .bell, freq: Music.freq(Music.pentatonicShift(midi, by: 4)), gain: 0.16, pan: pan - 0.2)
        engine.playLater(0.3, .shimmer, freq: Music.freq(midi + 12), gain: 0.09, pan: -pan)
        Haptics.tap()
        if rings.count < 16 {
            rings.append(FidgetRing(center: wheelCenter, age: 0, hue: 0.12, radius: wheelR * 0.25))
        }
        let seg: CGFloat = .pi * 2 / 8
        let mid: CGFloat = wheelAngle + (CGFloat(idx) + 0.5) * seg
        let tip = CGPoint(x: wheelCenter.x + cos(mid) * wheelR * 0.8, y: wheelCenter.y + sin(mid) * wheelR * 0.8)
        let hue: Double = Double(idx) / 8
        burst(at: tip, hue: hue, count: 14, speed: 220)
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
                // Each clack is felt too; very fast spins would only buzz, so they stay quiet in the hand.
                if fast < 0.6 { Haptics.tap() }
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
            bands[i].buzz *= 0.93
            if bands[i].buzz < 0.05 { bands[i].buzz = 0 }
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
            balls[i].glow *= 0.94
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
        balls[i].glow = max(balls[i].glow, min(1, speed / 1200))
        guard throttle.allow("ball.\(i)", gap: 0.09), throttle.allow("ball.any", gap: 0.03) else { return }
        if speed > 350 { Haptics.tap() }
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
        domes[i].squeeze = 1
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
        let hue = popHue(d.row)
        if rings.count < 16 {
            rings.append(FidgetRing(center: d.center, age: 0, hue: hue, radius: d.radius * 0.8))
        }
        burst(at: d.center, hue: hue, count: d.pressed ? 6 : 3, speed: popCell * 2.2)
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
        Haptics.tap()
    }

    private func bandsMoved(_ e: TouchEvent, _ f: inout FidgetFinger) {
        let i = f.band
        if i < 0 {
            // A finger that is not holding a band strums across them like a harp.
            strumBands(from: f.last, to: e.point)
            return
        }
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

    private func strumBands(from: CGPoint, to: CGPoint) {
        let travel: CGFloat = from.distance(to: to)
        guard travel > 0.5 else { return }
        for i in bands.indices where bands[i].held == nil {
            let lineY: CGFloat = bands[i].a.y + bands[i].disp.y
            let before: CGFloat = from.y - lineY
            let after: CGFloat = to.y - lineY
            if before * after >= 0 { continue }
            let x: CGFloat = (from.x + to.x) * 0.5
            if x <= bands[i].a.x || x >= bands[i].b.x { continue }
            guard throttle.allow("band.strum.\(i)", gap: 0.07) else { continue }
            let dir: CGFloat = after > 0 ? 1 : -1
            let kick: CGFloat = clamp(travel * 40, 260, 900)
            if motion > 0 {
                bands[i].vel.y += dir * kick
                bands[i].buzz = max(bands[i].buzz, bandMax * 0.08)
            }
            // Where the finger crosses picks the note; a run of strums climbs gently.
            let u: CGFloat = (x - bands[i].a.x) / max(bands[i].b.x - bands[i].a.x, 1)
            let st: Int = strumStreak.hit()
            let lift: Int = Int(u * 2.99) + min(st / 4, 2)
            let midi = Music.pentatonicShift(FidgetSim.bandMidis[i], by: lift)
            let pan = panFor(x)
            SoundEngine.shared.play(.twang, freq: Music.freq(midi), gain: 0.3, pan: pan, param: 0.12)
            SoundEngine.shared.play(.harp, freq: Music.freq(midi + 12), gain: 0.08, pan: pan)
            Haptics.tap()
            let hue = FidgetSim.bandHues[i]
            burst(at: CGPoint(x: x, y: lineY), hue: hue, count: 5, speed: 140)
        }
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
        if motion > 0 { bands[i].buzz = bandMax * 0.14 * stretch }
        Haptics.tap()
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
                balls[i].glow = 1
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
        puff(at: e.point)
    }

    /// Touching empty space sends out a soft puff of air that nudges nearby balls away.
    private func puff(at p: CGPoint) {
        let reach: CGFloat = min(size.width, size.height) * 0.38
        var moved = 0
        if motion > 0 {
            for k in balls.indices where balls[k].held == nil && !balls[k].lifted {
                let off = balls[k].pos - p
                let d: CGFloat = off.length
                if d < reach && d > 0.5 {
                    let fall: CGFloat = 1 - d / reach
                    let dir = off * (1 / d)
                    let push: CGFloat = 1100 * fall
                    balls[k].vel = balls[k].vel + CGPoint(x: dir.x * push, y: dir.y * push - 260 * fall)
                    moved += 1
                }
            }
        }
        if rings.count < 16 {
            rings.append(FidgetRing(center: p, age: 0, hue: 0.55, radius: 12))
        }
        guard throttle.allow("ball.puff", gap: 0.08) else { return }
        let st: Int = puffStreak.hit()
        let pan = panFor(p.x)
        SoundEngine.shared.play(.whoosh, freq: 520, gain: moved > 0 ? 0.14 : 0.07, pan: pan, param: 0.35)
        SoundEngine.shared.comboNote(st, base: 72, span: 8, kind: .plink, gain: 0.14, pan: pan)
        burst(at: p, hue: 0.55, count: 4, speed: 120)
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
            Haptics.tap()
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
        // Reduce Motion keeps the sparkle but with fewer, slower bits.
        let n: Int = motion > 0 ? count : max(1, count / 3)
        let sp0: CGFloat = motion > 0 ? speed : speed * 0.4
        for _ in 0..<n {
            if sparks.count >= 180 { return }
            let a: CGFloat = rand(0, .pi * 2)
            let sp: CGFloat = rand(sp0 * 0.4, sp0)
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
        case .pops: return [Color(hex: 0x3A0E6A), Color(hex: 0x7A1A8E), Color(hex: 0xC0306E)]
        case .wheel: return [Color(hex: 0x062C5A), Color(hex: 0x0A5C8A), Color(hex: 0x10A39A)]
        case .bands: return [Color(hex: 0x24095A), Color(hex: 0x4E1595), Color(hex: 0x8A22A8)]
        case .balls: return [Color(hex: 0x2E0A40), Color(hex: 0x6A1658), Color(hex: 0xB0304A)]
        case .patterns: return [Color(hex: 0x081A56), Color(hex: 0x1A3FA0), Color(hex: 0x2E7BE8)]
        }
    }

    private func auraColors() -> [Color] {
        switch mode {
        case .pops: return [Color(hex: 0xFF5BC8), Color(hex: 0xFFC83D)]
        case .wheel: return [Color(hex: 0x3EE6B5), Color(hex: 0x4FC3FF)]
        case .bands: return [Color(hex: 0xB07CFF), Color(hex: 0xFF5BC8)]
        case .balls: return [Color(hex: 0xFF8A3D), Color(hex: 0xFF4D6D)]
        case .patterns: return [Color(hex: 0x2EC4F1), Color(hex: 0xA65BFF)]
        }
    }

    private func drawBackground(_ gc: inout GraphicsContext) {
        let w = size.width
        let h = size.height
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        gc.fill(Path(rect), with: .linearGradient(Gradient(colors: bgColors()),
                                                  startPoint: CGPoint(x: 0, y: 0),
                                                  endPoint: CGPoint(x: w, y: h)))
        // Two slow pools of coloured light drift behind everything.
        let aura = auraColors()
        let big: CGFloat = max(w, h)
        let ax1: CGFloat = w * (0.3 + 0.12 * sin(animT * 0.11))
        let ay1: CGFloat = h * (0.25 + 0.1 * cos(animT * 0.09))
        let ax2: CGFloat = w * (0.72 + 0.1 * cos(animT * 0.08))
        let ay2: CGFloat = h * (0.75 + 0.08 * sin(animT * 0.13))
        var pools = gc
        pools.blendMode = .screen
        pools.fill(Path(rect), with: .radialGradient(Gradient(colors: [aura[0].opacity(0.4), aura[0].opacity(0)]),
                                                     center: CGPoint(x: ax1, y: ay1), startRadius: 0, endRadius: big * 0.55))
        pools.fill(Path(rect), with: .radialGradient(Gradient(colors: [aura[1].opacity(0.3), aura[1].opacity(0)]),
                                                     center: CGPoint(x: ax2, y: ay2), startRadius: 0, endRadius: big * 0.5))
        // A soft vignette for depth.
        gc.fill(Path(rect), with: .radialGradient(Gradient(colors: [Color.black.opacity(0), Color.black.opacity(0.32)]),
                                                  center: CGPoint(x: w * 0.5, y: h * 0.5),
                                                  startRadius: min(w, h) * 0.45, endRadius: big * 0.8))
        var motes = gc
        motes.blendMode = .plusLighter
        var dots = Path()
        var twinkles = Path()
        for i in 0..<18 {
            let bx: CGFloat = FidgetSim.hash(i, 1) * w
            let x: CGFloat = bx + sin(animT * 0.3 + CGFloat(i)) * 36
            let speed: CGFloat = 6 + FidgetSim.hash(i, 2) * 8
            let y: CGFloat = FidgetSim.wrap(FidgetSim.hash(i, 3) * h - animT * speed, h)
            let r: CGFloat = 1.5 + FidgetSim.hash(i, 4) * 2.5
            dots.addPath(Shapes.circle(CGPoint(x: x, y: y), r))
            let tw: CGFloat = sin(animT * 1.2 + CGFloat(i) * 1.7)
            if tw > 0.6 {
                twinkles.addPath(Shapes.sparkle(center: CGPoint(x: x, y: y), size: r * 3 * tw, rotation: animT * 0.4))
            }
        }
        motes.fill(dots, with: .color(Color.white.opacity(0.2)))
        motes.fill(twinkles, with: .color(Color.white.opacity(0.35)))
    }

    private func drawJuice(_ gc: inout GraphicsContext) {
        if !rings.isEmpty {
            var lit = gc
            lit.blendMode = .plusLighter
            for r in rings {
                let inv: CGFloat = 1 - r.age
                let ease: CGFloat = 1 - inv * inv
                let rad: CGFloat = r.radius + ease * max(50, r.radius * 1.1)
                let op: Double = Double(inv * 0.75)
                let lw: CGFloat = 1.5 + inv * 5
                let col = Color.hue(r.hue, s: 0.55, b: 1, opacity: op)
                lit.stroke(Shapes.circle(r.center, rad), with: .color(col), lineWidth: lw)
                lit.stroke(Shapes.circle(r.center, rad * 0.72), with: .color(Color.white.opacity(op * 0.35)), lineWidth: lw * 0.5)
            }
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
        let pad: CGFloat = popCell * 0.2
        let board = popBoard.insetBy(dx: -pad, dy: -pad)
        let corner: CGFloat = popCell * 0.5
        let boardPath = Path(roundedRect: board, cornerRadius: corner)
        // Soft drop shadow under the silicone tray.
        let shadowPath = boardPath.applying(CGAffineTransform(translationX: 0, y: popCell * 0.2))
        gc.drawLayer { l in
            l.addFilter(.blur(radius: popCell * 0.3))
            l.fill(shadowPath, with: .color(Color.black.opacity(0.5)))
        }
        // A breathing rainbow halo around the tray (cheap strokes, no blur).
        let breathe: CGFloat = 0.5 + 0.5 * sin(animT * 0.9)
        var halo = gc
        halo.blendMode = .plusLighter
        let haloHue: Double = popHue(0) + Double(animT) * 0.015
        let haloOp: Double = 0.06 + 0.05 * Double(breathe)
        halo.stroke(boardPath, with: .color(Color.hue(haloHue, s: 0.7, b: 1, opacity: haloOp)), lineWidth: popCell * 0.6)
        halo.stroke(boardPath, with: .color(Color.hue(haloHue + 0.1, s: 0.6, b: 1, opacity: haloOp * 1.4)), lineWidth: popCell * 0.3)

        var tray = gc
        tray.clip(to: boardPath)
        for r in 0..<popRows {
            let hue = popHue(r)
            var y0: CGFloat = popBoard.minY + popCell * CGFloat(r)
            var hgt: CGFloat = popCell
            if r == 0 { y0 -= pad; hgt += pad }
            if r == popRows - 1 { hgt += pad }
            let band = CGRect(x: board.minX, y: y0, width: board.width, height: hgt + 0.5)
            let top = Color.hue(hue, s: 0.58, b: 1)
            let bottom = Color.hue(hue + 0.03, s: 0.78, b: 0.92)
            tray.fill(Path(band), with: .linearGradient(Gradient(colors: [top, bottom]),
                                                        startPoint: CGPoint(x: 0, y: band.minY),
                                                        endPoint: CGPoint(x: 0, y: band.maxY)))
        }
        let sheen = Gradient(colors: [Color.white.opacity(0.3), Color.white.opacity(0), Color.black.opacity(0.18)])
        tray.fill(boardPath, with: .linearGradient(sheen,
                                                   startPoint: CGPoint(x: board.minX, y: board.minY),
                                                   endPoint: CGPoint(x: board.maxX, y: board.maxY)))
        // A slow sweep of light glides across the silicone, even when nobody is touching.
        if motion > 0 {
            let span: CGFloat = board.width * 2.4
            let sx: CGFloat = board.minX - board.width * 0.7 + FidgetSim.wrap(animT * board.width * 0.1, span)
            let sweepStops: [Gradient.Stop] = [
                Gradient.Stop(color: Color.white.opacity(0), location: 0),
                Gradient.Stop(color: Color.white.opacity(0.16), location: 0.5),
                Gradient.Stop(color: Color.white.opacity(0), location: 1),
            ]
            var sweep = tray
            sweep.blendMode = .plusLighter
            sweep.fill(boardPath, with: .linearGradient(Gradient(stops: sweepStops),
                                                        startPoint: CGPoint(x: sx, y: board.minY),
                                                        endPoint: CGPoint(x: sx + popCell * 2.2, y: board.maxY)))
        }
        gc.stroke(boardPath, with: .color(Color.white.opacity(0.55)), lineWidth: 2)
        let innerRim = Path(roundedRect: board.insetBy(dx: 3, dy: 3), cornerRadius: max(corner - 3, 1))
        gc.stroke(innerRim, with: .color(Color.black.opacity(0.12)), lineWidth: 2)
        for d in domes {
            drawDome(&gc, d)
        }
    }

    private func drawDome(_ gc: inout GraphicsContext, _ d: FidgetDome) {
        let c = d.center
        let r = d.radius
        let hue = popHue(d.row)
        let a: CGFloat = clamp(d.anim, 0, 1)
        let over: CGFloat = d.anim - a
        let bulge: CGFloat = max(0, -over)     // springing back out past flat
        let deep: CGFloat = max(0, over)       // pushed in past its rest

        // Socket: a soft recess in the silicone.
        let socketR: CGFloat = r * 1.12
        let socketGrad = Gradient(colors: [Color.hue(hue, s: 0.9, b: 0.42), Color.hue(hue, s: 0.72, b: 0.82)])
        let socketLight = CGPoint(x: c.x - r * 0.25, y: c.y - r * 0.3)
        gc.fill(Shapes.circle(c, socketR), with: .radialGradient(socketGrad, center: socketLight,
                                                                 startRadius: r * 0.2, endRadius: socketR * 1.15))
        var socketRim = Path()
        socketRim.addArc(center: c, radius: socketR - 1, startAngle: .degrees(5), endAngle: .degrees(95), clockwise: false)
        gc.stroke(socketRim, with: .color(Color.white.opacity(0.35)), style: StrokeStyle(lineWidth: max(1, r * 0.06), lineCap: .round))

        // Raised dome, lit from the top left.
        if a < 0.99 {
            var g = gc
            g.opacity = Double(1 - a)
            let rr: CGFloat = r * (1 - 0.16 * a + 0.8 * bulge)
            let shadowC = CGPoint(x: c.x + rr * 0.1, y: c.y + rr * 0.16)
            g.fill(Shapes.circle(shadowC, rr * 1.02), with: .color(Color.black.opacity(0.28)))
            let light = CGPoint(x: c.x - rr * 0.38, y: c.y - rr * 0.42)
            let stops: [Gradient.Stop] = [
                Gradient.Stop(color: Color.hue(hue, s: 0.16, b: 1), location: 0),
                Gradient.Stop(color: Color.hue(hue, s: 0.75, b: 1), location: 0.35),
                Gradient.Stop(color: Color.hue(hue, s: 0.95, b: 0.76), location: 0.82),
                Gradient.Stop(color: Color.hue(hue, s: 1, b: 0.55), location: 1),
            ]
            g.fill(Shapes.circle(c, rr), with: .radialGradient(Gradient(stops: stops), center: light,
                                                               startRadius: 0, endRadius: rr * 1.55))
            var bounce = Path()
            bounce.addArc(center: c, radius: rr * 0.82, startAngle: .degrees(30), endAngle: .degrees(150), clockwise: false)
            g.stroke(bounce, with: .color(Color.hue(hue + 0.08, s: 0.5, b: 1, opacity: 0.35)),
                     style: StrokeStyle(lineWidth: rr * 0.08, lineCap: .round))
            let hl = CGRect(x: c.x - rr * 0.58, y: c.y - rr * 0.66, width: rr * 0.6, height: rr * 0.36)
            let hlGrad = Gradient(colors: [Color.white.opacity(0.88), Color.white.opacity(0.05)])
            g.fill(Path(ellipseIn: hl), with: .linearGradient(hlGrad, startPoint: CGPoint(x: hl.midX, y: hl.minY),
                                                              endPoint: CGPoint(x: hl.midX, y: hl.maxY)))
            g.fill(Shapes.circle(CGPoint(x: c.x - rr * 0.12, y: c.y - rr * 0.5), rr * 0.06), with: .color(Color.white.opacity(0.9)))
        }
        // Pressed-in dome: a cup that catches light on its lower right.
        if a > 0.01 {
            var g = gc
            g.opacity = Double(a)
            let ri: CGFloat = r * 0.9
            let light = CGPoint(x: c.x + ri * 0.32, y: c.y + ri * 0.38)
            let grad = Gradient(colors: [Color.hue(hue, s: 0.4, b: 1), Color.hue(hue, s: 0.85, b: 0.8), Color.hue(hue, s: 1, b: 0.45)])
            g.fill(Shapes.circle(c, ri), with: .radialGradient(grad, center: light, startRadius: 0, endRadius: ri * 1.7))
            var crescent = Path()
            crescent.addArc(center: c, radius: ri * 0.84, startAngle: .degrees(170), endAngle: .degrees(300), clockwise: false)
            let shade: Double = min(0.6, 0.32 + Double(deep) * 1.5)
            g.stroke(crescent, with: .color(Color.black.opacity(shade)), style: StrokeStyle(lineWidth: ri * 0.2, lineCap: .round))
            var rim = Path()
            rim.addArc(center: c, radius: ri * 0.88, startAngle: .degrees(15), endAngle: .degrees(105), clockwise: false)
            g.stroke(rim, with: .color(Color.white.opacity(0.5)), style: StrokeStyle(lineWidth: ri * 0.08, lineCap: .round))
            g.fill(Shapes.circle(CGPoint(x: c.x + ri * 0.3, y: c.y + ri * 0.32), ri * 0.1), with: .color(Color.white.opacity(0.35)))
        }
        // A bright little flash right after the pop.
        if d.squeeze > 0.03 {
            var lit = gc
            lit.blendMode = .plusLighter
            let k: CGFloat = d.squeeze
            let flashR: CGFloat = r * (1 + 0.4 * (1 - k))
            let flash = Gradient(colors: [Color.white.opacity(0.5 * Double(k)), Color.hue(hue, s: 0.6, b: 1, opacity: 0.3 * Double(k)),
                                          Color.hue(hue, s: 0.6, b: 1, opacity: 0)])
            lit.fill(Shapes.circle(c, flashR), with: .radialGradient(flash, center: c, startRadius: 0, endRadius: flashR))
        }
    }

    // Wheel

    private func wedge(_ c: CGPoint, _ radius: CGFloat, _ a0: CGFloat, _ span: CGFloat) -> Path {
        var p = Path()
        p.move(to: c)
        p.addArc(center: c, radius: radius, startAngle: .radians(Double(a0)), endAngle: .radians(Double(a0 + span)), clockwise: false)
        p.closeSubpath()
        return p
    }

    private func drawWheel(_ gc: inout GraphicsContext) {
        let c = wheelCenter
        let R = wheelR
        let rimR: CGFloat = R * 1.1
        let seg: CGFloat = .pi * 2 / 8
        let liveVel: CGFloat = wheelHeldBy != nil ? wheelHeldVel : wheelVel
        let speed: CGFloat = min(abs(liveVel) / 18, 1)

        let shadowDisc = Shapes.circle(CGPoint(x: c.x, y: c.y + R * 0.1), rimR)
        gc.drawLayer { l in
            l.addFilter(.blur(radius: R * 0.12))
            l.fill(shadowDisc, with: .color(Color.black.opacity(0.5)))
        }
        // A warm aura that breathes when idle and blazes when spinning.
        let breathe: CGFloat = 0.5 + 0.5 * sin(animT * 1.1)
        let auraOp: Double = min(0.7, 0.16 + 0.12 * Double(breathe) + 0.4 * Double(speed))
        let auraGrad = Gradient(colors: [Color(hex: 0xFFD23F).opacity(auraOp), Color(hex: 0xFF5BC8).opacity(auraOp * 0.4),
                                         Color(hex: 0xFF5BC8).opacity(0)])
        var aura = gc
        aura.blendMode = .plusLighter
        aura.fill(Shapes.circle(c, rimR * 1.5), with: .radialGradient(auraGrad, center: c, startRadius: rimR * 0.92, endRadius: rimR * 1.5))

        let rimGrad = Gradient(colors: [Color(hex: 0xFFF0A0), Color(hex: 0xFF8A3D), Color(hex: 0xE0409A), Color(hex: 0x8A3DFF)])
        gc.fill(Shapes.circle(c, rimR), with: .linearGradient(rimGrad,
                                                              startPoint: CGPoint(x: c.x - rimR, y: c.y - rimR),
                                                              endPoint: CGPoint(x: c.x + rimR, y: c.y + rimR)))
        gc.stroke(Shapes.circle(c, rimR - 1.5), with: .color(Color.white.opacity(0.5)), lineWidth: 2)

        var wedges: [Path] = []
        wedges.reserveCapacity(8)
        for k in 0..<8 {
            wedges.append(wedge(c, R, wheelAngle + CGFloat(k) * seg, seg))
        }
        for k in 0..<8 {
            let col = Color(hex: FidgetSim.wheelColors[k])
            let stops: [Gradient.Stop] = [
                Gradient.Stop(color: Color.white.opacity(0.8), location: 0),
                Gradient.Stop(color: col, location: 0.38),
                Gradient.Stop(color: col, location: 1),
            ]
            gc.fill(wedges[k], with: .radialGradient(Gradient(stops: stops), center: c, startRadius: 0, endRadius: R))
        }
        // Motion blur: trailing copies of the colours smear behind the spin.
        let dir: CGFloat = liveVel >= 0 ? 1 : -1
        if speed > 0.12 {
            var smear = gc
            smear.clip(to: Shapes.circle(c, R))
            for gk in 1...3 {
                let off: CGFloat = -dir * CGFloat(gk) * seg * 0.17 * speed
                let op: Double = Double(speed) * 0.45 / Double(gk)
                for k in 0..<8 {
                    let p = wedge(c, R, wheelAngle + CGFloat(k) * seg + off, seg)
                    smear.fill(p, with: .color(Color(hex: FidgetSim.wheelColors[k]).opacity(op)))
                }
            }
        }
        // Darker edge for a rounded, glossy look.
        let edgeGrad = Gradient(colors: [Color.black.opacity(0), Color.black.opacity(0.2)])
        gc.fill(Shapes.circle(c, R), with: .radialGradient(edgeGrad, center: c, startRadius: R * 0.7, endRadius: R))
        // Dots and separators fade into the blur as the wheel speeds up.
        let crisp: Double = Double(1 - 0.75 * speed)
        var dots = Path()
        var dots2 = Path()
        var sep = Path()
        for k in 0..<8 {
            let a0: CGFloat = wheelAngle + CGFloat(k) * seg
            let mid: CGFloat = a0 + seg * 0.5
            dots.addPath(Shapes.circle(CGPoint(x: c.x + cos(mid) * R * 0.7, y: c.y + sin(mid) * R * 0.7), R * 0.075))
            dots2.addPath(Shapes.circle(CGPoint(x: c.x + cos(mid) * R * 0.47, y: c.y + sin(mid) * R * 0.47), R * 0.04))
            sep.move(to: c)
            sep.addLine(to: CGPoint(x: c.x + cos(a0) * R, y: c.y + sin(a0) * R))
        }
        gc.fill(dots, with: .color(Color.white.opacity(0.5 * crisp)))
        gc.fill(dots2, with: .color(Color.white.opacity(0.4 * crisp)))
        gc.stroke(sep, with: .color(Color.white.opacity(0.85 * crisp)), lineWidth: 3)
        gc.stroke(Shapes.circle(c, R), with: .color(Color.white.opacity(0.7)), lineWidth: 3)

        var lights = gc
        lights.blendMode = .plusLighter
        // Speed streaks: bright arcs that only appear in a fast spin.
        if speed > 0.3 {
            var arcs = Path()
            let len: CGFloat = 0.5 + 1.3 * speed
            for k in 0..<6 {
                let rr: CGFloat = R * (0.3 + 0.11 * CGFloat(k))
                let a0: CGFloat = wheelAngle * (1 + 0.1 * CGFloat(k)) + CGFloat(k) * 1.1
                arcs.move(to: CGPoint(x: c.x + cos(a0) * rr, y: c.y + sin(a0) * rr))
                arcs.addArc(center: c, radius: rr, startAngle: .radians(Double(a0)), endAngle: .radians(Double(a0 + len)), clockwise: false)
            }
            let arcOp: Double = Double((speed - 0.3) * 0.5)
            lights.stroke(arcs, with: .color(Color.white.opacity(arcOp)), style: StrokeStyle(lineWidth: R * 0.025, lineCap: .round))
        }
        // The winning segment glows after the wheel settles.
        if wheelFlash > 0.02 && wheelWin >= 0 && wheelWin < wedges.count {
            let fo: Double = Double(wheelFlash)
            let pulse: Double = 0.7 + 0.3 * Double(sin(time * 9))
            lights.fill(wedges[wheelWin], with: .color(Color.white.opacity(0.42 * fo * pulse)))
        }
        // Bulb lights around the rim chase after a win.
        var bulbs = Path()
        var brightBulbs = Path()
        for k in 0..<16 {
            let a: CGFloat = wheelAngle + CGFloat(k) * .pi / 8 + seg / 4
            let lp = CGPoint(x: c.x + cos(a) * R * 1.05, y: c.y + sin(a) * R * 1.05)
            let tw: CGFloat = sin(animT * 3 + CGFloat(k))
            let chase: Bool = wheelFlash > 0.1 && (k + Int(time * 12)) % 4 == 0
            if tw > 0.3 || chase || speed > 0.4 {
                brightBulbs.addPath(Shapes.circle(lp, R * 0.032))
            } else {
                bulbs.addPath(Shapes.circle(lp, R * 0.026))
            }
        }
        lights.fill(bulbs, with: .color(Color(hex: 0xFFF6C8).opacity(0.5)))
        lights.fill(brightBulbs, with: .color(Color(hex: 0xFFF6C8).opacity(0.95)))
        let glossCenter = CGPoint(x: c.x - R * 0.35, y: c.y - R * 0.45)
        lights.fill(Shapes.circle(c, R), with: .radialGradient(Gradient(colors: [Color.white.opacity(0.3), Color.white.opacity(0)]),
                                                                center: glossCenter, startRadius: 0, endRadius: R * 0.9))
        let hubR: CGFloat = R * 0.17
        let hubLight = CGPoint(x: c.x - hubR * 0.3, y: c.y - hubR * 0.35)
        gc.fill(Shapes.circle(CGPoint(x: c.x, y: c.y + hubR * 0.12), hubR), with: .color(Color.black.opacity(0.25)))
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
        pg.fill(tri.applying(CGAffineTransform(translationX: 2, y: 4)), with: .color(Color.black.opacity(0.3)))
        pg.fill(tri, with: .linearGradient(Gradient(colors: [Color(hex: 0xFF7A9A), Color(hex: 0xC0204A)]),
                                           startPoint: CGPoint(x: 0, y: -R * 0.06), endPoint: CGPoint(x: 0, y: R * 0.17)))
        pg.stroke(tri, with: .color(Color.white), lineWidth: 3)
        pg.fill(Shapes.circle(CGPoint(x: 0, y: -R * 0.02), R * 0.035), with: .color(Color.white))
    }

    // Bands

    private func pegRadius() -> CGFloat {
        clamp(min(size.width, size.height) * 0.028, 11, 20)
    }

    private func drawPeg(_ gc: inout GraphicsContext, _ p: CGPoint) {
        let r: CGFloat = pegRadius()
        gc.fill(Shapes.circle(CGPoint(x: p.x + r * 0.12, y: p.y + r * 0.3), r), with: .color(Color.black.opacity(0.32)))
        let light = CGPoint(x: p.x - r * 0.35, y: p.y - r * 0.4)
        gc.fill(Shapes.circle(p, r), with: .radialGradient(Gradient(colors: [Color.white, Color(hex: 0xFFD23F), Color(hex: 0xC07A10)]),
                                                           center: light, startRadius: 0, endRadius: r * 1.4))
        gc.fill(Shapes.circle(p, r * 0.35), with: .color(Color(hex: 0x7A4A10).opacity(0.6)))
        gc.fill(Shapes.circle(CGPoint(x: p.x - r * 0.4, y: p.y - r * 0.42), r * 0.18), with: .color(Color.white.opacity(0.85)))
    }

    /// The band as a smooth line, with a little visible buzz right after a pluck.
    private func bandPath(_ i: Int) -> Path {
        var path = Path()
        let bd = bands[i]
        let samples = 28
        for sIdx in 0...samples {
            let u: CGFloat = CGFloat(sIdx) / CGFloat(samples)
            var pt = bandPoint(i, u)
            if bd.buzz > 0 {
                let shape: CGFloat = sin(u * .pi * 3)
                let wiggle: CGFloat = sin(time * 48 + CGFloat(i) * 1.7)
                pt.y += bd.buzz * shape * wiggle
            }
            if sIdx == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        return path
    }

    private func drawBands(_ gc: inout GraphicsContext) {
        guard bands.count == 4 else { return }
        let first = bands[0]
        let last = bands[3]
        let padX: CGFloat = pegRadius() * 3.2
        let padY: CGFloat = max(bandMax * 0.9, pegRadius() * 3)
        let board = CGRect(x: first.a.x - padX, y: first.a.y - padY,
                           width: (first.b.x - first.a.x) + padX * 2, height: (last.a.y - first.a.y) + padY * 2)
        let corner: CGFloat = min(36, padX)
        let boardPath = Path(roundedRect: board, cornerRadius: corner)
        gc.fill(boardPath, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.04)]),
                                                 startPoint: CGPoint(x: board.minX, y: board.minY),
                                                 endPoint: CGPoint(x: board.maxX, y: board.maxY)))
        gc.stroke(boardPath, with: .color(Color.white.opacity(0.24)), lineWidth: 1.5)
        // Pegboard holes
        var holes = Path()
        let holeStep: CGFloat = max(30, pegRadius() * 2.8)
        var y: CGFloat = board.minY + holeStep * 0.6
        while y < board.maxY - holeStep * 0.4 {
            var x: CGFloat = board.minX + holeStep * 0.6
            while x < board.maxX - holeStep * 0.4 {
                holes.addPath(Shapes.circle(CGPoint(x: x, y: y), 3))
                x += holeStep
            }
            y += holeStep
        }
        gc.fill(holes, with: .color(Color.black.opacity(0.2)))

        var paths: [Path] = []
        var thicks: [CGFloat] = []
        var energies: [CGFloat] = []
        for i in bands.indices {
            let bd = bands[i]
            let stretch: CGFloat = min(bd.disp.length / max(bandMax, 1), 1.2)
            let base: CGFloat = clamp(min(size.width, size.height) * 0.026, 10, 18)
            thicks.append(max(base * 0.4, base - base * 0.45 * stretch))
            let buzzE: CGFloat = bd.buzz / max(bandMax * 0.1, 1)
            energies.append(min(1, stretch + bd.vel.length / 600 + buzzE))
            paths.append(bandPath(i))
        }
        // One shared glow layer for every band.
        let glowPaths = paths
        let glowThick = thicks
        let glowEnergy = energies
        var lg = gc
        lg.blendMode = .plusLighter
        lg.drawLayer { l in
            l.addFilter(.blur(radius: 12))
            for i in 0..<glowPaths.count {
                let op: Double = Double(0.22 + 0.55 * glowEnergy[i])
                let col = Color.hue(FidgetSim.bandHues[i], s: 0.8, b: 1, opacity: op)
                l.stroke(glowPaths[i], with: .color(col), style: StrokeStyle(lineWidth: glowThick[i] * 2.2, lineCap: .round))
            }
        }
        for i in bands.indices {
            let bd = bands[i]
            let path = paths[i]
            let thick = thicks[i]
            let hue = FidgetSim.bandHues[i]
            let shadowPath = path.applying(CGAffineTransform(translationX: 0, y: thick * 0.6))
            gc.stroke(shadowPath, with: .color(Color.black.opacity(0.25)), style: StrokeStyle(lineWidth: thick, lineCap: .round))
            let bodyGrad = Gradient(colors: [Color.hue(hue, s: 0.85, b: 0.9), Color.hue(hue + 0.08, s: 0.7, b: 1), Color.hue(hue, s: 0.85, b: 0.9)])
            gc.stroke(path, with: .linearGradient(bodyGrad, startPoint: bd.a, endPoint: bd.b),
                      style: StrokeStyle(lineWidth: thick, lineCap: .round))
            let under = path.applying(CGAffineTransform(translationX: 0, y: thick * 0.25))
            gc.stroke(under, with: .color(Color.black.opacity(0.18)), style: StrokeStyle(lineWidth: max(1.5, thick * 0.3), lineCap: .round))
            let hl = path.applying(CGAffineTransform(translationX: 0, y: -thick * 0.22))
            gc.stroke(hl, with: .color(Color.white.opacity(0.55)), style: StrokeStyle(lineWidth: max(1.5, thick * 0.2), lineCap: .round))
            drawPeg(&gc, bd.a)
            drawPeg(&gc, bd.b)
        }
    }

    // Balls

    private func drawBalls(_ gc: inout GraphicsContext) {
        let w = size.width
        let h = size.height
        let floorRect = CGRect(x: 0, y: floorY, width: w, height: h - floorY)
        gc.fill(Path(floorRect), with: .linearGradient(Gradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0.04)]),
                                                       startPoint: CGPoint(x: 0, y: floorY), endPoint: CGPoint(x: 0, y: h)))
        var line = Path()
        line.move(to: CGPoint(x: 0, y: floorY))
        line.addLine(to: CGPoint(x: w, y: floorY))
        gc.stroke(line, with: .color(Color.white.opacity(0.4)), lineWidth: 2)

        // Coloured light pooled on the floor under each ball, then a soft contact shadow.
        var pool = gc
        pool.blendMode = .plusLighter
        for b in balls {
            let gap: CGFloat = max(0, floorY - (b.pos.y + b.r))
            let close: CGFloat = clamp(1 - gap / max(h * 0.7, 1), 0.15, 1)
            let sw: CGFloat = b.r * 2 * (0.5 + 0.5 * close)
            let lightRect = CGRect(x: b.pos.x - sw, y: floorY - sw * 0.1, width: sw * 2, height: sw * 0.3)
            pool.fill(Path(ellipseIn: lightRect), with: .radialGradient(
                Gradient(colors: [Color.hue(b.hue, s: 0.7, b: 1, opacity: 0.22 * Double(close)), Color.hue(b.hue, s: 0.7, b: 1, opacity: 0)]),
                center: CGPoint(x: b.pos.x, y: floorY + sw * 0.05), startRadius: 0, endRadius: sw))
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
        let speed: CGFloat = b.vel.length
        let glowAmt: CGFloat = raised ? 1 : clamp(b.glow, 0, 1)
        if glowAmt > 0.03 {
            var glow = gc
            glow.blendMode = .plusLighter
            let gOp: Double = 0.55 * Double(glowAmt)
            let grad = Gradient(colors: [Color.hue(b.hue, s: 0.7, b: 1, opacity: gOp), Color.hue(b.hue, s: 0.7, b: 1, opacity: 0)])
            glow.fill(Shapes.circle(b.pos, r * 1.7), with: .radialGradient(grad, center: b.pos, startRadius: r * 0.6, endRadius: r * 1.7))
        }
        // A glowing comet trail for fast balls.
        if speed > 500 && motion > 0 {
            let tail = b.pos - b.vel * 0.045
            var trail = Path()
            trail.move(to: tail)
            trail.addLine(to: b.pos)
            var tg = gc
            tg.blendMode = .plusLighter
            let op: Double = Double(min(0.45, (speed - 500) / 3000))
            let tGrad = Gradient(colors: [Color.hue(b.hue, s: 0.6, b: 1, opacity: 0), Color.hue(b.hue, s: 0.6, b: 1, opacity: op)])
            tg.stroke(trail, with: .linearGradient(tGrad, startPoint: tail, endPoint: b.pos),
                      style: StrokeStyle(lineWidth: r * 1.5, lineCap: .round))
        }
        var g = gc
        g.translateBy(x: b.pos.x, y: b.pos.y)
        // Stretch along the direction of travel...
        let stretch: CGFloat = motion > 0 ? min(speed / 3200, 0.2) : 0
        if stretch > 0.01 {
            let ang: Double = Double(atan2(b.vel.y, b.vel.x))
            g.rotate(by: .radians(ang))
            g.scaleBy(x: 1 + stretch, y: 1 - stretch * 0.6)
            g.rotate(by: .radians(-ang))
        }
        // ...and squash flat on impact.
        let sq: CGFloat = b.squash * 0.16
        let grow: CGFloat = raised ? 1.06 : 1
        g.scaleBy(x: (1 + sq) * grow, y: (1 - sq) * grow)
        let light = CGPoint(x: -r * 0.35, y: -r * 0.4)
        let stops: [Gradient.Stop] = [
            Gradient.Stop(color: Color.hue(b.hue, s: 0.15, b: 1), location: 0),
            Gradient.Stop(color: Color.hue(b.hue, s: 0.8, b: 1), location: 0.32),
            Gradient.Stop(color: Color.hue(b.hue, s: 0.95, b: 0.78), location: 0.75),
            Gradient.Stop(color: Color.hue(b.hue, s: 1, b: 0.5), location: 1),
        ]
        g.fill(Shapes.circle(.zero, r), with: .radialGradient(Gradient(stops: stops), center: light, startRadius: 0, endRadius: r * 1.6))
        // Coloured bounce light from below.
        var rimLight = Path()
        rimLight.addArc(center: .zero, radius: r * 0.86, startAngle: .degrees(35), endAngle: .degrees(145), clockwise: false)
        g.stroke(rimLight, with: .color(Color.hue(b.hue + 0.1, s: 0.5, b: 1, opacity: 0.45)),
                 style: StrokeStyle(lineWidth: r * 0.1, lineCap: .round))
        // Candy band
        var band = Path()
        band.addArc(center: .zero, radius: r * 0.62, startAngle: .degrees(200), endAngle: .degrees(320), clockwise: false)
        g.stroke(band, with: .color(Color.white.opacity(0.2)), style: StrokeStyle(lineWidth: r * 0.12, lineCap: .round))
        let spec = CGRect(x: -r * 0.6, y: -r * 0.68, width: r * 0.58, height: r * 0.34)
        let specGrad = Gradient(colors: [Color.white.opacity(0.9), Color.white.opacity(0.1)])
        g.fill(Path(ellipseIn: spec), with: .linearGradient(specGrad, startPoint: CGPoint(x: 0, y: spec.minY), endPoint: CGPoint(x: 0, y: spec.maxY)))
        g.fill(Shapes.circle(CGPoint(x: -r * 0.12, y: -r * 0.55), r * 0.06), with: .color(Color.white.opacity(0.95)))
        g.fill(Shapes.circle(CGPoint(x: r * 0.42, y: r * 0.45), r * 0.07), with: .color(Color.white.opacity(0.35)))
        g.stroke(Shapes.circle(.zero, r), with: .color(Color.white.opacity(0.2)), lineWidth: 1.5)
    }

    // Patterns

    private func drawTiles(_ gc: inout GraphicsContext) {
        guard !tiles.isEmpty else { return }
        let gap: CGFloat = max(4, tileSize * 0.06)
        for i in tiles.indices {
            let t = tiles[i]
            let c = tileCenter(i)
            let scale: CGFloat = 1 + 0.1 * t.flash
            let side: CGFloat = (tileSize - gap) * scale
            let rect = CGRect(x: c.x - side / 2, y: c.y - side / 2, width: side, height: side)
            let path = Path(roundedRect: rect, cornerRadius: side * 0.2)
            gc.fill(path.applying(CGAffineTransform(translationX: 0, y: side * 0.06)), with: .color(Color.black.opacity(0.25)))
            if t.pattern == 0 {
                gc.fill(path, with: .linearGradient(Gradient(colors: [Color.hue(t.hue, s: 0.4, b: 0.78), Color.hue(t.hue, s: 0.5, b: 0.58)]),
                                                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                gc.fill(Shapes.circle(c, side * 0.06), with: .color(Color.white.opacity(0.3)))
            } else {
                gc.fill(path, with: .linearGradient(Gradient(colors: [Color.hue(t.hue, s: 0.72, b: 1), Color.hue(t.hue + 0.06, s: 0.92, b: 0.85)]),
                                                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                var pg = gc
                pg.clip(to: path)
                drawPattern(&pg, t, rect)
            }
            var rg = gc
            rg.blendMode = .plusLighter
            // Ripple of colour from nearby taps
            let rip = rippleAt(t)
            if rip.1 > 0.02 {
                rg.fill(path, with: .color(Color.hue(rip.0, s: 0.7, b: 1, opacity: Double(rip.1) * 0.55)))
            }
            // A just-tapped tile glows in its own colour.
            if t.flash > 0.03 {
                rg.fill(path, with: .color(Color.hue(t.hue, s: 0.5, b: 1, opacity: Double(t.flash) * 0.35)))
            }
            // A slow wave of light rolls across the board on its own.
            if motion > 0 {
                let wave: CGFloat = max(0, sin(animT * 0.9 - CGFloat(t.col + t.row) * 0.55))
                let w4: CGFloat = wave * wave * wave * wave
                if w4 > 0.05 {
                    rg.fill(path, with: .color(Color.white.opacity(Double(w4) * 0.12)))
                }
            }
            // Gloss
            let glossRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.5)
            var gl = gc
            gl.clip(to: path)
            gl.fill(Path(glossRect), with: .linearGradient(Gradient(colors: [Color.white.opacity(0.3), Color.white.opacity(0)]),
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
