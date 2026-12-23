import Foundation
import os

/// Every sound in Little Haven is synthesized live. Nothing is a recording.
/// New cases are always appended so existing raw values never change.
enum VoiceKind: Int32 {
    case bell = 0      // crystal chime (modal bell with real inharmonic partials)
    case marimba       // wooden keys
    case harp          // plucked string (Karplus-Strong)
    case pad           // soft warm breathy tone
    case sparkle       // bright tiny bell
    case pop           // bubble pop
    case drop          // water droplet "bloop"
    case grain         // sand grain hiss (param = duration, default 0.12 s)
    case squish        // slime squelch (param = duration)
    case click         // fidget dome click
    case twang         // elastic band (param = stretch 0...1, more stretch = more bend)
    case tick          // wheel tick
    case whoosh        // airy swish (param = duration)
    case thump         // soft ball bounce
    case glass         // UI chime
    case kalimba       // soft thumb piano
    case plink         // water plink: a tiny bubble that glides up onto its note
    case shimmer       // glassy shimmer cluster with a soft swell
    case tok           // soft wooden "tok"
    case boom          // gentle low boom for big moments (with an octave small speakers can play)
    case fizz          // tiny bubbly fizz (param = duration, default 0.6 s)
    case musicBox      // music-box comb tine
    case chime         // tubular wind chime
}

struct VoiceEvent {
    var kind: VoiceKind = .bell
    var freq: Float = 440
    var gain: Float = 1
    var pan: Float = 0
    var param: Float = 0
}

/// Continuous soundscapes. New cases are appended (musicBed keeps its raw value).
enum AmbienceKind: Int, CaseIterable {
    case rain = 0, wind, brook, birds, crickets, river, musicBed, pond, night
    case ocean, heartbeat, windChimes, musicBox, pinkNoise, brownNoise
}

private let TAU: Float = 2 * .pi

struct Voice {
    var active = false
    var kind: Int32 = 0
    var freq: Float = 440
    var gain: Float = 1
    var panL: Float = 0.707
    var panR: Float = 0.707
    var param: Float = 0
    var t: Float = 0
    var dur: Float = 1
    var ph1: Float = 0
    var ph2: Float = 0
    var ph3: Float = 0
    var ph4: Float = 0
    var ph5: Float = 0
    var lp: Float = 0
    var bp: Float = 0
    var lpB: Float = 0
    var bpB: Float = 0
    var toneLp: Float = 0      // gentle output smoothing filter state
    var toneK: Float = 1       // its coefficient (1 = fully open)
    var side: Float = 0        // stereo "side" signal of the last sample (already gain-scaled)
    var bright: Float = 1      // per-hit timbre variation, around 1
    var aux: Float = 0
    var aux2: Float = 0
    var k1: Float = 0
    var ksN: Int32 = 2
    var ksPos: Int32 = 0
    var rng: UInt32 = 1
    // Effect sends
    var sRev: Float = 0
    var sCho: Float = 0
    var sEcho: Float = 0
    // Modal resonators and their exciter
    var modeN: Int32 = 0
    var excN: Int32 = 2
    var n: Int32 = 0
    // Karplus-Strong fine tuning and loss
    var apC: Float = 0
    var apX1: Float = 0
    var apY1: Float = 0
    var ksLoss: Float = 0.996
    // Precomputed filter coefficients and a transient envelope
    var fk: Float = 0
    var fk2: Float = 0
    var e1: Float = 0
    var e1k: Float = 0
    var tailK: Float = 25
}

@inline(__always) private func noise(_ s: inout UInt32) -> Float {
    s ^= s << 13
    s ^= s >> 17
    s ^= s << 5
    return Float(s) * (2.0 / 4294967295.0) - 1
}

@inline(__always) private func unit(_ s: inout UInt32) -> Float {
    (noise(&s) + 1) * 0.5
}

@inline(__always) private func wrap(_ p: inout Float) {
    if p >= 1 { p -= Float(Int(p)) }
}

@inline(__always) private func attack(_ t: Float, _ a: Float) -> Float {
    t < a ? t / a : 1
}

@inline(__always) private func midiHz(_ m: Int) -> Float {
    440 * powf(2, (Float(m) - 69) / 12)
}

/// MIDI note `deg` steps along C major pentatonic above `base` (a C). Negative steps go down.
@inline(__always) private func pentaMidi(_ deg: Int, base: Int) -> Int {
    let o = deg >= 0 ? deg / 5 : -((-deg + 4) / 5)
    let d = deg - o * 5
    let off: Int
    switch d {
    case 0: off = 0
    case 1: off = 2
    case 2: off = 4
    case 3: off = 7
    default: off = 9
    }
    return base + 12 * o + off
}

/// Real-time synthesizer. `render` runs on the audio thread; every other method is called from the main thread
/// and only touches the lock-protected mailbox.
final class SynthCore {
    let sr: Float
    let dt: Float

    static let maxVoices = 48
    static let ksLen = 2048
    static let queueCap = 128
    static let ambCount = AmbienceKind.allCases.count
    static let toneSlots = 5
    static let maxModes = 8
    static let pendCap = 64

    // Audio-thread-only storage
    private let voices: UnsafeMutablePointer<Voice>
    private let ks: UnsafeMutablePointer<Float>
    private let modes: UnsafeMutablePointer<Float>
    private let work: UnsafeMutablePointer<VoiceEvent>
    private let ambCur: UnsafeMutablePointer<Float>
    private let ambTgtLocal: UnsafeMutablePointer<Float>
    private var rng: UInt32 = 0x9E3779B9
    private let toneOnLocal: UnsafeMutablePointer<Float>
    private let toneMidiLocal: UnsafeMutablePointer<Float>
    private let pend: UnsafeMutablePointer<VoiceEvent>
    private let pendWait: UnsafeMutablePointer<Int>
    private var pendCount = 0
    private static let pondNotes: [Float] = [392.0, 440.0, 523.25, 587.33, 659.25, 783.99]
    private static let nightNotes: [Float] = [1046.5, 1174.66, 1318.51, 1567.98, 1760.0, 2093.0]

    /// Chords shared by the music bed and the music box: bass, then four pad notes (MIDI).
    /// C, Am7, Fmaj7, G6sus, Dm7, Em7: every one sits happily under C major pentatonic.
    private static let chordTable: [Int] = [
        36, 55, 60, 62, 64,
        45, 55, 57, 60, 64,
        41, 57, 60, 64, 67,
        43, 55, 60, 62, 69,
        38, 53, 57, 60, 64,
        40, 55, 59, 62, 64,
    ]

    // Effects (audio thread)
    private let reverb: SynthReverb
    private let chorus: SynthChorus
    private let echo: SynthEcho
    private let beds: SynthBeds

    // Mailbox (guarded by lock)
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let queue: UnsafeMutablePointer<VoiceEvent>
    private var queueCount = 0
    private let ambTarget: UnsafeMutablePointer<Float>
    private let toneOn: UnsafeMutablePointer<Float>
    private let toneMidi: UnsafeMutablePointer<Float>
    private var mVoiceGain: Float = 1
    private var mAmbGain: Float = 1
    private var mMaster: Float = 0.75
    private var mToneInstrument: Int32 = 3
    private var mSofter: Float = 0
    private var mDuck: Float = 0
    private var mChord = 0

    // Smoothed (audio thread)
    private var voiceGain: Float = 1
    private var ambGain: Float = 1
    private var master: Float = 0.75
    private var softAmt: Float = 0
    private var duck: Float = 0

