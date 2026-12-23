import Foundation

// Continuous soundscapes for SynthCore. Each bed is built from noise, filters and a few sines,
// and every one of them is steered by slow random drifts so it never sounds like a loop.
// All of this runs on the audio thread: no allocation, no locks.

private let bTau: Float = 6.2831855

@inline(__always) func dspSvfK(_ hz: Float, _ sr: Float) -> Float {
    min(1.2, 2 * sinf(Float.pi * min(max(hz, 5), sr * 0.16) / sr))
}

/// Chamberlin state-variable filter (low-pass and band-pass outputs).
struct SynthSVF {
    var lp: Float = 0
    var bp: Float = 0

    @inline(__always) mutating func run(_ x: Float, _ f1: Float, _ q: Float) {
        let hp = x - lp - q * bp
        bp += f1 * hp
        lp += f1 * bp
    }
}

/// A tiny sine blip that glides and fades (water bubbles, rain drops).
struct SynthBlip {
    var env: Float = 0
    var ph: Float = 0
    var f: Float = 1000
    var glide: Float = 1
    var decay: Float = 0.999
    var pan: Float = 0

    @inline(__always) mutating func fire(f: Float, glide: Float, decay: Float, amp: Float, pan: Float) {
        // Start at phase zero: the sine rises from silence, so there is no click.
        env = amp
        ph = 0
        self.f = f
        self.glide = glide
        self.decay = decay
        self.pan = pan
    }

    @inline(__always) mutating func next(_ dt: Float) -> Float {
        if env < 0.0004 { return 0 }
        f *= glide
        ph += f * dt
        dspWrap(&ph)
        env *= decay
        return sinf(bTau * ph) * env
    }
}

/// One bird: either a quick warbler phrase or a slow, pure two-note whistle.
struct SynthBird {
    let whistler: Bool
    var wait: Int
    var notes = 0
    var t: Float = 0
    var f: Float = 3000
    var ph: Float = 0
    var trillPh: Float = 0
    var trill: Float = 0
    var sweep: Float = 0.4
    var noteLen: Float = 0.08
    var gap: Float = 0.05
    var amp: Float = 1
    var pan: Float = 0

    init(whistler: Bool, wait: Int) {
        self.whistler = whistler
        self.wait = wait
    }

    @inline(__always) mutating func render(_ rng: inout UInt32, _ dt: Float, _ sr: Float,
                                           _ outL: inout Float, _ outR: inout Float,
                                           _ sendL: inout Float, _ sendR: inout Float) {
        if notes == 0 {
            wait -= 1
            if wait > 0 { return }
            amp = 0.35 + 0.65 * dspUnit(&rng)
            pan = dspNoise(&rng) * 0.9
            t = 0
            ph = 0
            if whistler {
                notes = 2 + (dspUnit(&rng) < 0.25 ? 1 : 0)
                f = 3300 + dspUnit(&rng) * 600
                noteLen = 0.22 + dspUnit(&rng) * 0.1
                gap = 0.07 + dspUnit(&rng) * 0.05
                sweep = -0.04
                trill = 0
            } else {
                notes = 3 + Int(dspUnit(&rng) * 5)
                f = 2400 + dspUnit(&rng) * 1800
                noteLen = 0.06 + dspUnit(&rng) * 0.05
                gap = 0.04 + dspUnit(&rng) * 0.035
                let r = dspUnit(&rng)
                sweep = r < 0.5 ? 0.42 : (r < 0.8 ? -0.28 : 0.15)
                trill = dspUnit(&rng) < 0.3 ? 0.05 : 0
            }
            return
        }
        t += dt
        if t < noteLen {
            let x = t / noteLen
            trillPh += 28 * dt
            dspWrap(&trillPh)
            let fc = f * (1 + sweep * x) * (1 + trill * sinf(bTau * trillPh))
            ph += fc * dt
            dspWrap(&ph)
            let e = sinf(Float.pi * x)
            let shape = whistler ? e * e * (3 - 2 * e) : e
            var s = sinf(bTau * ph)
            if !whistler { s += sinf(2 * bTau * ph) * 0.08 }
            s *= shape * 0.095 * amp
            let gl = (1 - pan) * 0.5
            let gr = (1 + pan) * 0.5
            // Faraway birds sit further back in the room.
            let far: Float = 0.35 + 0.6 * (1 - amp)
            outL += s * gl
            outR += s * gr
            sendL += s * gl * far
            sendR += s * gr * far
        } else if t > noteLen + gap {
            t = 0
            notes -= 1
            if whistler {
                f *= 0.86 + dspUnit(&rng) * 0.04
            } else {
                f *= 0.93 + dspUnit(&rng) * 0.15
            }
            if notes == 0 {
                let lo: Float = whistler ? 4 : 1.4
                let span: Float = whistler ? 8 : 4
                wait = Int(sr * (lo + dspUnit(&rng) * span))
            }
        }
    }
}

