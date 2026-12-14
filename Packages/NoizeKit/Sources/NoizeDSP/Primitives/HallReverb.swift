import Foundation

// Owner: wave 5 BELLS. Used by the bells (BellEngine, ChimesEngine, BellVoice) and the recording engine's `space`.

/// Large, wide hall for bells: a high-passed send, six early reflections (7–42 ms, alternating sides), a pre-delay
/// into two Schroeder allpass diffusers per channel (heard directly, so the space has no hole before the tail), then
/// an 8-line feedback delay network (Householder matrix, one-pole damping in the loop, lines 46–113 ms at 48 kHz,
/// four of them slowly modulated) whose left and right outputs come from disjoint lines, so the tail is wide and
/// nearly uncorrelated between the ears above a few hundred hertz; below `bassCrossoverHz` the right wet output
/// follows the left one, as low notes in a real room reach both ears nearly in phase (no anti-phase bell
/// fundamental, safe in mono). The dry path is untouched and the late tail starts after the pre-delay, so strikes
/// keep their attack. The wet output is normalised to the send level (an estimate per setting, then a slow level
/// steadying for held tones), so `mix` (equal-power) changes the space, not the loudness.
/// Real-time safe after init (no allocation, no locks); every call processes a whole block in place, and the output
/// does not depend on how the input is cut into blocks.
public final class HallReverb {
    /// Delay line lengths at 48 kHz (46–113 ms). Copied into locals in `init`; statics are never read while rendering.
    private static let baseLines: [Double] = [2203, 2647, 3121, 3539, 4027, 4483, 4957, 5413]
    /// Allpass diffusers: left 1, left 2, right 1, right 2 (4.8–12.9 ms at 48 kHz).
    private static let baseDiffusers: [Double] = [229, 557, 263, 619]
    /// Early reflections (ms) and their gains; even ones go left, odd ones right, each read from the other side
    /// every second tap so the first echoes already cross the stereo field.
    private static let reflectionMs: [Double] = [7.3, 11.9, 17.1, 23.7, 31.3, 41.9]
    private static let reflectionGains: [Float] = [0.50, 0.43, 0.36, 0.30, 0.25, 0.21]
    static let maxPreDelayMs = 60.0
    static let diffusion: Float = 0.6
    /// Floats added after each buffer so power-of-two buffers do not start on the same cache sets.
    static let cachePad = 80
    /// Power shares of the wet output (each part normalised to white noise): early reflections, the diffused send
    /// right after the pre-delay (fills the gap until the first line comes round), and the tail.
    static let reflectionsShare: Float = 0.3
    static let diffuseShare: Float = 0.15
    static let tailTrimDb = 1.5
    /// Default of `set`'s `bassCrossoverHz`.
    public static let defaultBassCrossoverHz: Float = 120
    /// Slow modulation of four line lengths (1, 2, 5, 6: two per side; ± this much, sine, one rate per line): the
    /// matrix couples every line, so a steady tone sweeps across the network's modes instead of sitting on one peak
    /// or notch, and its wet level and stereo phase average out over a few seconds. Pitch wobble of the tail stays
    /// under 1.5 cents. The other lines hold the mean length.
    static let modulationDepthMs = 0.4
    static let modulationRatesHz: [Double] = [0.127, 0.151, 0.173, 0.211]
    /// Frames between modulation updates (the fractional delays hold within one update).
    static let modulationBlock = 16
    /// Wet level steadying: a pure tone in any reverberant space lands on a random mix of modes (about ±5 dB from
    /// one pitch to the next), so a bowl would get louder or softer as its pitch changes. The send and wet powers
    /// are followed slowly (`levelSeconds`) and the wet gain moves (`levelGainSeconds`) towards send/wet, within
    /// ±`levelRangeDb`. It only adapts while the send holds or fades slowly (≥ `levelHoldRatio` of its average),
    /// so a tail after the input stops, or after a short strike, is left alone.
    static let levelSeconds = 1.5
    static let levelGainSeconds = 2.0
    static let levelRangeDb: Float = 6
    static let levelHoldRatio: Float = 0.25