    // Output stage (audio thread)
    private var limEnv: Float = 0
    private let limRelease: Float
    private let limThreshold: Float = 0.62
    private let outTrim: Float = 0.68
    private let shelfK: Float
    private var shelfL: Float = 0, shelfR: Float = 0
    private let dcR: Float
    private var dcXL: Float = 0, dcYL: Float = 0, dcXR: Float = 0, dcYR: Float = 0

    // Generative state (audio thread)
    private var toneCounter: [Int] = [0, 0, 0, 0, 0]
    private var pondWait: Int = 30000
    private var nightWait: Int = 60000
    private var bedCounter = 0
    private var bedStep = 0
    private var bedChord = 0
    private var bedStarted = false
    private var bedPhrase = 0
    private var bedDeg = 2
    private var bedInstr: VoiceKind = .kalimba
    private var bedPan: Float = 0
    private var mbCounter = 0
    private var mbStep = 0
    private var mbChord = 0
    private var mbStarted = false
    private var mbBar = 0
    private var mbDeg = 4
    private var mbPan: Float = 0

    init(sampleRate: Float) {
        sr = sampleRate
        dt = 1 / sampleRate
        limRelease = 1 - expf(-1 / (0.25 * sampleRate))
        shelfK = dspOnePoleK(2600, sampleRate)
        dcR = 1 - TAU * 10 / sampleRate
        voices = .allocate(capacity: SynthCore.maxVoices)
        voices.initialize(repeating: Voice(), count: SynthCore.maxVoices)
        ks = .allocate(capacity: SynthCore.maxVoices * SynthCore.ksLen)
        ks.initialize(repeating: 0, count: SynthCore.maxVoices * SynthCore.ksLen)
        modes = .allocate(capacity: SynthCore.maxVoices * SynthCore.maxModes * 6)
        modes.initialize(repeating: 0, count: SynthCore.maxVoices * SynthCore.maxModes * 6)
        work = .allocate(capacity: SynthCore.queueCap)
        work.initialize(repeating: VoiceEvent(), count: SynthCore.queueCap)
        queue = .allocate(capacity: SynthCore.queueCap)
        queue.initialize(repeating: VoiceEvent(), count: SynthCore.queueCap)
        pend = .allocate(capacity: SynthCore.pendCap)
        pend.initialize(repeating: VoiceEvent(), count: SynthCore.pendCap)
        pendWait = .allocate(capacity: SynthCore.pendCap)
        pendWait.initialize(repeating: 0, count: SynthCore.pendCap)
        ambCur = .allocate(capacity: SynthCore.ambCount)
        ambCur.initialize(repeating: 0, count: SynthCore.ambCount)
        ambTgtLocal = .allocate(capacity: SynthCore.ambCount)
        ambTgtLocal.initialize(repeating: 0, count: SynthCore.ambCount)
        ambTarget = .allocate(capacity: SynthCore.ambCount)
        ambTarget.initialize(repeating: 0, count: SynthCore.ambCount)
        toneOn = .allocate(capacity: SynthCore.toneSlots)
        toneOn.initialize(repeating: 0, count: SynthCore.toneSlots)
        toneMidi = .allocate(capacity: SynthCore.toneSlots)
        toneMidi.initialize(repeating: 60, count: SynthCore.toneSlots)
        toneOnLocal = .allocate(capacity: SynthCore.toneSlots)
        toneOnLocal.initialize(repeating: 0, count: SynthCore.toneSlots)
        toneMidiLocal = .allocate(capacity: SynthCore.toneSlots)
        toneMidiLocal.initialize(repeating: 60, count: SynthCore.toneSlots)
        reverb = SynthReverb(sampleRate: sampleRate, decay: 2.6, dampHz: 4800)
        chorus = SynthChorus(sampleRate: sampleRate)
        echo = SynthEcho(sampleRate: sampleRate, seconds: 0.42, feedback: 0.34)
        beds = SynthBeds(sampleRate: sampleRate)
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
    }

    deinit {
        voices.deallocate(); ks.deallocate(); modes.deallocate(); work.deallocate(); queue.deallocate()
        pend.deallocate(); pendWait.deallocate()
        ambCur.deallocate(); ambTgtLocal.deallocate(); ambTarget.deallocate()
        toneOn.deallocate(); toneMidi.deallocate(); toneOnLocal.deallocate(); toneMidiLocal.deallocate(); lock.deallocate()
    }

    // MARK: Main-thread API

    func trigger(_ e: VoiceEvent) {
        os_unfair_lock_lock(lock)
        if queueCount < SynthCore.queueCap {
            queue[queueCount] = e
            queueCount += 1
        }
        os_unfair_lock_unlock(lock)
    }

    func setAmbience(_ kind: AmbienceKind, level: Float) {
        os_unfair_lock_lock(lock)
        ambTarget[kind.rawValue] = level
        os_unfair_lock_unlock(lock)
    }

    func setTone(slot: Int, midi: Int, on: Bool) {
        guard slot >= 0, slot < SynthCore.toneSlots else { return }
        os_unfair_lock_lock(lock)
        toneOn[slot] = on ? 1 : 0
        toneMidi[slot] = Float(midi)
        os_unfair_lock_unlock(lock)
    }

    func setGains(voices v: Float, ambience a: Float, master m: Float) {
        os_unfair_lock_lock(lock)
        mVoiceGain = v
        mAmbGain = a
        mMaster = m
        os_unfair_lock_unlock(lock)
    }

    /// "Softer sounds": a gentle roll-off of the highest frequencies (smoothly faded in and out).
    func setSofter(_ on: Bool) {
        os_unfair_lock_lock(lock)
        mSofter = on ? 1 : 0
        os_unfair_lock_unlock(lock)
    }

    /// Lowers beds and music (and a little of the effects) while speech plays. 0 = none, 1 = full duck.
    func setDuck(_ amount: Float) {
        os_unfair_lock_lock(lock)
        mDuck = min(1, max(0, amount))
        os_unfair_lock_unlock(lock)
    }

    /// The MIDI notes (bass first) of the chord the music bed is playing now.
    func currentChordMidi() -> [Int] {
        os_unfair_lock_lock(lock)
        let c = mChord
        os_unfair_lock_unlock(lock)
        let base = min(max(c, 0), SynthCore.chordTable.count / 5 - 1) * 5
        return Array(SynthCore.chordTable[base..<(base + 5)])
    }

    // MARK: Audio thread

