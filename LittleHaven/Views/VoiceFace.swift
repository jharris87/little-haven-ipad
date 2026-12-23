import SwiftUI

/// The symbol for a My Voice word: a drawn feelings face for "mood:" symbols,
/// otherwise an SF Symbol.
struct VoiceSymbol: View {
    let phrase: Phrase
    var size: CGFloat

    var body: some View {
        if let mood = phrase.mood {
            VoiceFaceView(mood: mood, size: size * 1.25)
        } else {
            Image(systemName: phrase.symbol)
                .font(.system(size: size, weight: .bold))
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        }
    }
}

/// A friendly, expressive face drawn with shapes (SF Symbols has no sad or angry faces).
struct VoiceFaceView: View {
    let mood: VoiceMood
    var size: CGFloat = 60

    var body: some View {
        Canvas { ctx, canvasSize in
            VoiceFacePainter.draw(mood, in: &ctx, size: canvasSize)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
        .accessibilityHidden(true)
    }
}

enum VoiceFacePainter {
    private enum Eyes { case open, wide, happyArc, calmArc, sleepy, wink, swirl, hearts }
    private enum Mouth { case smile, grin, tongue, flat, frown, wavy, oh, small }
    private enum Brows { case none, angry, worried }

    private struct Spec {
        var face: Color
        var eyes: Eyes
        var mouth: Mouth
        var brows: Brows = .none
        var blush = false
        var tear = false
        var sweat = false
        var zzz = false
    }

    private static let sunny = Color(hex: 0xFFD84D)
    private static let ink = Color(hex: 0x3B2A1E)
    private static let pink = Color(hex: 0xFF7FA8)
    private static let tearBlue = Color(hex: 0x6CC8FF)

    private static func spec(_ m: VoiceMood) -> Spec {
        switch m {
        case .happy: return Spec(face: sunny, eyes: .open, mouth: .grin, blush: true)
        case .excited: return Spec(face: Color(hex: 0xFFCF3D), eyes: .happyArc, mouth: .grin, blush: true)
        case .calm: return Spec(face: Color(hex: 0xFFE38A), eyes: .calmArc, mouth: .smile, blush: true)
        case .silly: return Spec(face: sunny, eyes: .wink, mouth: .tongue, blush: true)
        case .loved: return Spec(face: Color(hex: 0xFFD45C), eyes: .hearts, mouth: .smile, blush: true)
        case .okay: return Spec(face: sunny, eyes: .open, mouth: .flat)
        case .sad: return Spec(face: Color(hex: 0xFFDB73), eyes: .open, mouth: .frown, brows: .worried, tear: true)
        case .worried: return Spec(face: Color(hex: 0xFFDF80), eyes: .open, mouth: .wavy, brows: .worried, sweat: true)
        case .scared: return Spec(face: Color(hex: 0xFFE7A6), eyes: .wide, mouth: .oh, brows: .worried, sweat: true)
        case .angry: return Spec(face: Color(hex: 0xFF946B), eyes: .open, mouth: .frown, brows: .angry)
        case .frustrated: return Spec(face: Color(hex: 0xFFB866), eyes: .open, mouth: .wavy, brows: .angry)
        case .tired: return Spec(face: Color(hex: 0xFFE08F), eyes: .sleepy, mouth: .small, zzz: true)
        case .overwhelmed: return Spec(face: Color(hex: 0xFFC97A), eyes: .swirl, mouth: .wavy, sweat: true)
        case .sick: return Spec(face: Color(hex: 0xBDE878), eyes: .sleepy, mouth: .wavy)
        }
    }