    public let sampleRate: Double
    private let storage: UnsafeMutablePointer<Float>
    private let total: Int
    // Every buffer is a power of two long and indexed from one shared write counter (no wrap branches).
    private var write = 0
    private let counterMask: Int
    // Delay lines: line k starts at k · lineStride (capacity plus a pad, so the lines do not alias in the cache).
    private let lineStride: Int, lineMask: Int
    private let n0: Int, n1: Int, n2: Int, n3: Int, n4: Int, n5: Int, n6: Int, n7: Int
    /// Line modulation: per modulated line a phasor (cos, sin) turned by a fixed step at every update; the read
    /// offset is n_k + depth · (1 + sin), read with linear interpolation. Layout: cos ×4, sin ×4, step cos ×4,
    /// step sin ×4, then the starting cos ×4 and sin ×4 (for `reset`).
    private let modulation: UnsafeMutablePointer<Float>
    private var modulationDepth: Float
    /// Shares and depth in use (the statics; tests may change them before `set`).
    private var reflectionsShareInUse = HallReverb.reflectionsShare
    private var diffuseShareInUse = HallReverb.diffuseShare
    static let maxModulationDepthMs = 2.0
    private var modulationCountdown = 0
    // Wet level steadying (updated with the modulation).
    private var sendSum: Float = 0, wetSum: Float = 0
    private var sendAverage: Float = 0, wetAverage: Float = 0
    private var levelGain: Float = 1
    private let levelAlpha: Float, levelGainAlpha: Float
    private var d0: Float = 0, d1: Float = 0, d2: Float = 0, d3: Float = 0
    private var d4: Float = 0, d5: Float = 0, d6: Float = 0, d7: Float = 0
    private var g0: Float = 0, g1: Float = 0, g2: Float = 0, g3: Float = 0
    private var g4: Float = 0, g5: Float = 0, g6: Float = 0, g7: Float = 0
    // Diffusers: diffuser k starts at diffuserBase + k · diffuserStride.
    private let diffuserBase: Int, diffuserStride: Int, diffuserMask: Int
    private let m0: Int, m1: Int, m2: Int, m3: Int
    // Pre-delay ring (both channels), shared by the reflections.
    private let ringLeft: Int, ringRight: Int, ringMask: Int
    private let t0: Int, t1: Int, t2: Int, t3: Int, t4: Int, t5: Int
    private let e0: Float, e1: Float, e2: Float, e3: Float, e4: Float, e5: Float
    private var preDelay = 1
    // Send high-pass (one-pole) and reflection low-pass states.
    private var hpLeft: Float = 0, hpRight: Float = 0, hpLastLeft: Float = 0, hpLastRight: Float = 0
    private var erLeft: Float = 0, erRight: Float = 0
    /// The two one-pole states of the high-passes on (left − right) of the wet output.
    private var bassSide: Float = 0, bassSide2: Float = 0
    private var bassCoefficient: Float = 0
    private var hpCoefficient: Float = 1
    private var damping: Float = 0
    private var reflectionDamping: Float = 0
    private var tailScale: Float = 0
    private var reflectionScale: Float = 0
    private var diffuseScale: Float = 0
    private var dryGain: Float = 1
    private var wetGain: Float = 0
    public private(set) var decaySeconds: Float = 4.5