    func render(frames: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        var n = 0
        var tVoice: Float = 1, tAmb: Float = 1, tMaster: Float = 1, tSoft: Float = 0, tDuck: Float = 0
        os_unfair_lock_lock(lock)
        n = queueCount
        for i in 0..<n { work[i] = queue[i] }
        queueCount = 0
        for i in 0..<SynthCore.ambCount { ambTgtLocal[i] = ambTarget[i] }
        for i in 0..<SynthCore.toneSlots {
            toneOnLocal[i] = toneOn[i]
            toneMidiLocal[i] = toneMidi[i]
        }
        tVoice = mVoiceGain; tAmb = mAmbGain; tMaster = mMaster
        tSoft = mSofter * 0.5
        tDuck = mDuck
        mChord = bedChord
        os_unfair_lock_unlock(lock)

        for i in 0..<n { start(work[i]) }

        // Scheduled notes (arpeggios and chime clusters from the generative beds)
        var pi = 0
        while pi < pendCount {
            pendWait[pi] -= frames
            if pendWait[pi] <= 0 {
                let e = pend[pi]
                pendCount -= 1
                pend[pi] = pend[pendCount]
                pendWait[pi] = pendWait[pendCount]
                start(e)
            } else {
                pi += 1
            }
        }

        // Generative tone loops (Sound Garden "Gentle tones")
        let period = Int(sr * 2.6)
        for s in 0..<SynthCore.toneSlots {
            if toneOnLocal[s] > 0.5 {
                toneCounter[s] -= frames
                if toneCounter[s] <= 0 {
                    toneCounter[s] = period + s * Int(sr * 0.37) + Int(noise(&rng) * sr * 0.25)
                    let f = 440 * powf(2, (toneMidiLocal[s] - 69) / 12)
                    start(VoiceEvent(kind: .pad, freq: f, gain: 0.5, pan: Float(s - 2) * 0.35, param: 0))
                    if unit(&rng) > 0.5 {
                        start(VoiceEvent(kind: .bell, freq: f * 2, gain: 0.15, pan: Float(2 - s) * 0.3, param: 0))
                    } else {
                        start(VoiceEvent(kind: .kalimba, freq: f * 2, gain: 0.24, pan: Float(2 - s) * 0.3, param: 0))
                    }
                    if unit(&rng) < 0.2 {
                        start(VoiceEvent(kind: .shimmer, freq: f * 4, gain: 0.06, pan: noise(&rng) * 0.6, param: 0))
                    }
                }
            } else {
                toneCounter[s] = s * Int(sr * 0.21)
            }
        }

        // Music bed: a slow generative lullaby over the pad chords.
        let bedLevel = ambCur[AmbienceKind.musicBed.rawValue]
        if bedLevel > 0.02 || ambTgtLocal[AmbienceKind.musicBed.rawValue] > 0 {
            bedCounter -= frames
            if bedCounter <= 0 {
                // Eighth notes at about 64 bpm, with a little human sway.
                bedCounter += Int(sr * 0.46875 * (1 + noise(&rng) * 0.025))
                musicBedTick(max(bedLevel, 0.05))
            }
        } else {
            bedCounter = 0
            bedStep = 0
        }

        // Pond: occasional soft plinks over the lapping water
        let pondLevel = ambCur[AmbienceKind.pond.rawValue]
        if pondLevel > 0.02 {
            pondWait -= frames
            if pondWait <= 0 {
                pondWait = Int(sr * (1.4 + unit(&rng) * 3.4))
                let notes = SynthCore.pondNotes
                let f = notes[Int(unit(&rng) * Float(notes.count - 1) + 0.5)]
                start(VoiceEvent(kind: .plink, freq: f, gain: 0.16 * pondLevel, pan: noise(&rng) * 0.8, param: 0))
            }
        }

        // Night: rare, faraway twinkles
        let nightLevel = ambCur[AmbienceKind.night.rawValue]
        if nightLevel > 0.02 {
            nightWait -= frames
            if nightWait <= 0 {
                nightWait = Int(sr * (2.8 + unit(&rng) * 5.5))
                let notes = SynthCore.nightNotes
                let f = notes[Int(unit(&rng) * Float(notes.count - 1) + 0.5)]
                let kind: VoiceKind = unit(&rng) > 0.5 ? .sparkle : .shimmer
                let g: Float = kind == .sparkle ? 0.07 : 0.09
                start(VoiceEvent(kind: kind, freq: f, gain: g * nightLevel, pan: noise(&rng) * 0.8, param: 0))
            }
        }

        // Wind chimes: the breeze decides how often the tubes touch.
        let chimeLevel = ambCur[AmbienceKind.windChimes.rawValue]
        if chimeLevel > 0.02 {
            let g = beds.chimeGust
            let rate = 0.12 + 1.9 * g * g * g
            if unit(&rng) < rate * Float(frames) / sr {
                let tube = Int(unit(&rng) * 4.999)
                strikeChime(tube, level: chimeLevel, gust: g, after: 0)
                if unit(&rng) < 0.35 * g {
                    let other = min(4, max(0, tube + (unit(&rng) < 0.5 ? -1 : 1)))
                    strikeChime(other, level: chimeLevel * 0.7, gust: g, after: Int(sr * (0.05 + unit(&rng) * 0.09)))
                }
            }
        }

        // Music box: a tiny waltz that winds on and on.
        let mbLevel = ambCur[AmbienceKind.musicBox.rawValue]
        if mbLevel > 0.02 || ambTgtLocal[AmbienceKind.musicBox.rawValue] > 0 {
            mbCounter -= frames
            if mbCounter <= 0 {
                mbCounter += Int(sr * 0.375 * (1 + noise(&rng) * 0.03))
                musicBoxTick(max(mbLevel, 0.05))
            }
        } else {
            mbCounter = 0
            mbStep = 0
        }

        let ks = self.ks
        let voices = self.voices
        for f in 0..<frames {
            voiceGain += (tVoice - voiceGain) * 0.002
            ambGain += (tAmb - ambGain) * 0.002
            master += (tMaster - master) * 0.002
            softAmt += (tSoft - softAmt) * 0.0005
            duck += (tDuck - duck) * 0.0004

            var l: Float = 0
            var r: Float = 0
            var revL: Float = 0
            var revR: Float = 0
            var choSend: Float = 0
            var echoSend: Float = 0
            for vi in 0..<SynthCore.maxVoices where voices[vi].active {
                let s = sample(&voices[vi], vi, ks)
                let sd = voices[vi].side
                let vl = (s + sd) * voices[vi].panL
                let vr = (s - sd) * voices[vi].panR
                l += vl
                r += vr
                let rv = voices[vi].sRev
                revL += vl * rv
                revR += vr * rv
                let mono = vl + vr
                choSend += mono * voices[vi].sCho
                echoSend += mono * voices[vi].sEcho
            }
            let vg = voiceGain * (1 - 0.3 * duck)
            l *= vg
            r *= vg
            revL *= vg
            revR *= vg
            choSend *= vg * 0.5
            echoSend *= vg * 0.5

            var al: Float = 0
            var ar: Float = 0
            var asl: Float = 0
            var asr: Float = 0
            ambience(&al, &ar, &asl, &asr)
            let ag = ambGain * (1 - 0.6 * duck)
            l += al * ag
            r += ar * ag
            revL += asl * ag
            revR += asr * ag

            // Shared space: chorus and echo feed the room, the room blooms around everything.
            var cL: Float = 0
            var cR: Float = 0
            chorus.process(choSend, &cL, &cR)
            var eL: Float = 0
            var eR: Float = 0
            echo.process(echoSend, &eL, &eR)
            var wL: Float = 0
            var wR: Float = 0
            let inL = revL + cL * 0.3 + eL * 0.35
            let inR = revR + cR * 0.3 + eR * 0.35
            reverb.process(inL, inR, &wL, &wR)
            l += cL * 0.45 + eL * 0.7 + wL
            r += cR * 0.45 + eR * 0.7 + wR

            l *= master
            r *= master

            // "Softer sounds": a gentle high shelf.
            shelfL += (l - shelfL) * shelfK
            shelfR += (r - shelfR) * shelfK
            l -= (l - shelfL) * softAmt
            r -= (r - shelfR) * softAmt

            // Soft limiter: fast attack, slow release, so a crowd of voices gets quieter instead of distorting.
            let peak = max(fabsf(l), fabsf(r))
            if peak > limEnv {
                limEnv += (peak - limEnv) * 0.3
            } else {
                limEnv += (peak - limEnv) * limRelease
            }
            if limEnv > limThreshold {
                let g = limThreshold / limEnv
                l *= g
                r *= g
            }

            // Remove any DC drift, then a smooth knee that can never exceed full scale.
            let yl = l - dcXL + dcR * dcYL
            dcXL = l
            dcYL = yl
            let yr = r - dcXR + dcR * dcYR
            dcXR = r
            dcYR = yr
            left[f] = SynthCore.softClip(yl) * outTrim
            right[f] = SynthCore.softClip(yr) * outTrim
        }
    }