/// One ocean wave: a slow swell, a soft crest, then a long hissing wash.
struct SynthWave {
    var env: Float = 0
    var stage = 2            // 0 rising, 1 falling, 2 resting
    var x: Float = 0
    var riseStep: Float = 0
    var fallK: Float = 0.9999
    var peak: Float = 1
    var wait: Int
    var filt = SynthSVF()
    var foamLp: Float = 0

    init(wait: Int) { self.wait = wait }

    @inline(__always) mutating func render(_ rng: inout UInt32, _ sr: Float) -> Float {
        switch stage {
        case 0:
            x += riseStep
            if x >= 1 { x = 1; stage = 1 }
            let s = x * x * (3 - 2 * x)
            env = max(env, peak * s)
        case 1:
            env *= fallK
            if env < 0.05 * peak {
                stage = 2
                wait = Int(sr * (0.4 + dspUnit(&rng) * 2.2))
            }
        default:
            env *= fallK
            wait -= 1
            if wait <= 0 {
                stage = 0
                x = 0
                peak = 0.55 + 0.45 * dspUnit(&rng)
                riseStep = 1 / (sr * (2.4 + dspUnit(&rng) * 2.0))
                fallK = expf(-1 / (sr * (1.3 + dspUnit(&rng) * 0.9)))
            }
        }
        let n = dspNoise(&rng)
        let fc = 170 + 1900 * env * env
        filt.run(n, dspSvfK(fc, sr), 0.9)
        foamLp += (n - foamLp) * 0.25
        let foam = (n - foamLp) * env * env * env * (stage == 1 ? 0.07 : 0.025)
        return filt.lp * (0.1 + 0.9 * env) * 0.42 + foam
    }
}

/// All continuous beds. `process` adds one stereo sample of dry signal and reverb send.
final class SynthBeds {
    let sr: Float
    let dt: Float
    var rng: UInt32 = 0x2545F491

    /// The music bed's pad (4 notes) and bass, in Hz. SynthCore writes these when the chord changes.
    let bedTarget: UnsafeMutablePointer<Float>
    private let bedF: UnsafeMutablePointer<Float>
    private let bedPh: UnsafeMutablePointer<Float>
    private let bedAmp: UnsafeMutablePointer<Float>
    private let bedLfoPh: UnsafeMutablePointer<Float>
    private var ctl = 0
    private var bassPh: Float = 0
    private var bassPh2: Float = 0
    private var bedBreath: Float = 1

    // Rain
    private var rHl1: Float = 0, rHl2: Float = 0, rHr1: Float = 0, rHr2: Float = 0
    private var rainInt: SynthDrift
    private var patFc: SynthDrift
    private var patL = SynthSVF(), patR = SynthSVF()
    private var rumB: Float = 0, rumLp: Float = 0
    private var drop1 = SynthBlip(), drop2 = SynthBlip()

    // Wind
    private var wBrL: Float = 0, wBrR: Float = 0
    private var wFL = SynthSVF(), wFR = SynthSVF()
    private var wCenterL: SynthDrift
    private var wCenterR: SynthDrift
    private var gust: SynthDrift
    private var leafLpL: Float = 0, leafLpR: Float = 0

    // Brook
    private var brookFc: Float = 1500
    private var brookFc2: SynthDrift
    private var bkL = SynthSVF(), bkR = SynthSVF(), bkL2 = SynthSVF(), bkR2 = SynthSVF()
    private var bub1 = SynthBlip(), bub2 = SynthBlip(), bub3 = SynthBlip()
    private var gurgleLp: Float = 0
    private var gurgle: SynthDrift

    // Birds
    private var birdA: SynthBird
    private var birdB: SynthBird
    private var birdC: SynthBird