    /// `seed` jitters each line length by up to ±1 %, so two halls with different seeds do not ring alike.
    public init(sampleRate: Double, seed: UInt64) {
        let fs = max(sampleRate, 8_000)
        self.sampleRate = fs
        let scale = fs / 48_000
        var rng = Rng(seed: seed)
        func prime(_ value: Double) -> Int { HallReverb.nearestPrime(max(3, Int(value.rounded()))) }
        let lines = HallReverb.baseLines.map { prime($0 * scale * (1 + 0.01 * Double(rng.bipolar()))) }
        let diffusers = HallReverb.baseDiffusers.map { prime($0 * scale) }
        n0 = lines[0]; n1 = lines[1]; n2 = lines[2]; n3 = lines[3]
        n4 = lines[4]; n5 = lines[5]; n6 = lines[6]; n7 = lines[7]
        m0 = diffusers[0]; m1 = diffusers[1]; m2 = diffusers[2]; m3 = diffusers[3]
        func powerOfTwo(atLeast value: Int) -> Int {
            var n = 16
            while n < value { n <<= 1 }
            return n
        }
        let ring = powerOfTwo(atLeast: Int((HallReverb.maxPreDelayMs + (HallReverb.reflectionMs.last ?? 0)) * fs / 1000) + 4)
        let depth = HallReverb.modulationDepthMs * fs / 1000
        modulationDepth = Float(depth)
        let lineCapacity = powerOfTwo(atLeast: (lines.max() ?? 1) + Int(2 * HallReverb.maxModulationDepthMs * fs / 1000) + 4)
        lineMask = lineCapacity - 1
        lineStride = lineCapacity + HallReverb.cachePad
        let diffuserCapacity = powerOfTwo(atLeast: (diffusers.max() ?? 1) + 1)
        diffuserMask = diffuserCapacity - 1
        diffuserStride = diffuserCapacity + HallReverb.cachePad
        diffuserBase = 8 * lineStride
        ringLeft = diffuserBase + 4 * diffuserStride
        ringRight = ringLeft + ring + HallReverb.cachePad
        ringMask = ring - 1
        counterMask = max(lineCapacity, diffuserCapacity, ring) - 1
        total = ringRight + ring
        storage = .allocate(capacity: total)
        storage.initialize(repeating: 0, count: total)
        let taps = HallReverb.reflectionMs.map { max(1, min(ring - 2, Int(($0 * fs / 1000).rounded()))) }
        t0 = taps[0]; t1 = taps[1]; t2 = taps[2]; t3 = taps[3]; t4 = taps[4]; t5 = taps[5]
        levelAlpha = Float(1 - exp(-Double(HallReverb.modulationBlock) / (HallReverb.levelSeconds * fs)))
        levelGainAlpha = Float(1 - exp(-Double(HallReverb.modulationBlock) / (HallReverb.levelGainSeconds * fs)))
        modulation = .allocate(capacity: 24)
        for k in 0..<4 {
            let phase = 2 * Double.pi * Double(rng.uniform())
            let step = 2 * Double.pi * HallReverb.modulationRatesHz[k] * Double(HallReverb.modulationBlock) / fs
            modulation[k] = Float(cos(phase))
            modulation[4 + k] = Float(sin(phase))
            modulation[8 + k] = Float(cos(step))
            modulation[12 + k] = Float(sin(step))
            modulation[16 + k] = modulation[k]
            modulation[20 + k] = modulation[4 + k]
        }
        let gains = HallReverb.reflectionGains
        e0 = gains[0]; e1 = gains[1]; e2 = gains[2]; e3 = gains[3]; e4 = gains[4]; e5 = gains[5]
        set(decayS: 4.5, dampingHz: 4_000, preDelayMs: 24, mix: 0.4)
    }

    deinit {
        storage.deallocate()
        modulation.deallocate()
    }

