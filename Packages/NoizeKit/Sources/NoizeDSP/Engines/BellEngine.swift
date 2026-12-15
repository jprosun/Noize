import Foundation

// Engine "bell" (owner: noize-sound-tonal). Spec: docs/04c-AM-THIEN-VA-NHAC.md, section 1.
// This file also holds the pieces shared with `BellVoice`: partial tables (`BellRecipe`), mallet noise
// (`BellMallet`), the gong "bloom" filter (`GongBloom`) and the debug event ring (`TonalEventLog`).

/// Ring buffer of the last 512 events, for tests only (`internal`). Allocated once; `record` never allocates.
final class TonalEventLog {
    static let capacity = 512

    private let times: UnsafeMutablePointer<Int64>
    private let values: UnsafeMutablePointer<Int32>
    private(set) var total = 0

    init() {
        times = .allocate(capacity: TonalEventLog.capacity)
        times.initialize(repeating: 0, count: TonalEventLog.capacity)
        values = .allocate(capacity: TonalEventLog.capacity)
        values.initialize(repeating: 0, count: TonalEventLog.capacity)
    }

    deinit {
        times.deallocate()
        values.deallocate()
    }

    @inline(__always)
    func record(_ sample: Int64, _ value: Int32) {
        let i = total & (TonalEventLog.capacity - 1)
        times[i] = sample
        values[i] = value
        total += 1
    }

    func reset() {
        total = 0
    }

    /// Recorded events, oldest first (at most the last 512). Allocates: tests only.
    func snapshot() -> [(sample: Int64, value: Int32)] {
        let count = min(total, TonalEventLog.capacity)
        var out: [(sample: Int64, value: Int32)] = []
        out.reserveCapacity(count)
        let first = total - count
        for k in 0..<count {
            let i = (first + k) & (TonalEventLog.capacity - 1)
            out.append((times[i], values[i]))
        }
        return out
    }
}

/// Partial tables of the three struck bells and the shared `strike` routine (used by `BellEngine` and `BellVoice`).
/// Tables are copied into pointers in `init`, so the render thread never touches a lazily created global.
final class BellRecipe {
    static let singingBowl = 0
    static let temple = 1
    static let gong = 2

    /// Row layout: ratio, amplitude, T60 (s), beatHz, pan range.
    private static let stride = 5
    private let table: UnsafeMutablePointer<Float>
    private let starts: UnsafeMutablePointer<Int>
    private let counts: UnsafeMutablePointer<Int>

    init() {
        var rows: [Float] = []
        var rowStarts: [Int] = []
        var rowCounts: [Int] = []
        func add(_ kind: [[Float]]) {
            rowStarts.append(rows.count / BellRecipe.stride)
            rowCounts.append(kind.count)
            for row in kind { rows.append(contentsOf: row) }
        }
        // singing bowl (measured Himalayan bowl ratios)
        add([
            [1.000, 1.00, 30, 0.7, 0.15],
            [2.770, 0.55, 16, 1.3, 0.20],
            [5.150, 0.28, 8, 2.1, 0.30],
            [8.110, 0.14, 4, 2.8, 0.35],
            [11.600, 0.06, 2, 0, 0.40],
        ])
        // temple bell (big bronze bell, hum an octave below the strike note)
        add([
            [0.500, 0.50, 40, 0.3, 0.10],
            [1.000, 1.00, 30, 0.6, 0.10],
            [2.040, 0.50, 18, 0.8, 0.10],
            [2.660, 0.35, 12, 1.0, 0.10],
            [3.980, 0.25, 8, 1.2, 0.10],
            [5.200, 0.15, 5, 1.5, 0.10],
            [6.800, 0.08, 3, 0, 0.10],
        ])
        // gong (inharmonic)
        let ratios: [Float] = [1.00, 1.52, 2.10, 2.66, 3.24, 3.90, 4.47, 5.20, 6.01, 6.90, 7.70, 8.90]
        let amps: [Float] = [1.0, 0.7, 0.6, 0.55, 0.5, 0.45, 0.4, 0.35, 0.3, 0.25, 0.2, 0.15]
        let t60s: [Float] = [28, 24, 20, 18, 16, 14, 12, 10, 9, 8, 7, 6]
        let beats: [Float] = [0.4, 0, 0.9, 0, 1.3, 0, 0, 1.8, 0, 0, 0, 0]
        var gongRows: [[Float]] = []
        for k in 0..<ratios.count { gongRows.append([ratios[k], amps[k], t60s[k], beats[k], 0.4]) }
        add(gongRows)

        table = .allocate(capacity: rows.count)
        table.initialize(from: rows, count: rows.count)
        starts = .allocate(capacity: rowStarts.count)
        starts.initialize(from: rowStarts, count: rowStarts.count)
        counts = .allocate(capacity: rowCounts.count)
        counts.initialize(from: rowCounts, count: rowCounts.count)
    }

