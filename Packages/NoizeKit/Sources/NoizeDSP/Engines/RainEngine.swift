import Foundation
import simd

/// Engine "rain". Owner: noize-sound-nature. Spec: docs/04a-AM-THIEN-NHIEN.md §2.
/// Variants: light, heavy, tin_roof, window, leaves, tent. A filtered pink wash plus a Poisson stream of
/// band-passed noise drops (some with a rising "bubble"), and per-variant layers: ground rumble and thumps
/// (heavy), a six-mode metal resonator (tin_roof), glass taps and rivulets (window), leaf drips (leaves),
/// fabric thuds (tent). Voices run eight at a time in SIMD lanes and start at their exact sample, so the
/// output never depends on the host block size.
public final class RainEngine: SoundGenerator {
    private enum Variant {
        case light, heavy, tinRoof, window, leaves, tent

        init(name: String) {
            switch name {
            case "heavy": self = .heavy
            case "tin_roof": self = .tinRoof
            case "window": self = .window
            case "leaves": self = .leaves
            case "tent": self = .tent
            default: self = .light
            }
        }

        /// Output gain to −20 dBFS RMS at the catalog params (measured by NatureEngineTests).
        var gain: Float {
            switch self {
            case .light: return 4.369
            case .heavy: return 1.026
            case .tinRoof: return 2.222
            case .window: return 2.785
            case .leaves: return 2.812
            case .tent: return 2.698
            }
        }

        /// Wash level factor (docs/04a §2.5.1).
        var washFactor: Float {
            switch self {
            case .light: return 0.8
            case .heavy: return 1.2
            case .tinRoof: return 0.5
            case .window: return 1.0
            case .leaves: return 0.9
            case .tent: return 0.7
            }
        }

        /// Level of each voice family relative to its spec amplitude, balanced against the wash by measurement
        /// (docs/progress/noize-sound-nature.md, "Hiệu chỉnh mưa"). drops: direct drop bursts; bubbles: the drop
        /// bubbles; accents: heavy thumps, tin "bộp", tent fabric rings, leaf drips; modes: tin roof modes;
        /// taps: window glass taps; rivulets: window rivulets.
        var mix: (drops: Float, bubbles: Float, accents: Float, modes: Float, taps: Float, rivulets: Float) {
            switch self {
            case .light: return (0.877, 0.813, 1, 1, 1, 1)
            case .heavy: return (1.827, 1.283, 0.471, 1, 1, 1)
            case .tinRoof: return (1.734, 0.818, 0.215, 0.1915, 1, 1)
            case .window: return (1.411, 1.298, 1, 1, 2.27, 8.6)
            case .leaves: return (0.90, 0.815, 1.43, 1, 1, 1)
            case .tent: return (0.740, 0.629, 0.432, 1, 1, 1)
            }
        }

        /// Level trim per unit of intensity away from the catalog value (dB), and that value. With the spec's
        /// mapping intensity 0 → 1 raises the level 13–19 dB; §8 asks 5–12 dB and "Đo mức" keeps every setting within
        /// −28 … −14 dBFS, so the output leans back by this slope (docs/progress/noize-sound-nature.md).
        var intensityTrim: (dbPerUnit: Float, reference: Float) {
            switch self {
            case .light: return (5, 0.3)
            case .heavy: return (7, 0.85)
            case .tinRoof: return (9.7, 0.55)
            case .window: return (5, 0.5)
            case .leaves: return (4.5, 0.5)
            case .tent: return (9, 0.5)
            }
        }

        var bubbleChance: Float {
            switch self {
            case .light: return 0.10
            case .heavy: return 0.15
            default: return 0.12
            }
        }
    }

    // MARK: SIMD voice lanes

    /// Eight band-passed bursts side by side: (noise × noiseGain + pulseGain) × envelope → band-pass → pan.
    /// Envelope = min(ramp, decay): a linear attack to the peak, then a T60 decay, sample for sample like ExpDecay.
    /// Band-pass: RBJ 0 dB peak in direct form I, b0 folded into the input gains (b1 = 0, b2 = −b0) and the
    /// feedback coefficients stored negated, so the loop is all fused multiply-adds.
    private struct BurstLanes {
        var noise = SIMD8<UInt32>(repeating: 1)
        var noiseGain = SIMD8<Float>()
        var pulseGain = SIMD8<Float>()
        var ramp = SIMD8<Float>()
        var step = SIMD8<Float>()
        var decay = SIMD8<Float>()
        var factor = SIMD8<Float>()
        var na1 = SIMD8<Float>()
        var na2 = SIMD8<Float>()
        var x1 = SIMD8<Float>()
        var x2 = SIMD8<Float>()
        var y1 = SIMD8<Float>()
        var y2 = SIMD8<Float>()
        var gl = SIMD8<Float>()
        var gr = SIMD8<Float>()

        mutating func start(_ t: BurstTrigger) {
            let l = t.lane & 7
            noise[l] = t.seed
            noiseGain[l] = t.noiseGain
            pulseGain[l] = t.pulseGain
            ramp[l] = 0
            step[l] = t.step
            decay[l] = t.decay
            factor[l] = t.factor
            na1[l] = -t.a1
            na2[l] = -t.a2
            x1[l] = 0
            x2[l] = 0
            y1[l] = 0
            y2[l] = 0
            gl[l] = t.gl
            gr[l] = t.gr
        }

        mutating func silence(_ l: Int) {
            noiseGain[l] = 0
            pulseGain[l] = 0
            ramp[l] = 0
            step[l] = 0
            decay[l] = 0
            x1[l] = 0
            x2[l] = 0
            y1[l] = 0
            y2[l] = 0
        }

        /// Adds samples [from, to) to the SIMD buses.
        @inline(__always)
        mutating func run(_ busL: UnsafeMutablePointer<SIMD8<Float>>, _ busR: UnsafeMutablePointer<SIMD8<Float>>,
                          from: Int, to: Int) {
            guard to > from else { return }
            var noise = self.noise, ramp = self.ramp, decay = self.decay
            var x1 = self.x1, x2 = self.x2, y1 = self.y1, y2 = self.y2
            let nGain = noiseGain, pGain = pulseGain, step = self.step, factor = self.factor
            let na1 = self.na1, na2 = self.na2, gl = self.gl, gr = self.gr
            let tiny = SIMD8<Float>(repeating: 1e-20)
            for k in from..<to {
                noise = noise &* 1_664_525 &+ 1_013_904_223
                let w = unsafeBitCast((noise &>> 9) | 0x4000_0000, to: SIMD8<Float>.self) - 3
                ramp += step
                decay = tiny.addingProduct(decay, factor)
                let x = simd_min(ramp, decay) * pGain.addingProduct(w, nGain)
                let y = (x - x2).addingProduct(na2, y2).addingProduct(na1, y1)
                x2 = x1
                x1 = x
                y2 = y1
                y1 = y
                busL[k] = busL[k].addingProduct(y, gl)
                busR[k] = busR[k].addingProduct(y, gr)
            }
            self.noise = noise
            self.ramp = ramp
            self.decay = decay
            self.x1 = x1
            self.x2 = x2
            self.y1 = y1
            self.y2 = y2
        }
    }

