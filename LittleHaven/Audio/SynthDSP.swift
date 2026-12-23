import Foundation

// Small, allocation-free DSP building blocks used by SynthCore on the audio thread.
// Everything here allocates only in `init` and frees in `deinit`.

private let kTau: Float = 6.2831855

@inline(__always) func dspNoise(_ s: inout UInt32) -> Float {
    s ^= s << 13
    s ^= s >> 17
    s ^= s << 5
    return Float(s) * (2.0 / 4294967295.0) - 1
}

@inline(__always) func dspUnit(_ s: inout UInt32) -> Float {
    (dspNoise(&s) + 1) * 0.5
}

@inline(__always) func dspWrap(_ p: inout Float) {
    if p >= 1 { p -= Float(Int(p)) }
}

/// One-pole smoothing coefficient for a corner frequency in Hz.
@inline(__always) func dspOnePoleK(_ hz: Float, _ sr: Float) -> Float {
    min(1, max(0.00001, 1 - expf(-kTau * hz / sr)))
}

/// A value that wanders slowly between random targets, so beds never sound looped.
struct SynthDrift {
    var value: Float
    var smooth: Float
    var target: Float
    let lo: Float
    let hi: Float
    let k: Float
    let minHold: Int
    let maxHold: Int
    var count: Int = 0

    /// `seconds` is roughly how long a move takes; holds last between `holdMin` and `holdMax` seconds.
    init(lo: Float, hi: Float, seconds: Float, holdMin: Float, holdMax: Float, sr: Float, start: Float? = nil) {
        self.lo = lo
        self.hi = hi
        let s0 = start ?? (lo + hi) * 0.5
        value = s0
        smooth = s0
        target = s0
        k = min(1, 1 / max(1, seconds * sr * 0.5))
        minHold = max(1, Int(holdMin * sr))
        maxHold = max(minHold + 1, Int(holdMax * sr))
    }

    @inline(__always) mutating func next(_ rng: inout UInt32) -> Float {
        count -= 1
        if count <= 0 {
            target = lo + (hi - lo) * dspUnit(&rng)
            count = minHold + Int(dspUnit(&rng) * Float(maxHold - minHold))
        }
        value += (target - value) * k
        smooth += (value - smooth) * k
        return smooth
    }

    /// Advances `n` samples at once (for control-rate use).
    @inline(__always) mutating func advance(_ n: Int, _ rng: inout UInt32) -> Float {
        count -= n
        if count <= 0 {
            target = lo + (hi - lo) * dspUnit(&rng)
            count = minHold + Int(dspUnit(&rng) * Float(maxHold - minHold))
        }
        let kk = min(1, k * Float(n))
        value += (target - value) * kk
        smooth += (value - smooth) * kk
        return smooth
    }
}

/// A quadrature sine LFO run by rotation, so it costs no trig per sample.
struct SynthQuadLFO {
    var c: Float = 1
    var s: Float = 0
    let cw: Float
    let sw: Float

    init(hz: Float, sr: Float, phase: Float = 0) {
        let w = kTau * hz / sr
        cw = cosf(w)
        sw = sinf(w)
        c = cosf(kTau * phase)
        s = sinf(kTau * phase)
    }

    @inline(__always) mutating func step() {
        let nc = c * cw - s * sw
        let ns = s * cw + c * sw
        // Keep the radius at 1 so rounding never makes it grow or shrink.
        let g = 1.5 - 0.5 * (nc * nc + ns * ns)
        c = nc * g
        s = ns * g
    }
}

// MARK: - Reverb

/// An 8-line feedback delay network with gentle damping and slow modulation: a soft, warm room
/// that blooms around bells and pads without the metallic ring of a stock preset.
final class SynthReverb {
    private static let baseLens: [Int] = [1123, 1361, 1567, 1783, 2011, 2269, 2503, 2797]
    private static let apBase: [Int] = [149, 113, 383, 283]