    static func draw(_ mood: VoiceMood, in ctx: inout GraphicsContext, size: CGSize) {
        let s = spec(mood)
        let r = min(size.width, size.height) * 0.47
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        drawHead(s, ctx: &ctx, c: c, r: r)
        if s.blush { drawBlush(ctx: &ctx, c: c, r: r) }
        drawEyes(s.eyes, ctx: &ctx, c: c, r: r)
        drawBrows(s.brows, ctx: &ctx, c: c, r: r)
        drawMouth(s.mouth, ctx: &ctx, c: c, r: r)
        if s.tear { drawDrop(ctx: &ctx, at: CGPoint(x: c.x - r * 0.36, y: c.y + r * 0.2), size: r * 0.16) }
        if s.sweat { drawDrop(ctx: &ctx, at: CGPoint(x: c.x + r * 0.62, y: c.y - r * 0.5), size: r * 0.14) }
        if s.zzz { drawZzz(ctx: &ctx, c: c, r: r) }
    }

    private static func line(_ w: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round)
    }

    private static func drawHead(_ s: Spec, ctx: inout GraphicsContext, c: CGPoint, r: CGFloat) {
        let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        let head = Path(ellipseIn: rect)
        let gradient = Gradient(colors: [s.face.mix(with: .white, by: 0.3), s.face])
        ctx.fill(head, with: .linearGradient(gradient,
                                             startPoint: CGPoint(x: c.x, y: c.y - r),
                                             endPoint: CGPoint(x: c.x, y: c.y + r)))
        ctx.stroke(Path(ellipseIn: rect.insetBy(dx: r * 0.03, dy: r * 0.03)),
                   with: .color(Color.black.opacity(0.12)), lineWidth: r * 0.06)
        let shine = CGRect(x: c.x - r * 0.58, y: c.y - r * 0.84, width: r * 0.62, height: r * 0.3)
        ctx.fill(Path(ellipseIn: shine), with: .color(Color.white.opacity(0.4)))
    }

    private static func drawBlush(ctx: inout GraphicsContext, c: CGPoint, r: CGFloat) {
        for side in [CGFloat(-1), CGFloat(1)] {
            let rect = CGRect(x: c.x + side * r * 0.56 - r * 0.15, y: c.y + r * 0.16, width: r * 0.3, height: r * 0.16)
            ctx.fill(Path(ellipseIn: rect), with: .color(pink.opacity(0.5)))
        }
    }

    private static func drawEyes(_ eyes: Eyes, ctx: inout GraphicsContext, c: CGPoint, r: CGFloat) {
        let ey = c.y - r * 0.12
        let left = CGPoint(x: c.x - r * 0.34, y: ey)
        let right = CGPoint(x: c.x + r * 0.34, y: ey)
        switch eyes {
        case .wink:
            openEye(ctx: &ctx, at: left, r: r)
            arcEye(ctx: &ctx, at: right, r: r, up: true)
        default:
            for p in [left, right] { oneEye(eyes, ctx: &ctx, at: p, r: r) }
        }
    }

    private static func oneEye(_ eyes: Eyes, ctx: inout GraphicsContext, at p: CGPoint, r: CGFloat) {
        switch eyes {
        case .open, .wink:
            openEye(ctx: &ctx, at: p, r: r)
        case .wide:
            let white = CGRect(x: p.x - r * 0.16, y: p.y - r * 0.16, width: r * 0.32, height: r * 0.32)
            ctx.fill(Path(ellipseIn: white), with: .color(.white))
            ctx.stroke(Path(ellipseIn: white), with: .color(ink), lineWidth: r * 0.035)
            let pupil = CGRect(x: p.x - r * 0.075, y: p.y - r * 0.06, width: r * 0.15, height: r * 0.15)
            ctx.fill(Path(ellipseIn: pupil), with: .color(ink))
        case .happyArc:
            arcEye(ctx: &ctx, at: p, r: r, up: true)
        case .calmArc:
            arcEye(ctx: &ctx, at: p, r: r, up: false)
        case .sleepy:
            var lid = Path()
            lid.move(to: CGPoint(x: p.x - r * 0.13, y: p.y + r * 0.02))
            lid.addQuadCurve(to: CGPoint(x: p.x + r * 0.13, y: p.y + r * 0.02),
                             control: CGPoint(x: p.x, y: p.y + r * 0.08))
            ctx.stroke(lid, with: .color(ink), style: line(r * 0.07))
        case .swirl:
            var spiral = Path()
            let turns = 40
            for i in 0...turns {
                let t = CGFloat(i) / CGFloat(turns)
                let a = t * CGFloat.pi * 5
                let rr = r * (0.02 + 0.13 * t)
                let pt = CGPoint(x: p.x + cos(a) * rr, y: p.y + sin(a) * rr)
                if i == 0 { spiral.move(to: pt) } else { spiral.addLine(to: pt) }
            }
            ctx.stroke(spiral, with: .color(ink), style: line(r * 0.045))
        case .hearts:
            ctx.fill(Shapes.heart(center: CGPoint(x: p.x, y: p.y - r * 0.02), size: r * 0.14),
                     with: .color(Color(hex: 0xFF3D6E)))
        }
    }