    /// decayS: T60 of the tail in seconds (0.3…12); dampingHz: cutoff of the in-loop low-pass (higher partials die
    /// sooner); preDelayMs: gap before the tail (0…60); mix: 0 dry … 1 wet, equal-power; bassCrossoverHz: below it
    /// the right wet output follows the left (right = left − HP(HP(left − right)), first-order high-passes: nearly no
    /// phase shift in the lows), 0 = off. Real-time safe.
    public func set(decayS: Float, dampingHz: Float, preDelayMs: Float, mix: Float, sendHighpassHz: Float = 150,
                    bassCrossoverHz: Float = HallReverb.defaultBassCrossoverHz) {
        let fs = sampleRate
        let crossover = Double(bassCrossoverHz.isFinite ? min(max(bassCrossoverHz, 0), 2_000) : 0)
        bassCoefficient = crossover > 0 ? Float(1 - exp(-2 * Double.pi * crossover / fs)) : 0
        let t60 = Double(min(max(decayS.isFinite ? decayS : 4.5, 0.3), 12))
        decaySeconds = Float(t60)
        let meanExtra = Double(modulationDepth)
        func feedback(_ n: Int) -> Float { Float(pow(10, -3 * (Double(n) + meanExtra) / (t60 * fs))) }
        g0 = feedback(n0); g1 = feedback(n1); g2 = feedback(n2); g3 = feedback(n3)
        g4 = feedback(n4); g5 = feedback(n5); g6 = feedback(n6); g7 = feedback(n7)
        let cutoff = min(max(Double(dampingHz.isFinite ? dampingHz : 4_000), 500), 0.45 * fs)
        let a = exp(-2 * Double.pi * cutoff / fs)
        damping = Float(a)
        reflectionDamping = Float(exp(-2 * Double.pi * min(1.5 * cutoff, 0.45 * fs) / fs))
        let hp = min(max(Double(sendHighpassHz.isFinite ? sendHighpassHz : 150), 10), 0.2 * fs)
        hpCoefficient = Float(exp(-2 * Double.pi * hp / fs))
        let delay = Double(min(max(preDelayMs.isFinite ? preDelayMs : 24, 0), Float(HallReverb.maxPreDelayMs)))
        preDelay = max(1, min(ringMask - 1, Int((delay * fs / 1000).rounded())))
        // Tail level over the band where bells live (150 Hz – 3 kHz): each line holds about P_in · mean of
        // |H|² / (1 − ḡ²·|H|²) (H = the damping low-pass, ḡ² = mean squared feedback, orthogonal mix); four lines per
        // side at 0.5 each sum back to one line's power. Reflections: three taps per side, unity low-pass in that band.
        // Broadband noise comes out a little lower, since the damping shortens the treble.
        let meanSquare = (Double(g0) * Double(g0) + Double(g1) * Double(g1) + Double(g2) * Double(g2)
            + Double(g3) * Double(g3) + Double(g4) * Double(g4) + Double(g5) * Double(g5)
            + Double(g6) * Double(g6) + Double(g7) * Double(g7)) / 8
        var tailPower = 0.0
        let points = 64
        let bandLow = 150.0, bandHigh = min(3_000, 0.4 * fs)
        for index in 0..<points {
            let omega = 2 * Double.pi * (bandLow + (bandHigh - bandLow) * (Double(index) + 0.5) / Double(points)) / fs
            let h2 = (1 - a) * (1 - a) / (1 - 2 * a * cos(omega) + a * a)
            tailPower += h2 / max(1 - meanSquare * h2, 1e-6)
        }
        tailPower /= Double(points)
        // Measured correction (HallReverbTests, tones every 37 Hz from 200 Hz to 3 kHz, with the modulation and the
        // level steadying): brings the mean of steady tones to the input level.
        tailPower *= pow(10, -HallReverb.tailTrimDb / 10)
        let tailShare = 1 - Double(reflectionsShareInUse) - Double(diffuseShareInUse)
        tailScale = Float((tailShare / max(tailPower, 1e-9)).squareRoot())
        diffuseScale = diffuseShareInUse.squareRoot()
        let sideTaps = (Double(e0) * Double(e0) + Double(e2) * Double(e2) + Double(e4) * Double(e4)
            + Double(e1) * Double(e1) + Double(e3) * Double(e3) + Double(e5) * Double(e5)) / 2
        reflectionScale = Float((Double(reflectionsShareInUse) / max(sideTaps, 1e-9)).squareRoot())
        let m = Double(min(max(mix.isFinite ? mix : 0, 0), 1))
        dryGain = Float(cos(m * Double.pi / 2))
        wetGain = Float(sin(m * Double.pi / 2))
    }

