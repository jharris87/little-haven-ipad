import AVFoundation
import UIKit

enum Instrument: String, Codable, CaseIterable {
    case chimes, wooden, harp

    var voice: VoiceKind {
        switch self {
        case .chimes: return .bell
        case .wooden: return .marimba
        case .harp: return .harp
        }
    }
}

/// Main-thread facade over the live synthesizer, with hall reverb and a soft echo.
final class SoundEngine: NSObject {
    static let shared = SoundEngine()

    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    private let delay = AVAudioUnitDelay()
    private var source: AVAudioSourceNode?
    private var core: SynthCore?
    private var started = false

    // Gates
    private(set) var effectsAllowed = true   // caregiver "Quiet game effects" off
    private(set) var tempMuted = false       // play toolbar mute
    private(set) var paused = false          // play paused
    private(set) var ceiling: Float = 0.75   // app sound ceiling
    private(set) var softer = false

    private var ambienceLevels: [AmbienceKind: Float] = [:]
    private var activityBeds: [AmbienceKind: Float] = [:]

    private override init() { super.init() }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        let sr = session.sampleRate > 0 ? session.sampleRate : 48000
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else { return }

        let core = SynthCore(sampleRate: Float(sr))
        self.core = core
        let src = AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard buffers.count > 0, let l = buffers[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            var r = l
            if buffers.count > 1, let rr = buffers[1].mData?.assumingMemoryBound(to: Float.self) { r = rr }
            core.render(frames: Int(frameCount), left: l, right: r)
            return noErr
        }
        source = src

        engine.attach(src)
        engine.attach(delay)
        engine.attach(reverb)
        engine.connect(src, to: delay, format: format)
        engine.connect(delay, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)

        reverb.loadFactoryPreset(.largeHall)
        reverb.wetDryMix = 30
        delay.delayTime = 0.34
        delay.feedback = 26
        delay.wetDryMix = 13
        delay.lowPassCutoff = 3800