    private let buf: UnsafeMutablePointer<Float>
    private let cap: UnsafeMutablePointer<Int>
    private let off: UnsafeMutablePointer<Int>
    private let len: UnsafeMutablePointer<Float>
    private let wpos: UnsafeMutablePointer<Int>
    private let gain: UnsafeMutablePointer<Float>
    private let lp: UnsafeMutablePointer<Float>
    private let total: Int

    // Input diffusion (two allpasses per side) and a short pre-delay.
    private let apBuf: UnsafeMutablePointer<Float>
    private let apLen: UnsafeMutablePointer<Int>
    private let apOff: UnsafeMutablePointer<Int>
    private let apPos: UnsafeMutablePointer<Int>
    private let apTotal: Int
    private let preL: UnsafeMutablePointer<Float>
    private let preR: UnsafeMutablePointer<Float>
    private let preLen: Int
    private var prePos = 0

    private let dampK: Float
    private let inLpK: Float
    private let hpK: Float
    private var hpL: Float = 0
    private var hpR: Float = 0
    private var inLpL: Float = 0
    private var inLpR: Float = 0
    private var lfo: SynthQuadLFO
    private let modDepth: Float

    init(sampleRate sr: Float, decay: Float = 2.6, dampHz: Float = 4800) {
        let scale = sr / 48000
        var o = 0
        cap = .allocate(capacity: 8)
        off = .allocate(capacity: 8)
        len = .allocate(capacity: 8)
        wpos = .allocate(capacity: 8)
        gain = .allocate(capacity: 8)
        lp = .allocate(capacity: 8)
        modDepth = 7 * scale
        for i in 0..<8 {
            let l = Float(SynthReverb.baseLens[i]) * scale
            let c = Int(l + modDepth * 2) + 4
            cap[i] = c
            off[i] = o
            len[i] = l
            wpos[i] = 0
            lp[i] = 0
            // Per-line feedback for the requested RT60.
            gain[i] = powf(10, -3 * l / (decay * sr))
            o += c
        }
        total = o
        buf = .allocate(capacity: o)
        buf.initialize(repeating: 0, count: o)

        apLen = .allocate(capacity: 4)
        apOff = .allocate(capacity: 4)
        apPos = .allocate(capacity: 4)
        var ao = 0
        for i in 0..<4 {
            let l = max(2, Int(Float(SynthReverb.apBase[i]) * scale))
            apLen[i] = l
            apOff[i] = ao
            apPos[i] = 0
            ao += l
        }
        apTotal = ao
        apBuf = .allocate(capacity: ao)
        apBuf.initialize(repeating: 0, count: ao)

        preLen = max(2, Int(0.016 * sr))
        preL = .allocate(capacity: preLen)
        preL.initialize(repeating: 0, count: preLen)
        preR = .allocate(capacity: preLen)
        preR.initialize(repeating: 0, count: preLen)

        dampK = dspOnePoleK(dampHz, sr)
        inLpK = dspOnePoleK(7000, sr)
        hpK = dspOnePoleK(140, sr)
        lfo = SynthQuadLFO(hz: 0.21, sr: sr)
    }

    deinit {
        buf.deallocate(); cap.deallocate(); off.deallocate(); len.deallocate()
        wpos.deallocate(); gain.deallocate(); lp.deallocate()
        apBuf.deallocate(); apLen.deallocate(); apOff.deallocate(); apPos.deallocate()
        preL.deallocate(); preR.deallocate()
    }

    @inline(__always) private func allpass(_ i: Int, _ x: Float) -> Float {
        let g: Float = 0.6
        let p = apBuf + apOff[i]
        let pos = apPos[i]
        let d = p[pos]
        let w = x + d * g
        p[pos] = w
        let n = pos + 1
        apPos[i] = n >= apLen[i] ? 0 : n
        return d - w * g
    }

