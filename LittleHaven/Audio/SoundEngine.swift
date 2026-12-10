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

    /// Interface sounds (home taps, menus). They ignore play pause but respect quiet effects.
    func ui(_ kind: VoiceKind = .glass, midi: Int = 84, gain: Float = 0.35, pan: CGFloat = 0) {
        guard started, effectsAllowed, let core else { return }
        core.trigger(VoiceEvent(kind: kind, freq: Music.freq(midi), gain: gain, pan: Float(pan), param: 0))
    }

    /// A short rising arpeggio used for welcoming moments.
    func flourish(base: Int = 72, kind: VoiceKind = .sparkle) {
        let notes = [0, 4, 7, 12, 16]
        for (i, n) in notes.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.075) {
                self.ui(kind, midi: base + n, gain: 0.3, pan: CGFloat(i - 2) * 0.3)
            }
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

    func stopAllPlaySounds() {
        for k in AmbienceKind.allCases where k != .musicBed { setAmbience(k, on: false) }
        for s in 0..<SynthCore.toneSlots { setTone(slot: s, midi: 60, on: false) }
    }

    func setMusicBed(_ on: Bool) {
        setAmbience(.musicBed, on: on, level: 0.9)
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