    /// A burst queued for its exact sample in the current segment.
    private struct BurstTrigger {
        var offset = 0
        var lane = 0
        var seed: UInt32 = 1
        var noiseGain: Float = 0
        var pulseGain: Float = 0
        var step: Float = 0
        var decay: Float = 0
        var factor: Float = 0
        var a1: Float = 0
        var a2: Float = 0
        var gl: Float = 0
        var gr: Float = 0
    }

    /// Eight swept sines side by side: a complex rotor z ← z·r, r ← r·d gives a linear frequency sweep;
    /// × the same envelope as BurstLanes → pan. Magnitudes are renormalised at every control tick.
    private struct ToneLanes {
        var re = SIMD8<Float>(repeating: 1)
        var im = SIMD8<Float>()
        var rr = SIMD8<Float>(repeating: 1)
        var ri = SIMD8<Float>()
        var dr = SIMD8<Float>(repeating: 1)
        var di = SIMD8<Float>()
        var ramp = SIMD8<Float>()
        var step = SIMD8<Float>()
        var decay = SIMD8<Float>()
        var factor = SIMD8<Float>()
        var gl = SIMD8<Float>()
        var gr = SIMD8<Float>()

        mutating func start(_ t: ToneTrigger) {
            let l = t.lane & 7
            re[l] = 1
            im[l] = 0
            rr[l] = t.rr
            ri[l] = t.ri
            dr[l] = t.dr
            di[l] = t.di
            ramp[l] = 0
            step[l] = t.step
            decay[l] = t.decay
            factor[l] = t.factor
            gl[l] = t.gl
            gr[l] = t.gr
        }

        mutating func silence(_ l: Int) {
            re[l] = 1
            im[l] = 0
            rr[l] = 1
            ri[l] = 0
            dr[l] = 1
            di[l] = 0
            ramp[l] = 0
            step[l] = 0
            decay[l] = 0
        }

        /// One Newton step toward |z| = |r| = |d| = 1 against rounding drift.
        mutating func renormalise() {
            let half = SIMD8<Float>(repeating: 0.5), threeHalves = SIMD8<Float>(repeating: 1.5)
            let gz = threeHalves - half * (re * re + im * im)
            re *= gz
            im *= gz
            let gr = threeHalves - half * (rr * rr + ri * ri)
            rr *= gr
            ri *= gr
        }

        @inline(__always)
        mutating func run(_ busL: UnsafeMutablePointer<SIMD8<Float>>, _ busR: UnsafeMutablePointer<SIMD8<Float>>,
                          from: Int, to: Int) {
            guard to > from else { return }
            var re = self.re, im = self.im, rr = self.rr, ri = self.ri, ramp = self.ramp, decay = self.decay
            let dr = self.dr, di = self.di, ndi = -self.di, step = self.step, factor = self.factor
            let gl = self.gl, gr = self.gr
            let tiny = SIMD8<Float>(repeating: 1e-20)
            for k in from..<to {
                ramp += step
                decay = tiny.addingProduct(decay, factor)
                let y = im * simd_min(ramp, decay)
                let nre = (re * rr).addingProduct(im, -ri)
                let nim = (re * ri).addingProduct(im, rr)
                let nrr = (rr * dr).addingProduct(ri, ndi)
                let nri = (rr * di).addingProduct(ri, dr)
                re = nre
                im = nim
                rr = nrr
                ri = nri
                busL[k] = busL[k].addingProduct(y, gl)
                busR[k] = busR[k].addingProduct(y, gr)
            }
            self.re = re
            self.im = im
            self.rr = rr
            self.ri = ri
            self.ramp = ramp
            self.decay = decay
        }
    }

    private struct ToneTrigger {
        var offset = 0
        var lane = 0
        var rr: Float = 1
        var ri: Float = 0
        var dr: Float = 1
        var di: Float = 0
        var step: Float = 0
        var decay: Float = 0
        var factor: Float = 0
        var gl: Float = 0
        var gr: Float = 0
    }

    /// Lane bookkeeping shared by the burst and tone banks: lanes are claimed in event order at their exact
    /// sample; a lane is free once its life has ended, otherwise the lane closest to its end is stolen.
    /// Expired lanes are silenced at control ticks (absolute time), so nothing depends on the block size.
    private struct LaneBook {
        let ends: UnsafeMutablePointer<Int>
        let live: UnsafeMutablePointer<Bool>
        let liveInGroup: UnsafeMutablePointer<Int>
        let laneCount: Int

        init(groups: Int) {
            laneCount = groups * 8
            ends = .allocate(capacity: laneCount)
            live = .allocate(capacity: laneCount)
            liveInGroup = .allocate(capacity: groups)
            ends.initialize(repeating: 0, count: laneCount)
            live.initialize(repeating: false, count: laneCount)
            liveInGroup.initialize(repeating: 0, count: groups)
        }

        func free() {
            ends.deallocate()
            live.deallocate()
            liveInGroup.deallocate()
        }

        func clear() {
            ends.update(repeating: 0, count: laneCount)
            live.update(repeating: false, count: laneCount)
            liveInGroup.update(repeating: 0, count: laneCount / 8)
        }

        func claim(time: Int, life: Int) -> Int {
            var chosen = 0
            var earliest = Int.max
            for lane in 0..<laneCount {
                let end = ends[lane]
                if end <= time {
                    chosen = lane
                    break
                }
                if end < earliest {
                    earliest = end
                    chosen = lane
                }
            }
            ends[chosen] = time + max(life, 1)
            if !live[chosen] {
                live[chosen] = true
                liveInGroup[chosen >> 3] += 1
            }
            return chosen
        }

        /// Calls `silence(lane)` for every live lane whose life ended at or before `now`.
        @inline(__always)
        func retire(now: Int, _ silence: (Int) -> Void) {
            for g in 0..<(laneCount / 8) where liveInGroup[g] > 0 {
                for l in 0..<8 {
                    let lane = g * 8 + l
                    if live[lane] && ends[lane] <= now {
                        live[lane] = false
                        liveInGroup[g] -= 1
                        silence(lane)
                    }
                }
            }
        }
    }