        engine.prepare()
        do { try engine.start() } catch { print("Audio engine failed: \(error)") }
        started = true
        pushGains()

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handleInterruption(_:)),
                       name: AVAudioSession.interruptionNotification, object: session)
        nc.addObserver(self, selector: #selector(handleConfigChange(_:)),
                       name: .AVAudioEngineConfigurationChange, object: engine)
    }

    @objc private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .ended { resume() }
    }

    @objc private func handleConfigChange(_ note: Notification) {
        DispatchQueue.main.async { self.resume() }
    }

    func resume() {
        guard started, !engine.isRunning else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        engine.prepare()
        try? engine.start()
    }

    func suspend() {
        guard started else { return }
        engine.pause()
    }

    // MARK: Settings

    func configure(effects: Bool, ceilingIndex: Int, softer: Bool) {
        effectsAllowed = effects
        ceiling = [0.5, 0.75, 1.0][clamp(ceilingIndex, 0, 2)]
        self.softer = softer
        pushGains()
        if !activityBeds.isEmpty { applyActivityBeds() }
    }

    func setPlayGate(paused: Bool, muted: Bool) {
        self.paused = paused
        self.tempMuted = muted
        pushGains()
    }

    private func pushGains() {
        // Pause stops new game sounds at the trigger (see `play`); mute silences everything at once.
        let v: Float = tempMuted ? 0 : (softer ? 0.7 : 1)
        let a: Float = tempMuted ? 0 : 1
        core?.setGains(voices: v, ambience: a, master: ceiling)
    }

    // MARK: Playing

    var canPlayEffects: Bool { started && effectsAllowed && !tempMuted && !paused }

    /// Game sound effect. Respects quiet / mute / pause.
    func play(_ kind: VoiceKind, freq: Float, gain: Float = 1, pan: CGFloat = 0, param: Float = 0) {
        guard canPlayEffects, let core else { return }
        core.trigger(VoiceEvent(kind: kind, freq: freq, gain: gain, pan: Float(pan), param: param))
    }

    func note(_ instrument: Instrument, midi: Int, gain: Float = 0.8, pan: CGFloat = 0) {
        play(instrument.voice, freq: Music.freq(midi), gain: gain, pan: pan)
    }

    /// A game sound a little later (for arpeggios and layered moments). Respects quiet / mute / pause when it fires.
    func playLater(_ delay: TimeInterval, _ kind: VoiceKind, freq: Float, gain: Float = 1, pan: CGFloat = 0, param: Float = 0) {
        if delay <= 0 {
            play(kind, freq: freq, gain: gain, pan: pan, param: param)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.play(kind, freq: freq, gain: gain, pan: pan, param: param)
        }
    }

    /// The n-th note of a rising pentatonic run, for combos and streaks. It stops climbing after `span` steps.
    func comboNote(_ n: Int, base: Int = 72, span: Int = 10, kind: VoiceKind = .sparkle, gain: Float = 0.14, pan: CGFloat = 0) {
        let step = min(max(n, 0), max(span, 0))
        play(kind, freq: Music.freq(Music.pentatonicStep(step, base: base)), gain: gain, pan: pan)
    }

    /// A small cheerful flourish for finishing something in play (a full pop board, a matched pattern, a tune).
    func celebrate(base: Int = 72, pan: CGFloat = 0) {
        guard canPlayEffects else { return }
        play(.pad, freq: Music.freq(base - 12), gain: 0.16, pan: pan)
        let steps = [0, 2, 3, 5, 7]
        for (i, st) in steps.enumerated() {
            let m = Music.pentatonicStep(st, base: base)
            let d = Double(i) * 0.085
            let p = pan + CGFloat(i - 2) * 0.15
            playLater(d, .kalimba, freq: Music.freq(m), gain: 0.32, pan: p)
            if i % 2 == 0 {
                playLater(d + 0.02, .sparkle, freq: Music.freq(m + 12), gain: 0.09, pan: -p)
            }
        }
        playLater(0.48, .shimmer, freq: Music.freq(Music.pentatonicStep(10, base: base)), gain: 0.13, pan: pan)
    }

    private var lastUITime: TimeInterval = 0
    private var lastUIMidi: Int = -1

    /// Interface sounds (home taps, menus). They ignore play pause but respect quiet effects.
    func ui(_ kind: VoiceKind = .glass, midi: Int = 84, gain: Float = 0.35, pan: CGFloat = 0) {
        emitUI(kind, midi: midi, gain: gain, pan: pan, layered: true)
    }

    private func emitUI(_ kind: VoiceKind, midi: Int, gain: Float, pan: CGFloat, layered: Bool) {
        guard started, effectsAllowed, let core else { return }
        // The same note fired twice within a few milliseconds would only stack into a doubled, harsher attack.
        let now = CACurrentMediaTime()
        if midi == lastUIMidi && now - lastUITime < 0.04 { return }
        lastUITime = now
        lastUIMidi = midi
        core.trigger(VoiceEvent(kind: kind, freq: Music.freq(midi), gain: gain, pan: Float(pan), param: 0))
        // A whisper of shimmer an octave up gives every interface chime the same soft, airy finish.
        if layered {
            switch kind {
            case .glass, .bell, .sparkle:
                core.trigger(VoiceEvent(kind: .shimmer, freq: Music.freq(midi + 12), gain: gain * 0.12,
                                        pan: Float(-pan * 0.5), param: 0))
            default:
                break
            }
        }
    }

    /// A short rising arpeggio used for welcoming moments.
    func flourish(base: Int = 72, kind: VoiceKind = .sparkle) {
        let notes = [0, 4, 7, 12, 16]
        let gains: [Float] = [0.3, 0.28, 0.27, 0.27, 0.29]
        emitUI(.pad, midi: base - 12, gain: 0.14, pan: 0, layered: false)
        for (i, n) in notes.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.075) {
                self.emitUI(kind, midi: base + n, gain: gains[i], pan: CGFloat(i - 2) * 0.3, layered: false)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
            self.emitUI(.shimmer, midi: base + 24, gain: 0.12, pan: 0, layered: false)
        }
    }

    // MARK: Ambience

    func setAmbience(_ kind: AmbienceKind, on: Bool, level: Float = 1) {
        let l: Float = on ? level : 0
        ambienceLevels[kind] = l
        core?.setAmbience(kind, level: l)
    }

    func isAmbienceOn(_ kind: AmbienceKind) -> Bool { (ambienceLevels[kind] ?? 0) > 0 }

    func setTone(slot: Int, midi: Int, on: Bool) {
        core?.setTone(slot: slot, midi: midi, on: on)
    }

    /// Background bed for an activity (e.g. a pond, a night sky). Replaces every other non-music ambience,
    /// follows the "quiet game effects" setting, and is cleared by `stopAllPlaySounds()`.
    func setActivityAmbience(_ beds: [AmbienceKind: Float]) {
        activityBeds = beds
        applyActivityBeds()
    }

    private func applyActivityBeds() {
        let scale: Float = softer ? 0.75 : 1
        for k in AmbienceKind.allCases where k != .musicBed {
            let level: Float = effectsAllowed ? (activityBeds[k] ?? 0) * scale : 0
            ambienceLevels[k] = level
            core?.setAmbience(k, level: level)
        }
    }

    func stopAllPlaySounds() {
        activityBeds = [:]
        for k in AmbienceKind.allCases where k != .musicBed { setAmbience(k, on: false) }
        for s in 0..<SynthCore.toneSlots { setTone(slot: s, midi: 60, on: false) }
    }

    func setMusicBed(_ on: Bool) {
        setAmbience(.musicBed, on: on, level: 0.9)
    }
}