    @inline(__always) private static func softClip(_ x: Float) -> Float {
        let a = fabsf(x)
        if a <= 0.6 { return x }
        let y = 0.6 + 0.4 * tanhf((a - 0.6) / 0.4)
        return x < 0 ? -y : y
    }

    // MARK: Generative music (audio thread)

    private func schedule(_ e: VoiceEvent, after samples: Int) {
        if samples <= 0 {
            start(e)
            return
        }
        guard pendCount < SynthCore.pendCap else { return }
        pend[pendCount] = e
        pendWait[pendCount] = samples
        pendCount += 1
    }

    private static func nextChord(_ c: Int, _ r: Float) -> Int {
        switch c {
        case 0: return r < 0.4 ? 1 : (r < 0.75 ? 2 : 5)      // C  -> Am, F, Em
        case 1: return r < 0.5 ? 2 : (r < 0.75 ? 4 : 0)      // Am -> F, Dm, C
        case 2: return r < 0.45 ? 0 : (r < 0.8 ? 3 : 4)      // F  -> C, G, Dm
        case 3: return r < 0.55 ? 0 : (r < 0.8 ? 1 : 5)      // G  -> C, Am, Em
        case 4: return r < 0.6 ? 3 : 2                        // Dm -> G, F
        default: return r < 0.6 ? 2 : 1                       // Em -> F, Am
        }
    }

    private func isChordTone(_ midi: Int, _ chord: Int) -> Bool {
        let tab = SynthCore.chordTable
        let pc = ((midi % 12) + 12) % 12
        let base = chord * 5
        for j in 0..<5 where ((tab[base + j] % 12) + 12) % 12 == pc { return true }
        return false
    }

    /// Moves a melody degree by a small step, then on strong beats settles it onto a chord tone.
    private func walk(_ deg: Int, lo: Int, hi: Int, chord: Int, strong: Bool, base: Int) -> Int {
        let r = unit(&rng)
        var mv = r < 0.12 ? -2 : (r < 0.42 ? -1 : (r < 0.54 ? 0 : (r < 0.86 ? 1 : 2)))
        if deg >= hi - 1 { mv = -abs(mv) }
        if deg <= lo + 1 { mv = abs(mv) }
        var d = min(hi, max(lo, deg + mv))
        if strong && !isChordTone(pentaMidi(d, base: base), chord) {
            if d + 1 <= hi && isChordTone(pentaMidi(d + 1, base: base), chord) {
                d += 1
            } else if d - 1 >= lo && isChordTone(pentaMidi(d - 1, base: base), chord) {
                d -= 1
            }
        }
        return d
    }

    private func musicBedTick(_ level: Float) {
        let tab = SynthCore.chordTable
        let step = bedStep
        bedStep = (bedStep + 1) % 16
        if step == 0 {
            if bedStarted { bedChord = SynthCore.nextChord(bedChord, unit(&rng)) }
            bedStarted = true
            bedPhrase += 1
            let base = bedChord * 5
            beds.bedTarget[4] = midiHz(tab[base])
            for j in 0..<4 { beds.bedTarget[j] = midiHz(tab[base + 1 + j]) }
            let r = unit(&rng)
            bedInstr = r < 0.42 ? .kalimba : (r < 0.68 ? .harp : (r < 0.86 ? .musicBox : .bell))
            if unit(&rng) < 0.5 {
                // A soft harp roll up through the new chord.
                for j in 0..<4 {
                    let m = tab[base + 1 + j] + 12
                    let e = VoiceEvent(kind: .harp, freq: midiHz(m), gain: 0.1 * level,
                                       pan: Float(j) * 0.22 - 0.33, param: 0)
                    schedule(e, after: Int(Float(j) * 0.14 * sr))
                }
            }
            if unit(&rng) < 0.22 {
                let e = VoiceEvent(kind: .shimmer, freq: midiHz(tab[base + 4] + 24), gain: 0.045 * level,
                                   pan: noise(&rng) * 0.5, param: 0)
                start(e)
            }
        }
        // Breathe: every fourth phrase ends with a quieter bar.
        let resting = bedPhrase % 4 == 3 && step >= 8
        var p: Float = step % 4 == 0 ? 0.6 : (step % 2 == 1 ? 0.16 : 0.32)
        if resting { p *= 0.2 }
        if unit(&rng) < p {
            bedDeg = walk(bedDeg, lo: -3, hi: 8, chord: bedChord, strong: step % 4 == 0, base: 72)
            let m = pentaMidi(bedDeg, base: 72)
            let g: Float
            switch bedInstr {
            case .kalimba: g = 0.24
            case .harp: g = 0.22
            case .musicBox: g = 0.2
            default: g = 0.14
            }
            bedPan += (noise(&rng) * 0.5 - bedPan) * 0.3
            start(VoiceEvent(kind: bedInstr, freq: midiHz(m), gain: g * level, pan: bedPan, param: 0))
        }
    }

    private func musicBoxTick(_ level: Float) {
        let tab = SynthCore.chordTable
        let step = mbStep
        mbStep = (mbStep + 1) % 6
        if step == 0 {
            if mbStarted { mbChord = SynthCore.nextChord(mbChord, unit(&rng)) }
            mbStarted = true
            mbBar += 1
        }
        let base = mbChord * 5
        let quietBar = mbBar % 8 == 0
        switch step {
        case 0:
            let root = 55 + (((tab[base] - 55) % 12) + 12) % 12
            start(VoiceEvent(kind: .musicBox, freq: midiHz(root), gain: 0.15 * level, pan: -0.2, param: 0))
        case 2:
            start(VoiceEvent(kind: .musicBox, freq: midiHz(tab[base + 2] + 12), gain: 0.085 * level, pan: 0.15, param: 0))
        case 4:
            start(VoiceEvent(kind: .musicBox, freq: midiHz(tab[base + 3] + 12), gain: 0.085 * level, pan: 0.25, param: 0))
        default:
            break
        }
        var p: Float = step == 0 ? 0.85 : (step == 3 ? 0.45 : (step % 2 == 1 ? 0.3 : 0.14))
        if quietBar { p = step == 0 ? 0.5 : 0 }
        if unit(&rng) < p {
            mbDeg = walk(mbDeg, lo: 0, hi: 9, chord: mbChord, strong: step == 0 || step == 3, base: 72)
            let m = pentaMidi(mbDeg, base: 72)
            mbPan += (noise(&rng) * 0.4 - mbPan) * 0.3
            start(VoiceEvent(kind: .musicBox, freq: midiHz(m), gain: 0.19 * level, pan: mbPan, param: 0))
        }
    }

    private func strikeChime(_ tube: Int, level: Float, gust: Float, after: Int) {
        let m: Int
        switch tube {
        case 0: m = 76
        case 1: m = 79
        case 2: m = 81
        case 3: m = 84
        default: m = 88
        }
        let g = (0.06 + 0.07 * unit(&rng)) * level * (0.6 + 0.4 * gust)
        let pan = -0.6 + 0.3 * Float(tube) + noise(&rng) * 0.05
        schedule(VoiceEvent(kind: .chime, freq: midiHz(m), gain: g, pan: pan, param: 0), after: after)
    }

    // MARK: Voices

    /// Sets one modal resonator of voice `vi`: frequency, peak amplitude, decay time (seconds to 1/e) and stereo side weight.
    private func setMode(_ vi: Int, _ m: Int, _ hz: Float, _ amp: Float, _ tau: Float, _ side: Float) {
        let p = modes + (vi * SynthCore.maxModes + m) * 6
        var a = amp
        var f = hz
        if f >= sr * 0.45 || f <= 15 {
            a = 0
            f = 100
        }
        // A gentle, automatic roll-off keeps very high partials soft.
        let x = f / 7500
        a /= 1 + x * x
        let w = TAU * f / sr
        let r = expf(-1 / (max(tau, 0.002) * sr))
        p[0] = 0
        p[1] = 0
        p[2] = 2 * r * cosf(w)
        p[3] = -r * r
        p[4] = a * sinf(w)
        p[5] = side
    }