    private struct BurstBank {
        let groups: UnsafeMutablePointer<BurstLanes>
        let pending: UnsafeMutablePointer<BurstTrigger>
        let pendingCount: UnsafeMutablePointer<Int>
        let book: LaneBook
        let groupCount: Int
        let pendingCapacity: Int

        init(groups count: Int, pendingCapacity: Int) {
            groupCount = count
            self.pendingCapacity = pendingCapacity
            groups = .allocate(capacity: count)
            groups.initialize(repeating: BurstLanes(), count: count)
            pending = .allocate(capacity: pendingCapacity)
            pending.initialize(repeating: BurstTrigger(), count: pendingCapacity)
            pendingCount = .allocate(capacity: 1)
            pendingCount.initialize(to: 0)
            book = LaneBook(groups: count)
        }

        func free() {
            groups.deinitialize(count: groupCount)
            groups.deallocate()
            pending.deallocate()
            pendingCount.deallocate()
            book.free()
        }

        func clear() {
            for g in 0..<groupCount { groups[g] = BurstLanes() }
            pendingCount[0] = 0
            book.clear()
        }

        func add(_ trigger: BurstTrigger, time: Int, life: Int) {
            guard pendingCount[0] < pendingCapacity else { return }
            var t = trigger
            t.lane = book.claim(time: time, life: life)
            pending[pendingCount[0]] = t
            pendingCount[0] += 1
        }

        func retire(now: Int) {
            let groups = self.groups
            book.retire(now: now) { lane in groups[lane >> 3].silence(lane & 7) }
        }

        func render(_ busL: UnsafeMutablePointer<SIMD8<Float>>, _ busR: UnsafeMutablePointer<SIMD8<Float>>, _ n: Int) {
            let count = pendingCount[0]
            for g in 0..<groupCount where book.liveInGroup[g] > 0 {
                var from = 0
                for i in 0..<count where pending[i].lane >> 3 == g {
                    groups[g].run(busL, busR, from: from, to: pending[i].offset)
                    groups[g].start(pending[i])
                    from = pending[i].offset
                }
                groups[g].run(busL, busR, from: from, to: n)
            }
            pendingCount[0] = 0
        }
    }

    private struct ToneBank {
        let groups: UnsafeMutablePointer<ToneLanes>
        let pending: UnsafeMutablePointer<ToneTrigger>
        let pendingCount: UnsafeMutablePointer<Int>
        let book: LaneBook
        let groupCount: Int
        let pendingCapacity: Int

        init(groups count: Int, pendingCapacity: Int) {
            groupCount = count
            self.pendingCapacity = pendingCapacity
            groups = .allocate(capacity: count)
            groups.initialize(repeating: ToneLanes(), count: count)
            pending = .allocate(capacity: pendingCapacity)
            pending.initialize(repeating: ToneTrigger(), count: pendingCapacity)
            pendingCount = .allocate(capacity: 1)
            pendingCount.initialize(to: 0)
            book = LaneBook(groups: count)
        }

        func free() {
            groups.deinitialize(count: groupCount)
            groups.deallocate()
            pending.deallocate()
            pendingCount.deallocate()
            book.free()
        }

        func clear() {
            for g in 0..<groupCount { groups[g] = ToneLanes() }
            pendingCount[0] = 0
            book.clear()
        }

        func add(_ trigger: ToneTrigger, time: Int, life: Int) {
            guard pendingCount[0] < pendingCapacity else { return }
            var t = trigger
            t.lane = book.claim(time: time, life: life)
            pending[pendingCount[0]] = t
            pendingCount[0] += 1
        }

        func retire(now: Int) {
            let groups = self.groups
            book.retire(now: now) { lane in groups[lane >> 3].silence(lane & 7) }
            for g in 0..<groupCount where book.liveInGroup[g] > 0 { groups[g].renormalise() }
        }

        func render(_ busL: UnsafeMutablePointer<SIMD8<Float>>, _ busR: UnsafeMutablePointer<SIMD8<Float>>, _ n: Int) {
            let count = pendingCount[0]
            for g in 0..<groupCount where book.liveInGroup[g] > 0 {
                var from = 0
                for i in 0..<count where pending[i].lane >> 3 == g {
                    groups[g].run(busL, busR, from: from, to: pending[i].offset)
                    groups[g].start(pending[i])
                    from = pending[i].offset
                }
                groups[g].run(busL, busR, from: from, to: n)
            }
            pendingCount[0] = 0
        }
    }

    /// Tin roof: six band-pass modes for one channel in SIMD lanes (two lanes unused), driven by a shared pulse.
    private struct ModeLanes {
        var b0 = SIMD8<Float>()
        var a1 = SIMD8<Float>()
        var a2 = SIMD8<Float>()
        var out = SIMD8<Float>()
        var x1 = SIMD8<Float>()
        var x2 = SIMD8<Float>()
        var y1 = SIMD8<Float>()
        var y2 = SIMD8<Float>()

        @inline(__always)
        mutating func run(_ input: UnsafeMutablePointer<Float>, _ bus: UnsafeMutablePointer<SIMD8<Float>>, _ n: Int) {
            var x1 = self.x1, x2 = self.x2, y1 = self.y1, y2 = self.y2
            let b0 = self.b0, na1 = -a1, na2 = -a2, out = self.out
            for k in 0..<n {
                let x = SIMD8<Float>(repeating: input[k])
                let y = (b0 * (x - x2)).addingProduct(na2, y2).addingProduct(na1, y1)
                x2 = x1
                x1 = x
                y2 = y1
                y1 = y
                bus[k] = bus[k].addingProduct(y, out)
            }
            self.x1 = x1
            self.x2 = x2
            self.y1 = y1
            self.y2 = y2
        }
    }

    // MARK: Stereo helpers (both channels in one SIMD2)

    /// Kellet pink noise for L and R at once: the PinkNoise filter and level; one Rng draw feeds both channels.
    private struct StereoPink {
        private var rng: Rng
        private var b0 = SIMD2<Float>()
        private var b1 = SIMD2<Float>()
        private var b2 = SIMD2<Float>()
        private var b3 = SIMD2<Float>()
        private var b4 = SIMD2<Float>()
        private var b5 = SIMD2<Float>()
        private var b6 = SIMD2<Float>()

        init(seed: UInt64) { rng = Rng(seed: seed) }

        @inline(__always)
        mutating func next() -> SIMD2<Float> {
            let r = rng.next()
            let u = SIMD2<Float>(Float(r >> 40), Float((r >> 16) & 0xFF_FFFF))
            let w = u * (2 / 16_777_216) - 1
            b0 = b0 * 0.998_86 + w * 0.055_517_9 + 1e-20
            b1 = b1 * 0.993_32 + w * 0.075_075_9
            b2 = b2 * 0.969_00 + w * 0.153_852_0
            b3 = b3 * 0.866_50 + w * 0.310_485_6
            b4 = b4 * 0.550_00 + w * 0.532_952_2
            b5 = b5 * -0.761_6 - w * 0.016_898_0
            var pink = b0 + b1 + b2 + b3
            pink += b4 + b5 + b6 + w * 0.536_2
            b6 = w * 0.115_926
            return pink * 0.056_96
        }
    }