    // Crickets
    private var crPh1: Float = 0, crPh2: Float = 0, crPh3: Float = 0
    private var crPulse1: Float = 0, crPulse2: Float = 0.3, crPulse3: Float = 0.6
    private var crCycle1: Float = 0, crCycle2: Float = 0.45, crCycle3: Float = 0.2
    private var crLevel: SynthDrift

    // River
    private var rvL1: Float = 0, rvL2: Float = 0, rvR1: Float = 0, rvR2: Float = 0
    private var rvSwell: SynthDrift
    private var rvMidL = SynthSVF(), rvMidR = SynthSVF()
    private let rvMidK: Float

    // Pond
    private var pdL1: Float = 0, pdL2: Float = 0, pdR1: Float = 0, pdR2: Float = 0
    private var lapL: Float = 0, lapR: Float = 0
    private var lapTgtL: Float = 0, lapTgtR: Float = 0
    private var lapWaitL: Int = 0, lapWaitR: Int = 9000
    private var glug = SynthBlip()

    // Night
    private var nPh1: Float = 0, nPh2: Float = 0, nPh3: Float = 0, nPh4: Float = 0, nPh5: Float = 0, nLfo: Float = 0
    private var nThird: SynthDrift
    private var nAirL = SynthSVF(), nAirR = SynthSVF()
    private let nAirK: Float

    // Ocean
    private var waveA: SynthWave
    private var waveB: SynthWave
    private var oRum: Float = 0, oRumLp: Float = 0

    // Heartbeat + hum
    private var hbT: Float = 0
    private var hbPeriod: SynthDrift
    private var hbDub = false
    private var hbA: Float = 0, hbB: Float = 0
    private var hbPh: Float = 0
    private var hbF: Float = 48
    private let hbKA: Float, hbKB: Float
    private var humPh1: Float = 0, humPh2: Float = 0, humPh3: Float = 0, humPh4: Float = 0, humLfo: Float = 0

    // Wind chimes: a soft breeze underneath; SynthCore reads `chimeGust` to strike the chimes.
    private var chBr: Float = 0, chLp: Float = 0, chBrR: Float = 0, chLpR: Float = 0
    private var chGust: SynthDrift
    private(set) var chimeGust: Float = 0.5

    // Pink and brown noise
    private var pk0L: Float = 0, pk1L: Float = 0, pk2L: Float = 0, pkLpL: Float = 0
    private var pk0R: Float = 0, pk1R: Float = 0, pk2R: Float = 0, pkLpR: Float = 0
    private let pkLpK: Float
    private var brL: Float = 0, brR: Float = 0, brHpL: Float = 0, brHpR: Float = 0, brLpL: Float = 0, brLpR: Float = 0
    private let brHpK: Float, brLpK: Float