    deinit {
        table.deallocate()
        starts.deallocate()
        counts.deallocate()
    }

    /// One strike: every partial gets its ratio × U(0.997, 1.003), beat × U(0.85, 1.15) and a random pan.
    /// Three random numbers per partial, always, so the stream does not depend on the table contents.
    /// When the bank is already busy (> 40 partials) the velocity is cut by 20 % so overlapping strikes stay under the ceiling.
    func strike(kind: Int, rootHz: Float, velocity: Float, bank: PartialBank, rng: inout Rng) {
        let k = min(max(kind, 0), 2)
        let v = bank.activeCount > 40 ? velocity * 0.8 : velocity
        let first = starts[k]
        for row in 0..<counts[k] {
            let base = (first + row) * BellRecipe.stride
            let ratio = table[base] * rng.range(0.997, 1.003)
            let beat = table[base + 3] * rng.range(0.85, 1.15)
            let panRange = table[base + 4]
            let pan = rng.range(-panRange, panRange)
            bank.addPartial(frequencyHz: rootHz * ratio, amplitude: table[base + 1] * v,
                            decayS: table[base + 2], beatHz: beat, pan: pan)
        }
    }
}

/// Mallet noise for the three bells: a small pool of voices, each one or two enveloped, filtered noise bursts.
final class BellMallet {
    private struct Voice {
        var white: WhiteNoise
        var brown: BrownNoise
        var click: WhiteNoise
        var envA = ExpDecay()
        var envB = ExpDecay()
        var filterA = Biquad()
        var filterB = Biquad()
        var useBrown = false
        var levelA: Float = 0
        var levelB: Float = 0
    }

    private let voices: UnsafeMutablePointer<Voice>
    private let count: Int
    private let sampleRate: Double
    private var cursor = 0

    init(voices: Int, sampleRate: Double, seed: UInt64) {
        count = max(voices, 1)
        self.sampleRate = sampleRate
        self.voices = .allocate(capacity: count)
        for k in 0..<count {
            (self.voices + k).initialize(to: BellMallet.makeVoice(index: k, sampleRate: sampleRate, seed: seed))
        }
    }

    private static func makeVoice(index k: Int, sampleRate: Double, seed: UInt64) -> Voice {
        let s = UInt64(k) * 3
        return Voice(white: WhiteNoise(seed: Rng.derive(seed, s)),
                     brown: BrownNoise(seed: Rng.derive(seed, s + 1)),
                     click: WhiteNoise(seed: Rng.derive(seed, s + 2)))
    }

    /// Silences every voice and reseeds (for `SoundGenerator.reset()`).
    func reset(seed: UInt64) {
        for k in 0..<count { voices[k] = BellMallet.makeVoice(index: k, sampleRate: sampleRate, seed: seed) }
        cursor = 0
    }

    deinit {
        voices.deinitialize(count: count)
        voices.deallocate()
    }

    /// Starts a mallet hit for bell `kind` (0 singing bowl, 1 temple, 2 gong).
    func trigger(kind: Int, velocity: Float) {
        let i = cursor
        cursor = (cursor + 1) % count
        let fs = sampleRate
        switch kind {
        case BellRecipe.temple:
            // wooden beam "thịch": brown noise, lowpass 400 Hz; plus a tiny click around 1.2 kHz
            voices[i].useBrown = true
            voices[i].envA.trigger(attackMs: 2, decayS: 0.040, peak: 1, sampleRate: fs)
            voices[i].filterA.setLowpass(400, q: 0.7071, sampleRate: fs)
            voices[i].levelA = 0.25 * velocity
            voices[i].envB.trigger(attackMs: 0.5, decayS: 0.008, peak: 1, sampleRate: fs)
            voices[i].filterB.setBandpass(1_200, q: 1, sampleRate: fs)
            voices[i].levelB = 0.05 * velocity
        case BellRecipe.gong:
            // heavy soft beater: brown noise, lowpass 300 Hz
            voices[i].useBrown = true
            voices[i].envA.trigger(attackMs: 3, decayS: 0.060, peak: 1, sampleRate: fs)
            voices[i].filterA.setLowpass(300, q: 0.7071, sampleRate: fs)
            voices[i].levelA = 0.3 * velocity
            voices[i].levelB = 0
        default:
            // soft leather-wrapped wood on a singing bowl: short band-limited tick
            voices[i].useBrown = false
            voices[i].envA.trigger(attackMs: 0.5, decayS: 0.006, peak: 1, sampleRate: fs)
            voices[i].filterA.setBandpass(2_500, q: 0.8, sampleRate: fs)
            voices[i].levelA = 0.08 * velocity
            voices[i].levelB = 0
        }
    }