    private func start(_ e: VoiceEvent) {
        // Find a free voice or steal the oldest.
        var idx = -1
        var oldest: Float = -1
        var oldestIdx = 0
        for i in 0..<SynthCore.maxVoices {
            if !voices[i].active { idx = i; break }
            let age = voices[i].t / max(voices[i].dur, 0.01)
            if age > oldest { oldest = age; oldestIdx = i }
        }
        if idx < 0 { idx = oldestIdx }

        rng = rng &* 1664525 &+ 1013904223
        var v = Voice()
        v.rng = rng | 1

        // Light per-hit variation so repeated taps never sound identical.
        let jPitch = noise(&v.rng)
        let jGain = noise(&v.rng)
        let jTone = noise(&v.rng)
        let jPan = noise(&v.rng)
        let pitchJitter: Float
        switch e.kind {
        case .pop, .drop, .grain, .squish, .click, .tick, .whoosh, .thump, .tok, .fizz, .boom:
            pitchJitter = 0.022            // untuned-ish sounds: a little more life
        default:
            pitchJitter = 0.0023           // about 4 cents: musical notes stay in key
        }
        v.active = true
        v.kind = e.kind.rawValue
        v.freq = max(20, e.freq * (1 + jPitch * pitchJitter))
        v.gain = max(0, e.gain) * (1 + jGain * 0.08)
        v.bright = 1 + jTone * 0.15
        v.param = e.param
        let p = min(1, max(-1, e.pan + jPan * 0.04))
        let ang = (p + 1) * .pi / 4
        v.panL = cosf(ang)
        v.panR = sinf(ang)

        let f = v.freq
        let b = v.bright
        var toneHz: Float = 8000
        var modeCount = 0
        var exc: Float = 0.0003
        switch e.kind {
        case .bell:
            // Real bell partials: hum, prime, a beating twin, soft tierce, quint, nominal and two uppers.
            let sc = min(1.5, max(0.65, powf(523 / f, 0.3)))
            v.dur = 5.2 * sc
            toneHz = 9000
            exc = 0.00025
            setMode(idx, 0, f * 0.5, 0.07, 1.1 * sc, -0.3)
            setMode(idx, 1, f, 0.36, 1.0 * sc, 0)
            setMode(idx, 2, f * 1.0021, 0.2, 0.9 * sc, 0.85)
            setMode(idx, 3, f * 1.19, 0.045 * b, 0.45 * sc, -0.5)
            setMode(idx, 4, f * 1.506, 0.075 * b, 0.5 * sc, 0.5)
            setMode(idx, 5, f * 2.0, 0.11 * b, 0.38 * sc, -0.4)
            setMode(idx, 6, f * 2.74, 0.05 * b, 0.2 * sc, 0.6)
            setMode(idx, 7, f * 3.76, 0.025 * b, 0.11 * sc, -0.6)
            modeCount = 8
            v.sRev = 0.42; v.sCho = 0.3; v.sEcho = 0.14
        case .marimba:
            // Bar tuned 1 : 4 : 10, a resonator tube that blooms, and a soft yarn mallet.
            let tf = min(0.9, max(0.16, 0.42 * powf(440 / f, 0.5)))
            v.dur = max(0.8, tf * 1.25 * 5)
            toneHz = 7000
            exc = min(0.0007, 0.4 / f)
            setMode(idx, 0, f, 0.55, tf, 0)
            setMode(idx, 1, f * 1.0016, 0.12, tf * 1.25, 0.7)
            setMode(idx, 2, f * 3.93, 0.16 * b, tf * 0.28, -0.4)
            setMode(idx, 3, f * 9.2, 0.04 * b, tf * 0.1, 0.4)
            modeCount = 4
            v.e1 = 0.035 * b
            v.e1k = expf(-1 / (0.0025 * sr))
            v.fk = dspOnePoleK(2200, sr)
            v.sRev = 0.25; v.sCho = 0; v.sEcho = 0.06
        case .harp:
            let period = sr / f
            let sLoop: Float = 0.5
            // Loop delay = N - 0.5 (two-point average) + d (allpass), with d kept in 0.1...1.1.
            var nInt = Int(period + sLoop - 0.1)
            nInt = min(SynthCore.ksLen - 1, max(2, nInt))
            let d = min(1.9, max(0.05, period + sLoop - Float(nInt)))
            v.apC = (1 - d) / (1 + d)
            v.ksN = Int32(nInt)
            let t60 = min(5, max(1.2, 3.2 * powf(220 / f, 0.35)))
            v.ksLoss = powf(10, -3 / (t60 * f))
            v.dur = min(4.2, max(1.6, t60 * 0.8))
            toneHz = 5200
            // Exciter: a rounded finger-pluck shape plus a little breathy noise, plucked near one end.
            let base = idx * SynthCore.ksLen
            let pick = max(1, Int(Float(nInt) * 0.14))
            let sm: Float = min(0.7, max(0.3, 0.42 * (2 - b)))
            var last: Float = 0
            var mean: Float = 0
            for i in 0..<nInt {
                let x = noise(&v.rng)
                last = last * sm + x * (1 - sm)
                let tri: Float = i < pick ? Float(i) / Float(pick) : Float(nInt - i) / Float(max(1, nInt - pick))
                let val = tri * 0.7 + last * 0.5
                ks[base + i] = val
                mean += val
            }
            mean /= Float(nInt)
            var peak: Float = 0.0001
            for i in 0..<nInt {
                let val = ks[base + i] - mean
                ks[base + i] = val
                peak = max(peak, fabsf(val))
            }
            let norm = 0.85 / peak
            for i in 0..<nInt { ks[base + i] *= norm }
            v.sRev = 0.32; v.sCho = 0.08; v.sEcho = 0.12
        case .pad:
            v.dur = 6.0
            toneHz = 3200
            v.fk = dspSvfK(min(f * 3, 4000), sr)
            v.k1 = 0.16 + 0.1 * unit(&v.rng)   // breathing rate (Hz)
            v.sRev = 0.45; v.sCho = 0.25; v.sEcho = 0
        case .sparkle:
            v.dur = 1.9
            toneHz = 8000
            exc = 0.00015
            setMode(idx, 0, f, 0.36, 0.3, 0)
            setMode(idx, 1, f * 1.0027, 0.14, 0.36, 0.8)
            setMode(idx, 2, f * 2.0, 0.08, 0.16, -0.5)
            setMode(idx, 3, f * 2.76, 0.07 * b, 0.1, 0.5)
            setMode(idx, 4, f * 5.4, 0.03 * b, 0.05, -0.5)
            modeCount = 5
            v.sRev = 0.5; v.sCho = 0.45; v.sEcho = 0.1
        case .pop:
            v.dur = 0.32
            toneHz = 6500
            exc = 0.0003
            setMode(idx, 0, f * 1.6, 0.12, 0.025, 0.2)
            setMode(idx, 1, f * 3.1, 0.05, 0.012, -0.3)
            modeCount = 2
            v.e1 = 0.16
            v.e1k = expf(-1 / (0.0011 * sr))
            v.fk = dspSvfK(3000 * b, sr)
            v.sRev = 0.12; v.sCho = 0; v.sEcho = 0
        case .drop:
            v.dur = 0.6
            toneHz = 6000
            exc = 0.0008
            setMode(idx, 0, f * 0.8, 0.22, 0.05, 0.3)
            modeCount = 1
            v.sRev = 0.3; v.sCho = 0; v.sEcho = 0.05
        case .grain:
            v.dur = e.param > 0 ? e.param : 0.12
            toneHz = 9000
            v.fk = dspSvfK(f * b, sr)
            v.fk2 = dspSvfK(f * 1.37, sr)
            v.sRev = 0.08; v.sCho = 0; v.sEcho = 0
        case .squish:
            v.dur = e.param > 0 ? e.param : 0.42
            toneHz = 3500
            v.sRev = 0.1; v.sCho = 0; v.sEcho = 0
        case .click:
            v.dur = 0.2
            toneHz = 5000
            exc = 0.0002
            setMode(idx, 0, f, 0.42, 0.018, 0)
            setMode(idx, 1, f * 0.5, 0.26, 0.03, 0.3)
            setMode(idx, 2, f * 2.32, 0.1 * b, 0.008, -0.3)
            setMode(idx, 3, f * 0.31, 0.14, 0.035, 0)
            modeCount = 4
            v.e1 = 0.25 * b
            v.e1k = expf(-1 / (0.0012 * sr))
            v.fk = dspSvfK(2800 * b, sr)
            v.sRev = 0.07; v.sCho = 0; v.sEcho = 0
        case .twang:
            v.dur = 2.2
            toneHz = 5000
            v.sRev = 0.2; v.sCho = 0; v.sEcho = 0.05
        case .tick:
            v.dur = 0.06
            toneHz = 5500
            exc = 0.00012
            setMode(idx, 0, f, 0.34, 0.008, 0)
            setMode(idx, 1, f * 0.5, 0.2, 0.012, 0.3)
            setMode(idx, 2, f * 2.7, 0.08 * b, 0.004, -0.3)
            modeCount = 3
            v.e1 = 0.14 * b
            v.e1k = expf(-1 / (0.0006 * sr))
            v.fk = dspOnePoleK(5000, sr)
            v.sRev = 0.05; v.sCho = 0; v.sEcho = 0
        case .whoosh:
            v.dur = e.param > 0 ? e.param : 0.6
            toneHz = 9000
            v.sRev = 0.3; v.sCho = 0; v.sEcho = 0
        case .thump:
            v.dur = 0.45
            toneHz = 2500
            v.sRev = 0.1; v.sCho = 0; v.sEcho = 0
        case .glass:
            v.dur = 3.0
            toneHz = 8500
            exc = 0.0002
            setMode(idx, 0, f, 0.34, 0.55, 0)
            setMode(idx, 1, f * 1.0035, 0.16, 0.6, 0.8)
            setMode(idx, 2, f * 2.32, 0.12, 0.25, -0.5)
            setMode(idx, 3, f * 4.25, 0.05 * b, 0.12, 0.5)
            setMode(idx, 4, f * 6.63, 0.02 * b, 0.06, -0.4)
            modeCount = 5
            v.sRev = 0.38; v.sCho = 0.3; v.sEcho = 0.1
        case .kalimba:
            let tk = min(0.85, max(0.25, 0.5 * powf(440 / f, 0.4)))
            v.dur = tk * 1.15 * 5
            toneHz = 6000
            exc = 0.0003
            setMode(idx, 0, f, 0.46, tk, 0)
            setMode(idx, 1, f * 1.0018, 0.13, tk * 1.15, 0.7)
            setMode(idx, 2, f * 2.0, 0.025, tk * 0.3, -0.3)
            setMode(idx, 3, f * 5.92, 0.12 * b, 0.07, 0.4)
            setMode(idx, 4, f * 11.6, 0.03 * b, 0.03, -0.4)
            setMode(idx, 5, 240, 0.04, 0.05, 0)
            modeCount = 6
            v.e1 = 0.05
            v.e1k = expf(-1 / (0.002 * sr))
            v.fk = dspOnePoleK(1500, sr)
            v.sRev = 0.3; v.sCho = 0.1; v.sEcho = 0.1
        case .plink:
            v.dur = 0.4
            toneHz = 7000
            v.sRev = 0.35; v.sCho = 0; v.sEcho = 0.08
        case .shimmer:
            v.dur = 3.2
            toneHz = 9000
            v.sRev = 0.55; v.sCho = 0.5; v.sEcho = 0.12
        case .tok:
            v.dur = 0.28
            toneHz = 4500
            exc = 0.0004
            setMode(idx, 0, f, 0.5, 0.04, 0)
            setMode(idx, 1, f * 2.76, 0.2 * b, 0.018, 0.3)
            setMode(idx, 2, f * 5.4, 0.06 * b, 0.009, -0.3)
            setMode(idx, 3, f * 0.5, 0.12, 0.03, 0)
            modeCount = 4
            v.e1 = 0.1
            v.e1k = expf(-1 / (0.0005 * sr))
            v.fk = dspOnePoleK(3000, sr)
            v.sRev = 0.12; v.sCho = 0; v.sEcho = 0
        case .boom:
            v.dur = 2.6
            toneHz = 1800
            v.fk = dspSvfK(380, sr)
            v.sRev = 0.15; v.sCho = 0; v.sEcho = 0
        case .fizz:
            v.dur = e.param > 0 ? e.param : 0.6
            toneHz = 7000
            v.aux = 0
            v.k1 = expf(-dt / 0.007)
            v.sRev = 0.2; v.sCho = 0; v.sEcho = 0
        case .musicBox:
            // Cantilever tine: partials 1 : 6.27 : 17.55, a touch of second harmonic and a little comb box.
            let tm = min(1.2, max(0.3, 0.7 * powf(660 / f, 0.4)))
            v.dur = tm * 1.1 * 5
            toneHz = 8000
            exc = 0.00012
            setMode(idx, 0, f, 0.42, tm, 0)
            setMode(idx, 1, f * 1.0011, 0.1, tm * 1.1, 0.7)
            setMode(idx, 2, f * 2.0, 0.04, tm * 0.4, -0.3)
            setMode(idx, 3, f * 6.27, 0.1 * b, 0.06, 0.4)
            setMode(idx, 4, f * 17.55, 0.03 * b, 0.02, -0.4)
            setMode(idx, 5, 520, 0.03, 0.04, 0)
            modeCount = 6
            v.e1 = 0.03
            v.e1k = expf(-1 / (0.0004 * sr))
            v.fk = dspOnePoleK(6000, sr)
            v.sRev = 0.4; v.sCho = 0.2; v.sEcho = 0.12
        case .chime:
            // Free-free tube: 1 : 2.756 : 5.404 : 8.933, with a slowly beating twin.
            let sc = min(1.4, max(0.7, powf(880 / f, 0.3)))
            v.dur = 1.4 * sc * 5
            toneHz = 8500
            exc = 0.00035
            setMode(idx, 0, f, 0.3, 1.4 * sc, 0)
            setMode(idx, 1, f * 1.0024, 0.14, 1.2 * sc, 0.8)
            setMode(idx, 2, f * 2.756, 0.16 * b, 0.7 * sc, -0.5)
            setMode(idx, 3, f * 5.404, 0.07 * b, 0.35 * sc, 0.5)
            setMode(idx, 4, f * 8.933, 0.025 * b, 0.18 * sc, -0.5)
            modeCount = 5
            v.sRev = 0.5; v.sCho = 0.35; v.sEcho = 0.1
        }
        v.modeN = Int32(modeCount)
        v.excN = Int32(max(2, Int(exc * sr)))
        v.n = 0
        // Fade the very end over at most 120 ms (shorter sounds use a shorter fade).
        v.tailK = 1 / min(0.12, max(0.004, v.dur * 0.3))
        v.toneK = min(1, 1 - expf(-TAU * toneHz * v.bright / sr))
        voices[idx] = v
    }