    init(sampleRate: Float) {
        sr = sampleRate
        dt = 1 / sampleRate
        let s = sampleRate
        bedTarget = .allocate(capacity: 5)
        bedTarget.initialize(repeating: 0, count: 5)
        let start: [Float] = [196.0, 261.63, 293.66, 329.63, 65.41]
        for i in 0..<5 { bedTarget[i] = start[i] }
        bedF = .allocate(capacity: 5)
        bedF.initialize(repeating: 0, count: 5)
        for i in 0..<5 { bedF[i] = start[i] }
        bedPh = .allocate(capacity: 8)
        bedPh.initialize(repeating: 0, count: 8)
        bedAmp = .allocate(capacity: 4)
        bedAmp.initialize(repeating: 1, count: 4)
        bedLfoPh = .allocate(capacity: 4)
        bedLfoPh.initialize(repeating: 0, count: 4)
        for i in 0..<4 { bedLfoPh[i] = Float(i) * 0.27 }

        rainInt = SynthDrift(lo: 0.7, hi: 1.15, seconds: 4, holdMin: 5, holdMax: 14, sr: s)
        patFc = SynthDrift(lo: 2300, hi: 4600, seconds: 3, holdMin: 3, holdMax: 9, sr: s)
        wCenterL = SynthDrift(lo: 210, hi: 900, seconds: 4, holdMin: 4, holdMax: 11, sr: s, start: 420)
        wCenterR = SynthDrift(lo: 210, hi: 900, seconds: 4.5, holdMin: 4, holdMax: 12, sr: s, start: 560)
        gust = SynthDrift(lo: 0.3, hi: 1.0, seconds: 2.5, holdMin: 3, holdMax: 9, sr: s)
        brookFc2 = SynthDrift(lo: 600, hi: 1300, seconds: 1.5, holdMin: 1, holdMax: 4, sr: s)
        gurgle = SynthDrift(lo: 0.15, hi: 1.0, seconds: 1.2, holdMin: 1, holdMax: 5, sr: s)
        birdA = SynthBird(whistler: false, wait: Int(s * 1.5))
        birdB = SynthBird(whistler: true, wait: Int(s * 4.5))
        birdC = SynthBird(whistler: false, wait: Int(s * 6.5))
        crLevel = SynthDrift(lo: 0.6, hi: 1.0, seconds: 3, holdMin: 4, holdMax: 10, sr: s)
        rvSwell = SynthDrift(lo: 0.5, hi: 1.0, seconds: 3, holdMin: 4, holdMax: 10, sr: s)
        rvMidK = dspSvfK(650, s)
        nThird = SynthDrift(lo: 0, hi: 1, seconds: 5, holdMin: 8, holdMax: 20, sr: s, start: 0.3)
        nAirK = dspSvfK(2600, s)
        waveA = SynthWave(wait: Int(s * 0.3))
        waveB = SynthWave(wait: Int(s * 4.1))
        hbPeriod = SynthDrift(lo: 0.96, hi: 1.06, seconds: 6, holdMin: 6, holdMax: 14, sr: s, start: 1.0)
        hbKA = expf(-1 / (0.09 * s))
        hbKB = expf(-1 / (0.012 * s))
        chGust = SynthDrift(lo: 0.15, hi: 1.0, seconds: 2.5, holdMin: 2, holdMax: 8, sr: s)
        pkLpK = dspOnePoleK(6000, s)
        brHpK = dspOnePoleK(25, s)
        brLpK = dspOnePoleK(900, s)
    }

    deinit {
        bedTarget.deallocate(); bedF.deallocate(); bedPh.deallocate(); bedAmp.deallocate(); bedLfoPh.deallocate()
    }

