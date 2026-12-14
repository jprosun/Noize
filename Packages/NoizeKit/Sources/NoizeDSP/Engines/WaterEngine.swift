import Foundation
import simd

/// Engine "water". Owner: noize-sound-nature. Spec: docs/04a-AM-THIEN-NHIEN.md §4.
/// Variants: stream, waterfall, fountain. A lumpy band-limited pink wash, Poisson bubbles (rising sines,
/// some in short chains), spiky high splashes; waterfall adds a low roar and slow surges, fountain adds a
/// hissing jet and droplets falling back into the basin. Voices run eight at a time in SIMD lanes and start
/// at their exact sample, so the output never depends on the host block size.
public final class WaterEngine: SoundGenerator {
    private enum Variant {
        case stream, waterfall, fountain

        init(name: String) {
            switch name {
            case "waterfall": self = .waterfall
            case "fountain": self = .fountain
            default: self = .stream
            }
        }

        /// Output gain to −20 dBFS RMS at the catalog params (measured by NatureEngineTests).
        var gain: Float {
            switch self {
            case .stream: return 2.142
            case .waterfall: return 1.618
            case .fountain: return 1.561
            }
        }

        var bubbleRateFactor: Float {
            switch self {
            case .stream: return 1
            case .waterfall: return 3
            case .fountain: return 2
            }
        }

        var splashLevel: Float {
            switch self {
            case .stream: return 0.08
            case .waterfall: return 0.15
            case .fountain: return 0.12
            }
        }

        /// Bubble lanes in groups of eight: 32 (stream), 48 (waterfall, fountain).
        var bubbleGroups: Int { self == .stream ? 4 : 6 }

