import SwiftUI

enum CompanionMood {
    case idle, wave, smile, cuddle
}

/// Pip: a soft round friend drawn entirely in code. Gently bobs and blinks unless still.
struct CompanionView: View {
    var settings: CompanionSettings
    var mood: CompanionMood = .idle
    var size: CGFloat = 80
    var still = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still || settings.presence == .still)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let moving = !(still || settings.presence == .still)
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
        let bob = CGFloat(sin(t * 2.0)) * w * 0.025
        let squash: CGFloat = mood == .cuddle ? 1.08 : 1 + CGFloat(sin(t * 2.0)) * 0.015
        let bodyW = w * 0.86 * squash
        let bodyH = w * 0.8 / squash
        let cx = sz.width / 2
        let cy = sz.height * 0.6 + bob
        let bodyRect = CGRect(x: cx - bodyW / 2, y: cy - bodyH / 2, width: bodyW, height: bodyH)

        // Shadow
        let shadowRect = CGRect(x: cx - bodyW * 0.38, y: sz.height * 0.6 + w * 0.39, width: bodyW * 0.76, height: w * 0.08)
        gc.fill(Path(ellipseIn: shadowRect), with: .color(.black.opacity(0.12)))

        // Accessory (behind head top)
        drawAccessory(&gc, top: CGPoint(x: cx, y: bodyRect.minY + w * 0.04), w: w, t: t)

        // Arms (wave lifts the right arm)
        let armY = cy + bodyH * 0.05
        let waveAngle: CGFloat = mood == .wave ? CGFloat(sin(t * 10)) * 0.5 - 1.1 : 0.4
        drawArm(&gc, at: CGPoint(x: bodyRect.minX + w * 0.04, y: armY), angle: .pi - 0.4, w: w, color: pal[1])
        drawArm(&gc, at: CGPoint(x: bodyRect.maxX - w * 0.04, y: armY), angle: waveAngle, w: w, color: pal[1])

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

        // Eyes (blink every ~4 s)
        let blinkPhase = t.truncatingRemainder(dividingBy: 4.2)
        let blink: CGFloat = blinkPhase < 0.12 ? 0.15 : 1
        let eyeY = cy - bodyH * 0.1
        let eyeDX = bodyW * 0.17
        let happy = mood == .smile || mood == .cuddle
        for side in [-1.0, 1.0] {
            let ex = cx + CGFloat(side) * eyeDX
            if happy {
                var arc = Path()
                arc.addArc(center: CGPoint(x: ex, y: eyeY + w * 0.02), radius: w * 0.045,
                           startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
                gc.stroke(arc, with: .color(Palette.ink), style: StrokeStyle(lineWidth: w * 0.03, lineCap: .round))
            } else {
                let eh = w * 0.1 * blink
                let eye = CGRect(x: ex - w * 0.038, y: eyeY - eh / 2, width: w * 0.076, height: eh)
                gc.fill(Path(ellipseIn: eye), with: .color(Palette.ink))
                if blink > 0.5 {
                    gc.fill(Shapes.circle(CGPoint(x: ex + w * 0.012, y: eyeY - w * 0.022), w * 0.014), with: .color(.white))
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
        var mouth = Path()
        let mw: CGFloat = happy || mood == .wave ? w * 0.1 : w * 0.06
        mouth.move(to: CGPoint(x: cx - mw / 2, y: eyeY + w * 0.085))
        mouth.addQuadCurve(to: CGPoint(x: cx + mw / 2, y: eyeY + w * 0.085),
                           control: CGPoint(x: cx, y: eyeY + w * (happy ? 0.16 : 0.12)))
        gc.stroke(mouth, with: .color(Palette.ink), style: StrokeStyle(lineWidth: w * 0.026, lineCap: .round))

        // Hearts when cuddling
        if mood == .cuddle {
            for i in 0..<3 {
                let fi = CGFloat(i)
                let p = CGPoint(x: cx + (fi - 1) * w * 0.3, y: bodyRect.minY - w * 0.02 - fi.truncatingRemainder(dividingBy: 2) * w * 0.08)
                gc.fill(Shapes.heart(center: p, size: w * 0.06), with: .color(Color(hex: 0xFF4D8D)))
            }
        }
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
            gc.fill(Shapes.star(center: c, outer: w * 0.11, inner: w * 0.05, rotation: sway), with: .color(Palette.gold))
        case .flower:
            let c = CGPoint(x: top.x + w * 0.16, y: top.y + w * 0.02)
            gc.fill(Shapes.flower(center: c, radius: w * 0.11, petals: 5, rotation: sway), with: .color(Color(hex: 0xFF7AC6)))
            gc.fill(Shapes.circle(c, w * 0.035), with: .color(Palette.gold))
        }
    }
}

/// Companion that reacts to taps: wave → smile → cuddle, settling after ~1.4 s. Silent, never pauses play.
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
            .contentShape(Rectangle())
            .onTapGesture {
                let moods: [CompanionMood] = [.wave, .smile, .cuddle]
                mood = moods[step % 3]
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
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Say hello to \(settings.name)")
    }
}