    /// Adds one stereo sample. `lv` holds the current (smoothed) level of every AmbienceKind.
    @inline(__always) func process(_ lv: UnsafeMutablePointer<Float>, _ outL: inout Float, _ outR: inout Float,
                                   _ sendL: inout Float, _ sendR: inout Float) {
        let dt = self.dt
        let sr = self.sr

        // Rain: a soft wide hiss, a fine patter, a far-off rumble and a few close drops.
        let rain = lv[0]
        if rain > 0 {
            let nl = dspNoise(&rng), nr = dspNoise(&rng)
            rHl1 += (nl - rHl1) * 0.45
            rHl2 += (rHl1 - rHl2) * 0.035
            rHr1 += (nr - rHr1) * 0.45
            rHr2 += (rHr1 - rHr2) * 0.035
            let inten = rainInt.next(&rng)
            var l = (rHl1 - rHl2) * 0.2 * inten
            var r = (rHr1 - rHr2) * 0.2 * inten
            // Patter: sparse tiny impulses through a bright resonance.
            let pk = dspSvfK(patFc.next(&rng), sr)
            let iL: Float = dspUnit(&rng) < 0.006 * inten ? dspNoise(&rng) : 0
            let iR: Float = dspUnit(&rng) < 0.006 * inten ? dspNoise(&rng) : 0
            patL.run(iL, pk, 0.5)
            patR.run(iR, pk, 0.5)
            l += patL.bp * 0.22
            r += patR.bp * 0.22
            rumB = (rumB + dspNoise(&rng) * 0.02) * 0.995
            rumLp += (rumB - rumLp) * 0.02
            l += rumLp * 0.5
            r += rumLp * 0.45
            if dspUnit(&rng) < 0.0004 * inten {
                let a = 0.05 + dspUnit(&rng) * 0.06
                let f = 1500 + dspUnit(&rng) * 2800
                let p = dspNoise(&rng)
                if drop1.env < drop2.env {
                    drop1.fire(f: f, glide: 1.00004, decay: 0.99825, amp: a, pan: p)
                } else {
                    drop2.fire(f: f, glide: 1.00004, decay: 0.99825, amp: a, pan: p)
                }
            }
            let d1 = drop1.next(dt)
            let d2 = drop2.next(dt)
            l += d1 * (1 - drop1.pan) * 0.5 + d2 * (1 - drop2.pan) * 0.5
            r += d1 * (1 + drop1.pan) * 0.5 + d2 * (1 + drop2.pan) * 0.5
            outL += l * rain
            outR += r * rain
            sendL += l * rain * 0.12
            sendR += r * rain * 0.12
        }

        // Wind: brown noise through wandering resonances, with gusts and a rustle of leaves.
        let wind = lv[1]
        if wind > 0 {
            wBrL = (wBrL + dspNoise(&rng) * 0.04) * 0.996
            wBrR = (wBrR + dspNoise(&rng) * 0.04) * 0.996
            let kL = dspSvfK(wCenterL.next(&rng), sr)
            let kR = dspSvfK(wCenterR.next(&rng), sr)
            wFL.run(wBrL * 4, kL, 0.55)
            wFR.run(wBrR * 4, kR, 0.55)
            let g = gust.next(&rng)
            let nl = dspNoise(&rng), nr = dspNoise(&rng)
            leafLpL += (nl - leafLpL) * 0.3
            leafLpR += (nr - leafLpR) * 0.3
            let leaves = g * g * g * 0.03
            let l = wFL.bp * 0.42 * g + (nl - leafLpL) * leaves
            let r = wFR.bp * 0.42 * g + (nr - leafLpR) * leaves
            outL += l * wind
            outR += r * wind
            sendL += l * wind * 0.1
            sendR += r * wind * 0.1
        }

        // Brook: babbling water, little rising bubbles and a low gurgle.
        let brook = lv[2]
        if brook > 0 {
            brookFc += dspNoise(&rng) * 40
            brookFc = min(2800, max(900, brookFc))
            let k1 = dspSvfK(brookFc, sr)
            let k2 = dspSvfK(brookFc2.next(&rng), sr)
            bkL.run(dspNoise(&rng), k1, 0.35)
            bkR.run(dspNoise(&rng), k1, 0.35)
            bkL2.run(dspNoise(&rng), k2, 0.5)
            bkR2.run(dspNoise(&rng), k2, 0.5)
            var l = bkL.bp * 0.11 + bkL2.bp * 0.06
            var r = bkR.bp * 0.11 + bkR2.bp * 0.06
            if dspUnit(&rng) < 0.0008 {
                let f = 300 + dspUnit(&rng) * 800
                let gl = 1.00007 + dspUnit(&rng) * 0.0001
                let dec = expf(-1 / (sr * (0.025 + dspUnit(&rng) * 0.03)))
                let a = 0.06 + dspUnit(&rng) * 0.06
                let p = dspNoise(&rng) * 0.8
                if bub1.env < 0.001 {
                    bub1.fire(f: f, glide: gl, decay: dec, amp: a, pan: p)
                } else if bub2.env < 0.001 {
                    bub2.fire(f: f, glide: gl, decay: dec, amp: a, pan: p)
                } else {
                    bub3.fire(f: f, glide: gl, decay: dec, amp: a, pan: p)
                }
            }
            let b1 = bub1.next(dt), b2 = bub2.next(dt), b3 = bub3.next(dt)
            l += b1 * (1 - bub1.pan) * 0.5 + b2 * (1 - bub2.pan) * 0.5 + b3 * (1 - bub3.pan) * 0.5
            r += b1 * (1 + bub1.pan) * 0.5 + b2 * (1 + bub2.pan) * 0.5 + b3 * (1 + bub3.pan) * 0.5
            gurgleLp += (dspNoise(&rng) - gurgleLp) * 0.025
            let gg = gurgle.next(&rng)
            l += gurgleLp * 0.35 * gg
            r += gurgleLp * 0.3 * gg
            outL += l * brook
            outR += r * brook
            sendL += l * brook * 0.2
            sendR += r * brook * 0.2
        }

        // Birds: two warblers and a soft whistler, near and far.
        let birds = lv[3]
        if birds > 0 {
            var l: Float = 0, r: Float = 0, sl: Float = 0, sr2: Float = 0
            birdA.render(&rng, dt, sr, &l, &r, &sl, &sr2)
            birdB.render(&rng, dt, sr, &l, &r, &sl, &sr2)
            birdC.render(&rng, dt, sr, &l, &r, &sl, &sr2)
            outL += l * birds
            outR += r * birds
            sendL += sl * birds
            sendR += sr2 * birds
        }

        // Crickets: two nearby, one far away.
        let cr = lv[4]
        if cr > 0 {
            crPh1 += 4450 * dt; dspWrap(&crPh1)
            crPh2 += 4780 * dt; dspWrap(&crPh2)
            crPh3 += 5150 * dt; dspWrap(&crPh3)
            crPulse1 += 31 * dt; dspWrap(&crPulse1)
            crPulse2 += 27 * dt; dspWrap(&crPulse2)
            crPulse3 += 35 * dt; dspWrap(&crPulse3)
            crCycle1 += 0.85 * dt; dspWrap(&crCycle1)
            crCycle2 += 0.62 * dt; dspWrap(&crCycle2)
            crCycle3 += 0.47 * dt; dspWrap(&crCycle3)
            let g1: Float = crCycle1 < 0.28 ? max(0, sinf(bTau * crPulse1)) : 0
            let g2: Float = crCycle2 < 0.22 ? max(0, sinf(bTau * crPulse2)) : 0
            let g3: Float = crCycle3 < 0.18 ? max(0, sinf(bTau * crPulse3)) : 0
            let lvl = crLevel.next(&rng)
            let a = sinf(bTau * crPh1) * g1 * g1 * 0.045 * lvl
            let b = sinf(bTau * crPh2) * g2 * g2 * 0.036
            let c = sinf(bTau * crPh3) * g3 * g3 * 0.016
            let l = a * 0.8 + b * 0.25 + c * 0.5
            let r = a * 0.25 + b * 0.8 + c * 0.6
            outL += l * cr
            outR += r * cr
            sendL += (a * 0.2 + c * 0.9) * cr
            sendR += (b * 0.2 + c * 0.9) * cr
        }

        // River: deep, slow, rolling water.
        let river = lv[5]
        if river > 0 {
            let sw = rvSwell.next(&rng)
            rvL1 += (dspNoise(&rng) - rvL1) * 0.05
            rvL2 += (rvL1 - rvL2) * 0.12
            rvR1 += (dspNoise(&rng) - rvR1) * 0.05
            rvR2 += (rvR1 - rvR2) * 0.12
            rvMidL.run(dspNoise(&rng), rvMidK, 0.8)
            rvMidR.run(dspNoise(&rng), rvMidK, 0.8)
            let l = (rvL2 * 0.7 + rvMidL.bp * 0.035) * sw
            let r = (rvR2 * 0.7 + rvMidR.bp * 0.035) * (1.25 - sw * 0.5) * sw
            outL += l * river
            outR += r * river
            sendL += l * river * 0.08
            sendR += r * river * 0.08
        }

        // Music bed: a warm, slowly breathing chord with a soft bass. Melody notes come from SynthCore.
        let bed = lv[6]
        if bed > 0 {
            ctl -= 1
            if ctl <= 0 {
                ctl = 64
                let step = 64 * dt
                let rates: (Float, Float, Float, Float) = (0.071, 0.093, 0.057, 0.083)
                bedLfoPh[0] += rates.0 * step
                bedLfoPh[1] += rates.1 * step
                bedLfoPh[2] += rates.2 * step
                bedLfoPh[3] += rates.3 * step
                for i in 0..<4 {
                    if bedLfoPh[i] >= 1 { bedLfoPh[i] -= 1 }
                    bedAmp[i] = 0.62 + 0.38 * (0.5 + 0.5 * sinf(bTau * bedLfoPh[i]))
                }
                bedBreath = 0.85 + 0.15 * bedAmp[0]
            }
            var l: Float = 0, r: Float = 0
            for i in 0..<4 {
                bedF[i] += (bedTarget[i] - bedF[i]) * 0.00008
                let f = bedF[i]
                bedPh[i] += f * 0.9982 * dt; dspWrap(&bedPh[i])
                bedPh[i + 4] += f * 1.0021 * dt; dspWrap(&bedPh[i + 4])
                let pa = sinf(bTau * bedPh[i])
                let pb = sinf(bTau * bedPh[i + 4] + 0.3 * pa)
                let g = bedAmp[i] * 0.03
                // Alternate sides so the chord is wide.
                if i % 2 == 0 {
                    l += (pa * 0.7 + pb * 0.3) * g
                    r += (pa * 0.3 + pb * 0.7) * g
                } else {
                    l += (pa * 0.3 + pb * 0.7) * g
                    r += (pa * 0.7 + pb * 0.3) * g
                }
            }
            bedF[4] += (bedTarget[4] - bedF[4]) * 0.00008
            bassPh += bedF[4] * dt; dspWrap(&bassPh)
            bassPh2 += bedF[4] * 2.003 * dt; dspWrap(&bassPh2)
            let bass = (sinf(bTau * bassPh) * 0.034 + sinf(bTau * bassPh2) * 0.014) * bedBreath
            l = l * bedBreath + bass
            r = r * bedBreath + bass
            outL += l * bed
            outR += r * bed
            sendL += l * bed * 0.35
            sendR += r * bed * 0.35
        }

        // Pond: water lapping gently at the edge, each side on its own rhythm.
        let pond = lv[7]
        if pond > 0 {
            pdL1 += (dspNoise(&rng) - pdL1) * 0.06
            pdL2 += (pdL1 - pdL2) * 0.15
            pdR1 += (dspNoise(&rng) - pdR1) * 0.06
            pdR2 += (pdR1 - pdR2) * 0.15
            lapWaitL -= 1
            if lapWaitL <= 0 {
                lapWaitL = Int(sr * (1.6 + dspUnit(&rng) * 2.6))
                lapTgtL = 0.6 + 0.4 * dspUnit(&rng)
            }
            lapWaitR -= 1
            if lapWaitR <= 0 {
                lapWaitR = Int(sr * (1.8 + dspUnit(&rng) * 2.8))
                lapTgtR = 0.6 + 0.4 * dspUnit(&rng)
            }
            // Quick soft rise toward the lap, slower fall away.
            lapL += (lapTgtL - lapL) * 0.00012
            lapR += (lapTgtR - lapR) * 0.00012
            lapTgtL *= 0.99996
            lapTgtR *= 0.99996
            var l = pdL2 * 0.8 * (0.22 + 0.78 * lapL * lapL)
            var r = pdR2 * 0.8 * (0.22 + 0.78 * lapR * lapR)
            if dspUnit(&rng) < 0.00008 {
                glug.fire(f: 170 + dspUnit(&rng) * 240, glide: 1.00012, decay: expf(-1 / (sr * 0.06)),
                          amp: 0.07, pan: dspNoise(&rng) * 0.7)
            }
            let gl = glug.next(dt)
            l += gl * (1 - glug.pan) * 0.5
            r += gl * (1 + glug.pan) * 0.5
            outL += l * pond
            outR += r * pond
            sendL += l * pond * 0.2
            sendR += r * pond * 0.2
        }

        // Night: a hushed open fifth that breathes, a third that comes and goes, and a little air.
        let night = lv[8]
        if night > 0 {
            nLfo += 0.05 * dt; dspWrap(&nLfo)
            nPh1 += 130.81 * dt; dspWrap(&nPh1)
            nPh2 += 131.2 * dt; dspWrap(&nPh2)
            nPh3 += 196.0 * dt; dspWrap(&nPh3)
            nPh4 += 196.5 * dt; dspWrap(&nPh4)
            nPh5 += 329.63 * dt; dspWrap(&nPh5)
            let third = nThird.next(&rng)
            let breathe = 0.7 + 0.3 * sinf(bTau * nLfo)
            let e = sinf(bTau * nPh5) * 0.008 * third
            let a = sinf(bTau * nPh1) * 0.022 + sinf(2 * bTau * nPh1) * 0.008 + sinf(bTau * nPh3) * 0.014 + e
            let b = sinf(bTau * nPh2) * 0.022 + sinf(2 * bTau * nPh2) * 0.008 + sinf(bTau * nPh4) * 0.014 + e
            nAirL.run(dspNoise(&rng), nAirK, 1.2)
            nAirR.run(dspNoise(&rng), nAirK, 1.2)
            let air = 0.03 * (0.4 + 0.6 * breathe)
            let l = a * breathe + nAirL.bp * air
            let r = b * breathe + nAirR.bp * air
            outL += l * night
            outR += r * night
            sendL += l * night * 0.4
            sendR += r * night * 0.4
        }

        // Ocean: slow waves rolling in on each side, over a deep rumble.
        let ocean = lv[9]
        if ocean > 0 {
            let a = waveA.render(&rng, sr)
            let b = waveB.render(&rng, sr)
            oRum = (oRum + dspNoise(&rng) * 0.02) * 0.995
            oRumLp += (oRum - oRumLp) * 0.015
            let l = a * 0.8 + b * 0.35 + oRumLp * 0.5
            let r = a * 0.35 + b * 0.8 + oRumLp * 0.5
            outL += l * ocean
            outR += r * ocean
            sendL += l * ocean * 0.15
            sendR += r * ocean * 0.15
        }

        // Heartbeat: a slow, soft "lub-dub" under a warm hum that breathes about six times a minute.
        let hb = lv[10]
        if hb > 0 {
            hbT += dt
            let period = hbPeriod.next(&rng)
            if !hbDub && hbT >= 0.3 {
                hbDub = true
                hbA = 0.72; hbB = 0.72; hbF = 56
            }
            if hbT >= period {
                hbT = 0
                hbDub = false
                hbA = 1; hbB = 1; hbF = 48
            }
            hbA *= hbKA
            hbB *= hbKB
            let env = (hbA - hbB) * 1.55
            hbPh += hbF * (1 + 0.25 * hbB) * dt; dspWrap(&hbPh)
            let x = sinf(bTau * hbPh) * 0.5 + sinf(2 * bTau * hbPh) * 0.25 + sinf(3 * bTau * hbPh) * 0.08
            let beat = x * env * 0.36
            humLfo += 0.1 * dt; dspWrap(&humLfo)
            humPh1 += 65.41 * dt; dspWrap(&humPh1)
            humPh2 += 98.0 * dt; dspWrap(&humPh2)
            humPh3 += 130.81 * dt; dspWrap(&humPh3)
            humPh4 += 131.1 * dt; dspWrap(&humPh4)
            let br = 0.6 + 0.4 * (0.5 + 0.5 * sinf(bTau * humLfo))
            let h1 = sinf(bTau * humPh1) * 0.028 + sinf(bTau * humPh2) * 0.016
            let hl = (h1 + sinf(bTau * humPh3) * 0.014) * br
            let hr = (h1 + sinf(bTau * humPh4) * 0.014) * br
            outL += (beat + hl) * hb
            outR += (beat + hr) * hb
            sendL += (beat * 0.05 + hl * 0.2) * hb
            sendR += (beat * 0.05 + hr * 0.2) * hb
        }

        // Wind chimes: only the breeze lives here; the chimes themselves are voices.
        let chimes = lv[11]
        if chimes > 0 {
            let g = chGust.next(&rng)
            chimeGust = g
            chBr = (chBr + dspNoise(&rng) * 0.03) * 0.996
            chBrR = (chBrR + dspNoise(&rng) * 0.03) * 0.996
            chLp += (chBr - chLp) * 0.06
            chLpR += (chBrR - chLpR) * 0.06
            let l = chLp * 0.6 * g
            let r = chLpR * 0.6 * g
            outL += l * chimes
            outR += r * chimes
            sendL += l * chimes * 0.1
            sendR += r * chimes * 0.1
        }

        // Pink noise: soft, even and steady.
        let pink = lv[13]
        if pink > 0 {
            let wl = dspNoise(&rng), wr = dspNoise(&rng)
            pk0L = 0.99765 * pk0L + wl * 0.0990460
            pk1L = 0.96300 * pk1L + wl * 0.2965164
            pk2L = 0.57000 * pk2L + wl * 1.0526913
            pk0R = 0.99765 * pk0R + wr * 0.0990460
            pk1R = 0.96300 * pk1R + wr * 0.2965164
            pk2R = 0.57000 * pk2R + wr * 1.0526913
            let pl = pk0L + pk1L + pk2L + wl * 0.1848
            let pr = pk0R + pk1R + pk2R + wr * 0.1848
            pkLpL += (pl - pkLpL) * pkLpK
            pkLpR += (pr - pkLpR) * pkLpK
            outL += pkLpL * 0.042 * pink
            outR += pkLpR * 0.042 * pink
        }

        // Brown noise: deep and rumbly, like a distant waterfall.
        let brown = lv[14]
        if brown > 0 {
            brL = (brL + 0.02 * dspNoise(&rng)) * (1 / 1.02)
            brR = (brR + 0.02 * dspNoise(&rng)) * (1 / 1.02)
            brHpL += (brL - brHpL) * brHpK
            brHpR += (brR - brHpR) * brHpK
            brLpL += ((brL - brHpL) - brLpL) * brLpK
            brLpR += ((brR - brHpR) - brLpR) * brLpK
            outL += brLpL * 1.3 * brown
            outR += brLpR * 1.3 * brown
        }
    }
}