    @inline(__always) private func svf(_ v: inout Voice, _ x: Float, _ fc: Float, _ q: Float) {
        let f1 = min(1.3, 2 * sinf(.pi * min(fc, sr * 0.2) / sr))
        let hp = x - v.lp - q * v.bp
        v.bp += f1 * hp
        v.lp += f1 * v.bp
    }

    @inline(__always) private func svfB(_ v: inout Voice, _ x: Float, _ fc: Float, _ q: Float) {
        let f1 = min(1.3, 2 * sinf(.pi * min(fc, sr * 0.2) / sr))
        let hp = x - v.lpB - q * v.bpB
        v.bpB += f1 * hp
        v.lpB += f1 * v.bpB
    }

    /// Raised-cosine strike pulse (sums to 1 over its length), then silence.
    @inline(__always) private func exciter(_ v: inout Voice) -> Float {
        let i = v.n
        if i >= v.excN { return 0 }
        v.n = i + 1
        let len = Float(v.excN)
        let x = (Float(i) + 0.5) / len
        return (1 - cosf(TAU * x)) / len
    }

    /// Runs the voice's modal resonators. Adds the stereo side part to `side`.
    @inline(__always) private func modal(_ index: Int, _ count: Int, _ x: Float, _ side: inout Float) -> Float {
        var p = modes + index * SynthCore.maxModes * 6
        var s: Float = 0
        var sd: Float = 0
        for _ in 0..<count {
            let y = p[2] * p[0] + p[3] * p[1] + x * p[4]
            p[1] = p[0]
            p[0] = y
            s += y
            sd += y * p[5]
            p += 6
        }
        side += sd
        return s
    }

