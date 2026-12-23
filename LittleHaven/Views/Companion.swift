import SwiftUI

enum CompanionMood {
    case idle, wave, smile, cuddle, sleepy
}

/// Pip: a soft round friend drawn entirely in code. Gently breathes, bobs, blinks and looks
/// around unless still.
struct CompanionView: View {
    var settings: CompanionSettings
    var mood: CompanionMood = .idle
    var size: CGFloat = 80
    var still = false

    var body: some View {
        let moving = !(still || settings.presence == .still)
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !moving)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { gc, sz in
                draw(&gc, sz, t: moving ? t : 0)
            }
            .frame(width: size, height: size * 1.15)
        }
        .accessibilityElement()
        .accessibilityLabel(settings.name)
    }

    private func draw(_ gc: inout GraphicsContext, _ sz: CGSize, t: Double) {
        let w = sz.width
        let pal = settings.palette
        let breathe = CGFloat(sin(t * 1.6))
        let bob = mood == .sleepy ? breathe * w * 0.012 : CGFloat(sin(t * 2.0)) * w * 0.025
        let squash: CGFloat = mood == .cuddle ? 1.08 : 1 + breathe * 0.02
        let bodyW = w * 0.86 * squash
        let bodyH = w * 0.8 / squash
        let cx = sz.width / 2
        let cy = sz.height * 0.6 + bob
        let bodyRect = CGRect(x: cx - bodyW / 2, y: cy - bodyH / 2, width: bodyW, height: bodyH)

        // Soft halo so Pip glows a little against any background.
        let haloR = w * 0.58
        gc.fill(Shapes.circle(CGPoint(x: cx, y: cy), haloR),
                with: .radialGradient(Gradient(colors: [pal[0].opacity(0.35), pal[0].opacity(0)]),
                                      center: CGPoint(x: cx, y: cy), startRadius: w * 0.2, endRadius: haloR))

        // Shadow
        let shadowRect = CGRect(x: cx - bodyW * 0.38, y: sz.height * 0.6 + w * 0.39, width: bodyW * 0.76, height: w * 0.08)
        gc.fill(Path(ellipseIn: shadowRect), with: .color(.black.opacity(0.12)))

        // Feet
        for side in [-1.0, 1.0] {
            let fx = cx + CGFloat(side) * bodyW * 0.2
            let foot = CGRect(x: fx - w * 0.08, y: bodyRect.maxY - w * 0.06, width: w * 0.16, height: w * 0.09)
            gc.fill(Path(ellipseIn: foot), with: .color(pal[1]))
        }

        // Accessory (behind head top)
        drawAccessory(&gc, top: CGPoint(x: cx, y: bodyRect.minY + w * 0.04), w: w, t: t)

        // Arms (wave lifts the right arm, cuddle hugs both in)
        let armY = cy + bodyH * 0.05
        let rightAngle: CGFloat
        let leftAngle: CGFloat
        switch mood {
        case .wave:
            rightAngle = CGFloat(sin(t * 10)) * 0.5 - 1.1
            leftAngle = .pi - 0.4
        case .cuddle:
            rightAngle = 2.2
            leftAngle = .pi - 2.2
        default:
            rightAngle = 0.4 + breathe * 0.06
            leftAngle = .pi - 0.4 - breathe * 0.06
        }
        drawArm(&gc, at: CGPoint(x: bodyRect.minX + w * 0.04, y: armY), angle: leftAngle, w: w, color: pal[1])
        drawArm(&gc, at: CGPoint(x: bodyRect.maxX - w * 0.04, y: armY), angle: rightAngle, w: w, color: pal[1])

        // Body
        let body = Path(roundedRect: bodyRect, cornerSize: CGSize(width: bodyW * 0.48, height: bodyH * 0.5), style: .continuous)
        gc.fill(body, with: .linearGradient(Gradient(colors: [pal[0], pal[1]]),
                                            startPoint: CGPoint(x: cx, y: bodyRect.minY),
                                            endPoint: CGPoint(x: cx, y: bodyRect.maxY)))
        // Gloss
        let gloss = CGRect(x: bodyRect.minX + bodyW * 0.16, y: bodyRect.minY + bodyH * 0.08, width: bodyW * 0.36, height: bodyH * 0.2)
        gc.fill(Path(ellipseIn: gloss), with: .color(.white.opacity(0.45)))
        // Belly
        let belly = CGRect(x: cx - bodyW * 0.26, y: cy + bodyH * 0.05, width: bodyW * 0.52, height: bodyH * 0.36)
        gc.fill(Path(ellipseIn: belly), with: .color(.white.opacity(0.28)))

        drawFace(&gc, cx: cx, cy: cy, bodyW: bodyW, bodyH: bodyH, w: w, t: t)

        // Hearts float up when cuddling
        if mood == .cuddle {
            for i in 0..<3 {
                let fi = CGFloat(i)
                let rise = CGFloat((t * 0.8 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1))
                let p = CGPoint(x: cx + (fi - 1) * w * 0.3, y: bodyRect.minY - w * 0.02 - rise * w * 0.18)
                gc.fill(Shapes.heart(center: p, size: w * 0.06), with: .color(Color(hex: 0xFF4D8D).opacity(Double(1 - rise * 0.6))))
            }
        }
        // Little sparkles when smiling
        if mood == .smile || mood == .wave {
            for i in 0..<3 {
                let a = t * 1.5 + Double(i) * 2.1
                let p = CGPoint(x: cx + CGFloat(cos(a)) * w * 0.5, y: cy - bodyH * 0.2 + CGFloat(sin(a)) * w * 0.2)
                gc.fill(Shapes.sparkle(center: p, size: w * 0.05, rotation: CGFloat(a)), with: .color(Palette.gold))
            }
        }
        // Soft Z's when sleepy
        if mood == .sleepy {
            for i in 0..<2 {
                let rise = CGFloat((t * 0.25 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1))
                let p = CGPoint(x: bodyRect.maxX - w * 0.02 + rise * w * 0.12, y: bodyRect.minY - rise * w * 0.25)
                let r = CGRect(x: p.x, y: p.y, width: w * 0.08 * (0.6 + rise), height: w * 0.08 * (0.6 + rise))
                var z = Path()
                z.move(to: CGPoint(x: r.minX, y: r.minY))
                z.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                z.addLine(to: CGPoint(x: r.minX, y: r.maxY))
                z.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                gc.stroke(z, with: .color(.white.opacity(Double(1 - rise))), style: StrokeStyle(lineWidth: w * 0.018, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private func drawFace(_ gc: inout GraphicsContext, cx: CGFloat, cy: CGFloat, bodyW: CGFloat, bodyH: CGFloat, w: CGFloat, t: Double) {
        // Eyes (blink every ~4 s; drift gently to look around)
        let blinkPhase = t.truncatingRemainder(dividingBy: 4.2)
        let blink: CGFloat = blinkPhase < 0.12 ? 0.15 : 1
        let lookX = CGFloat(sin(t * 0.37) * 0.6 + sin(t * 0.13) * 0.4) * w * 0.018
        let lookY = CGFloat(cos(t * 0.29)) * w * 0.008
        let eyeY = cy - bodyH * 0.1
        let eyeDX = bodyW * 0.17
        let happy = mood == .smile || mood == .cuddle
        for side in [-1.0, 1.0] {
            let ex = cx + CGFloat(side) * eyeDX
            if mood == .sleepy {
                var arc = Path()
                arc.addArc(center: CGPoint(x: ex, y: eyeY - w * 0.01), radius: w * 0.04,
                           startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false)
                gc.stroke(arc, with: .color(Palette.ink), style: StrokeStyle(lineWidth: w * 0.026, lineCap: .round))
            } else if happy {
                var arc = Path()
                arc.addArc(center: CGPoint(x: ex, y: eyeY + w * 0.02), radius: w * 0.045,
                           startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
                gc.stroke(arc, with: .color(Palette.ink), style: StrokeStyle(lineWidth: w * 0.03, lineCap: .round))
            } else {
                let eh = w * 0.1 * blink
                let px = ex + lookX
                let py = eyeY + lookY
                let eye = CGRect(x: px - w * 0.038, y: py - eh / 2, width: w * 0.076, height: eh)
                gc.fill(Path(ellipseIn: eye), with: .color(Palette.ink))
                if blink > 0.5 {
                    gc.fill(Shapes.circle(CGPoint(x: px + w * 0.012, y: py - w * 0.022), w * 0.014), with: .color(.white))
                }
            }
        }
        // Cheeks
        for side in [-1.0, 1.0] {
            let c = CGPoint(x: cx + CGFloat(side) * bodyW * 0.3, y: eyeY + w * 0.08)
            gc.fill(Path(ellipseIn: CGRect(x: c.x - w * 0.055, y: c.y - w * 0.03, width: w * 0.11, height: w * 0.06)),
                    with: .color(Color(hex: 0xFF6FA5).opacity(mood == .cuddle ? 0.75 : 0.45)))
        }
        // Mouth
        if mood == .sleepy {
            let m = CGRect(x: cx - w * 0.025, y: eyeY + w * 0.08, width: w * 0.05, height: w * 0.04)
            gc.fill(Path(ellipseIn: m), with: .color(Palette.ink.opacity(0.7)))
            return
        }
        var mouth = Path()
        let mw: CGFloat = happy || mood == .wave ? w * 0.1 : w * 0.06
        mouth.move(to: CGPoint(x: cx - mw / 2, y: eyeY + w * 0.085))
        mouth.addQuadCurve(to: CGPoint(x: cx + mw / 2, y: eyeY + w * 0.085),
                           control: CGPoint(x: cx, y: eyeY + w * (happy ? 0.16 : 0.12)))
        gc.stroke(mouth, with: .color(Palette.ink), style: StrokeStyle(lineWidth: w * 0.026, lineCap: .round))
    }

    private func drawArm(_ gc: inout GraphicsContext, at p: CGPoint, angle: CGFloat, w: CGFloat, color: Color) {
        let len = w * 0.2
        let end = CGPoint(x: p.x + cos(angle) * len, y: p.y + sin(angle) * len)
        var path = Path()
        path.move(to: p)
        path.addLine(to: end)
        gc.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: w * 0.1, lineCap: .round))
    }

    private func drawAccessory(_ gc: inout GraphicsContext, top: CGPoint, w: CGFloat, t: Double) {
        let sway = CGFloat(sin(t * 1.6)) * 0.15
        switch settings.accessory {
        case .sprout:
            var stem = Path()
            stem.move(to: top)
            let tip = CGPoint(x: top.x + sway * w * 0.3, y: top.y - w * 0.16)
            stem.addQuadCurve(to: tip, control: CGPoint(x: top.x - w * 0.04, y: top.y - w * 0.08))
            gc.stroke(stem, with: .color(Color(hex: 0x2FA84F)), style: StrokeStyle(lineWidth: w * 0.03, lineCap: .round))
            for side in [-1.0, 1.0] {
                let s = CGFloat(side)
                let leafRect = CGRect(x: -w * 0.08, y: -w * 0.04, width: w * 0.16, height: w * 0.08)
                let tr = CGAffineTransform(translationX: tip.x + s * w * 0.07, y: tip.y)
                    .rotated(by: s * -0.5 + sway)
                gc.fill(Path(ellipseIn: leafRect).applying(tr), with: .color(Color(hex: 0x4ED46B)))
            }
        case .star:
            let c = CGPoint(x: top.x + sway * w * 0.1, y: top.y - w * 0.1)
            gc.fill(Shapes.circle(c, w * 0.16), with: .color(Palette.gold.opacity(0.22)))
            gc.fill(Shapes.star(center: c, outer: w * 0.11, inner: w * 0.05, rotation: sway), with: .color(Palette.gold))
        case .flower:
            let c = CGPoint(x: top.x + w * 0.16, y: top.y + w * 0.02)
            gc.fill(Shapes.flower(center: c, radius: w * 0.11, petals: 5, rotation: sway), with: .color(Color(hex: 0xFF7AC6)))
            gc.fill(Shapes.circle(c, w * 0.035), with: .color(Palette.gold))
        default:
            // Any accessory added later draws nothing until it has art here.
            break
        }
    }
}

/// Companion that reacts to taps: wave → smile → cuddle with a little hop and a soft chirp,
/// settling after ~1.4 s. Never pauses play.
struct TappableCompanion: View {
    var settings: CompanionSettings
    var size: CGFloat
    var still = false
    @State private var mood: CompanionMood = .idle
    @State private var step = 0
    @State private var resetToken = 0
    @State private var pop = false

    var body: some View {
        CompanionView(settings: settings, mood: mood, size: size, still: still)
            .scaleEffect(pop && !still ? 1.12 : 1)
            .offset(y: pop && !still ? -size * 0.08 : 0)
            .contentShape(Rectangle())
            .onTapGesture { react() }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Say hello to \(settings.name)")
    }

    private func react() {
        let moods: [CompanionMood] = [.wave, .smile, .cuddle]
        mood = moods[step % 3]
        // A tiny, soft chirp that climbs a little with each tap.
        let notes = [79, 84, 88]
        SoundEngine.shared.ui(.kalimba, midi: notes[step % 3], gain: 0.2)
        if mood == .cuddle {
            SoundEngine.shared.ui(.shimmer, midi: 91, gain: 0.08)
        }
        Haptics.tap()
        step += 1
        withAnimation(.spring(response: 0.25, dampingFraction: 0.45)) { pop = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { pop = false }
        }
        resetToken += 1
        let token = resetToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if token == resetToken { mood = .idle }
        }
    }
}