    private static func openEye(ctx: inout GraphicsContext, at p: CGPoint, r: CGFloat) {
        let eye = CGRect(x: p.x - r * 0.085, y: p.y - r * 0.12, width: r * 0.17, height: r * 0.24)
        ctx.fill(Path(ellipseIn: eye), with: .color(ink))
        let glint = CGRect(x: p.x - r * 0.05, y: p.y - r * 0.09, width: r * 0.07, height: r * 0.07)
        ctx.fill(Path(ellipseIn: glint), with: .color(.white))
    }

    private static func arcEye(ctx: inout GraphicsContext, at p: CGPoint, r: CGFloat, up: Bool) {
        var arc = Path()
        let y = up ? p.y + r * 0.04 : p.y - r * 0.02
        arc.move(to: CGPoint(x: p.x - r * 0.12, y: y))
        arc.addQuadCurve(to: CGPoint(x: p.x + r * 0.12, y: y),
                         control: CGPoint(x: p.x, y: up ? p.y - r * 0.15 : p.y + r * 0.11))
        ctx.stroke(arc, with: .color(ink), style: line(r * 0.07))
    }

    private static func drawBrows(_ brows: Brows, ctx: inout GraphicsContext, c: CGPoint, r: CGFloat) {
        let by = c.y - r * 0.4
        var path = Path()
        switch brows {
        case .none:
            return
        case .angry:
            path.move(to: CGPoint(x: c.x - r * 0.52, y: by - r * 0.06))
            path.addLine(to: CGPoint(x: c.x - r * 0.18, y: by + r * 0.07))
            path.move(to: CGPoint(x: c.x + r * 0.52, y: by - r * 0.06))
            path.addLine(to: CGPoint(x: c.x + r * 0.18, y: by + r * 0.07))
        case .worried:
            path.move(to: CGPoint(x: c.x - r * 0.52, y: by + r * 0.05))
            path.addLine(to: CGPoint(x: c.x - r * 0.2, y: by - r * 0.07))
            path.move(to: CGPoint(x: c.x + r * 0.52, y: by + r * 0.05))
            path.addLine(to: CGPoint(x: c.x + r * 0.2, y: by - r * 0.07))
        }
        ctx.stroke(path, with: .color(ink), style: line(r * 0.07))
    }