    @inline(__always) private func sample(_ v: inout Voice, _ index: Int, _ ks: UnsafeMutablePointer<Float>) -> Float {
        let t = v.t
        let f = v.freq
        var s: Float = 0
        var sd: Float = 0
        switch v.kind {
        case 0, 4, 14, 22: // bell, sparkle, glass, chime: pure modal
            let x = exciter(&v)
            s = modal(index, Int(v.modeN), x, &sd)
        case 1, 15, 18, 21: // marimba, kalimba, tok, music box: modal plus a soft touch of mallet / thumb / knock / pin
            let x = exciter(&v)
            s = modal(index, Int(v.modeN), x, &sd)
            if v.e1 > 0.0003 {
                v.lp += (noise(&v.rng) - v.lp) * v.fk
                s += v.lp * v.e1
                v.e1 *= v.e1k
            }
        case 9: // click: a soft dome snap over a tiny body resonance
            let x = exciter(&v)
            s = modal(index, Int(v.modeN), x, &sd)
            if v.e1 > 0.0003 {
                let hp = noise(&v.rng) - v.lp - 1.0 * v.bp
                v.bp += v.fk * hp
                v.lp += v.fk * v.bp
                s += v.bp * v.e1
                v.e1 *= v.e1k
            }
        case 11: // tick
            let x = exciter(&v)
            s = modal(index, Int(v.modeN), x, &sd)
            if v.e1 > 0.0003 {
                v.lp += (noise(&v.rng) - v.lp) * v.fk
                s += v.lp * v.e1
                v.e1 *= v.e1k
            }
        case 2: // harp: tuned Karplus-Strong string, with a little stereo from the other half of the string
            let base = index * SynthCore.ksLen
            let nN = Int(v.ksN)
            let pos = Int(v.ksPos)
            let nxt = pos + 1 >= nN ? 0 : pos + 1
            let a = ks[base + pos]
            let b = ks[base + nxt]
            let c = ks[base + (pos + nN / 2) % nN]
            let avg = (a + b) * 0.5
            let ap = v.apC * avg + v.apX1 - v.apC * v.apY1
            v.apX1 = avg
            v.apY1 = ap
            ks[base + pos] = ap * v.ksLoss
            v.ksPos = Int32(nxt)
            v.ph1 += f * dt; wrap(&v.ph1)
            let fade = min(1, (v.dur - t) * 3)
            s = (a * 0.5 + sinf(TAU * v.ph1) * 0.1 * expf(-t * 2)) * fade
            sd = c * 0.16 * fade
        case 3: // pad: detuned warm voices, slow brightness movement and a breath of air
            v.ph1 += f * 0.9985 * dt; wrap(&v.ph1)
            v.ph2 += f * 1.0018 * dt; wrap(&v.ph2)
            v.ph3 += f * dt; wrap(&v.ph3)
            v.ph4 += f * 2.0007 * dt; wrap(&v.ph4)
            v.ph5 += v.k1 * dt; wrap(&v.ph5)
            let a0 = min(t / 0.6, 1)
            let a = a0 * a0 * (3 - 2 * a0)
            let env = a * expf(-max(t - 0.6, 0) * 0.7)
            let lfo = sinf(TAU * v.ph5)
            let idx = (0.3 + 0.18 * lfo) * v.bright
            let c3 = sinf(TAU * v.ph3)
            let center = sinf(TAU * v.ph3 + idx * c3) * 0.3
            let x1 = sinf(TAU * v.ph1) * 0.24
            let x2 = sinf(TAU * v.ph2 + idx * 0.6 * c3) * 0.24
            let oct = sinf(TAU * v.ph4) * 0.05 * v.bright
            // Breath: band-passed noise around the third harmonic.
            let hp = noise(&v.rng) - v.lp - 1.1 * v.bp
            v.bp += v.fk * hp
            v.lp += v.fk * v.bp
            let breath = v.bp * 0.03 * (0.6 + 0.4 * lfo)
            let breathe = 1 + 0.06 * lfo
            s = (center + (x1 + x2) * 0.5 + oct + breath) * env * 0.62 * breathe
            sd = ((x1 - x2) * 0.5 + breath * 0.5) * env * 0.62
        case 5: // pop: a rising bubble chirp, a soft snap and a tiny body
            let rise = 1 - expf(-t * 40)
            let fc = f * (0.85 + 1.5 * v.bright * rise)
            v.ph1 += fc * dt; wrap(&v.ph1)
            let env = attack(t, 0.0012) * expf(-t * 22)
            let x = exciter(&v)
            let body = modal(index, Int(v.modeN), x, &sd)
            var snap: Float = 0
            if v.e1 > 0.0003 {
                let hp = noise(&v.rng) - v.lp - 1.0 * v.bp
                v.bp += v.fk * hp
                v.lp += v.fk * v.bp
                snap = v.bp * v.e1
                v.e1 *= v.e1k
            }
            s = sinf(TAU * v.ph1) * 0.62 * env + body + snap
            sd += snap * 0.4
        case 6: // drop: round water "bloop", rising onto its note, with a resonant body
            let rise = 1 - expf(-t * 26)
            let fc = f * (0.55 + 0.95 * rise)
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph2 += fc * 2.6 * dt; wrap(&v.ph2)
            let a0 = min(t / 0.003, 1)
            let env = a0 * a0 * (3 - 2 * a0) * expf(-t * 9)
            let ring = sinf(TAU * v.ph2) * 0.1 * expf(-t * 30)
            let x = exciter(&v)
            let bloop = modal(index, Int(v.modeN), x, &sd)
            s = (sinf(TAU * v.ph1) * 0.6 + ring) * env + bloop
            sd += ring * 0.8 * env
        case 7: // grain: two decorrelated noise bands
            let n1 = noise(&v.rng)
            let h1 = n1 - v.lp - 0.3 * v.bp
            v.bp += v.fk * h1
            v.lp += v.fk * v.bp
            let n2 = noise(&v.rng)
            let h2 = n2 - v.lpB - 0.4 * v.bpB
            v.bpB += v.fk2 * h2
            v.lpB += v.fk2 * v.bpB
            let env = attack(t, 0.002) * expf(-t * (5 / max(v.dur, 0.02)))
            s = (v.bp + v.bpB * 0.45) * env
            sd = (v.bp - v.bpB) * 0.3 * env
        case 8: // squish: wobbling squelch with a wet low blob
            v.ph2 += 9 * v.bright * dt; wrap(&v.ph2)
            let x = min(t / v.dur, 1)
            let wob = 1 + 0.18 * sinf(TAU * v.ph2)
            let fc = f * (1.25 - 0.55 * x) * wob
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph3 += fc * 0.5 * dt; wrap(&v.ph3)
            svf(&v, noise(&v.rng), fc * 3, 0.9)
            let env = sinf(.pi * x)
            let wet = sinf(TAU * v.ph3) * 0.22 * (1 - x)
            s = (sinf(TAU * v.ph1) * 0.5 + v.lp * 0.35 + wet) * env
            sd = v.lp * 0.12 * env
        case 10: // twang: elastic band, bend grows with stretch (param)
            v.ph2 += 6 * dt; wrap(&v.ph2)
            let bend = 0.07 + 0.08 * min(max(v.param, 0), 1)
            let fc = f * (1 + bend * expf(-t * 6)) * (1 + 0.01 * sinf(TAU * v.ph2))
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph3 += fc * 2 * dt; wrap(&v.ph3)
            v.ph4 += fc * 3.01 * dt; wrap(&v.ph4)
            v.ph5 += fc * 1.003 * dt; wrap(&v.ph5)
            let env = attack(t, 0.003) * expf(-t * 2.4)
            let p2 = sinf(TAU * v.ph3) * 0.2 * expf(-t * 4)
            let p3 = sinf(TAU * v.ph4) * 0.08 * v.bright * expf(-t * 7)
            let tw = sinf(TAU * v.ph5) * 0.15
            s = (sinf(TAU * v.ph1) * 0.45 + tw * 0.5 + p2 + p3) * env
            sd = (tw * 0.5 + p3 * 0.5) * env
        case 12: // whoosh: two filtered noise bands, one per side, for width
            let x = min(t / v.dur, 1)
            let sx = sinf(.pi * x)
            let fc = 280 + 2400 * sx * (f / 440)
            svf(&v, noise(&v.rng), fc, 0.55)
            svfB(&v, noise(&v.rng), fc * 1.12, 0.6)
            s = (v.bp + v.bpB) * 0.5 * sx * sx * 1.1
            sd = (v.bp - v.bpB) * 0.45 * sx * sx
        case 13: // thump: soft ball bounce, warmed a little so small speakers can hear it
            let fc = f * (1 + 1.4 * expf(-t * 28))
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph2 += fc * 2 * dt; wrap(&v.ph2)
            let env = attack(t, 0.001) * expf(-t * 15)
            let raw = (sinf(TAU * v.ph1) * 0.85 + sinf(TAU * v.ph2) * 0.18 * expf(-t * 30)) * env
            s = tanhf(raw * 1.2) * 0.9 + noise(&v.rng) * expf(-t * 300) * 0.06
        case 16: // plink: a tiny water bubble that glides up and settles on its note
            let fc = f * (1 - 0.3 * expf(-t * 45))
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph2 += fc * 2.02 * dt; wrap(&v.ph2)
            let env = attack(t, 0.0015) * expf(-t * 16)
            let up = sinf(TAU * v.ph2) * 0.14 * expf(-t * 35)
            s = (sinf(TAU * v.ph1) * 0.6 + up) * env
            sd = up * 0.7 * env
        case 17: // shimmer: soft glassy cluster that swells in and trembles gently
            v.ph1 += f * dt; wrap(&v.ph1)
            v.ph2 += f * 2.003 * dt; wrap(&v.ph2)
            v.ph3 += f * 3.0 * dt; wrap(&v.ph3)
            v.ph4 += f * 4.007 * dt; wrap(&v.ph4)
            v.ph5 += 5.5 * dt; wrap(&v.ph5)
            let a = min(t / 0.06, 1)
            let env = a * expf(-t * 1.25)
            let trem = 0.85 + 0.15 * sinf(TAU * v.ph5)
            let p1 = sinf(TAU * v.ph1) * 0.3
            let p2 = sinf(TAU * v.ph2) * 0.18 * expf(-t * 0.6)
            let p3 = sinf(TAU * v.ph3) * 0.1 * v.bright * expf(-t * 1.6)
            let p4 = sinf(TAU * v.ph4) * 0.07 * v.bright * expf(-t * 2.4)
            s = (p1 + p2 + p3 + p4) * env * trem
            sd = (p2 - p4 + p3 * 0.5) * 0.6 * env * trem
        case 19: // boom: a velvety low bloom, gently saturated so phones can hear it, with a breath of air
            let fc = f * (1 + 0.35 * expf(-t * 12))
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph2 += fc * 2 * dt; wrap(&v.ph2)
            v.ph3 += fc * 3 * dt; wrap(&v.ph3)
            let a0 = min(t / 0.015, 1)
            let a = a0 * a0 * (3 - 2 * a0)
            let env = a * expf(-t * 1.7)
            let low = sinf(TAU * v.ph1) * 0.6 + sinf(TAU * v.ph2) * 0.2 * expf(-t * 2.2) + sinf(TAU * v.ph3) * 0.06 * expf(-t * 4)
            let warm = tanhf(low * 1.4) * 0.72
            let hp = noise(&v.rng) - v.lp - 0.8 * v.bp
            v.bp += v.fk * hp
            v.lp += v.fk * v.bp
            let air = v.lp * 0.2 * expf(-t * 5) * a
            s = warm * env + air
            sd = air * 0.3
        case 20: // fizz: a cloud of tiny rising bubble blips
            let x = min(t / v.dur, 1)
            let envAll = sinf(.pi * x)
            v.aux -= dt
            if v.aux <= 0 {
                v.aux = 0.006 + unit(&v.rng) * 0.035
                v.lp = 0.4 + unit(&v.rng) * 0.6
                v.bp = f * (0.6 + unit(&v.rng) * 1.4)
                v.aux2 = noise(&v.rng)
            }
            v.lp *= v.k1
            v.bp *= 1.00006
            v.ph1 += v.bp * dt; wrap(&v.ph1)
            let blip = sinf(TAU * v.ph1) * v.lp * 0.35
            s = blip * envAll
            sd = blip * v.aux2 * 0.6 * envAll
        default:
            s = 0
        }
        // Gentle output smoothing takes the edge off bright partials and noise.
        v.toneLp += (s - v.toneLp) * v.toneK
        // Short tail fade so no voice ever ends with a click.
        let tail = min(1, max(0, (v.dur - t) * v.tailK))
        v.t += dt
        if v.t >= v.dur { v.active = false }
        let g = v.gain * tail
        v.side = sd * g
        return v.toneLp * g
    }

    // MARK: Ambience

    @inline(__always) private func ambience(_ outL: inout Float, _ outR: inout Float,
                                            _ sendL: inout Float, _ sendR: inout Float) {
        for k in 0..<SynthCore.ambCount {
            let tgt = ambTgtLocal[k]
            let c = ambCur[k] + (tgt - ambCur[k]) * 0.000035
            ambCur[k] = c < 0.00005 && tgt == 0 ? 0 : c
        }
        beds.process(ambCur, &outL, &outR, &sendL, &sendR)
    }
}
