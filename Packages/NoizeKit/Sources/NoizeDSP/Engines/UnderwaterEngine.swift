import Foundation
import simd

/// Engine "underwater". Owner: noize-sound-nature. Spec: docs/04a-AM-THIEN-NHIEN.md §7.
/// Variants: deep, aquarium. deep: slowly drifting low-passed brown noise with chains of muffled rising
/// bubbles. aquarium: faint 50 Hz pump hum, filter water falling with small bubbles, constant fizz and
/// occasional large bubbles bursting. Voices run eight at a time in SIMD lanes and start at their exact
/// sample, so the output never depends on the host block size.
public final class UnderwaterEngine: SoundGenerator {
    private enum Variant {
        case deep, aquarium

        init(name: String) {
            self = name == "aquarium" ? .aquarium : .deep
        }

        /// Output gain to −20 dBFS RMS at the catalog params (measured by NatureEngineTests).
        var gain: Float {
            switch self {
            case .deep: return 1.513
            case .aquarium: return 1.714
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
        /// Absolute sample where the frequency sweep stops (applied at the next control tick).
        var sweepEnd = Int.max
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
        let sweepEnds: UnsafeMutablePointer<Int>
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
            sweepEnds = .allocate(capacity: count * 8)
            sweepEnds.initialize(repeating: Int.max, count: count * 8)
            pending = .allocate(capacity: pendingCapacity)
            pending.initialize(repeating: ToneTrigger(), count: pendingCapacity)
            pendingCount = .allocate(capacity: 1)
            pendingCount.initialize(to: 0)
            book = LaneBook(groups: count)
        }

        func free() {
            groups.deinitialize(count: groupCount)
            groups.deallocate()
            sweepEnds.deallocate()
            pending.deallocate()
            pendingCount.deallocate()
            book.free()
        }

        func clear() {
            for g in 0..<groupCount { groups[g] = ToneLanes() }
            sweepEnds.update(repeating: Int.max, count: groupCount * 8)
            pendingCount[0] = 0
            book.clear()
        }

        func add(_ trigger: ToneTrigger, time: Int, life: Int) {
            guard pendingCount[0] < pendingCapacity else { return }
            var t = trigger
            t.lane = book.claim(time: time, life: life)
            sweepEnds[t.lane] = t.sweepEnd
            pending[pendingCount[0]] = t
            pendingCount[0] += 1
        }

        func retire(now: Int) {
            let groups = self.groups
            book.retire(now: now) { lane in groups[lane >> 3].silence(lane & 7) }
            for g in 0..<groupCount where book.liveInGroup[g] > 0 {
                groups[g].renormalise()
                for l in 0..<8 where sweepEnds[g * 8 + l] <= now {
                    sweepEnds[g * 8 + l] = Int.max
                    groups[g].dr[l] = 1
                    groups[g].di[l] = 0
                }
            }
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

    /// White noise for L and R at once (uniform, RMS 0.1 like WhiteNoise); one Rng draw feeds both channels.
    private struct StereoWhite {
        private var rng: Rng

        init(seed: UInt64) { rng = Rng(seed: seed) }

        @inline(__always)
        mutating func next() -> SIMD2<Float> {
            let r = rng.next()
            let u = SIMD2<Float>(Float(r >> 40), Float((r >> 16) & 0xFF_FFFF))
            return (u * (2 / 16_777_216) - 1) * 0.173_205_08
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

        mutating func setBandpass(_ hz: Float, q: Float, sampleRate: Double) {
            let (c, alpha) = StereoBiquad.prepare(hz, q, sampleRate)
            assign(alpha, 0, -alpha, 1 + alpha, -2 * c, 1 - alpha)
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

    /// Bubble of a deep chain waiting for its time.
    private struct Pending {
        var due = 0
        var f0: Float = 0
        var lifeS: Float = 0
        var amplitude: Float = 0
        var pan: Float = 0
        var used = false
    }

    private struct Ramp {
        var value: Float
        var step: Float = 0
        init(_ value: Float) { self.value = value }
        mutating func aim(_ target: Float) { step = (target - value) * (1 / Float(UnderwaterEngine.controlPeriod)) }
        @inline(__always) mutating func next() -> Float {
            value += step
            return value
        }
    }

    private struct State {
        var bubblesSmoother: Smoother
        var bubbles: Float
        var controlPhase = 0
        /// Absolute sample index of the start of the current segment.
        var now = 0
        var rng: Rng
        // deep
        var bed: StereoBrown
        var bedHP = StereoBiquad()
        var bedLP1 = StereoBiquad()
        var bedLP2 = StereoBiquad()
        var cutoffWalk: RandomWalk
        var levelWalk: RandomWalk
        var bedGain = Ramp(1)
        var chainClock: PoissonClock
        // aquarium
        var hum50: SineOsc
        var hum100: SineOsc
        var hum150: SineOsc
        var humLFO: SineLFO
        var humGain = Ramp(1)
        var pump: BrownNoise
        var pumpLP = Biquad()
        var filter: StereoPink
        var filterBP = StereoBiquad()
        var filterWalk: RandomWalk
        var filterGain = Ramp(0)
        var fizzClock: PoissonClock
        var waterBubbleClock: PoissonClock
        var bigClock: PoissonClock
        var fizzLevel: Float = 0.2
        /// Offsets of the next events from the start of the current segment.
        var chainDue = Int.max
        var fizzDue = Int.max
        var waterDue = Int.max
        var bigDue = Int.max
        var eventCount = 0

        init(seed: UInt64, sampleRate: Double, variant: Variant, bubbles: Float) {
            let controlRate = sampleRate / Double(UnderwaterEngine.controlPeriod)
            self.bubbles = bubbles
            bubblesSmoother = Smoother(timeMs: 1000, sampleRate: controlRate, initial: bubbles)
            var seeder = Rng(seed: seed)
            rng = Rng(seed: seeder.next())
            bed = StereoBrown(seed: seeder.next(), sampleRate: sampleRate)
            cutoffWalk = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 4, maxPeriodS: 12)
            levelWalk = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 4, maxPeriodS: 12)
            chainClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            hum50 = SineOsc(sampleRate: sampleRate)
            hum100 = SineOsc(sampleRate: sampleRate)
            hum150 = SineOsc(sampleRate: sampleRate)
            hum50.setFrequency(50)
            hum100.setFrequency(100)
            hum150.setFrequency(150)
            humLFO = SineLFO(rateHz: 0.3, sampleRate: controlRate)
            pump = BrownNoise(seed: seeder.next(), sampleRate: sampleRate)
            filter = StereoPink(seed: seeder.next())
            filterWalk = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 0.05, maxPeriodS: 0.25)
            fizzClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            waterBubbleClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            bigClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            bedHP.setHighpass(25, q: 0.707, sampleRate: sampleRate)
            pumpLP.setLowpass(120, q: 0.707, sampleRate: sampleRate)
            filterBP.setBandpass(800, q: 0.8, sampleRate: sampleRate)
            filterGain = Ramp(0.12 * 0.5)
            // Rates as the first control tick sets them.
            switch variant {
            case .deep:
                chainClock.setRate(0.3 + 8 * bubbles * bubbles)
                chainDue = chainClock.nextIntervalSamples() - 1
            case .aquarium:
                fizzClock.setRate(200 + 400 * bubbles)
                fizzDue = fizzClock.nextIntervalSamples() - 1
                waterBubbleClock.setRate(30)
                waterDue = waterBubbleClock.nextIntervalSamples() - 1
                bigClock.setRate(0.2 + 1.5 * bubbles)
                bigDue = bigClock.nextIntervalSamples() - 1
            }
        }
    }

    // MARK: Constants

    private static let controlPeriod = 32
    private static let pendingCapacity = 64
    /// Pump rumble under the hum: keeps the 50 Hz line 6–20 dB above its neighbourhood (docs/04a §7.8).
    /// Pump rumble under the hum. With the spec's 0.05 (and hum 0.02) the 50 Hz line stands 26 dB over its
    /// 40–60 Hz neighbourhood (§8 asks 6–20 dB); the hum is halved and the pump doubled.
    private static let pumpLevel: Float = 0.1
    private static let humScale: Float = 0.5
    /// aquarium: level of each layer relative to its spec amplitude, balanced against the hum by measurement
    /// (docs/progress/noize-sound-nature.md, "Hiệu chỉnh dưới nước"); the spec's filter water assumes unit-RMS pink.
    private static let aquariumMix: (fizz: Float, filter: Float, bubbles: Float, big: Float) = (2.64, 12.68, 1.318, 1.524)
    /// Voices are dropped 72 dB after their peak (1.2 × T60).
    private static let tailT60s: Float = 1.2

    private let sampleRate: Double
    private let fs: Float
    private let seed: UInt64
    private let variant: Variant
    private let kGain: Float
    /// [0] bubbles.
    private let targets: UnsafeMutablePointer<Float>
    private let tones: ToneBank
    /// Clicks of large bursting bubbles (aquarium).
    private let ticks: BurstBank
    private let pending: UnsafeMutablePointer<Pending>
    private let busL: UnsafeMutablePointer<SIMD8<Float>>
    private let busR: UnsafeMutablePointer<SIMD8<Float>>
    private var state: State

    /// deep: bubble chains started; aquarium: fizz events.
    internal var debugEventCount: Int { state.eventCount }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        fs = Float(config.sampleRate)
        seed = config.seed
        variant = Variant(name: config.variant)
        kGain = variant.gain
        targets = .allocate(capacity: 1)
        targets[0] = min(max(config.value("bubbles", 0.4), 0), 1)
        tones = ToneBank(groups: 6, pendingCapacity: 128)
        ticks = BurstBank(groups: 1, pendingCapacity: 32)
        pending = .allocate(capacity: UnderwaterEngine.pendingCapacity)
        pending.initialize(repeating: Pending(), count: UnderwaterEngine.pendingCapacity)
        busL = .allocate(capacity: UnderwaterEngine.controlPeriod)
        busL.initialize(repeating: SIMD8<Float>(), count: UnderwaterEngine.controlPeriod)
        busR = .allocate(capacity: UnderwaterEngine.controlPeriod)
        busR.initialize(repeating: SIMD8<Float>(), count: UnderwaterEngine.controlPeriod)
        state = State(seed: config.seed, sampleRate: config.sampleRate, variant: variant, bubbles: targets[0])
    }

    deinit {
        targets.deallocate()
        tones.free()
        ticks.free()
        pending.deinitialize(count: UnderwaterEngine.pendingCapacity)
        pending.deallocate()
        busL.deallocate()
        busR.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "bubbles" { targets[0] = min(max(value, 0), 1) }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var s = state
        defer { state = s }
        var offset = 0
        while offset < frameCount {
            if s.controlPhase == 0 { updateControl(&s) }
            let n = min(frameCount - offset, UnderwaterEngine.controlPeriod - s.controlPhase)
            renderSegment(&s, left + offset, right + offset, n)
            s.controlPhase = (s.controlPhase + n) & (UnderwaterEngine.controlPeriod - 1)
            s.now += n
            offset += n
        }
    }

    public func reset() {
        tones.clear()
        ticks.clear()
        for i in 0..<UnderwaterEngine.pendingCapacity { pending[i] = Pending() }
        state = State(seed: seed, sampleRate: sampleRate, variant: variant, bubbles: targets[0])
    }

    /// Current smoothed value of a parameter (tests only).
    /// Bit mask of layers rendered (tests and tuning). deep: 1 bed, 2 bubble chains. aquarium: 1 hum and pump,
    /// 2 fizz, 4 filter water, 8 filter bubbles, 16 large bubbles (sweep and click). Muted voices keep their lanes.
    internal var debugLayers = 31

    @inline(__always)
    private func layer(_ bit: Int) -> Float { debugLayers & bit != 0 ? 1 : 0 }

    internal func debugSmoothed(_ key: String) -> Float {
        key == "bubbles" ? state.bubbles : 0
    }

    // MARK: Control

    private func updateControl(_ s: inout State) {
        tones.retire(now: s.now)
        s.bubbles = s.bubblesSmoother.next(targets[0])
        let b = s.bubbles
        switch variant {
        case .deep:
            let fc = 180 + 220 * s.cutoffWalk.next()
            s.bedLP1.setLowpass(fc, q: 0.5412, sampleRate: sampleRate)
            s.bedLP2.setLowpass(fc, q: 1.3066, sampleRate: sampleRate)
            s.bedGain.aim(powf(10, (s.levelWalk.next() - 0.5) * 6 / 20))   // ±3 dB
            s.chainClock.setRate(0.3 + 8 * b * b)
        case .aquarium:
            ticks.retire(now: s.now)
            s.humGain.aim(1 + 0.005 * s.humLFO.next())
            s.filterGain.aim(0.12 * UnderwaterEngine.aquariumMix.filter * s.filterWalk.next())
            s.fizzClock.setRate(200 + 400 * b)
            s.fizzLevel = 0.1 + 0.25 * b
            s.bigClock.setRate(0.2 + 1.5 * b)
        }
    }

    // MARK: Segment

    private func renderSegment(_ s: inout State, _ left: UnsafeMutablePointer<Float>,
                               _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        switch variant {
        case .deep: deepEvents(&s, n)
        case .aquarium: aquariumEvents(&s, n)
        }
        tones.render(busL, busR, n)
        if variant == .aquarium { ticks.render(busL, busR, n) }

        let gain = kGain
        let mute1 = layer(1), mute4 = layer(4)
        switch variant {
        case .deep:
            for k in 0..<n {
                let bed = s.bedLP2.process(s.bedLP1.process(s.bedHP.process(s.bed.next()))) * (s.bedGain.next() * mute1)
                let y = (bed + busSum(k)) * gain
                left[k] = SoftClip.ceiling(y[0])
                right[k] = SoftClip.ceiling(y[1])
            }
        case .aquarium:
            for k in 0..<n {
                let hum = ((0.02 * s.hum50.next() + 0.012 * s.hum100.next() + 0.006 * s.hum150.next())
                    * (s.humGain.next() * UnderwaterEngine.humScale)
                    + s.pumpLP.process(s.pump.next()) * UnderwaterEngine.pumpLevel) * mute1
                let water = s.filterBP.process(s.filter.next()) * (s.filterGain.next() * mute4)
                let y = (water + hum + busSum(k)) * gain
                left[k] = SoftClip.ceiling(y[0])
                right[k] = SoftClip.ceiling(y[1])
            }
        }
    }

    /// Chains and their pending bubbles, in time order.
    private func deepEvents(_ s: inout State, _ n: Int) {
        while true {
            var chained = Int.max
            var chainedIndex = -1
            for p in 0..<UnderwaterEngine.pendingCapacity where pending[p].used {
                let at = max(pending[p].due - s.now, 0)
                if at < chained {
                    chained = at
                    chainedIndex = p
                }
            }
            let next = min(s.chainDue, chained)
            if next >= n { break }
            if s.chainDue == next {
                triggerChain(&s, at: next)
                s.chainDue = next + s.chainClock.nextIntervalSamples()
            } else {
                let p = pending[chainedIndex]
                pending[chainedIndex].used = false
                startDeepBubble(time: s.now + next, offset: next, f0: p.f0, lifeS: p.lifeS, amplitude: p.amplitude,
                                pan: p.pan)
            }
        }
        s.chainDue -= n
    }

    /// Fizz, filter-outlet bubbles and large bubbles, in time order.
    private func aquariumEvents(_ s: inout State, _ n: Int) {
        while true {
            let next = min(s.fizzDue, s.waterDue, s.bigDue)
            if next >= n { break }
            let time = s.now + next
            if s.fizzDue == next {
                s.eventCount += 1
                let f = s.rng.range(1500, 4000)
                let decay = s.rng.range(0.005, 0.015)
                let a = s.rng.range(0.02, 0.06) * (s.fizzLevel / 0.3) * UnderwaterEngine.aquariumMix.fizz * layer(2)
                startTone(time: time, offset: next, f0: f, sweepRatio: 1, sweepS: 0, attackMs: 0.5, t60: decay,
                          peak: a, pan: s.rng.range(-0.3, 0.3))
                s.fizzDue = next + s.fizzClock.nextIntervalSamples()
            } else if s.waterDue == next {
                // Water-engine bubble under the filter outlet: f(t) = f0 · (1 + 0.5 · t/τ) (life ends before 2 τ).
                let f0 = s.rng.range(600, 1800)
                let tau = s.rng.range(0.010, 0.040)
                let x = s.rng.range(0.3, 1)
                startTone(time: time, offset: next, f0: f0, sweepRatio: 2, sweepS: 2 * tau, attackMs: 1, t60: tau,
                          peak: 0.25 * x * x * UnderwaterEngine.aquariumMix.bubbles * layer(8),
                          pan: s.rng.range(-0.5, 0.5))
                s.waterDue = next + s.waterBubbleClock.nextIntervalSamples()
            } else {
                let f0 = s.rng.range(300, 700)
                let pan = Panner.gains(pan: s.rng.range(-0.5, 0.5))
                startTone(time: time, offset: next, f0: f0, sweepRatio: 1.4, sweepS: 0.060, attackMs: 2, t60: 0.060,
                          peak: 0.25 * UnderwaterEngine.aquariumMix.big * layer(16), pan: 0, gains: pan)
                startTick(time: time, offset: next, seed: s.rng.next(), hz: s.rng.range(2000, 4000),
                          peak: 0.1 * UnderwaterEngine.aquariumMix.big * layer(16), pan: pan)
                s.bigDue = next + s.bigClock.nextIntervalSamples()
            }
        }
        s.fizzDue -= n
        s.waterDue -= n
        s.bigDue -= n
    }

    /// Lane sums of the SIMD buses at sample `k` (left, right); clears that slot.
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

    // MARK: Voice design

    /// ExpDecay as lane values: linear attack to `peak` in `attackMs`, then T60 `t60` seconds; life ends 72 dB down.
    @inline(__always)
    private static func envelope(attackMs: Float, t60: Float, peak: Float, fs: Float)
        -> (step: Float, decay: Float, factor: Float, life: Int) {
        let attack = max(1, Int((attackMs * fs / 1000).rounded()))
        let t60Samples = max(t60, 1e-4) * fs
        let factor = expf(-6.907_755 / t60Samples)
        let decay = peak * min(expf(6.907_755 * Float(attack) / t60Samples), 1e30)
        return (peak / Float(attack), decay, factor, attack + Int(tailT60s * t60Samples))
    }

    private func triggerChain(_ s: inout State, at offset: Int) {
        s.eventCount += 1
        let count = 3 + Int(s.rng.uniform() * 10)        // 3…12 bubbles
        let pan = s.rng.range(-0.6, 0.6)
        let drift = s.rng.range(-0.1, 0.1)
        var delay = 0.0
        for k in 0..<count {
            let f = s.rng.range(250, 900) * (1 + 0.05 * Float(k))
            let life = s.rng.range(0.040, 0.120)
            let amplitude = s.rng.range(0.15, 0.35) * layer(2)
            let p = min(max(pan + drift * Float(k) / Float(count), -1), 1)
            if k == 0 {
                startDeepBubble(time: s.now + offset, offset: offset, f0: f, lifeS: life, amplitude: amplitude, pan: p)
            } else {
                for q in 0..<UnderwaterEngine.pendingCapacity where !pending[q].used {
                    pending[q] = Pending(due: s.now + offset + Int(delay * sampleRate), f0: f, lifeS: life,
                                         amplitude: amplitude, pan: p, used: true)
                    break
                }
            }
            delay += Double(s.rng.range(0.040, 0.090))
        }
    }

    /// Deep bubble: rises ×1.6 over its life, ExpDecay(3 ms, 50 ms), through a 2 kHz low-pass. The low-pass on a
    /// single swept sine is a gain: its Butterworth magnitude at the mid-sweep frequency.
    private func startDeepBubble(time: Int, offset: Int, f0: Float, lifeS: Float, amplitude: Float, pan: Float) {
        let mid = f0 * 1.3 / 2000
        let lowpass = 1 / (1 + mid * mid * mid * mid).squareRoot()
        startTone(time: time, offset: offset, f0: f0, sweepRatio: 1.6, sweepS: lifeS, attackMs: 3, t60: 0.050,
                  peak: amplitude * lowpass, pan: pan)
    }

    /// Sine from f0 rising linearly to f0 · sweepRatio over sweepS seconds, then holding.
    private func startTone(time: Int, offset: Int, f0: Float, sweepRatio: Float, sweepS: Float, attackMs: Float,
                           t60: Float, peak: Float, pan: Float, gains: (left: Float, right: Float)? = nil) {
        let env = UnderwaterEngine.envelope(attackMs: attackMs, t60: t60, peak: peak, fs: fs)
        let g = gains ?? Panner.gains(pan: pan)
        let w0 = 2 * Double.pi * Double(f0) / sampleRate
        let sweepSamples = max(1, Double(sweepS) * sampleRate)
        let dw = sweepS > 0 ? 2 * Double.pi * Double(f0 * (sweepRatio - 1)) / sampleRate / sweepSamples : 0
        var t = ToneTrigger()
        t.offset = offset
        t.rr = Float(cos(w0))
        t.ri = Float(sin(w0))
        t.dr = Float(cos(dw))
        t.di = Float(sin(dw))
        t.step = env.step
        t.decay = env.decay
        t.factor = env.factor
        t.gl = g.left
        t.gr = g.right
        t.sweepEnd = sweepS > 0 ? time + Int(sweepSamples) : Int.max
        tones.add(t, time: time, life: env.life)
    }

    /// Click of a large bubble bursting: white × ExpDecay(0.1 ms, 3 ms) → band-pass Q 1.5.
    private func startTick(time: Int, offset: Int, seed: UInt64, hz: Float, peak: Float,
                           pan: (left: Float, right: Float)) {
        let env = UnderwaterEngine.envelope(attackMs: 0.1, t60: 0.003, peak: peak, fs: fs)
        let f = min(max(hz, 10), 0.49 * fs)
        let w = 2 * Float.pi * f / fs
        let alpha = sinf(w) / 3
        let inv = 1 / (1 + alpha)
        var t = BurstTrigger()
        t.offset = offset
        t.seed = UInt32(truncatingIfNeeded: seed >> 32) | 1
        t.noiseGain = alpha * inv
        t.step = env.step
        t.decay = env.decay
        t.factor = env.factor
        t.a1 = -2 * cosf(w) * inv
        t.a2 = (1 - alpha) * inv
        t.gl = pan.left
        t.gr = pan.right
        ticks.add(t, time: time, life: env.life)
    }
}