    @inline(__always)
    func next() -> Float {
        var sum: Float = 0
        for k in 0..<count {
            if voices[k].envA.isActive {
                let e = voices[k].envA.next()
                let n = voices[k].useBrown ? voices[k].brown.next() : voices[k].white.next()
                sum += voices[k].filterA.process(n * e) * voices[k].levelA
            }
            if voices[k].envB.isActive {
                let e = voices[k].envB.next()
                sum += voices[k].filterB.process(voices[k].click.next() * e) * voices[k].levelB
            }
        }
        return sum
    }

    var isActive: Bool {
        for k in 0..<count where voices[k].envA.isActive || voices[k].envB.isActive { return true }
        return false
    }
}

/// Gong "bloom": lowpass on both channels whose cutoff opens from ~300 Hz to 6 kHz in 2.5 s after a strike and then
/// relaxes to 1 kHz (time constant 8 s), plus a faint metallic shimmer (band-passed noise) that follows the cutoff.
/// The shimmer is also gated by a decaying envelope so the gong is silent between strikes.
struct GongBloom {
    /// Shimmer amplitude relative to the unit-amplitude partial recipe (the white noise primitive has RMS 0.1 and the
    /// 3 kHz band keeps about a tenth of its power): at 2 s after the strike the sheen is roughly 18 dB under the tones,
    /// which is what makes the gong visibly "bloom" brighter after the strike.
    static let shimmerGain: Float = 8

    private let sampleRate: Double
    private let seed: UInt64
    private var svfL = SVF()
    private var svfR = SVF()
    private var noiseL: WhiteNoise
    private var noiseR: WhiteNoise
    private var shimmerL = Biquad()
    private var shimmerR = Biquad()
    private var shimmerEnvelope = ExpDecay()
    private var age = 1_000_000_000          // samples since the last strike (huge = never struck)
    private var startHz: Float = 300
    private var shimmerLevel: Float = 0
    private(set) var cutoffHz: Float = 1_000

    init(sampleRate: Double, seed: UInt64) {
        self.sampleRate = sampleRate
        self.seed = seed
        noiseL = WhiteNoise(seed: Rng.derive(seed, 0))
        noiseR = WhiteNoise(seed: Rng.derive(seed, 1))
        shimmerL.setBandpass(3_000, q: 1.5, sampleRate: sampleRate)
        shimmerR.setBandpass(3_000, q: 1.5, sampleRate: sampleRate)
        svfL.set(cutoffHz: 1_000, q: 0.8, sampleRate: sampleRate)
        svfR.set(cutoffHz: 1_000, q: 0.8, sampleRate: sampleRate)
    }

    /// A new gong strike: the curve restarts from max(current cutoff × 0.5, 300 Hz).
    mutating func restart(velocity: Float) {
        startHz = max(cutoffHz * 0.5, 300)
        age = 0
        shimmerEnvelope.trigger(attackMs: 40, decayS: 14, peak: velocity, sampleRate: sampleRate)
    }

    /// Control-rate update; call every 32 samples.
    mutating func updateControl() {
        age = min(age + 32, 2_000_000_000)
        let t = Float(Double(age) / sampleRate)
        if t < 2.5 {
            cutoffHz = startHz * powf(6_000 / startHz, t / 2.5)
        } else {
            cutoffHz = 1_000 + 5_000 * expf(-(t - 2.5) / 8)
        }
        svfL.set(cutoffHz: cutoffHz, q: 0.8, sampleRate: sampleRate)
        svfR.set(cutoffHz: cutoffHz, q: 0.8, sampleRate: sampleRate)
        shimmerLevel = GongBloom.shimmerGain * (cutoffHz / 6_000)
    }