    /// BrownNoise (leaky integrator, corner 20 Hz, RMS 0.1) for L and R at once.
    private struct StereoBrown {
        private var rng: Rng
        private let a: Float
        private let inputGain: Float
        private var y = SIMD2<Float>()

        init(seed: UInt64, sampleRate: Double) {
            rng = Rng(seed: seed)
            let ad = exp(-2 * Double.pi * 20 / max(sampleRate, 1))
            let g = 0.1 / ((1 / 3.0.squareRoot()) * ((1 - ad) / (1 + ad)).squareRoot())
            a = Float(ad)
            inputGain = Float((1 - ad) * g)
        }

        @inline(__always)
        mutating func next() -> SIMD2<Float> {
            let r = rng.next()
            let u = SIMD2<Float>(Float(r >> 40), Float((r >> 16) & 0xFF_FFFF))
            let w = u * (2 / 16_777_216) - 1
            y = y * a + w * inputGain + 1e-20
            return y
        }
    }

    /// RBJ low/high-pass biquad (DF2T) filtering L and R with one design.
    private struct StereoBiquad {
        private var b0: Float = 1
        private var b1: Float = 0
        private var b2: Float = 0
        private var a1: Float = 0
        private var a2: Float = 0
        private var z1 = SIMD2<Float>()
        private var z2 = SIMD2<Float>()

        mutating func setLowpass(_ hz: Float, q: Float, sampleRate: Double) {
            let (c, alpha) = StereoBiquad.prepare(hz, q, sampleRate)
            assign((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + alpha, -2 * c, 1 - alpha)
        }

        mutating func setHighpass(_ hz: Float, q: Float, sampleRate: Double) {
            let (c, alpha) = StereoBiquad.prepare(hz, q, sampleRate)
            assign((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + alpha, -2 * c, 1 - alpha)
        }

        @inline(__always)
        mutating func process(_ x: SIMD2<Float>) -> SIMD2<Float> {
            let y = x * b0 + z1
            z1 = x * b1 - y * a1 + z2 + 1e-20
            z2 = x * b2 - y * a2
            return y
        }

        private static func prepare(_ hz: Float, _ q: Float, _ sampleRate: Double) -> (Double, Double) {
            let fs = max(sampleRate, 1)
            let w0 = 2 * Double.pi * min(max(Double(hz), 10), 0.49 * fs) / fs
            return (cos(w0), sin(w0) / (2 * max(Double(q), 1e-3)))
        }

        private mutating func assign(_ nb0: Double, _ nb1: Double, _ nb2: Double, _ a0: Double, _ na1: Double,
                                     _ na2: Double) {
            let inv = 1 / a0
            b0 = Float(nb0 * inv)
            b1 = Float(nb1 * inv)
            b2 = Float(nb2 * inv)
            a1 = Float(na1 * inv)
            a2 = Float(na2 * inv)
        }
    }

    /// Water running down the glass (window): pink → band-pass × fast walk × slow envelope.
    private struct Rivulet {
        var noise = PinkNoise(seed: 0)
        var bp = Biquad()
        var walk = RandomWalk(seed: 0, sampleRate: 1500, minPeriodS: 0.05, maxPeriodS: 0.2)
        var gain = Ramp(0)
        var ageTicks = 0
        var lengthTicks = 0
        var gl: Float = 0
        var gr: Float = 0
        var active = false
    }

    /// Linear per-sample ramp toward the value computed at the last control tick.
    private struct Ramp {
        var value: Float
        var step: Float = 0
        init(_ value: Float) { self.value = value }
        mutating func aim(_ target: Float) { step = (target - value) * (1 / Float(RainEngine.controlPeriod)) }
        mutating func snap(_ v: Float) { value = v; step = 0 }
        @inline(__always) mutating func next() -> Float {
            value += step
            return value
        }
    }

    /// Mutable render state (voice lanes live in pre-allocated pointers).
    private struct State {
        var intensitySmoother: Smoother
        var distanceSmoother: Smoother
        var resonanceSmoother: Smoother
        var intensity: Float
        var distance: Float
        var resonance: Float
        var appliedDistance: Float = -1
        var appliedResonance: Float = -1
        var controlPhase = 0
        /// Absolute sample index of the start of the current segment.
        var time = 0

        var breath: RandomWalk
        var wash: StereoPink
        var washHP = StereoBiquad()
        var washLP = StereoBiquad()     // tent: outside wash dulled
        var washLevel = Ramp(0)
        var trim = Ramp(1)
        /// Polarity of the next heavy thump. A decaying sine that starts at phase 0 has a positive mean, so thumps of
        /// one sign add up to a DC offset (0.018 at the catalog setting); alternating cancels it.
        var thumpSign: Float = 1
        var rumble: StereoBrown
        var rumbleLP = StereoBiquad()

        var dropClock: PoissonClock
        var dropRng: Rng
        var glassClock: PoissonClock
        var glassRng: Rng
        var leafClock: PoissonClock
        var leafRng: Rng
        var rivuletRng: Rng
        var rivuletCountdownTicks = 0
        /// Offsets of the next events from the start of the current segment (PoissonClock.nextIntervalSamples).
        var dropDue = 0
        var glassDue = Int.max
        var leafDue = Int.max

        var distanceLP = StereoBiquad()
        var windowLP = StereoBiquad()

        var meanSize: Float = 0.2
        var attackMs: Float = 1
        var dropDistanceGain: Float = 1
        var exciter: Float = 0          // tin roof shared pulse state

        var eventCount = 0

        init(seed: UInt64, sampleRate: Double, variant: Variant, intensity: Float, distance: Float, resonance: Float) {
            let controlRate = sampleRate / Double(RainEngine.controlPeriod)
            self.intensity = intensity
            self.distance = distance
            self.resonance = resonance
            intensitySmoother = Smoother(timeMs: 1500, sampleRate: controlRate, initial: intensity)
            distanceSmoother = Smoother(timeMs: 300, sampleRate: controlRate, initial: distance)
            resonanceSmoother = Smoother(timeMs: 500, sampleRate: controlRate, initial: resonance)
            var seeder = Rng(seed: seed)
            breath = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 8, maxPeriodS: 25)
            wash = StereoPink(seed: seeder.next())
            rumble = StereoBrown(seed: seeder.next(), sampleRate: sampleRate)
            dropClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            dropRng = Rng(seed: seeder.next())
            glassClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            glassRng = Rng(seed: seeder.next())
            leafClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            leafRng = Rng(seed: seeder.next())
            rivuletRng = Rng(seed: seeder.next())
            rivuletCountdownTicks = Int(Double(rivuletRng.range(1, 4)) * controlRate)
            washHP.setHighpass(300, q: 0.707, sampleRate: sampleRate)
            washLP.setLowpass(3500, q: 0.707, sampleRate: sampleRate)
            rumbleLP.setLowpass(200, q: 0.707, sampleRate: sampleRate)
            windowLP.setLowpass(6000, q: 0.707, sampleRate: sampleRate)
            washLevel = Ramp(RainEngine.washTarget(variant: variant, intensityEffective: intensity))
            trim = Ramp(RainEngine.intensityTrim(variant: variant, intensity: intensity))
            // Rates as the first control tick sets them (breath starts at 0.5, so i_eff = intensity).
            dropClock.setRate(RainEngine.dropRate(intensityEffective: intensity))
            dropDue = dropClock.nextIntervalSamples() - 1
            if variant == .window {
                glassClock.setRate(1.5 + 2 * intensity)
                glassDue = glassClock.nextIntervalSamples() - 1
            }
            if variant == .leaves {
                leafClock.setRate(2 + 3 * intensity)
                leafDue = leafClock.nextIntervalSamples() - 1
            }
        }
    }