    @inline(__always) private func readLine(_ i: Int, _ extra: Float) -> Float {
        let c = cap[i]
        let p = buf + off[i]
        var r = Float(wpos[i]) - len[i] - extra
        let cf = Float(c)
        if r < 0 { r += cf }
        if r < 0 { r += cf }
        let i0 = Int(r)
        let fr = r - Float(i0)
        let a = p[i0 >= c ? i0 - c : i0]
        let j = i0 + 1
        let b = p[j >= c ? j - c : j]
        return a + (b - a) * fr
    }

    @inline(__always) private func writeLine(_ i: Int, _ x: Float) {
        let p = buf + off[i]
        let w = wpos[i]
        p[w] = x
        let n = w + 1
        wpos[i] = n >= cap[i] ? 0 : n
    }

    /// Feeds one stereo sample of send signal and adds the wet output to `outL` / `outR`.
    @inline(__always) func process(_ inL: Float, _ inR: Float, _ outL: inout Float, _ outR: inout Float) {
        // Keep lows and harsh highs out of the tail.
        inLpL += (inL - inLpL) * inLpK
        inLpR += (inR - inLpR) * inLpK
        hpL += (inLpL - hpL) * hpK
        hpR += (inLpR - hpR) * hpK
        var xl = inLpL - hpL
        var xr = inLpR - hpR

        // Pre-delay
        let pl = preL[prePos]
        let pr = preR[prePos]
        preL[prePos] = xl
        preR[prePos] = xr
        prePos += 1
        if prePos >= preLen { prePos = 0 }
        xl = allpass(1, allpass(0, pl))
        xr = allpass(3, allpass(2, pr))

        lfo.step()
        let m1 = modDepth * (1 + lfo.c)
        let m2 = modDepth * (1 + lfo.s)
        let m3 = modDepth * (1 - lfo.c)
        let m4 = modDepth * (1 - lfo.s)

        var d0 = readLine(0, m1)
        var d1 = readLine(1, 0)
        var d2 = readLine(2, m2)
        var d3 = readLine(3, 0)
        var d4 = readLine(4, m3)
        var d5 = readLine(5, 0)
        var d6 = readLine(6, m4)
        var d7 = readLine(7, 0)

        // Gentle damping inside the loop: the tail gets warmer as it fades.
        let k = dampK
        lp[0] += (d0 - lp[0]) * k; d0 = lp[0]
        lp[1] += (d1 - lp[1]) * k; d1 = lp[1]
        lp[2] += (d2 - lp[2]) * k; d2 = lp[2]
        lp[3] += (d3 - lp[3]) * k; d3 = lp[3]
        lp[4] += (d4 - lp[4]) * k; d4 = lp[4]
        lp[5] += (d5 - lp[5]) * k; d5 = lp[5]
        lp[6] += (d6 - lp[6]) * k; d6 = lp[6]
        lp[7] += (d7 - lp[7]) * k; d7 = lp[7]

        let wl = (d0 + d2 + d4 + d6) * 0.5
        let wr = (d1 + d3 + d5 + d7) * 0.5
        outL += wl
        outR += wr

        // Orthonormal 8x8 Hadamard mix.
        let a0 = d0 + d1, a1 = d0 - d1, a2 = d2 + d3, a3 = d2 - d3
        let a4 = d4 + d5, a5 = d4 - d5, a6 = d6 + d7, a7 = d6 - d7
        let b0 = a0 + a2, b2 = a0 - a2, b1 = a1 + a3, b3 = a1 - a3
        let b4 = a4 + a6, b6 = a4 - a6, b5 = a5 + a7, b7 = a5 - a7
        let h: Float = 0.35355339
        let c0 = (b0 + b4) * h, c4 = (b0 - b4) * h
        let c1 = (b1 + b5) * h, c5 = (b1 - b5) * h
        let c2 = (b2 + b6) * h, c6 = (b2 - b6) * h
        let c3 = (b3 + b7) * h, c7 = (b3 - b7) * h

        let tiny: Float = 1e-18
        writeLine(0, c0 * gain[0] + xl + tiny)
        writeLine(1, c1 * gain[1] + xr)
        writeLine(2, c2 * gain[2] + xl)
        writeLine(3, c3 * gain[3] - xr)
        writeLine(4, c4 * gain[4] - xl)
        writeLine(5, c5 * gain[5] + xr - tiny)
        writeLine(6, c6 * gain[6] - xl)
        writeLine(7, c7 * gain[7] - xr)
    }
}