    @inline(__always)
    mutating func process(_ l: Float, _ r: Float) -> (Float, Float) {
        var outL = svfL.process(l).lp
        var outR = svfR.process(r).lp
        if shimmerEnvelope.isActive {
            let gain = shimmerEnvelope.next() * shimmerLevel
            outL += shimmerL.process(noiseL.next()) * gain
            outR += shimmerR.process(noiseR.next()) * gain
        }
        return (outL, outR)
    }

    var isShimmerActive: Bool { shimmerEnvelope.isActive }

    mutating func reset() {
        svfL = SVF()
        svfR = SVF()
        noiseL = WhiteNoise(seed: Rng.derive(seed, 0))
        noiseR = WhiteNoise(seed: Rng.derive(seed, 1))
        shimmerL.reset()
        shimmerR.reset()
        shimmerEnvelope = ExpDecay()
        age = 1_000_000_000
        startHz = 300
        cutoffHz = 1_000
        shimmerLevel = 0
        updateControl()
    }
}

/// Engine "bell": one big struck bell, ringing for a long time, struck every `interval` seconds ± 20 %.
/// Variants: singing_bowl, temple, gong. Every variant rings in a wide `HallReverb` (wave 5: bells need space).
/// `debugEventCount` counts strikes.
public final class BellEngine: SoundGenerator {
    private enum Slot {
        static let rootHz = 0
        static let interval = 1
    }

    /// Hall per variant (singing bowl, temple, gong): long, wide tails; the temple and the gong sit in bigger spaces.
    static let hallSettings: [(decayS: Float, dampingHz: Float, preDelayMs: Float, mix: Float)] = [
        (4.0, 4_500, 22, 0.42),
        (5.5, 3_500, 30, 0.45),
        (8.0, 3_200, 45, 0.55),   // gong: owner asked for it to carry farther (15/12): longer, later, darker, wetter hall
    ]
    /// Gain that keeps the active RMS at −20 dBFS with the hall (measured with testPrintCalibration): the send is
    /// high-passed, so the low partials of the temple bell and the gong lose a little to the dry/wet balance.
    /// The bowl entry is for its catalog default (165 Hz, wave 6: 1.464 → 1.111, which put the 165 Hz bowl at −17.6 dBFS);
    /// temple and gong keep theirs at their wave 6 defaults (21 s and 16 s between strikes).
    static let hallGainCompensation: [Float] = [1.111, 1.572, 1.040]   // gong 1.160 → 1.040 with its longer hall (15/12)

    private let sampleRate: Double
    private let kind: Int
    private let kGain: Float
    private let rngSeed: UInt64
    private let malletSeed: UInt64
    private let bloomSeed: UInt64
    private let targets: UnsafeMutablePointer<Float>
    private let recipe = BellRecipe()
    private let bank: PartialBank
    private let mallet: BellMallet
    private let hall: HallReverb
    private var bloom: GongBloom
    private var rotation: SineLFO
    private var rng: Rng
    private var sampleClock: Int64 = 0
    private var nextStrike: Int64
    private var controlPhase = 0
    private let log = TonalEventLog()

    /// Strikes since init or the last `reset()`.
    internal var debugEventCount = 0

    public init(config: GeneratorConfig) {
        sampleRate = max(config.sampleRate, 1)
        switch config.variant {
        case "temple": kind = BellRecipe.temple
        case "gong": kind = BellRecipe.gong
        default: kind = BellRecipe.singingBowl
        }
        switch kind {
        case BellRecipe.temple: kGain = 0.69 * BellEngine.hallGainCompensation[1]
        case BellRecipe.gong: kGain = 0.49 * BellEngine.hallGainCompensation[2]
        default: kGain = 0.70 * BellEngine.hallGainCompensation[0]
        }
        // Order of seeds drawn from the seeder is fixed: strike rng, mallet noise, gong shimmer noise.
        var seeder = Rng(seed: config.seed)
        rngSeed = seeder.next()
        malletSeed = seeder.next()
        bloomSeed = seeder.next()
        rng = Rng(seed: rngSeed)
        hall = HallReverb(sampleRate: sampleRate, seed: Rng.derive(config.seed, 0x4A11))
        let space = BellEngine.hallSettings[kind]
        hall.set(decayS: space.decayS, dampingHz: space.dampingHz, preDelayMs: space.preDelayMs, mix: space.mix)
        bank = PartialBank(capacity: 64, sampleRate: sampleRate)
        mallet = BellMallet(voices: 3, sampleRate: sampleRate, seed: malletSeed)
        bloom = GongBloom(sampleRate: sampleRate, seed: bloomSeed)
        rotation = SineLFO(rateHz: 0.15, sampleRate: sampleRate)
        targets = .allocate(capacity: 2)
        targets[Slot.rootHz] = min(max(config.value("rootHz", 220), 50), 800)
        targets[Slot.interval] = min(max(config.value("interval", 20), 4), 120)
        nextStrike = Int64(0.3 * sampleRate)
        bloom.updateControl()
    }