    /// Mixes the hall into a block in place at the `set` mix: `out = in·dry + wet·hall(in)`.
    public func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        process(left: left, right: right, frameCount: frameCount, dry: dryGain, dryStep: 0, wet: wetGain, wetStep: 0)
    }

    /// Same, with the dry and wet gains given and stepped per frame (smooth changes, e.g. the recording engine).
    public func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int,
                        dry dryStart: Float, dryStep: Float, wet wetStart: Float, wetStep: Float) {
        guard frameCount > 0 else { return }
        let s = storage
        let lc = lineStride, lm = lineMask
        let p0 = s, p1 = s + lc, p2 = s + 2 * lc, p3 = s + 3 * lc
        let p4 = s + 4 * lc, p5 = s + 5 * lc, p6 = s + 6 * lc, p7 = s + 7 * lc
        let dc = diffuserStride, dm = diffuserMask
        let q0 = s + diffuserBase, q1 = q0 + dc, q2 = q0 + 2 * dc, q3 = q0 + 3 * dc
        let ringL = s + ringLeft, ringR = s + ringRight, rm = ringMask, cm = counterMask
        let n0 = self.n0, n1 = self.n1, n2 = self.n2, n3 = self.n3, n4 = self.n4, n5 = self.n5, n6 = self.n6, n7 = self.n7
        let m0 = self.m0, m1 = self.m1, m2 = self.m2, m3 = self.m3
        let g0 = self.g0, g1 = self.g1, g2 = self.g2, g3 = self.g3, g4 = self.g4, g5 = self.g5, g6 = self.g6, g7 = self.g7
        let t0 = self.t0, t1 = self.t1, t2 = self.t2, t3 = self.t3, t4 = self.t4, t5 = self.t5
        let e0 = self.e0, e1 = self.e1, e2 = self.e2, e3 = self.e3, e4 = self.e4, e5 = self.e5
        let pre = preDelay, k = HallReverb.diffusion
        let a = damping, b = 1 - a
        let ra = reflectionDamping, rb = 1 - ra
        let hp = hpCoefficient
        let tail = tailScale * 0.5, early = reflectionScale, diffuse = diffuseScale
        var d0 = self.d0, d1 = self.d1, d2 = self.d2, d3 = self.d3, d4 = self.d4, d5 = self.d5, d6 = self.d6, d7 = self.d7
        var w = write
        var hl = hpLeft, hr = hpRight, xlLast = hpLastLeft, xrLast = hpLastRight
        var el = erLeft, er = erRight
        var bass = bassSide, bass2 = bassSide2
        let bc = bassCoefficient
        var dry = dryStart, wet = wetStart
        let mod = modulation, depth = modulationDepth
        var countdown = modulationCountdown
        var sendSum = self.sendSum, wetSum = self.wetSum
        let maxLevel = powf(10, HallReverb.levelRangeDb / 20), minLevel = 1 / maxLevel
        var start = 0
        while start < frameCount {
            if countdown == 0 {
                // Wet level steadying from the stretch that just ended.
                let block = 1 / Float(HallReverb.modulationBlock)
                let sendBlock = sendSum * block, wetBlock = wetSum * block
                sendAverage += levelAlpha * (sendBlock - sendAverage)
                wetAverage += levelAlpha * (wetBlock - wetAverage)
                if sendAverage > 1e-10, wetAverage > 1e-12, sendBlock >= HallReverb.levelHoldRatio * sendAverage {
                    let target = min(max((sendAverage / wetAverage).squareRoot(), minLevel), maxLevel)
                    levelGain += levelGainAlpha * (target - levelGain)
                }
                sendSum = 0
                wetSum = 0
                // Turn every phasor one step (and pull it back onto the unit circle).
                for line in 0..<4 {
                    let c = mod[line], sn = mod[4 + line], cs = mod[8 + line], ss = mod[12 + line]
                    var nc = c * cs - sn * ss, ns = sn * cs + c * ss
                    let norm = 1.5 - 0.5 * (nc * nc + ns * ns)
                    nc *= norm
                    ns *= norm
                    mod[line] = nc
                    mod[4 + line] = ns
                }
                countdown = HallReverb.modulationBlock
            }
            let run = min(countdown, frameCount - start)
            countdown -= run
            // Read offsets of this stretch: whole samples o_k and the fraction v_k towards one sample older.
            let f1 = depth * (1 + mod[4]), f2 = depth * (1 + mod[5]), f5 = depth * (1 + mod[6]), f6 = depth * (1 + mod[7])
            let u1 = Int(f1), u2 = Int(f2), u5 = Int(f5), u6 = Int(f6)
            let v1 = f1 - Float(u1), v2 = f2 - Float(u2), v5 = f5 - Float(u5), v6 = f6 - Float(u6)
            let fixed = Int(depth.rounded())
            let o0 = n0 + fixed, o3 = n3 + fixed, o4 = n4 + fixed, o7 = n7 + fixed
            let o1 = n1 + u1, o2 = n2 + u2, o5 = n5 + u5, o6 = n6 + u6
            let level = levelGain
        for frame in start..<(start + run) {
            let inLeft = left[frame], inRight = right[frame]
            // Send high-pass, then the shared ring for reflections and pre-delay.
            hl = hp * (hl + inLeft - xlLast) + 1e-20
            hr = hp * (hr + inRight - xrLast) + 1e-20
            xlLast = inLeft
            xrLast = inRight
            let wr = w & rm
            ringL[wr] = hl
            ringR[wr] = hr
            let reflectLeft = ringL[(w &- t0) & rm] * e0 + ringR[(w &- t2) & rm] * e2 + ringL[(w &- t4) & rm] * e4
            let reflectRight = ringR[(w &- t1) & rm] * e1 + ringL[(w &- t3) & rm] * e3 + ringR[(w &- t5) & rm] * e5
            el = rb * reflectLeft + ra * el + 1e-20
            er = rb * reflectRight + ra * er + 1e-20
            var x = ringL[(w &- pre) & rm]
            var z = ringR[(w &- pre) & rm]
            // Diffusers (Schroeder allpass), two per side.
            let wd = w & dm
            let y0 = q0[(w &- m0) & dm] - k * x
            q0[wd] = x + k * y0
            let y1 = q1[(w &- m1) & dm] - k * y0
            q1[wd] = y0 + k * y1
            x = y1
            let y2 = q2[(w &- m2) & dm] - k * z
            q2[wd] = z + k * y2
            let y3 = q3[(w &- m3) & dm] - k * y2
            q3[wd] = y2 + k * y3
            z = y3
            // Line outputs through the damping one-poles.
            let r1 = p1[(w &- o1) & lm], r2 = p2[(w &- o2) & lm], r5 = p5[(w &- o5) & lm], r6 = p6[(w &- o6) & lm]
            d0 = b * p0[(w &- o0) & lm] + a * d0 + 1e-20
            d1 = b * (r1 + v1 * (p1[(w &- o1 &- 1) & lm] - r1)) + a * d1 + 1e-20
            d2 = b * (r2 + v2 * (p2[(w &- o2 &- 1) & lm] - r2)) + a * d2 + 1e-20
            d3 = b * p3[(w &- o3) & lm] + a * d3 + 1e-20
            d4 = b * p4[(w &- o4) & lm] + a * d4 + 1e-20
            d5 = b * (r5 + v5 * (p5[(w &- o5 &- 1) & lm] - r5)) + a * d5 + 1e-20
            d6 = b * (r6 + v6 * (p6[(w &- o6 &- 1) & lm] - r6)) + a * d6 + 1e-20
            d7 = b * p7[(w &- o7) & lm] + a * d7 + 1e-20
            let mean = 0.25 * (d0 + d1 + d2 + d3 + d4 + d5 + d6 + d7)
            // Householder mix; the left send feeds the even lines, the right send the odd ones (alternating signs).
            let wl = w & lm
            p0[wl] = (d0 - mean) * g0 + x
            p1[wl] = (d1 - mean) * g1 + z
            p2[wl] = (d2 - mean) * g2 - x
            p3[wl] = (d3 - mean) * g3 - z
            p4[wl] = (d4 - mean) * g4 + x
            p5[wl] = (d5 - mean) * g5 + z
            p6[wl] = (d6 - mean) * g6 - x
            p7[wl] = (d7 - mean) * g7 - z
            w = (w &+ 1) & cm
            let rawLeft = (d0 - d2 + d4 - d6) * tail + el * early + x * diffuse
            let rawRight = (d1 - d3 + d5 - d7) * tail + er * early + z * diffuse
            sendSum += hl * hl + hr * hr
            wetSum += rawLeft * rawLeft + rawRight * rawRight
            let wetLeft = rawLeft * level, wetRightWide = rawRight * level
            // Lows of the right side follow the left: right = left − HP(HP(left − right)).
            let difference = wetLeft - wetRightWide
            bass += bc * (difference - bass) + 1e-20
            let high1 = difference - bass
            bass2 += bc * (high1 - bass2) + 1e-20
            let wetRight = wetLeft - (high1 - bass2)
            left[frame] = inLeft * dry + wetLeft * wet
            right[frame] = inRight * dry + wetRight * wet
            dry += dryStep
            wet += wetStep
        }
            start += run
        }
        modulationCountdown = countdown
        self.sendSum = sendSum
        self.wetSum = wetSum
        // Runaway guard (NaN input or misuse), once per block.
        if !(abs(d0) < 1e6) || !(abs(d1) < 1e6) || !(abs(hl) < 1e6) || !(abs(hr) < 1e6) {
            reset()
            return
        }
        self.d0 = d0; self.d1 = d1; self.d2 = d2; self.d3 = d3; self.d4 = d4; self.d5 = d5; self.d6 = d6; self.d7 = d7
        write = w
        hpLeft = hl; hpRight = hr; hpLastLeft = xlLast; hpLastRight = xrLast
        erLeft = el; erRight = er
        bassSide = bass
        bassSide2 = bass2
    }

    /// Clears the tail (for `SoundGenerator.reset()` or when the hall is switched off).
    public func reset() {
        storage.update(repeating: 0, count: total)
        d0 = 0; d1 = 0; d2 = 0; d3 = 0; d4 = 0; d5 = 0; d6 = 0; d7 = 0
        write = 0
        hpLeft = 0; hpRight = 0; hpLastLeft = 0; hpLastRight = 0
        erLeft = 0; erRight = 0
        bassSide = 0
        bassSide2 = 0
        for k in 0..<8 { modulation[k] = modulation[16 + k] }
        modulationCountdown = 0
        sendSum = 0; wetSum = 0; sendAverage = 0; wetAverage = 0
        levelGain = 1
    }

    /// Frames after the input stops until the tail has decayed 90 dB: pre-delay plus 1.5 T60.
    public var tailFrames: Int { preDelay + Int(1.5 * Double(decaySeconds) * sampleRate) }

    /// Tests: other wet shares and modulation depth (call `set` afterwards).
    func debugConfigure(reflectionsShare: Float, diffuseShare: Float, modulationDepthMs: Double) {
        reflectionsShareInUse = reflectionsShare
        diffuseShareInUse = diffuseShare
        modulationDepth = Float(min(modulationDepthMs, HallReverb.maxModulationDepthMs) * sampleRate / 1000)
    }

    /// Line lengths in samples (tests).
    var lineLengths: [Int] { [n0, n1, n2, n3, n4, n5, n6, n7] }

    private static func nearestPrime(_ n: Int) -> Int {
        if n <= 2 { return 2 }
        var offset = 0
        while true {
            if isPrime(n - offset) { return n - offset }
            if isPrime(n + offset) { return n + offset }
            offset += 1
        }
    }

    private static func isPrime(_ n: Int) -> Bool {
        if n < 2 { return false }
        if n % 2 == 0 { return n == 2 }
        var d = 3
        while d * d <= n {
            if n % d == 0 { return false }
            d += 2
        }
        return true
    }
}