        /// Level of each layer relative to its spec amplitude, balanced against the bed by measurement
        /// (docs/progress/noize-sound-nature.md, "Hiệu chỉnh nước"). The spec levels assume unit-RMS noise sources;
        /// the primitives' noises are 0.1 RMS, which leaves splash and jet 15–25 dB too quiet.
        var mix: (bubbles: Float, splash: Float, roar: Float, jet: Float, droplets: Float) {
            switch self {
            case .stream: return (0.80, 4.62, 1, 1, 1)
            case .waterfall: return (0.747, 3.94, 0.873, 1, 1)
            case .fountain: return (0.349, 4.30, 1, 3.126, 1.334)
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

    /// Chained bubble waiting for its time.
    private struct Pending {
        var due = 0
        var f0: Float = 0
        var tau: Float = 0
        var amplitude: Float = 0
        var pan: Float = 0
        var used = false
    }

    private struct Ramp {
        var value: Float
        var step: Float = 0
        init(_ value: Float) { self.value = value }
        mutating func aim(_ target: Float) { step = (target - value) * (1 / Float(WaterEngine.controlPeriod)) }
        @inline(__always) mutating func next() -> Float {
            value += step
            return value
        }
    }

    /// Ramp for both channels.
    private struct StereoRamp {
        var value: SIMD2<Float>
        var step = SIMD2<Float>()
        init(_ value: Float) { self.value = SIMD2(repeating: value) }
        mutating func aim(_ target: SIMD2<Float>) { step = (target - value) * (1 / Float(WaterEngine.controlPeriod)) }
        @inline(__always) mutating func next() -> SIMD2<Float> {
            value += step
            return value
        }
    }

    private struct State {
        var flowSmoother: Smoother
        var brightnessSmoother: Smoother
        var flow: Float
        var brightness: Float
        var appliedBrightness: Float = -1
        var controlPhase = 0
        /// Absolute sample index of the start of the current segment.
        var now = 0

        var wash: StereoPink
        var washHP = StereoBiquad()
        var washLP = StereoBiquad()
        var lumpL: RandomWalk
        var lumpR: RandomWalk
        var washGain = StereoRamp(0)
        var splash: StereoWhite
        var splashHP = StereoBiquad()
        var splashWalk: RandomWalk
        var splashGain = Ramp(0)
        var roar: StereoBrown
        var roarLP = StereoBiquad()
        var surgeWalk: RandomWalk
        var surge = Ramp(1)
        var jet: StereoWhite
        var jetBP = StereoBiquad()
        var jetWalk: RandomWalk
        var jetGain = Ramp(0)

        var bubbleClock: PoissonClock
        var dropletClock: PoissonClock
        var rng: Rng
        /// Offsets of the next events from the start of the current segment.
        var bubbleDue = 0
        var dropletDue = Int.max
        var meanHz: Float = 1000
        var eventCount = 0

        init(seed: UInt64, sampleRate: Double, variant: Variant, flow: Float, brightness: Float) {
            let controlRate = sampleRate / Double(WaterEngine.controlPeriod)
            self.flow = flow
            self.brightness = brightness
            flowSmoother = Smoother(timeMs: 800, sampleRate: controlRate, initial: flow)
            brightnessSmoother = Smoother(timeMs: 500, sampleRate: controlRate, initial: brightness)
            var seeder = Rng(seed: seed)
            wash = StereoPink(seed: seeder.next())
            lumpL = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 0.05, maxPeriodS: 0.3)
            lumpR = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 0.05, maxPeriodS: 0.3)
            splash = StereoWhite(seed: seeder.next())
            splashWalk = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 0.02, maxPeriodS: 0.1)
            roar = StereoBrown(seed: seeder.next(), sampleRate: sampleRate)
            surgeWalk = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 3, maxPeriodS: 8)
            jet = StereoWhite(seed: seeder.next())
            jetWalk = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 0.5, maxPeriodS: 2)
            bubbleClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            dropletClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            rng = Rng(seed: seeder.next())
            washHP.setHighpass(250, q: 0.707, sampleRate: sampleRate)
            splashHP.setHighpass(6000, q: 0.707, sampleRate: sampleRate)
            roarLP.setLowpass(150, q: 0.707, sampleRate: sampleRate)
            jetBP.setBandpass(4000, q: 0.6, sampleRate: sampleRate)
            washGain = StereoRamp(WaterEngine.washLevel(variant: variant, flow: flow) * 0.8)
            splashGain = Ramp(variant.splashLevel * (0.5 + brightness) * 0.125)
            jetGain = Ramp(0.2 * 0.95)
            // Rates as the first control tick sets them.
            bubbleClock.setRate(WaterEngine.bubbleRate(variant: variant, flow: flow))
            bubbleDue = bubbleClock.nextIntervalSamples() - 1
            if variant == .fountain {
                dropletClock.setRate(80 + 150 * flow)
                dropletDue = dropletClock.nextIntervalSamples() - 1
            }
        }
    }

    // MARK: Constants

    private static let controlPeriod = 32
    private static let pendingCapacity = 16
    /// Voices are dropped 72 dB after their peak (1.2 × T60).
    private static let tailT60s: Float = 1.2

    private let sampleRate: Double
    private let fs: Float
    private let seed: UInt64
    private let variant: Variant
    private let kGain: Float
    /// [0] flow, [1] brightness.
    private let targets: UnsafeMutablePointer<Float>
    private let bubbles: ToneBank
    private let droplets: BurstBank
    private let pending: UnsafeMutablePointer<Pending>
    private let busL: UnsafeMutablePointer<SIMD8<Float>>
    private let busR: UnsafeMutablePointer<SIMD8<Float>>
    private var state: State

    /// Main bubbles started since init or reset (chained bubbles and droplets are not counted).
    /// Variant đã nâng độ thật (noize-sound-algo) chạy ở engine riêng; nil với các variant giữ nguyên.
    private let algo: AlgoDelegate?

    internal var debugEventCount: Int { algo?.debugEventCount ?? state.eventCount }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        fs = Float(config.sampleRate)
        seed = config.seed
        variant = Variant(name: config.variant)
        algo = variant == .fountain ? FountainEngine(config: config) : nil
        kGain = variant.gain
        targets = .allocate(capacity: 2)
        targets[0] = min(max(config.value("flow", 0.5), 0), 1)
        targets[1] = min(max(config.value("brightness", 0.5), 0), 1)
        bubbles = ToneBank(groups: variant.bubbleGroups, pendingCapacity: 96)
        droplets = BurstBank(groups: 3, pendingCapacity: 48)
        pending = .allocate(capacity: WaterEngine.pendingCapacity)
        pending.initialize(repeating: Pending(), count: WaterEngine.pendingCapacity)
        busL = .allocate(capacity: WaterEngine.controlPeriod)
        busL.initialize(repeating: SIMD8<Float>(), count: WaterEngine.controlPeriod)
        busR = .allocate(capacity: WaterEngine.controlPeriod)
        busR.initialize(repeating: SIMD8<Float>(), count: WaterEngine.controlPeriod)
        state = State(seed: config.seed, sampleRate: config.sampleRate, variant: variant,
                      flow: targets[0], brightness: targets[1])
    }

    deinit {
        targets.deallocate()
        bubbles.free()
        droplets.free()
        pending.deinitialize(count: WaterEngine.pendingCapacity)
        pending.deallocate()
        busL.deallocate()
        busR.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        if let a = algo { a.setParameter(key, value: value); return }
        guard value.isFinite else { return }
        switch key {
        case "flow": targets[0] = min(max(value, 0), 1)
        case "brightness": targets[1] = min(max(value, 0), 1)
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
            let n = min(frameCount - offset, WaterEngine.controlPeriod - s.controlPhase)
            renderSegment(&s, left + offset, right + offset, n)
            s.controlPhase = (s.controlPhase + n) & (WaterEngine.controlPeriod - 1)
            s.now += n
            offset += n
        }
    }

    public func reset() {
        if let a = algo { a.reset(); return }
        bubbles.clear()
        droplets.clear()
        for i in 0..<WaterEngine.pendingCapacity { pending[i] = Pending() }
        state = State(seed: seed, sampleRate: sampleRate, variant: variant, flow: targets[0], brightness: targets[1])
    }

    /// Current smoothed value of a parameter (tests only).
    /// Bit mask of layers rendered (tests and tuning): 1 bed, 2 bubbles, 4 splash, 8 waterfall roar, 16 fountain jet,
    /// 32 fountain droplets (with their bubbles). Muted voices still take their lanes.
    internal var debugLayers = 63

    @inline(__always)
    private func layer(_ bit: Int) -> Float { debugLayers & bit != 0 ? 1 : 0 }

    internal func debugSmoothed(_ key: String) -> Float {
        if let a = algo { return a.debugSmoothed(key) }
        switch key {
        case "flow": return state.flow
        case "brightness": return state.brightness
        default: return 0
        }
    }

    // MARK: Control

    private static func washLevel(variant: Variant, flow: Float) -> Float {
        variant == .waterfall ? 0.6 + 0.4 * flow : 0.3 + 0.7 * flow
    }

    private static func bubbleRate(variant: Variant, flow: Float) -> Float {
        (40 + 200 * flow) * variant.bubbleRateFactor
    }

    private func updateControl(_ s: inout State) {
        bubbles.retire(now: s.now)
        if variant == .fountain { droplets.retire(now: s.now) }
        s.flow = s.flowSmoother.next(targets[0])
        s.brightness = s.brightnessSmoother.next(targets[1])
        if abs(s.brightness - s.appliedBrightness) > 1e-5 {
            s.appliedBrightness = s.brightness
            s.washLP.setLowpass(3000 * powf(4.7, s.brightness), q: 0.707, sampleRate: sampleRate)
        }
        let wash = WaterEngine.washLevel(variant: variant, flow: s.flow)
        s.washGain.aim(SIMD2(wash * (0.6 + 0.4 * s.lumpL.next()), wash * (0.6 + 0.4 * s.lumpR.next())))
        let sp = s.splashWalk.next()
        s.splashGain.aim(variant.splashLevel * variant.mix.splash * (0.5 + s.brightness) * sp * sp * sp)
        switch variant {
        case .waterfall:
            s.surge.aim(0.85 + 0.15 * s.surgeWalk.next())
        case .fountain:
            s.jetGain.aim(0.2 * variant.mix.jet * (0.9 + 0.1 * s.jetWalk.next()))
            s.dropletClock.setRate(80 + 150 * s.flow)
        case .stream:
            break
        }
        s.bubbleClock.setRate(WaterEngine.bubbleRate(variant: variant, flow: s.flow))
        s.meanHz = 1400 - 700 * s.flow
    }

    // MARK: Segment

    private func renderSegment(_ s: inout State, _ left: UnsafeMutablePointer<Float>,
                               _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        // 1. Events in time order: bubbles, droplets, chained bubbles (lanes are claimed in that order).
        while true {
            var chained = Int.max
            var chainedIndex = -1
            for p in 0..<WaterEngine.pendingCapacity where pending[p].used {
                let at = max(pending[p].due - s.now, 0)
                if at < chained {
                    chained = at
                    chainedIndex = p
                }
            }
            let next = min(s.bubbleDue, s.dropletDue, chained)
            if next >= n { break }
            if s.bubbleDue == next {
                s.eventCount += 1
                triggerBubble(&s, at: next)
                s.bubbleDue = next + s.bubbleClock.nextIntervalSamples()
            } else if s.dropletDue == next {
                triggerDroplet(&s, at: next)
                s.dropletDue = next + s.dropletClock.nextIntervalSamples()
            } else {
                let p = pending[chainedIndex]
                pending[chainedIndex].used = false
                startBubble(time: s.now + next, offset: next, f0: p.f0, tau: p.tau, amplitude: p.amplitude, pan: p.pan)
            }
        }
        s.bubbleDue -= n
        if variant == .fountain { s.dropletDue -= n }

        // 2. Voices into the SIMD buses.
        bubbles.render(busL, busR, n)
        if variant == .fountain { droplets.render(busL, busR, n) }

        // 3. Beds + voices → gain (× surge) → soft ceiling, in one pass.
        let gain = kGain
        let washMute = layer(1), splashMute = layer(4), roarMute = layer(8) * 0.5 * variant.mix.roar, jetMute = layer(16)
        for k in 0..<n {
            var x = s.washLP.process(s.washHP.process(s.wash.next())) * (s.washGain.next() * washMute)
            x += s.splashHP.process(s.splash.next()) * (s.splashGain.next() * splashMute)
            var g = gain
            switch variant {
            case .waterfall:
                x += s.roarLP.process(s.roar.next()) * roarMute
                g *= s.surge.next()
            case .fountain:
                x += s.jetBP.process(s.jet.next()) * (s.jetGain.next() * jetMute)
            case .stream:
                break
            }
            let y = (x + busSum(k)) * g
            left[k] = SoftClip.ceiling(y[0])
            right[k] = SoftClip.ceiling(y[1])
        }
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

    /// RBJ band-pass (0 dB peak) as (b0, a1, a2) with b1 = 0 and b2 = −b0.
    @inline(__always)
    private static func bandpass(_ hz: Float, _ q: Float, _ fs: Float) -> (b0: Float, a1: Float, a2: Float) {
        let f = min(max(hz, 10), 0.49 * fs)
        let w = 2 * Float.pi * f / fs
        let alpha = sinf(w) / (2 * max(q, 1e-3))
        let inv = 1 / (1 + alpha)
        return (alpha * inv, -2 * cosf(w) * inv, (1 - alpha) * inv)
    }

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

    // MARK: Triggers

    private func triggerBubble(_ s: inout State, at offset: Int) {
        var rng = s.rng
        defer { s.rng = rng }
        let f0 = min(max(rng.gaussian() * 250 + s.meanHz, 300), 2500)
        let tau = rng.range(0.010, 0.040)
        let x = rng.range(0.3, 1)
        var amplitude = 0.25 * x * x * variant.mix.bubbles * layer(2)
        if variant == .waterfall { amplitude *= 0.4 }
        let pan = rng.range(-0.7, 0.7)
        startBubble(time: s.now + offset, offset: offset, f0: f0, tau: tau, amplitude: amplitude, pan: pan)
        if rng.chance(0.2) {
            let extra = 1 + Int(rng.uniform() * 3)
            var delay = 0.0
            var f = f0
            for _ in 0..<extra {
                delay += Double(rng.range(0.015, 0.040))
                f *= 1.1
                for q in 0..<WaterEngine.pendingCapacity where !pending[q].used {
                    pending[q] = Pending(due: s.now + offset + Int(delay * sampleRate), f0: min(f, 2500), tau: tau,
                                         amplitude: amplitude, pan: pan, used: true)
                    break
                }
            }
        }
    }

    /// f(t) = f0 · (1 + 0.5 · t/τ), envelope attack 1 ms, T60 τ. The voice ends at 1.2 τ, before the spec's
    /// sweep limit of 2 τ, so the sweep never needs to stop.
    private func startBubble(time: Int, offset: Int, f0: Float, tau: Float, amplitude: Float, pan: Float) {
        let env = WaterEngine.envelope(attackMs: 1, t60: tau, peak: amplitude, fs: fs)
        let gains = Panner.gains(pan: pan)
        let w0 = 2 * Double.pi * Double(f0) / sampleRate
        let dw = 2 * Double.pi * Double(0.5 * f0 / tau) / (sampleRate * sampleRate)
        var t = ToneTrigger()
        t.offset = offset
        t.rr = Float(cos(w0))
        t.ri = Float(sin(w0))
        t.dr = Float(cos(dw))
        t.di = Float(sin(dw))
        t.step = env.step
        t.decay = env.decay
        t.factor = env.factor
        t.gl = gains.left
        t.gr = gains.right
        bubbles.add(t, time: time, life: env.life)
    }

    private func triggerDroplet(_ s: inout State, at offset: Int) {
        var rng = s.rng
        defer { s.rng = rng }
        let centre = rng.range(2500, 7000)
        let amplitude = rng.range(0.15, 0.4) * variant.mix.droplets * layer(32)
        let pan = rng.range(-0.7, 0.7)
        let seedValue = rng.next()
        let gains = Panner.gains(pan: pan)
        let env = WaterEngine.envelope(attackMs: 0.3, t60: 0.003, peak: amplitude, fs: fs)
        let bp = WaterEngine.bandpass(centre, 2, fs)
        var t = BurstTrigger()
        t.offset = offset
        t.seed = UInt32(truncatingIfNeeded: seedValue >> 32) | 1
        t.noiseGain = bp.b0
        t.step = env.step
        t.decay = env.decay
        t.factor = env.factor
        t.a1 = bp.a1
        t.a2 = bp.a2
        t.gl = gains.left
        t.gr = gains.right
        droplets.add(t, time: s.now + offset, life: env.life)
        if rng.chance(0.3) {
            let f0 = rng.range(1500, 3500)
            let tau = rng.range(0.010, 0.040)
            let x = rng.range(0.3, 1)
            startBubble(time: s.now + offset, offset: offset, f0: f0, tau: tau, amplitude: 0.25 * x * x * variant.mix.droplets * layer(32),
                        pan: pan)
        }
    }
}