    // MARK: Constants

    private static let controlPeriod = 32
    /// Tin roof mode table (ratio, Q, gain); copied into `modeTable` in init so the render thread never
    /// touches a lazily initialised static array.
    private static let modeSpec: [(ratio: Float, q: Float, gain: Float)] = [
        (0.62, 28, 0.7), (0.81, 35, 0.9), (1.00, 45, 1.0), (1.23, 40, 0.8), (1.51, 55, 0.6), (1.87, 60, 0.45),
    ]
    /// Bursts and tones are dropped 72 dB after their peak (1.2 × T60).
    private static let tailT60s: Float = 1.2

    // MARK: Stored properties

    private let sampleRate: Double
    private let fs: Float
    private let seed: UInt64
    private let variant: Variant
    private let kGain: Float
    /// [0] intensity, [1] distance, [2] resonanceHz. Written by the main thread, read by the render thread.
    private let targets: UnsafeMutablePointer<Float>
    /// Drops, leaf drips, tin "bộp" and tent fabric rings (before the distance filter).
    private let bursts: BurstBank
    /// Bubbles and heavy thumps.
    private let tones: ToneBank
    /// Window glass taps (after the distance filter).
    private let taps: BurstBank
    private let rivulets: UnsafeMutablePointer<Rivulet>
    /// Tin roof modes: [0] left, [1] right (+1.5 %).
    private let modes: UnsafeMutablePointer<ModeLanes>
    /// 6 × (ratio, Q, gain).
    private let modeTable: UnsafeMutablePointer<Float>
    private let busL: UnsafeMutablePointer<SIMD8<Float>>
    private let busR: UnsafeMutablePointer<SIMD8<Float>>
    /// Per-segment tin pulse input (≤ 32 samples).
    private let excite: UnsafeMutablePointer<Float>
    private let pulseDecay: Float
    private var state: State

    /// Drops started since init or reset.
    /// Variant đã nâng độ thật (noize-sound-algo) chạy ở engine riêng; nil với các variant giữ nguyên.
    private let algo: AlgoDelegate?

    internal var debugEventCount: Int { algo?.debugEventCount ?? state.eventCount }
    /// Bit mask of layers rendered (tests and tuning): 1 wash and rumble, 2 drop bursts, 4 rivulets, 8 bubbles,
    /// 16 tin modes, 32 glass taps, 64 accents (thumps, "bộp", fabric rings, leaf drips). Voices of a muted layer
    /// still take their lanes, so the other layers render exactly as in the full mix.
    internal var debugLayers = 127

    @inline(__always)
    private func layer(_ bit: Int) -> Float { debugLayers & bit != 0 ? 1 : 0 }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        fs = Float(config.sampleRate)
        seed = config.seed
        variant = Variant(name: config.variant)
        algo = variant == .tinRoof || variant == .window ? RainSurfaceEngine(config: config) : nil
        kGain = variant.gain
        targets = .allocate(capacity: 3)
        targets[0] = min(max(config.value("intensity", 0.5), 0), 1)
        targets[1] = min(max(config.value("distance", 0.3), 0), 1)
        targets[2] = min(max(config.value("resonanceHz", 0), 0), 6000)
        bursts = BurstBank(groups: 8, pendingCapacity: 128)
        tones = ToneBank(groups: 5, pendingCapacity: 64)
        taps = BurstBank(groups: 1, pendingCapacity: 32)
        rivulets = .allocate(capacity: 2)
        rivulets.initialize(repeating: Rivulet(), count: 2)
        modes = .allocate(capacity: 2)
        modes.initialize(repeating: ModeLanes(), count: 2)
        modeTable = .allocate(capacity: 18)
        for (i, m) in RainEngine.modeSpec.enumerated() {
            modeTable[3 * i] = m.ratio
            modeTable[3 * i + 1] = m.q
            modeTable[3 * i + 2] = m.gain
        }
        busL = .allocate(capacity: RainEngine.controlPeriod)
        busL.initialize(repeating: SIMD8<Float>(), count: RainEngine.controlPeriod)
        busR = .allocate(capacity: RainEngine.controlPeriod)
        busR.initialize(repeating: SIMD8<Float>(), count: RainEngine.controlPeriod)
        excite = .allocate(capacity: RainEngine.controlPeriod)
        excite.initialize(repeating: 0, count: RainEngine.controlPeriod)
        // Tin pulse: one-pole decay with T60 0.5 ms (docs/04a: ExpDecay attack 0.05 ms, decay 0.5 ms).
        pulseDecay = Float(pow(10, -3 / (0.0005 * config.sampleRate)))
        state = State(seed: config.seed, sampleRate: config.sampleRate, variant: variant,
                      intensity: targets[0], distance: targets[1], resonance: targets[2])
    }

