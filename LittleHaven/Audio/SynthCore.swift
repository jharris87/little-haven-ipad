import Foundation
import os

/// Every sound in Little Haven is synthesized live. Nothing is a recording.
/// New cases are always appended so existing raw values never change.
enum VoiceKind: Int32 {
    case bell = 0      // crystal chime (FM bell)
    case marimba       // wooden keys
    case harp          // plucked string (Karplus-Strong)
    case pad           // soft warm tone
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

    // Audio-thread-only storage
    private let voices: UnsafeMutablePointer<Voice>
    private let ks: UnsafeMutablePointer<Float>
    private let work: UnsafeMutablePointer<VoiceEvent>
    private let ambCur: UnsafeMutablePointer<Float>
    private let ambTgtLocal: UnsafeMutablePointer<Float>
    private var rng: UInt32 = 0x9E3779B9
    private let toneOnLocal: UnsafeMutablePointer<Float>
    private let toneMidiLocal: UnsafeMutablePointer<Float>
    private static let bedNotes: [Float] = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.66]
    private static let pondNotes: [Float] = [392.0, 440.0, 523.25, 587.33, 659.25, 783.99]
    private static let nightNotes: [Float] = [1046.5, 1174.66, 1318.51, 1567.98, 1760.0, 2093.0]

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

    // Smoothed (audio thread)
    private var voiceGain: Float = 1
    private var ambGain: Float = 1
    private var master: Float = 0.75

    // Soft master limiter (audio thread)
    private var limEnv: Float = 0
    private let limRelease: Float
    private let limThreshold: Float = 0.62

    // Ambience state (audio thread)
    private var rainA: Float = 0, rainB: Float = 0, rainC: Float = 0, rainD: Float = 0
    private var dropEnv: Float = 0, dropPh: Float = 0, dropF: Float = 2000, dropPan: Float = 0
    private var windBrown: Float = 0, windBrownR: Float = 0
    private var windLp: Float = 0, windBp: Float = 0, windLpR: Float = 0, windBpR: Float = 0
    private var windL1: Float = 0, windL2: Float = 0.3
    private var brookLp: Float = 0, brookBp: Float = 0, brookLpR: Float = 0, brookBpR: Float = 0
    private var brookFc: Float = 1500
    private var blipEnv: Float = 0, blipPh: Float = 0, blipF: Float = 600, blipPan: Float = 0
    private var birdWait: Int = 20000, birdNotes = 0, birdT: Float = 0, birdF: Float = 3000, birdPh: Float = 0, birdPan: Float = 0
    private var crPh1: Float = 0, crPh2: Float = 0, crPulse1: Float = 0, crPulse2: Float = 0.3, crCycle1: Float = 0, crCycle2: Float = 0.45
    private var riverLp: Float = 0, riverLp2: Float = 0, riverLpR: Float = 0, riverSwell: Float = 0
    private var pondLp: Float = 0, pondLp2: Float = 0, pondLpR: Float = 0, pondLpR2: Float = 0
    private var pondSwell: Float = 0, pondSwell2: Float = 0.5
    private var pondWait: Int = 30000
    private var nightPh1: Float = 0, nightPh2: Float = 0, nightPh3: Float = 0, nightPh4: Float = 0, nightLfo: Float = 0
    private var nightAirLp: Float = 0, nightAirBp: Float = 0, nightAirLpR: Float = 0, nightAirBpR: Float = 0
    private let nightAirF1: Float
    private var nightWait: Int = 60000
    private var bedF: [Float] = [130.81, 196.0, 329.63]
    private var bedTarget: [Float] = [130.81, 196.0, 329.63]
    private var bedPh: [Float] = [0, 0, 0, 0, 0, 0]
    private var bedChord = 0
    private var bedCounter = 0
    private var bedBellWait = 48000
    private var bedTrem: Float = 0
    private var toneCounter: [Int] = [0, 0, 0, 0, 0]

    private static let chords: [[Float]] = [
        [130.81, 196.00, 329.63],   // C
        [110.00, 164.81, 261.63],   // Am
        [87.31, 130.81, 220.00],    // F
        [98.00, 146.83, 293.66],    // G (sus feel)
    ]

    init(sampleRate: Float) {
        sr = sampleRate
        dt = 1 / sampleRate
        limRelease = 1 - expf(-1 / (0.25 * sampleRate))
        nightAirF1 = 2 * sinf(Float.pi * 2600 / sampleRate)
        voices = .allocate(capacity: SynthCore.maxVoices)
        voices.initialize(repeating: Voice(), count: SynthCore.maxVoices)
        ks = .allocate(capacity: SynthCore.maxVoices * SynthCore.ksLen)
        ks.initialize(repeating: 0, count: SynthCore.maxVoices * SynthCore.ksLen)
        work = .allocate(capacity: SynthCore.queueCap)
        work.initialize(repeating: VoiceEvent(), count: SynthCore.queueCap)
        queue = .allocate(capacity: SynthCore.queueCap)
        queue.initialize(repeating: VoiceEvent(), count: SynthCore.queueCap)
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
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
    }

    deinit {
        voices.deallocate(); ks.deallocate(); work.deallocate(); queue.deallocate()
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

    // MARK: Audio thread

    func render(frames: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        var n = 0
        var tVoice: Float = 1, tAmb: Float = 1, tMaster: Float = 1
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
        os_unfair_lock_unlock(lock)

        for i in 0..<n { start(work[i]) }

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

        // Music bed sparkles
        if ambCur[AmbienceKind.musicBed.rawValue] > 0.02 || ambTgtLocal[AmbienceKind.musicBed.rawValue] > 0 {
            bedCounter += frames
            if bedCounter > Int(sr * 9) {
                bedCounter = 0
                bedChord = (bedChord + 1) % SynthCore.chords.count
                bedTarget = SynthCore.chords[bedChord]
            }
            bedBellWait -= frames
            if bedBellWait <= 0 {
                bedBellWait = Int(sr * (1.8 + unit(&rng) * 3.5))
                let notes = SynthCore.bedNotes
                let f = notes[Int(unit(&rng) * Float(notes.count - 1) + 0.5)]
                let amb = ambCur[AmbienceKind.musicBed.rawValue]
                let r = unit(&rng)
                let kind: VoiceKind = r < 0.4 ? .bell : (r < 0.7 ? .harp : .kalimba)
                let g: Float = kind == .kalimba ? 0.28 : 0.22
                start(VoiceEvent(kind: kind, freq: f, gain: g * amb, pan: noise(&rng) * 0.7, param: 0))
            }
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

        let ks = self.ks
        let voices = self.voices
        for f in 0..<frames {
            voiceGain += (tVoice - voiceGain) * 0.002
            ambGain += (tAmb - ambGain) * 0.002
            master += (tMaster - master) * 0.002

            var l: Float = 0
            var r: Float = 0
            for vi in 0..<SynthCore.maxVoices where voices[vi].active {
                let s = sample(&voices[vi], vi, ks)
                let sd = voices[vi].side
                l += (s + sd) * voices[vi].panL
                r += (s - sd) * voices[vi].panR
            }
            l *= voiceGain
            r *= voiceGain

            var al: Float = 0
            var ar: Float = 0
            ambience(&al, &ar)
            l += al * ambGain
            r += ar * ambGain

            // Soft limiter: fast attack, slow release, so a crowd of voices gets quieter instead of distorting.
            l *= master
            r *= master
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
            left[f] = tanhf(l)
            right[f] = tanhf(r)
        }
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

        var toneHz: Float = 8000
        switch e.kind {
        case .bell: v.dur = 4.5; toneHz = 9000
        case .marimba: v.dur = 1.8; toneHz = 7000
        case .harp:
            v.dur = 3.6
            toneHz = 5200
            let len = Int32(min(Float(SynthCore.ksLen - 1), max(2, sr / v.freq)))
            v.ksN = len
            let base = idx * SynthCore.ksLen
            let sm: Float = min(0.6, max(0.3, 0.45 * (2 - v.bright)))
            var last: Float = 0
            for i in 0..<Int(len) {
                let x = noise(&v.rng)
                last = last * sm + x * (1 - sm)
                ks[base + i] = last
            }
        case .pad: v.dur = 5.5; toneHz = 3200
        case .sparkle: v.dur = 1.6; toneHz = 8000
        case .pop: v.dur = 0.3; toneHz = 6500
        case .drop: v.dur = 0.6; toneHz = 6000
        case .grain: v.dur = e.param > 0 ? e.param : 0.12; toneHz = 9000
        case .squish: v.dur = e.param > 0 ? e.param : 0.42; toneHz = 3500
        case .click: v.dur = 0.18; toneHz = 5000
        case .twang: v.dur = 2.2; toneHz = 5000
        case .tick: v.dur = 0.06; toneHz = 5500
        case .whoosh: v.dur = e.param > 0 ? e.param : 0.6; toneHz = 9000
        case .thump: v.dur = 0.45; toneHz = 2500
        case .glass: v.dur = 2.4; toneHz = 8500
        case .kalimba: v.dur = 2.6; toneHz = 6000
        case .plink: v.dur = 0.4; toneHz = 7000
        case .shimmer: v.dur = 3.2; toneHz = 9000
        case .tok: v.dur = 0.28; toneHz = 4500
        case .boom: v.dur = 2.4; toneHz = 1800
        case .fizz:
            v.dur = e.param > 0 ? e.param : 0.6
            toneHz = 7000
            v.aux = 0
            v.k1 = expf(-dt / 0.007)
        }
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

    @inline(__always) private func sample(_ v: inout Voice, _ index: Int, _ ks: UnsafeMutablePointer<Float>) -> Float {
        let t = v.t
        let f = v.freq
        var s: Float = 0
        var sd: Float = 0
        switch v.kind {
        case 0: // bell: FM bell with a detuned twin (slow, warm beating) and a soft hum tone
            v.ph1 += f * dt; wrap(&v.ph1)
            v.ph2 += f * 3.5 * dt; wrap(&v.ph2)
            v.ph3 += f * 2.756 * dt; wrap(&v.ph3)
            v.ph4 += f * 1.0031 * dt; wrap(&v.ph4)
            v.ph5 += f * 0.5 * dt; wrap(&v.ph5)
            let idx = 1.6 * v.bright * expf(-t * 3.2)
            let env = attack(t, 0.003) * expf(-t * 1.35)
            let mod2 = sinf(TAU * v.ph2)
            let body = sinf(TAU * v.ph1 + idx * mod2) * 0.42
            let twin = sinf(TAU * v.ph4 + idx * 0.6 * mod2) * 0.2
            let third = sinf(TAU * v.ph3) * 0.14 * expf(-t * 2.4)
            let hum = sinf(TAU * v.ph5) * 0.07 * expf(-t * 0.9)
            s = (body + twin * 0.5 + third + hum) * env
            sd = (twin * 0.5 + third * 0.3) * env
        case 1: // marimba: warm bar, a whisper of mallet, gentle chorus
            v.ph1 += f * dt; wrap(&v.ph1)
            v.ph2 += f * 3.93 * dt; wrap(&v.ph2)
            v.ph3 += f * 9.2 * dt; wrap(&v.ph3)
            v.ph4 += f * 1.002 * dt; wrap(&v.ph4)
            let env = attack(t, 0.002)
            let fund = sinf(TAU * v.ph1) * expf(-t * 3.6)
            let twin = sinf(TAU * v.ph4) * expf(-t * 4.2) * 0.25
            let p2 = 0.3 * v.bright * sinf(TAU * v.ph2) * expf(-t * 12)
            let p3 = 0.07 * v.bright * sinf(TAU * v.ph3) * expf(-t * 34)
            let mallet = noise(&v.rng) * expf(-t * 600) * 0.06 * v.bright
            s = (fund + twin * 0.5 + p2 + p3 + mallet) * env * 0.6
            sd = twin * 0.5 * env * 0.6
        case 2: // harp (Karplus-Strong) with a little stereo from the other half of the string
            let base = index * SynthCore.ksLen
            let nN = Int(v.ksN)
            let pos = Int(v.ksPos)
            let nxt = pos + 1 >= nN ? 0 : pos + 1
            let a = ks[base + pos]
            let b = ks[base + nxt]
            let c = ks[base + (pos + nN / 2) % nN]
            ks[base + pos] = (a + b) * 0.5 * 0.9968
            v.ksPos = Int32(nxt)
            v.ph1 += f * dt; wrap(&v.ph1)
            let fade = min(1, (v.dur - t) * 3)
            s = (a * 0.72 + sinf(TAU * v.ph1) * 0.14 * expf(-t * 2)) * fade
            sd = c * 0.16 * fade
        case 3: // pad: three-voice chorus, slow breathing, wide
            v.ph1 += f * dt; wrap(&v.ph1)
            v.ph2 += f * 1.0045 * dt; wrap(&v.ph2)
            v.ph3 += f * 2.002 * dt; wrap(&v.ph3)
            v.ph4 += f * 0.9962 * dt; wrap(&v.ph4)
            v.ph5 += 0.35 * dt; wrap(&v.ph5)
            let a0 = min(t / 0.45, 1)
            let a = a0 * a0 * (3 - 2 * a0)
            let env = a * expf(-max(t - 0.45, 0) * 0.85)
            let breathe = 1 + 0.06 * sinf(TAU * v.ph5)
            let x1 = sinf(TAU * v.ph1) * 0.42
            let x2 = sinf(TAU * v.ph2) * 0.3
            let x4 = sinf(TAU * v.ph4) * 0.3
            let oct = sinf(TAU * v.ph3) * 0.08 * v.bright
            s = (x1 + (x2 + x4) * 0.5 + oct) * env * 0.6 * breathe
            sd = (x2 - x4) * 0.5 * env * 0.6
        case 4: // sparkle
            v.ph1 += f * dt; wrap(&v.ph1)
            v.ph2 += f * 2 * dt; wrap(&v.ph2)
            v.ph3 += f * 4.2 * dt; wrap(&v.ph3)
            v.ph4 += f * 1.004 * dt; wrap(&v.ph4)
            let env = attack(t, 0.002) * expf(-t * 4.5)
            let m = sinf(TAU * v.ph1 + 0.9 * v.bright * expf(-t * 8) * sinf(TAU * v.ph2)) * 0.4
            let tw = sinf(TAU * v.ph4) * 0.12 * expf(-t * 3)
            s = (m + tw * 0.5 + sinf(TAU * v.ph3) * 0.08 * expf(-t * 11)) * env
            sd = tw * 0.5 * env
        case 5: // pop: rising bloop with a soft snap
            let fc = f * (1 + 2.3 * v.bright * min(t / 0.06, 1))
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph2 += fc * 1.5 * dt; wrap(&v.ph2)
            let env = attack(t, 0.001) * expf(-t * 24)
            let upper = sinf(TAU * v.ph2) * 0.12 * expf(-t * 40)
            s = (sinf(TAU * v.ph1) * 0.7 + upper) * env + noise(&v.rng) * expf(-t * 420) * 0.16
            sd = upper * 0.6 * env
        case 6: // drop: water "bloop" with a tiny ringing partial
            let fc = f * (0.55 + 0.95 * (1 - expf(-t * 24)))
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph2 += fc * 2.6 * dt; wrap(&v.ph2)
            let env = attack(t, 0.002) * expf(-t * 10)
            let ring = sinf(TAU * v.ph2) * 0.12 * expf(-t * 30)
            s = (sinf(TAU * v.ph1) * 0.66 + ring) * env
            sd = ring * 0.8 * env
        case 7: // grain: two decorrelated noise bands
            svf(&v, noise(&v.rng), f * v.bright, 0.3)
            svfB(&v, noise(&v.rng), f * 1.37, 0.4)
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
        case 9: // click: dome click with a soft body underneath
            v.ph1 += f * dt; wrap(&v.ph1)
            v.ph2 += f * 0.5 * dt; wrap(&v.ph2)
            let body = sinf(TAU * v.ph2) * expf(-t * 30) * 0.25
            s = (sinf(TAU * v.ph1) * expf(-t * 42) * 0.55 + body + noise(&v.rng) * expf(-t * 300) * 0.2 * v.bright) * attack(t, 0.0008)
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
        case 11: // tick
            v.ph1 += f * dt; wrap(&v.ph1)
            v.ph2 += f * 0.5 * dt; wrap(&v.ph2)
            s = (sinf(TAU * v.ph1) * 0.4 + sinf(TAU * v.ph2) * 0.2 + noise(&v.rng) * 0.18 * v.bright) * expf(-t * 110)
        case 12: // whoosh: two filtered noise bands, one per side, for width
            let x = min(t / v.dur, 1)
            let sx = sinf(.pi * x)
            let fc = 280 + 2400 * sx * (f / 440)
            svf(&v, noise(&v.rng), fc, 0.55)
            svfB(&v, noise(&v.rng), fc * 1.12, 0.6)
            s = (v.bp + v.bpB) * 0.5 * sx * sx * 1.1
            sd = (v.bp - v.bpB) * 0.45 * sx * sx
        case 13: // thump: soft ball bounce, with an octave so small speakers can hear it
            let fc = f * (1 + 1.4 * expf(-t * 28))
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph2 += fc * 2 * dt; wrap(&v.ph2)
            let env = attack(t, 0.001) * expf(-t * 15)
            s = (sinf(TAU * v.ph1) * 0.85 + sinf(TAU * v.ph2) * 0.18 * expf(-t * 30)) * env + noise(&v.rng) * expf(-t * 300) * 0.08
        case 14: // glass
            v.ph1 += f * dt; wrap(&v.ph1)
            v.ph2 += f * 2.4 * dt; wrap(&v.ph2)
            v.ph3 += f * 5.4 * dt; wrap(&v.ph3)
            v.ph4 += f * 1.0035 * dt; wrap(&v.ph4)
            let env = attack(t, 0.002) * expf(-t * 2.6)
            let tw = sinf(TAU * v.ph4) * 0.18
            s = (sinf(TAU * v.ph1) * 0.38 + tw * 0.5 + sinf(TAU * v.ph2) * 0.16 * expf(-t * 4) + sinf(TAU * v.ph3) * 0.05 * v.bright * expf(-t * 9)) * env
            sd = tw * 0.5 * env
        case 15: // kalimba: round tine, quick bright overtone, soft thumb touch
            v.ph1 += f * dt; wrap(&v.ph1)
            v.ph2 += f * 5.92 * dt; wrap(&v.ph2)
            v.ph3 += f * 1.0018 * dt; wrap(&v.ph3)
            let env = attack(t, 0.0015)
            let fund = sinf(TAU * v.ph1) * expf(-t * 2.4) * 0.5
            let tw = sinf(TAU * v.ph3) * expf(-t * 2.8) * 0.16
            let ot = sinf(TAU * v.ph2) * expf(-t * 16) * 0.12 * v.bright
            let thumb = noise(&v.rng) * expf(-t * 900) * 0.05
            s = (fund + tw * 0.5 + ot + thumb) * env
            sd = (tw * 0.5 + ot * 0.3) * env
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
        case 18: // tok: soft wooden knock
            let fc = f * (1 + 0.25 * expf(-t * 60))
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph2 += fc * 2.76 * dt; wrap(&v.ph2)
            let env = attack(t, 0.0008)
            let body = sinf(TAU * v.ph1) * expf(-t * 28) * 0.55
            let wood = sinf(TAU * v.ph2) * expf(-t * 55) * 0.22 * v.bright
            let knock = noise(&v.rng) * expf(-t * 500) * 0.08
            s = (body + wood + knock) * env
            sd = wood * 0.3 * env
        case 19: // boom: rounded low bloom with a breath of air
            let fc = f * (1 + 0.5 * expf(-t * 9))
            v.ph1 += fc * dt; wrap(&v.ph1)
            v.ph2 += fc * 2 * dt; wrap(&v.ph2)
            v.ph3 += fc * 3 * dt; wrap(&v.ph3)
            let a = min(t / 0.012, 1)
            let env = a * expf(-t * 2.2)
            svf(&v, noise(&v.rng), 400, 0.8)
            let air = v.lp * 0.25 * expf(-t * 5) * a
            s = (sinf(TAU * v.ph1) * 0.55 + sinf(TAU * v.ph2) * 0.22 * expf(-t * 3) + sinf(TAU * v.ph3) * 0.08 * expf(-t * 5)) * env + air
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
        let tail = min(1, max(0, (v.dur - t) * 25))
        v.t += dt
        if v.t >= v.dur { v.active = false }
        let g = v.gain * tail
        v.side = sd * g
        return v.toneLp * g
    }

    // MARK: Ambience generators

    @inline(__always) private func ambience(_ outL: inout Float, _ outR: inout Float) {
        for k in 0..<SynthCore.ambCount {
            let tgt = ambTgtLocal[k]
            let c = ambCur[k] + (tgt - ambCur[k]) * 0.000035
            ambCur[k] = c < 0.00005 && tgt == 0 ? 0 : c
        }

        // Rain
        let rain = ambCur[0]
        if rain > 0 {
            let nl = noise(&rng), nr = noise(&rng)
            rainA += (nl - rainA) * 0.3
            rainB += (rainA - rainB) * 0.015
            rainC += (nr - rainC) * 0.3
            rainD += (rainC - rainD) * 0.015
            var l = (rainA - rainB) * 0.32
            var r = (rainC - rainD) * 0.32
            if unit(&rng) < 0.0009 {
                dropEnv = 0.6 + unit(&rng) * 0.4
                dropF = 1600 + unit(&rng) * 3000
                dropPan = noise(&rng)
                dropPh = 0
            }
            if dropEnv > 0.001 {
                dropPh += dropF * dt; wrap(&dropPh)
                dropF *= 1.00004
                dropEnv *= 0.9982
                let d = sinf(TAU * dropPh) * dropEnv * 0.09
                l += d * (1 - dropPan) * 0.5
                r += d * (1 + dropPan) * 0.5
            }
            outL += l * rain
            outR += r * rain
        }

        // Wind
        let wind = ambCur[1]
        if wind > 0 {
            windL1 += 0.06 * dt; wrap(&windL1)
            windL2 += 0.11 * dt; wrap(&windL2)
            windBrown = (windBrown + noise(&rng) * 0.04) * 0.996
            windBrownR = (windBrownR + noise(&rng) * 0.04) * 0.996
            let fc = 260 + 520 * (0.5 + 0.5 * sinf(TAU * windL1))
            let f1 = 2 * sinf(.pi * fc / sr)
            var hp = windBrown * 4 - windLp - 0.5 * windBp
            windBp += f1 * hp; windLp += f1 * windBp
            hp = windBrownR * 4 - windLpR - 0.5 * windBpR
            windBpR += f1 * hp; windLpR += f1 * windBpR
            let gust = 0.45 + 0.55 * (0.5 + 0.5 * sinf(TAU * windL2))
            outL += windBp * 0.5 * gust * wind
            outR += windBpR * 0.5 * gust * wind
        }

        // Brook
        let brook = ambCur[2]
        if brook > 0 {
            brookFc += noise(&rng) * 40
            brookFc = min(2800, max(900, brookFc))
            let f1 = 2 * sinf(.pi * brookFc / sr)
            var hp = noise(&rng) - brookLp - 0.35 * brookBp
            brookBp += f1 * hp; brookLp += f1 * brookBp
            hp = noise(&rng) - brookLpR - 0.35 * brookBpR
            brookBpR += f1 * hp; brookLpR += f1 * brookBpR
            var l = brookBp * 0.13
            var r = brookBpR * 0.13
            if unit(&rng) < 0.0005 {
                blipEnv = 0.5 + unit(&rng) * 0.5
                blipF = 380 + unit(&rng) * 600
                blipPan = noise(&rng) * 0.8
            }
            if blipEnv > 0.001 {
                blipF *= 1.00012
                blipPh += blipF * dt; wrap(&blipPh)
                blipEnv *= 0.9988
                let b = sinf(TAU * blipPh) * blipEnv * 0.12
                l += b * (1 - blipPan) * 0.5
                r += b * (1 + blipPan) * 0.5
            }
            outL += l * brook
            outR += r * brook
        }

        // Birds
        let birds = ambCur[3]
        if birds > 0 {
            if birdNotes == 0 {
                birdWait -= 1
                if birdWait <= 0 {
                    birdNotes = 2 + Int(unit(&rng) * 5)
                    birdT = 0
                    birdF = 2400 + unit(&rng) * 1800
                    birdPan = noise(&rng) * 0.9
                }
            } else {
                birdT += dt
                let noteLen: Float = 0.085, gap: Float = 0.055
                if birdT < noteLen {
                    let x = birdT / noteLen
                    let fc = birdF * (1 + 0.45 * x)
                    birdPh += fc * dt; wrap(&birdPh)
                    let s = sinf(TAU * birdPh) * sinf(.pi * x) * 0.11
                    outL += s * (1 - birdPan) * 0.5 * birds
                    outR += s * (1 + birdPan) * 0.5 * birds
                } else if birdT > noteLen + gap {
                    birdT = 0
                    birdNotes -= 1
                    birdF *= 0.94 + unit(&rng) * 0.14
                    if birdNotes == 0 { birdWait = Int(sr * (1.2 + unit(&rng) * 3.8)) }
                }
            }
        }

        // Crickets
        let cr = ambCur[4]
        if cr > 0 {
            crPh1 += 4450 * dt; wrap(&crPh1)
            crPh2 += 4780 * dt; wrap(&crPh2)
            crPulse1 += 31 * dt; wrap(&crPulse1)
            crPulse2 += 27 * dt; wrap(&crPulse2)
            crCycle1 += 0.85 * dt; wrap(&crCycle1)
            crCycle2 += 0.62 * dt; wrap(&crCycle2)
            let g1: Float = crCycle1 < 0.28 ? max(0, sinf(TAU * crPulse1)) : 0
            let g2: Float = crCycle2 < 0.22 ? max(0, sinf(TAU * crPulse2)) : 0
            let a = sinf(TAU * crPh1) * g1 * g1 * 0.05
            let b = sinf(TAU * crPh2) * g2 * g2 * 0.04
            outL += (a * 0.8 + b * 0.25) * cr
            outR += (a * 0.25 + b * 0.8) * cr
        }

        // River / riverbank
        let river = ambCur[5]
        if river > 0 {
            riverSwell += 0.07 * dt; wrap(&riverSwell)
            riverLp += (noise(&rng) - riverLp) * 0.05
            riverLp2 += (riverLp - riverLp2) * 0.12
            riverLpR += (noise(&rng) - riverLpR) * 0.05
            let sw = 0.6 + 0.4 * sinf(TAU * riverSwell)
            outL += riverLp2 * 0.9 * sw * river
            outR += riverLpR * 0.7 * sw * river
        }

        // Music bed: slow gliding chord
        let bed = ambCur[6]
        if bed > 0 {
            bedTrem += 0.18 * dt; wrap(&bedTrem)
            var l: Float = 0, r: Float = 0
            for i in 0..<3 {
                bedF[i] += (bedTarget[i] - bedF[i]) * 0.00004
                bedPh[i] += bedF[i] * dt; wrap(&bedPh[i])
                bedPh[i + 3] += bedF[i] * 1.006 * dt; wrap(&bedPh[i + 3])
                let a = sinf(TAU * bedPh[i]) * 0.05
                let b = sinf(TAU * bedPh[i + 3]) * 0.04
                l += a + b * 0.6
                r += a * 0.6 + b
            }
            let trem = 0.8 + 0.2 * sinf(TAU * bedTrem)
            outL += l * trem * bed
            outR += r * trem * bed
        }

        // Pond: slow, soft lapping water, each side swelling on its own
        let pond = ambCur[7]
        if pond > 0 {
            pondSwell += 0.11 * dt; wrap(&pondSwell)
            pondSwell2 += 0.075 * dt; wrap(&pondSwell2)
            pondLp += (noise(&rng) - pondLp) * 0.06
            pondLp2 += (pondLp - pondLp2) * 0.15
            pondLpR += (noise(&rng) - pondLpR) * 0.06
            pondLpR2 += (pondLpR - pondLpR2) * 0.15
            let s1 = 0.5 + 0.5 * sinf(TAU * pondSwell)
            let s2 = 0.5 + 0.5 * sinf(TAU * pondSwell2)
            outL += pondLp2 * 0.8 * (0.25 + 0.75 * s1 * s1) * pond
            outR += pondLpR2 * 0.8 * (0.25 + 0.75 * s2 * s2) * pond
        }

        // Night: a hushed open fifth (C and G) that breathes, plus a little air
        let night = ambCur[8]
        if night > 0 {
            nightLfo += 0.05 * dt; wrap(&nightLfo)
            nightPh1 += 130.81 * dt; wrap(&nightPh1)
            nightPh2 += 131.2 * dt; wrap(&nightPh2)
            nightPh3 += 196.0 * dt; wrap(&nightPh3)
            nightPh4 += 196.5 * dt; wrap(&nightPh4)
            let breathe = 0.7 + 0.3 * sinf(TAU * nightLfo)
            let a = sinf(TAU * nightPh1) * 0.022 + sinf(TAU * 2 * nightPh1) * 0.008 + sinf(TAU * nightPh3) * 0.014
            let b = sinf(TAU * nightPh2) * 0.022 + sinf(TAU * 2 * nightPh2) * 0.008 + sinf(TAU * nightPh4) * 0.014
            let f1 = nightAirF1
            var hp = noise(&rng) - nightAirLp - 1.2 * nightAirBp
            nightAirBp += f1 * hp; nightAirLp += f1 * nightAirBp
            hp = noise(&rng) - nightAirLpR - 1.2 * nightAirBpR
            nightAirBpR += f1 * hp; nightAirLpR += f1 * nightAirBpR
            let air = 0.03 * (0.4 + 0.6 * breathe)
            outL += (a * breathe + nightAirBp * air) * night
            outR += (b * breathe + nightAirBpR * air) * night
        }
    }
}