    private static func drawMouth(_ mouth: Mouth, ctx: inout GraphicsContext, c: CGPoint, r: CGFloat) {
        let my = c.y + r * 0.36
        let mw = r * 0.32
        switch mouth {
        case .smile:
            ctx.stroke(curve(c.x, my - r * 0.04, mw, bend: r * 0.3), with: .color(ink), style: line(r * 0.08))
        case .tongue:
            let tongue = CGRect(x: c.x - r * 0.02, y: my + r * 0.06, width: r * 0.2, height: r * 0.22)
            ctx.fill(Path(roundedRect: tongue, cornerRadius: r * 0.1), with: .color(pink))
            ctx.stroke(curve(c.x, my - r * 0.04, mw, bend: r * 0.28), with: .color(ink), style: line(r * 0.08))
        case .grin:
            var p = Path()
            p.move(to: CGPoint(x: c.x - mw, y: my - r * 0.06))
            p.addLine(to: CGPoint(x: c.x + mw, y: my - r * 0.06))
            p.addQuadCurve(to: CGPoint(x: c.x - mw, y: my - r * 0.06), control: CGPoint(x: c.x, y: my + r * 0.44))
            p.closeSubpath()
            ctx.fill(p, with: .color(ink))
            let tongue = CGRect(x: c.x - r * 0.13, y: my + r * 0.07, width: r * 0.26, height: r * 0.1)
            ctx.fill(Path(ellipseIn: tongue), with: .color(pink))
        case .flat:
            var p = Path()
            p.move(to: CGPoint(x: c.x - r * 0.22, y: my + r * 0.04))
            p.addLine(to: CGPoint(x: c.x + r * 0.22, y: my + r * 0.04))
            ctx.stroke(p, with: .color(ink), style: line(r * 0.08))
        case .frown:
            ctx.stroke(curve(c.x, my + r * 0.14, mw * 0.8, bend: -r * 0.24), with: .color(ink), style: line(r * 0.08))
        case .wavy:
            var p = Path()
            let steps = 24
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let x = c.x - mw + t * mw * 2
                let y = my + r * 0.06 + sin(t * CGFloat.pi * 4) * r * 0.045
                if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.stroke(p, with: .color(ink), style: line(r * 0.07))
        case .oh:
            let rect = CGRect(x: c.x - r * 0.11, y: my - r * 0.06, width: r * 0.22, height: r * 0.28)
            ctx.fill(Path(ellipseIn: rect), with: .color(ink))
        case .small:
            let rect = CGRect(x: c.x - r * 0.08, y: my, width: r * 0.16, height: r * 0.12)
            ctx.fill(Path(ellipseIn: rect), with: .color(ink))
        }
    }

    /// A curve from (cx - halfWidth, y) to (cx + halfWidth, y). Positive bend smiles, negative frowns.
    private static func curve(_ cx: CGFloat, _ y: CGFloat, _ halfWidth: CGFloat, bend: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: cx - halfWidth, y: y))
        p.addQuadCurve(to: CGPoint(x: cx + halfWidth, y: y), control: CGPoint(x: cx, y: y + bend))
        return p
    }

    private static func drawDrop(ctx: inout GraphicsContext, at p: CGPoint, size s: CGFloat) {
        var drop = Path()
        drop.move(to: CGPoint(x: p.x, y: p.y - s))
        drop.addQuadCurve(to: CGPoint(x: p.x, y: p.y + s * 0.7), control: CGPoint(x: p.x + s * 1.1, y: p.y + s * 0.5))
        drop.addQuadCurve(to: CGPoint(x: p.x, y: p.y - s), control: CGPoint(x: p.x - s * 1.1, y: p.y + s * 0.5))
        drop.closeSubpath()
        ctx.fill(drop, with: .color(tearBlue))
        let glint = CGRect(x: p.x - s * 0.3, y: p.y, width: s * 0.3, height: s * 0.3)
        ctx.fill(Path(ellipseIn: glint), with: .color(Color.white.opacity(0.7)))
    }

    private static func drawZzz(ctx: inout GraphicsContext, c: CGPoint, r: CGFloat) {
        let z = Text("z")
            .font(.system(size: r * 0.42, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(hex: 0x5B6CFF))
        ctx.draw(z, at: CGPoint(x: c.x + r * 0.78, y: c.y - r * 0.8))
        let small = Text("z")
            .font(.system(size: r * 0.28, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(hex: 0x5B6CFF))
        ctx.draw(small, at: CGPoint(x: c.x + r * 0.5, y: c.y - r * 1.0))
    }
}