    deinit {
        targets.deallocate()
        bursts.free()
        tones.free()
        taps.free()
        rivulets.deinitialize(count: 2)
        rivulets.deallocate()
        modes.deallocate()
        modeTable.deallocate()
        busL.deallocate()
        busR.deallocate()
        excite.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        if let a = algo { a.setParameter(key, value: value); return }
        guard value.isFinite else { return }
        switch key {
        case "intensity": targets[0] = min(max(value, 0), 1)
        case "distance": targets[1] = min(max(value, 0), 1)
        case "resonanceHz": targets[2] = min(max(value, 0), 6000)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        if let a = algo { a.render(left: left, right: right, frameCount: frameCount); return }
        var s = state
        defer { state = s }
        var offset = 0
        while offset < frameCount {
            if s.controlPhase == 0 { updateControl(&s) }
            let n = min(frameCount - offset, RainEngine.controlPeriod - s.controlPhase)
            renderSegment(&s, left + offset, right + offset, n)
            s.controlPhase = (s.controlPhase + n) & (RainEngine.controlPeriod - 1)
            s.time += n
            offset += n
        }
    }

    public func reset() {
        if let a = algo { a.reset(); return }
        bursts.clear()
        tones.clear()
        taps.clear()
        for i in 0..<2 {
            rivulets[i] = Rivulet()
            modes[i] = ModeLanes()
        }
        state = State(seed: seed, sampleRate: sampleRate, variant: variant,
                      intensity: targets[0], distance: targets[1], resonance: targets[2])
    }

    /// Current smoothed value of a parameter (tests only).
    internal func debugSmoothed(_ key: String) -> Float {
        if let a = algo { return a.debugSmoothed(key) }
        switch key {
        case "intensity": return state.intensity
        case "distance": return state.distance
        case "resonanceHz": return state.resonance
        default: return 0
        }
    }

    // MARK: Control

    /// Drops per second, 150 · 10^(1.2 · i_eff) (docs/04a §2.4).
    private static func dropRate(intensityEffective: Float) -> Float {
        150 * powf(10, 1.2 * intensityEffective)
    }

    private static func intensityTrim(variant: Variant, intensity: Float) -> Float {
        let t = variant.intensityTrim
        return powf(10, -t.dbPerUnit * (intensity - t.reference) / 20)
    }

    private static func washTarget(variant: Variant, intensityEffective: Float) -> Float {
        (0.25 + 0.75 * intensityEffective) * variant.washFactor
    }

    private func updateControl(_ s: inout State) {
        bursts.retire(now: s.time)
        tones.retire(now: s.time)
        if variant == .window { taps.retire(now: s.time) }

        s.intensity = s.intensitySmoother.next(targets[0])
        s.distance = s.distanceSmoother.next(targets[1])
        s.resonance = s.resonanceSmoother.next(targets[2])
        let breath = s.breath.next()
        let swing: Float = variant == .leaves ? (0.75 + 0.5 * breath) : (0.85 + 0.3 * breath)
        let iEff = min(max(s.intensity * swing, 0), 1)
        s.dropClock.setRate(RainEngine.dropRate(intensityEffective: iEff))
        s.trim.aim(RainEngine.intensityTrim(variant: variant, intensity: s.intensity))
        s.meanSize = (0.18 + 0.32 * s.intensity) * (variant == .light ? 0.8 : 1)
        // The wash also breathes ±2 dB on its own: through i_eff alone the 200 ms envelope of a wash-led mix moves
        // less than the 0.5 dB the spec's "thở" test asks for (docs/progress/noize-sound-nature.md).
        let breathGain = powf(10, (breath - 0.5) * 0.2)
        s.washLevel.aim(RainEngine.washTarget(variant: variant, intensityEffective: iEff) * breathGain)

        if abs(s.distance - s.appliedDistance) > 1e-5 {
            s.appliedDistance = s.distance
            var fc = 16_000 * powf(0.18, s.distance)
            if variant == .leaves { fc *= 1.2 }
            s.distanceLP.setLowpass(fc, q: 0.707, sampleRate: sampleRate)
            s.attackMs = 0.2 + 3 * s.distance
            s.dropDistanceGain = 1 - 0.5 * s.distance
        }

        switch variant {
        case .tinRoof:
            if abs(s.resonance - s.appliedResonance) > 0.01 {
                s.appliedResonance = s.resonance
                setModes(centre: s.resonance)
            }
        case .window:
            s.glassClock.setRate(1.5 + 2 * s.intensity)
            updateRivulets(&s)
        case .leaves:
            s.leafClock.setRate(2 + 3 * s.intensity)
        default:
            break
        }
    }

    /// Six band-pass modes per channel; each output is scaled by gain / (2α) so a unit-area pulse rings at ~gain.
    private func setModes(centre: Float) {
        for c in 0..<2 {
            var m = modes[c]
            for i in 0..<6 {
                let q = modeTable[3 * i + 1]
                let hz = max(centre, 20) * modeTable[3 * i] * (c == 0 ? 1 : 1.015)
                let bp = RainEngine.bandpass(hz, q, fs)
                m.b0[i] = bp.b0
                m.a1[i] = bp.a1
                m.a2[i] = bp.a2
                m.out[i] = modeTable[3 * i + 2] * RainEngine.ringDrive(hz: hz, q: q, fs: fs)
            }
            modes[c] = m
        }
    }

    private func updateRivulets(_ s: inout State) {
        let controlRate = fs / Float(RainEngine.controlPeriod)
        let wash = s.washLevel.value
        for v in 0..<2 where rivulets[v].active {
            var r = rivulets[v]
            r.ageTicks += 1
            let t = Float(r.ageTicks) / controlRate
            let total = Float(r.lengthTicks) / controlRate
            let attack: Float = 0.3, release: Float = 0.8
            var envelope: Float = 1
            if t < attack { envelope = t / attack }
            let untilEnd = total - t
            if untilEnd < release { envelope = min(envelope, max(untilEnd / release, 0)) }
            let walk = r.walk.next()
            r.gain.aim(0.25 * variant.mix.rivulets * wash * envelope * (0.3 + 0.7 * walk))
            if r.ageTicks >= r.lengthTicks + 1 {
                r.active = false
                r.gain.snap(0)
            }
            rivulets[v] = r
        }
        s.rivuletCountdownTicks -= 1
        if s.rivuletCountdownTicks <= 0 {
            s.rivuletCountdownTicks = Int(s.rivuletRng.range(3, 10) * controlRate)
            for v in 0..<2 where !rivulets[v].active {
                var r = Rivulet()
                r.noise = PinkNoise(seed: s.rivuletRng.next())
                r.walk = RandomWalk(seed: s.rivuletRng.next(), sampleRate: Double(controlRate),
                                    minPeriodS: 0.05, maxPeriodS: 0.2)
                r.bp.setBandpass(s.rivuletRng.range(1000, 2500), q: 2, sampleRate: sampleRate)
                r.lengthTicks = Int(s.rivuletRng.range(1, 4) * controlRate)
                let pan = Panner.gains(pan: s.rivuletRng.range(-0.7, 0.7))
                r.gl = pan.left
                r.gr = pan.right
                r.active = true
                rivulets[v] = r
                break
            }
        }
    }

    // MARK: Segment rendering

    private func renderSegment(_ s: inout State, _ left: UnsafeMutablePointer<Float>,
                               _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let layers = debugLayers
        // 1. Events in time order across the clocks (lanes are claimed in that order).
        if variant == .tinRoof { excite.update(repeating: 0, count: n) }
        while true {
            let next = min(s.dropDue, s.leafDue, s.glassDue)
            if next >= n { break }
            if s.dropDue == next {
                triggerDrop(&s, at: next)
                s.dropDue = next + s.dropClock.nextIntervalSamples()
            } else if s.leafDue == next {
                triggerLeafDrip(&s, at: next)
                s.leafDue = next + s.leafClock.nextIntervalSamples()
            } else {
                triggerGlassTap(&s, at: next)
                s.glassDue = next + s.glassClock.nextIntervalSamples()
            }
        }
        s.dropDue -= n
        if variant == .leaves { s.leafDue -= n }
        if variant == .window { s.glassDue -= n }

        // 2. Drops, bubbles, thumps, rings and tin modes into the SIMD buses.
        bursts.render(busL, busR, n)
        tones.render(busL, busR, n)
        if variant == .tinRoof { renderTinModes(&s, n) }
        let washMute: Float = layers & 1 != 0 ? 1 : 0
        let gain = kGain

        guard variant == .window else {
            // 3. Wash + voices → distance low-pass → gain → soft ceiling, in one pass.
            let heavy = variant == .heavy, tent = variant == .tent
            for k in 0..<n {
                let w = s.washLevel.next() * washMute
                var x = s.washHP.process(s.wash.next())
                if tent { x = s.washLP.process(x) }
                x *= w
                if heavy { x += s.rumbleLP.process(s.rumble.next()) * (0.35 * w) }
                x += busSum(k)
                let y = s.distanceLP.process(x) * (gain * s.trim.next())
                left[k] = SoftClip.ceiling(y[0])
                right[k] = SoftClip.ceiling(y[1])
            }
            return
        }

        // Window: outside rain and rivulets → distance low-pass + fixed 6 kHz low-pass, then the glass taps
        // that sit on the pane, then gain and ceiling.
        for k in 0..<n {
            let w = s.washLevel.next() * washMute
            let x = s.washHP.process(s.wash.next()) * w + busSum(k)
            left[k] = x[0]
            right[k] = x[1]
        }
        renderRivulets(left, right, n, enabled: layers & 4 != 0)
        taps.render(busL, busR, n)
        for k in 0..<n {
            var y = s.windowLP.process(s.distanceLP.process(SIMD2(left[k], right[k])))
            y = (y + busSum(k)) * (gain * s.trim.next())
            left[k] = SoftClip.ceiling(y[0])
            right[k] = SoftClip.ceiling(y[1])
        }
    }

    /// Lane sums of the SIMD buses at sample `k` (left, right); clears that slot for the next stage.
    @inline(__always)
    private func busSum(_ k: Int) -> SIMD2<Float> {
        let l4 = busL[k].lowHalf + busL[k].highHalf
        let r4 = busR[k].lowHalf + busR[k].highHalf
        busL[k] = SIMD8<Float>()
        busR[k] = SIMD8<Float>()
        let l2 = l4.lowHalf + l4.highHalf
        let r2 = r4.lowHalf + r4.highHalf
        return SIMD2(l2[0], r2[0]) + SIMD2(l2[1], r2[1])
    }

    private func renderTinModes(_ s: inout State, _ n: Int) {
        guard s.appliedResonance >= 20 else { return }
        let d = pulseDecay
        var e = s.exciter
        for k in 0..<n {
            e = e * d + excite[k] + 1e-20
            excite[k] = e
        }
        s.exciter = e
        modes[0].run(excite, busL, n)
        modes[1].run(excite, busR, n)
    }

    private func renderRivulets(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>,
                                _ n: Int, enabled: Bool) {
        let mute: Float = enabled ? 1 : 0
        for v in 0..<2 where rivulets[v].active || rivulets[v].gain.value > 1e-6 {
            var r = rivulets[v]
            for k in 0..<n {
                let y = r.bp.process(r.noise.next()) * r.gain.next() * mute
                left[k] += y * r.gl
                right[k] += y * r.gr
            }
            rivulets[v] = r
        }
    }

    // MARK: Voice design

    /// RBJ band-pass (0 dB peak) as (b0, a1, a2) with b1 = 0 and b2 = −b0.
    @inline(__always)
    private static func bandpass(_ hz: Float, _ q: Float, _ fs: Float) -> (b0: Float, a1: Float, a2: Float) {
        let f = min(max(hz, 10), 0.49 * fs)
        let w = 2 * Float.pi * f / fs
        let alpha = sinf(w) / (2 * max(q, 1e-3))
        let inv = 1 / (1 + alpha)
        return (alpha * inv, -2 * cosf(w) * inv, (1 - alpha) * inv)
    }

    /// 1 / (2α) of an RBJ band-pass: the impulse-response amplitude of a 0 dB-peak band-pass is about 2α.
    private static func ringDrive(hz: Float, q: Float, fs: Float) -> Float {
        let f = min(max(hz, 10), 0.49 * fs)
        let alpha = sinf(2 * Float.pi * f / fs) / (2 * max(q, 0.1))
        return 1 / (2 * alpha)
    }

    /// ExpDecay as lane values: linear attack to `peak` in `attackMs`, then T60 `t60` seconds.
    /// Returns the attack step, the decay term before the first sample, the per-sample factor and the life
    /// in samples (attack + 1.2 × T60, i.e. down 72 dB).
    @inline(__always)
    private static func envelope(attackMs: Float, t60: Float, peak: Float, fs: Float)
        -> (step: Float, decay: Float, factor: Float, life: Int) {
        let attack = max(1, Int((attackMs * fs / 1000).rounded()))
        let t60Samples = max(t60, 1e-4) * fs
        let factor = expf(-6.907_755 / t60Samples)
        let decay = peak * min(expf(6.907_755 * Float(attack) / t60Samples), 1e30)
        return (peak / Float(attack), decay, factor, attack + Int(tailT60s * t60Samples))
    }

    /// Band-passed white-noise burst.
    private func addNoiseBurst(_ bank: BurstBank, time: Int, offset: Int, seed: UInt64, peak: Float,
                               attackMs: Float, t60: Float, hz: Float, q: Float, pan: (left: Float, right: Float)) {
        let env = RainEngine.envelope(attackMs: attackMs, t60: t60, peak: peak, fs: fs)
        let bp = RainEngine.bandpass(hz, q, fs)
        var t = BurstTrigger()
        t.offset = offset
        t.seed = UInt32(truncatingIfNeeded: seed >> 32) | 1
        t.noiseGain = bp.b0
        t.step = env.step
        t.decay = env.decay
        t.factor = env.factor
        t.a1 = bp.a1
        t.a2 = bp.a2
        t.gl = pan.left
        t.gr = pan.right
        bank.add(t, time: time, life: env.life)
    }

    /// Band-pass rung by a short pulse (attack 0.1 ms, T60 1 ms), normalised to ring at about `amplitude`.
    private func addRing(time: Int, offset: Int, hz: Float, q: Float, amplitude: Float,
                         pan: (left: Float, right: Float)) {
        let env = RainEngine.envelope(attackMs: 0.1, t60: 0.001, peak: amplitude, fs: fs)
        let bp = RainEngine.bandpass(hz, q, fs)
        // Pulse area in samples ≈ attack/2 + 1/(1 − d).
        let area = max(1, 0.0001 * fs) / 2 + 1 / (1 - env.factor)
        // The ring itself decays with T60 ≈ Q · ln(1000) / (π f).
        let ringT60 = q * 6.907_755 / (Float.pi * max(hz, 10))
        var t = BurstTrigger()
        t.offset = offset
        t.pulseGain = bp.b0 * RainEngine.ringDrive(hz: hz, q: q, fs: fs) / area
        t.step = env.step
        t.decay = env.decay
        t.factor = env.factor
        t.a1 = bp.a1
        t.a2 = bp.a2
        t.gl = pan.left
        t.gr = pan.right
        bursts.add(t, time: time, life: env.life + Int(RainEngine.tailT60s * ringT60 * fs))
    }

    /// Sine sweeping linearly from `f0` at `sweepHzPerSecond`.
    private func addTone(time: Int, offset: Int, f0: Float, sweepHzPerSecond: Float, attackMs: Float, t60: Float,
                         peak: Float, pan: (left: Float, right: Float)) {
        let env = RainEngine.envelope(attackMs: attackMs, t60: t60, peak: peak, fs: fs)
        let w0 = 2 * Double.pi * Double(f0) / sampleRate
        let dw = 2 * Double.pi * Double(sweepHzPerSecond) / (sampleRate * sampleRate)
        var t = ToneTrigger()
        t.offset = offset
        t.rr = Float(cos(w0))
        t.ri = Float(sin(w0))
        t.dr = Float(cos(dw))
        t.di = Float(sin(dw))
        t.step = env.step
        t.decay = env.decay
        t.factor = env.factor
        t.gl = pan.left
        t.gr = pan.right
        tones.add(t, time: time, life: env.life)
    }

    // MARK: Triggers

    private func triggerDrop(_ s: inout State, at offset: Int) {
        var rng = s.dropRng
        defer { s.dropRng = rng }
        let time = s.time + offset
        let size = min(1, rng.exponential(mean: s.meanSize))
        let amplitude = 0.6 * powf(size, 1.5) * rng.range(0.7, 1.0) * s.dropDistanceGain
        let decayMs: Float
        let centre: Float
        let q: Float
        if variant == .leaves {
            decayMs = rng.range(2, 4)
            centre = rng.range(3000, 8000)
            q = rng.range(2, 4)
        } else {
            decayMs = 1.5 + 6.5 * size
            centre = 9000 * (1 - 0.75 * size) * rng.range(0.85, 1.15) * (variant == .light ? 1.1 : 1)
            q = rng.range(1.2, 3)
        }
        let pan = Panner.gains(pan: rng.range(-0.9, 0.9))
        let noiseSeed = rng.next()
        s.eventCount += 1

        let mix = variant.mix
        var direct = amplitude * mix.drops * layer(2)
        if variant == .tinRoof { direct *= 0.5 }   // direct drop −6 dB on metal
        addNoiseBurst(bursts, time: time, offset: offset, seed: noiseSeed, peak: direct, attackMs: s.attackMs,
                      t60: decayMs / 1000, hz: centre, q: q, pan: pan)

        // Bubble: a rising sine f0 (1 + 0.6 t/τ) (docs/04a §2.5.4).
        if rng.chance(variant.bubbleChance) {
            let f0 = rng.range(1500, 4000)
            let tau = rng.range(0.015, 0.040)
            addTone(time: time, offset: offset, f0: f0, sweepHzPerSecond: 0.6 * f0 / tau, attackMs: 0.5, t60: tau,
                    peak: 0.3 * amplitude * mix.bubbles * layer(8), pan: pan)
        }
        switch variant {
        case .heavy where size > 0.6:
            // The sign goes on the pan gains: the lane envelope is min(ramp, decay), which needs a positive peak.
            s.thumpSign = -s.thumpSign
            addTone(time: time, offset: offset, f0: rng.range(120, 220), sweepHzPerSecond: 0, attackMs: 1,
                    t60: 0.025, peak: 0.4 * amplitude * mix.accents * layer(64),
                    pan: (pan.left * s.thumpSign, pan.right * s.thumpSign))
        case .tinRoof:
            // Pulse into the shared six-mode roof (normalised so a pulse of area 1 rings at the mode gain).
            excite[offset] += amplitude * mix.modes * layer(16) * (1 - pulseDecay)
            if size > 0.5 {
                addRing(time: time, offset: offset, hz: 180, q: 4, amplitude: 0.5 * amplitude * mix.accents * layer(64),
                        pan: pan)
            }
        case .tent:
            if s.resonance >= 20 {
                let hz = s.resonance * rng.range(0.8, 1.4)
                let fabricQ = rng.range(3, 5)
                addRing(time: time, offset: offset, hz: hz, q: fabricQ, amplitude: amplitude * mix.accents * layer(64),
                        pan: pan)
            }
        default:
            break
        }
    }

    private func triggerGlassTap(_ s: inout State, at offset: Int) {
        var rng = s.glassRng
        defer { s.glassRng = rng }
        let centre = rng.range(4000, 6000)
        let pan = Panner.gains(pan: rng.range(-0.6, 0.6))
        addNoiseBurst(taps, time: s.time + offset, offset: offset, seed: rng.next(),
                      peak: 0.25 * variant.mix.taps * layer(32), attackMs: 0.1,
                      t60: 0.002, hz: centre, q: 3, pan: pan)
    }

    private func triggerLeafDrip(_ s: inout State, at offset: Int) {
        var rng = s.leafRng
        defer { s.leafRng = rng }
        let centre = rng.range(600, 1200)
        let amplitude = 0.8 * (0.5 + 0.5 * rng.uniform()) * variant.mix.accents * layer(64)
        let pan = Panner.gains(pan: rng.range(-0.7, 0.7))
        addNoiseBurst(bursts, time: s.time + offset, offset: offset, seed: rng.next(), peak: amplitude,
                      attackMs: 0.5, t60: 0.020, hz: centre, q: 2.5, pan: pan)
    }
}