// MARK: - Musical helpers for game sounds

extension Music {
    /// MIDI note `step` pentatonic degrees above `base` (base should be a C). Negative steps go down.
    static func pentatonicStep(_ step: Int, base: Int = 60) -> Int {
        let n = pentatonic.count
        let o = step >= 0 ? step / n : -((-step + n - 1) / n)
        let d = step - o * n
        return base + 12 * o + pentatonic[d]
    }

    /// Moves a MIDI note by `steps` degrees along C major pentatonic (snapping down onto the scale first).
    static func pentatonicShift(_ midi: Int, by steps: Int) -> Int {
        let pc = ((midi % 12) + 12) % 12
        var idx = 0
        for (k, p) in pentatonic.enumerated() where p <= pc { idx = k }
        return pentatonicStep(idx + steps, base: midi - pc)
    }
}

/// Counts quick successive hits (combos). `hit()` returns 0 for the first hit, then 1, 2, 3...
/// while hits keep landing within `window` seconds of each other.
final class SoundStreak {
    private var count: Int = -1
    private var last: TimeInterval = -100
    let window: TimeInterval

    init(window: TimeInterval = 1.2) {
        self.window = window
    }

    @discardableResult
    func hit() -> Int {
        let now = CACurrentMediaTime()
        if now - last > window { count = 0 } else { count += 1 }
        last = now
        return count
    }

    func reset() {
        count = -1
        last = -100
    }
}

// MARK: - Speech for My Voice

final class Speaker {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()

    func say(_ text: String) {
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.rate = 0.46
        u.pitchMultiplier = 1.08
        u.volume = 1
        u.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        synth.speak(u)
    }
}

// MARK: - Haptics (most iPads have no motor; this is harmless there)

enum Haptics {
    static var enabled = true
    private static let light = UIImpactFeedbackGenerator(style: .soft)
    private static var last: TimeInterval = 0

    static func tap() {
        guard enabled else { return }
        let now = CACurrentMediaTime()
        guard now - last > 0.06 else { return }
        last = now
        light.impactOccurred(intensity: 0.6)
    }
}