    deinit {
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "rootHz": targets[Slot.rootHz] = min(max(value, 50), 800)
        case "interval": targets[Slot.interval] = min(max(value, 4), 120)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        left.update(repeating: 0, count: frameCount)
        right.update(repeating: 0, count: frameCount)
        var done = 0
        while done < frameCount {
            while sampleClock >= nextStrike { strike() }
            let n = min(frameCount - done, Int(nextStrike - sampleClock))
            bank.render(addingTo: left + done, right: right + done, frameCount: n)
            finish(left + done, right + done, n)
            sampleClock += Int64(n)
            done += n
        }
        hall.process(left: left, right: right, frameCount: frameCount)
        for i in 0..<frameCount {
            left[i] = SoftClip.ceiling(left[i])
            right[i] = SoftClip.ceiling(right[i])
        }
    }

    public func reset() {
        rng = Rng(seed: rngSeed)
        bank.reset()
        mallet.reset(seed: malletSeed)
        bloom.reset()
        hall.reset()
        rotation = SineLFO(rateHz: 0.15, sampleRate: sampleRate)
        sampleClock = 0
        controlPhase = 0
        nextStrike = Int64(0.3 * sampleRate)
        debugEventCount = 0
        log.reset()
    }

    /// Current value of a parameter (no smoothing: both apply from the next strike).
    internal func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "rootHz": return targets[Slot.rootHz]
        case "interval": return targets[Slot.interval]
        default: return 0
        }
    }

    /// Tests: sets the hall's mix (0 = dry), to measure the bell itself.
    internal func debugSetHallMix(_ mix: Float) {
        let space = BellEngine.hallSettings[kind]
        hall.set(decayS: space.decayS, dampingHz: space.dampingHz, preDelayMs: space.preDelayMs, mix: mix)
    }

    /// Strike times (sample index) of the last 512 strikes; value is always 0.
    internal func debugEvents() -> [(sample: Int64, value: Int32)] {
        log.snapshot()
    }

    /// Adds the mallet, applies the variant colouring (gong bloom, bowl rotation) and the gain in place (the hall and
    /// the soft ceiling follow in `render`).
    /// State lives in locals during the loop to avoid exclusivity checks on class properties.
    private func finish(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        var bloom = self.bloom
        var rotation = self.rotation
        var phase = controlPhase
        let kind = self.kind
        let gain = kGain
        for i in 0..<n {
            if phase == 0 && kind == BellRecipe.gong { bloom.updateControl() }
            phase = (phase + 1) & 31
            let thump = mallet.next()
            var outL = l[i] + thump
            var outR = r[i] + thump
            if kind == BellRecipe.gong {
                (outL, outR) = bloom.process(outL, outR)
            } else if kind == BellRecipe.singingBowl {
                let lfo = rotation.next()
                outL *= 1 + 0.08 * lfo
                outR *= 1 - 0.08 * lfo
            }
            l[i] = outL * gain
            r[i] = outR * gain
        }
        self.bloom = bloom
        self.rotation = rotation
        controlPhase = phase
    }

    private func strike() {
        let velocity = rng.range(0.8, 1.0)
        recipe.strike(kind: kind, rootHz: targets[Slot.rootHz], velocity: velocity, bank: bank, rng: &rng)
        mallet.trigger(kind: kind, velocity: velocity)
        if kind == BellRecipe.gong { bloom.restart(velocity: velocity) }
        debugEventCount += 1
        log.record(sampleClock, 0)
        let gap = Double(targets[Slot.interval]) * Double(rng.range(0.8, 1.2)) * sampleRate
        nextStrike = sampleClock + max(1, Int64(gap))
    }
}
