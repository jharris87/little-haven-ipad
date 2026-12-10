# Brief for writing a Little Haven activity (native SwiftUI, iPadOS 18)

Read first: `LITTLE_HAVEN_PROJECT_GUIDE.md` section 4 (the activity spec), then these files, which you must use and must NOT edit:
`LittleHaven/Support/Geometry.swift`, `Support/Theme.swift`, `Support/MultiTouchLayer.swift`, `Audio/SoundEngine.swift`, `Audio/SynthCore.swift` (VoiceKind / AmbienceKind enums), `Model/Activity.swift` (choice ids), `Model/AppModel.swift` (SensorySettings), `Play/PlayContext.swift`.

## Hard constraints
- There is NO Swift compiler here. The code is compiled later in the cloud by Xcode 26 with SWIFT_VERSION 5 (not Swift 6 strict concurrency). Write conservative, explicit, boring-to-compile Swift. Re-read every line for type errors before finishing.
- Avoid the "compiler unable to type-check this expression in reasonable time" error: break long arithmetic into `let` steps with explicit `CGFloat` types; keep SwiftUI `body` small; no giant ternary chains.
- Be careful with CGFloat vs Double vs Float: `Color.hue(_:)` takes Double, `SoundEngine.play(freq:)` takes Float, geometry is CGFloat. Convert explicitly.
- Name every top-level type with your activity prefix (e.g. `PondSim`, `PondFish`) or make it `private`/`fileprivate`. Do not add global functions, operators or extensions (they would collide with other files). Only the public view struct is non-private.
- Only use Apple frameworks (SwiftUI, UIKit). No assets or files: all art is drawn in `Canvas`, all sound is the live synth.

## Required shape
```swift
struct XxxView: View {
    let ctx: PlayContext
    @State private var sim = XxxSim()          // final class, NOT @Observable; mutated from Canvas + touches

    var body: some View {
        TimelineView(.animation(paused: ctx.paused)) { timeline in
            Canvas { gc, size in
                sim.update(now: timeline.date.timeIntervalSinceReferenceDate, size: size, ctx: ctx)
                sim.draw(&gc, size: size, now: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
        .overlay(MultiTouchLayer { e in if !ctx.paused { sim.touch(e, ctx: ctx) } })
        .onAppear { registerTools() }
        .onChange(of: ctx.choice) { _, _ in sim.reset(); registerTools() }
        .onDisappear { /* stop any loops */ }
    }
}
```
- `update` must use `SimClock` (in PlayContext.swift) for fixed 1/60 s steps, and lazily lay out the scene when `size` first becomes known or changes (rotation).
- Touch points from `MultiTouchLayer` are in the same coordinate space as the Canvas. Support up to 5 fingers keyed by `TouchEvent.id`.
- Respect `ctx.reduceMotion` (`ctx.motion` is 0 or 1): no automatic drifting/bouncing/scaling when true, but direct touch responses still work. Respect `ctx.paused` (TimelineView already stops; ignore touches).
- Tools: in `registerTools()` set `ctx.tools = [ToolItem(id:title:symbol:action:)]` (closures capture `sim`). Toggles use `isOn:`; call `ctx.bumpTools()` after toggling. Every activity needs at least "Start fresh"/"Clear" plus button alternatives to gestures named in the spec.
- Sounds: `SoundEngine.shared.play(.drop, freq: Music.freq(midi), gain: 0.6, pan: x/size.width*2-1)` etc. Use pentatonic notes (`Music.pentatonicNote`) so everything sounds musical together. Throttle drag-triggered sounds with a `Throttle` instance (Geometry.swift). Never play a sound on appear.
- Visual bar: this app must look stunning — saturated jewel/candy colors, glow (draw twice: a blurred wide layer via `gc.drawLayer { l in l.addFilter(.blur(radius: 12)); ... }` then a crisp core), `.plusLighter` blend for light, soft gradients (`.linearGradient`, `.radialGradient` GraphicsContext.Shading), gentle ambient life (floating motes, shimmer), juicy feedback on every touch (rings, bursts, particles). Bound all particle counts. Keep it calm and pleasant, never strobing.
- No scores, timers, or failure states.

Deliver only the files you were assigned. At the end, report: file names, public view names, and any assumption you made about the shared API.