// MARK: - Chorus (for bells and pads)

/// Mono in, stereo out: two slowly swaying taps that give bells a soft, glassy width.
final class SynthChorus {
    private let bufL: UnsafeMutablePointer<Float>
    private let cap: Int
    private var w = 0
    private var lfo: SynthQuadLFO
    private var lfo2: SynthQuadLFO
    private let baseL: Float
    private let baseR: Float
    private let depth: Float

    init(sampleRate sr: Float) {
        cap = Int(0.045 * sr) + 8
        bufL = .allocate(capacity: cap)
        bufL.initialize(repeating: 0, count: cap)
        baseL = 0.0125 * sr
        baseR = 0.0165 * sr
        depth = 0.0032 * sr
        lfo = SynthQuadLFO(hz: 0.27, sr: sr)
        lfo2 = SynthQuadLFO(hz: 0.19, sr: sr, phase: 0.3)
    }

    deinit { bufL.deallocate() }

    @inline(__always) private func tap(_ delay: Float) -> Float {
        var r = Float(w) - delay
        let cf = Float(cap)
        if r < 0 { r += cf }
        if r < 0 { r += cf }
        let i0 = Int(r)
        let fr = r - Float(i0)
        let a = bufL[i0 >= cap ? i0 - cap : i0]
        let j = i0 + 1
        let b = bufL[j >= cap ? j - cap : j]
        return a + (b - a) * fr
    }

    @inline(__always) func process(_ x: Float, _ outL: inout Float, _ outR: inout Float) {
        bufL[w] = x
        lfo.step()
        lfo2.step()
        let dl = baseL + depth * (0.5 + 0.5 * lfo.s)
        let dr = baseR + depth * (0.5 + 0.5 * lfo2.c)
        outL += tap(dl)
        outR += tap(dr)
        w += 1
        if w >= cap { w = 0 }
    }
}

// MARK: - Soft ping-pong echo

/// A warm, darkening echo that bounces left and right a few times.
final class SynthEcho {
    private let bufL: UnsafeMutablePointer<Float>
    private let bufR: UnsafeMutablePointer<Float>
    private let len: Int
    private var pos = 0
    private var lpL: Float = 0
    private var lpR: Float = 0
    private var hpL: Float = 0
    private var hpR: Float = 0
    private let lpK: Float
    private let hpK: Float
    private let feedback: Float

    init(sampleRate sr: Float, seconds: Float = 0.42, feedback: Float = 0.34) {
        len = max(16, Int(seconds * sr))
        bufL = .allocate(capacity: len)
        bufL.initialize(repeating: 0, count: len)
        bufR = .allocate(capacity: len)
        bufR.initialize(repeating: 0, count: len)
        lpK = dspOnePoleK(2600, sr)
        hpK = dspOnePoleK(160, sr)
        self.feedback = feedback
    }

    deinit { bufL.deallocate(); bufR.deallocate() }

    @inline(__always) func process(_ x: Float, _ outL: inout Float, _ outR: inout Float) {
        let rl = bufL[pos]
        let rr = bufR[pos]
        lpL += (rl - lpL) * lpK
        lpR += (rr - lpR) * lpK
        hpL += (lpL - hpL) * hpK
        hpR += (lpR - hpR) * hpK
        let fl = lpL - hpL
        let fr = lpR - hpR
        // Left hears the dry send; each bounce crosses to the other side.
        bufL[pos] = x + fr * feedback
        bufR[pos] = fl * feedback
        outL += fl
        outR += fr
        pos += 1
        if pos >= len { pos = 0 }
    }
}
