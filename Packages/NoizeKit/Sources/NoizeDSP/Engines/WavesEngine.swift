import Foundation
import simd

/// Engine "waves". Owner: noize-sound-nature. Spec: docs/04a-AM-THIEN-NHIEN.md §5.
/// Variants: ocean, lake, distant_surf. Each wave rises (filtered brown + pink), breaks (pink through an
/// opening then closing low-pass) and washes back (high-passed white with gravel clicks), overlapping the
/// next wave; a low pink bed keeps the shore from ever going silent. lake replaces the break by small
/// slaps on a hull with a few bubbles; distant_surf is the ocean heard far away (distance param).
public final class WavesEngine: SoundGenerator {
    private enum Variant {
        case ocean, lake, distantSurf

        init(name: String) {
            switch name {
            case "lake": self = .lake
            case "distant_surf": self = .distantSurf
            default: self = .ocean
            }
        }

        /// Output gain to −20 dBFS RMS at the catalog params (measured by NatureEngineTests).
        var gain: Float {
            switch self {
            case .ocean: return 2.55
            case .lake: return 6.42
            case .distantSurf: return 2.586
            }
        }

        /// Catalog size: the level trim (`sizeTrimDb`) is 0 dB there.
        var referenceSize: Float {
            switch self {
            case .ocean: return 0.7
            case .lake: return 0.25
            case .distantSurf: return 0.5
            }
        }

        /// Level of each layer relative to its spec amplitude, balanced against the bed by measurement
        /// (docs/progress/noize-sound-nature.md, "Hiệu chỉnh sóng"): at the spec levels the pink bed covers the waves.
        var mix: (rise: Float, breaking: Float, wash: Float, gravel: Float, slap: Float, bubbles: Float) {
            switch self {
            case .ocean: return (1.895, 1.675, 3.09, 2.22, 1, 1)
            case .lake: return (1.552, 1, 2.28, 1, 0.532, 0.416)
            case .distantSurf: return (1.519, 1.232, 1.876, 2.2, 1, 1)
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

    /// Cytomic SVF low-pass for L and R with one design (same algorithm as SVF).
    private struct StereoSVF {
        private var a1: Float = 0
        private var a2: Float = 0
        private var a3: Float = 0
        private var ic1 = SIMD2<Float>()
        private var ic2 = SIMD2<Float>()

        mutating func set(cutoffHz: Float, q: Float, sampleRate: Double) {
            let fs = max(sampleRate, 1)
            let fc = min(max(Double(cutoffHz), 10), 0.49 * fs)
            let g = tan(Double.pi * fc / fs)
            let k = 1 / max(Double(q), 0.01)
            let d1 = 1 / (1 + g * (g + k))
            let d2 = g * d1
            a1 = Float(d1)
            a2 = Float(d2)
            a3 = Float(g * d2)
        }

        @inline(__always)
        mutating func lowpass(_ x: SIMD2<Float>) -> SIMD2<Float> {
            let v3 = x - ic2
            let v1 = ic1 * a1 + v3 * a2
            let v2 = ic2 + ic1 * a2 + v3 * a3
            ic1 = v1 * 2 - ic1 + 1e-20
            ic2 = v2 * 2 - ic2 + 1e-20
            return v2
        }
    }

    private struct Ramp {
        var value: Float
        var step: Float = 0
        init(_ value: Float) { self.value = value }
        mutating func aim(_ target: Float) { step = (target - value) * (1 / Float(WavesEngine.controlPeriod)) }
        @inline(__always) mutating func next() -> Float {
            value += step
            return value
        }
    }

    /// Ramp for both channels.
    private struct StereoRamp {
        var value = SIMD2<Float>()
        var step = SIMD2<Float>()
        mutating func aim(_ target: SIMD2<Float>) { step = (target - value) * (1 / Float(WavesEngine.controlPeriod)) }
        @inline(__always) mutating func next() -> SIMD2<Float> {
            value += step
            return value
        }
        var isSilent: Bool {
            abs(value[0]) < 1e-7 && abs(value[1]) < 1e-7 && abs(step[0]) < 1e-9 && abs(step[1]) < 1e-9
        }
    }

    /// One wave: rise, break and backwash layers, each with its own noise sources and filters.
    private struct Wave {
        var active = false
        var age = 0
        var period = 1
        var big: Float = 1
        var panCentre: Float = 0
        var panDrift: Float = 0
        var riseBrown = BrownNoise(seed: 0)
        var risePink = PinkNoise(seed: 0)
        var breakNoise = StereoPink(seed: 0)
        var washNoise = StereoWhite(seed: 0)
        var riseLP = SVF()
        var breakLP = StereoSVF()
        var washHP = StereoBiquad()
        var washLP = StereoBiquad()
        var riseGain = StereoRamp()
        var breakGain = StereoRamp()
        var washGain = StereoRamp()
        var riseOn = false
        var breakOn = false
        var washOn = false
        var washShape: Float = 0      // 0…1 backwash level (gravel density follows it)
        var panNow: Float = 0
        // lake
        var slapped = false
        var bubblesLeft = 0
        var nextBubbleAge = 0
        var bubbleGap = 0
    }

    private struct State {
        var sizeSmoother: Smoother
        var distanceSmoother: Smoother
        var size: Float
        var distance: Float
        var appliedDistance: Float = -1
        var controlPhase = 0
        /// Absolute sample index of the start of the current segment.
        var now = 0
        var countdown = 0                 // samples until the next wave starts
        var untilBig = 4
        var waveRng: Rng
        var gravelClock: PoissonClock
        var gravelRng: Rng
        /// Offset of the next gravel click from the start of the current segment (Int.max: none scheduled).
        var gravelDue = Int.max
        var floor: StereoPink
        var floorLP = StereoBiquad()
        var floorGain = Ramp(0)
        var trim = Ramp(1)
        var distanceLP = StereoBiquad()
        var compression: Float = 1
        var gravelPan: Float = 0
        var eventCount = 0

        init(seed: UInt64, sampleRate: Double, variant: Variant, size: Float, distance: Float) {
            let controlRate = sampleRate / Double(WavesEngine.controlPeriod)
            self.size = size
            self.distance = distance
            sizeSmoother = Smoother(timeMs: 2000, sampleRate: controlRate, initial: size)
            distanceSmoother = Smoother(timeMs: 1000, sampleRate: controlRate, initial: distance)
            var seeder = Rng(seed: seed)
            waveRng = Rng(seed: seeder.next())
            gravelClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            gravelRng = Rng(seed: seeder.next())
            floor = StereoPink(seed: seeder.next())
            floorLP.setLowpass(600, q: 0.707, sampleRate: sampleRate)
            untilBig = 3 + Int(waveRng.uniform() * 4)
            floorGain = Ramp(WavesEngine.floorLevel(size: size, distance: distance))
            trim = Ramp(WavesEngine.sizeTrim(variant: variant, size: size))
        }
    }

    // MARK: Constants

    private static let controlPeriod = 32
    private static let waveCapacity = 3
    /// Period jitter: ±30 % (docs/04a asks ±25 %, whose coefficient of variation 0.144 cannot meet the
    /// "CV ≥ 0.15" test; see docs/progress/noize-sound-nature.md).
    private static let jitter: Float = 0.30
    /// Voices are dropped 72 dB after their peak (1.2 × T60).
    private static let tailT60s: Float = 1.2

    private let sampleRate: Double
    private let fs: Float
    private let seed: UInt64
    private let variant: Variant
    private let kGain: Float
    /// [0] period, [1] size, [2] distance.
    private let targets: UnsafeMutablePointer<Float>
    private let waves: UnsafeMutablePointer<Wave>
    /// Gravel clicks, lake slaps and hull rings.
    private let hits: BurstBank
    /// Lake bubbles.
    private let bubbles: ToneBank
    private let mix: UnsafeMutablePointer<SIMD2<Float>>
    private let busL: UnsafeMutablePointer<SIMD8<Float>>
    private let busR: UnsafeMutablePointer<SIMD8<Float>>
    private var state: State

    /// Waves started since init or reset.
    /// Variant đã nâng độ thật (noize-sound-algo) chạy ở engine riêng; nil với các variant giữ nguyên.
    private let algo: AlgoDelegate?

    internal var debugEventCount: Int { algo?.debugEventCount ?? state.eventCount }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        fs = Float(config.sampleRate)
        seed = config.seed
        variant = Variant(name: config.variant)
        algo = variant == .lake ? LakeEngine(config: config) : nil
        kGain = variant.gain
        targets = .allocate(capacity: 3)
        targets[0] = min(max(config.value("period", 10), 4), 20)
        targets[1] = min(max(config.value("size", 0.6), 0), 1)
        targets[2] = min(max(config.value("distance", 0.2), 0), 1)
        waves = .allocate(capacity: WavesEngine.waveCapacity)
        waves.initialize(repeating: Wave(), count: WavesEngine.waveCapacity)
        hits = BurstBank(groups: 4, pendingCapacity: 48)
        bubbles = ToneBank(groups: 1, pendingCapacity: 16)
        mix = .allocate(capacity: WavesEngine.controlPeriod)
        mix.initialize(repeating: SIMD2<Float>(), count: WavesEngine.controlPeriod)
        busL = .allocate(capacity: WavesEngine.controlPeriod)
        busL.initialize(repeating: SIMD8<Float>(), count: WavesEngine.controlPeriod)
        busR = .allocate(capacity: WavesEngine.controlPeriod)
        busR.initialize(repeating: SIMD8<Float>(), count: WavesEngine.controlPeriod)
        state = State(seed: config.seed, sampleRate: config.sampleRate, variant: variant, size: targets[1],
                      distance: targets[2])
    }

    deinit {
        targets.deallocate()
        waves.deinitialize(count: WavesEngine.waveCapacity)
        waves.deallocate()
        hits.free()
        bubbles.free()
        mix.deallocate()
        busL.deallocate()
        busR.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        if let a = algo { a.setParameter(key, value: value); return }
        guard value.isFinite else { return }
        switch key {
        case "period": targets[0] = min(max(value, 4), 20)
        case "size": targets[1] = min(max(value, 0), 1)
        case "distance": targets[2] = min(max(value, 0), 1)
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
            let n = min(frameCount - offset, WavesEngine.controlPeriod - s.controlPhase)
            renderSegment(&s, left + offset, right + offset, n)
            s.controlPhase = (s.controlPhase + n) & (WavesEngine.controlPeriod - 1)
            s.countdown -= n
            s.now += n
            offset += n
        }
    }

    public func reset() {
        if let a = algo { a.reset(); return }
        for i in 0..<WavesEngine.waveCapacity { waves[i] = Wave() }
        hits.clear()
        bubbles.clear()
        state = State(seed: seed, sampleRate: sampleRate, variant: variant, size: targets[1], distance: targets[2])
    }

    /// Current smoothed value of a parameter (tests only). `period` applies from the next wave.
    /// Bit mask of layers rendered (tests and tuning): 1 bed, 2 rise, 4 break, 8 backwash, 16 gravel,
    /// 32 lake slap and hull, 64 lake bubbles. Muted voices still take their lanes.
    internal var debugLayers = 127

    @inline(__always)
    private func layer(_ bit: Int) -> Float { debugLayers & bit != 0 ? 1 : 0 }

    internal func debugSmoothed(_ key: String) -> Float {
        if let a = algo { return a.debugSmoothed(key) }
        switch key {
        case "period": return targets[0]
        case "size": return state.size
        case "distance": return state.distance
        default: return 0
        }
    }

    // MARK: Control

    /// Every layer scales with 0.3 + 0.7 · size (10.5 dB from size 0 to 1), which takes size 0 under −28 dBFS
    /// (ocean) and size 1 over −14 dBFS (lake); the output leans back 3 dB per unit of size from the catalog value.
    private static let sizeTrimDb: Float = 3

    private static func sizeTrim(variant: Variant, size: Float) -> Float {
        powf(10, -sizeTrimDb * (size - variant.referenceSize) / 20)
    }

    private static func floorLevel(size: Float, distance: Float) -> Float {
        0.25 * (0.3 + 0.7 * size) * (1 + 2 * distance)
    }

    private func updateControl(_ s: inout State) {
        hits.retire(now: s.now)
        if variant == .lake { bubbles.retire(now: s.now) }
        s.size = s.sizeSmoother.next(targets[1])
        s.distance = s.distanceSmoother.next(targets[2])
        if abs(s.distance - s.appliedDistance) > 1e-5 {
            s.appliedDistance = s.distance
            s.distanceLP.setLowpass(14_000 * powf(0.1, s.distance), q: 0.707, sampleRate: sampleRate)
            s.compression = 1 - 0.5 * s.distance
        }
        s.floorGain.aim(WavesEngine.floorLevel(size: s.size, distance: s.distance))
        s.trim.aim(WavesEngine.sizeTrim(variant: variant, size: s.size))

        if s.countdown <= 0 { startWave(&s) }

        var gravelRate: Float = 0
        var loudestWash: Float = 0
        for w in 0..<WavesEngine.waveCapacity where waves[w].active {
            updateWave(&waves[w], &s)
            if variant != .lake {
                gravelRate += (300 + 1200 * s.size) * waves[w].washShape
            }
            if waves[w].washShape > loudestWash {
                loudestWash = waves[w].washShape
                s.gravelPan = waves[w].panNow
            }
        }
        s.gravelClock.setRate(gravelRate)
        if s.gravelDue == Int.max && gravelRate > 0 {
            s.gravelDue = s.gravelClock.nextIntervalSamples() - 1
        }
    }

    private func startWave(_ s: inout State) {
        var rng = s.waveRng
        defer { s.waveRng = rng }
        let periodS = targets[0] * rng.range(1 - WavesEngine.jitter, 1 + WavesEngine.jitter)
        s.untilBig -= 1
        var big: Float = 1
        if s.untilBig <= 0 {
            big = 1.3
            s.untilBig = 3 + Int(rng.uniform() * 4)
        }
        var slot = -1
        var oldest = -1
        for w in 0..<WavesEngine.waveCapacity {
            if !waves[w].active { slot = w; break }
            if waves[w].age > oldest { oldest = waves[w].age; slot = w }
        }
        var wave = Wave()
        wave.active = true
        wave.period = max(1, Int(periodS * fs))
        wave.big = big
        wave.panCentre = rng.range(-0.4, 0.4)
        wave.panDrift = rng.range(-0.2, 0.2)
        wave.panNow = wave.panCentre
        wave.riseBrown = BrownNoise(seed: rng.next(), sampleRate: sampleRate)
        wave.risePink = PinkNoise(seed: rng.next())
        wave.breakNoise = StereoPink(seed: rng.next())
        wave.washNoise = StereoWhite(seed: rng.next())
        wave.washHP.setHighpass(1500, q: 0.707, sampleRate: sampleRate)
        wave.washLP.setLowpass(9000, q: 0.707, sampleRate: sampleRate)
        if variant == .lake {
            wave.bubblesLeft = 2 + Int(rng.uniform() * 5)
            wave.bubbleGap = max(1, Int(0.45 * Float(wave.period) / Float(wave.bubblesLeft)))
            wave.nextBubbleAge = Int(0.45 * Float(wave.period)) + Int(rng.uniform() * Float(wave.bubbleGap))
        }
        // The very first wave starts just before its break so the sound is immediately recognisable.
        if s.eventCount == 0 { wave.age = Int(0.3 * Float(wave.period)) }
        s.countdown += wave.period - wave.age
        s.eventCount += 1
        waves[slot] = wave
    }

    /// Envelopes, filter cut-offs and pan of one wave at the current control tick.
    private func updateWave(_ wave: inout Wave, _ s: inout State) {
        let periodS = Float(wave.period) / fs
        let t = Float(wave.age) / fs
        let u = t / periodS
        let breakAmp = (0.3 + 0.7 * s.size) * wave.big
        let c = s.compression

        // Rise: 0.5 · (u/0.35)^1.5, then a short cosine hand-over to the break.
        var rise: Float = 0
        if u < 0.35 {
            rise = powf(u / 0.35, 1.5)
        } else if u < 0.5 {
            rise = 0.5 + 0.5 * cosf(Float.pi * (u - 0.35) / 0.15)
        }
        let a1 = 0.5 * breakAmp * powf(rise, c)
        if a1 > 0 { wave.riseLP.set(cutoffHz: 300 + 900 * min(u / 0.35, 1), q: 0.707, sampleRate: sampleRate) }

        // Break: linear 0.15 s up to the peak at u = 0.4, then exponential decay (0.12 · P).
        let tPeak = 0.4 * periodS
        var b: Float = 0
        if t >= tPeak - 0.15 {
            b = t < tPeak ? (t - (tPeak - 0.15)) / 0.15 : expf(-(t - tPeak) / (0.12 * periodS))
        }
        var a2: Float = 0
        if variant != .lake {
            a2 = breakAmp * powf(b, c)
            if a2 > 1e-6 {
                let open = 2500 + 7500 * s.size
                wave.breakLP.set(cutoffHz: 300 + (open - 300) * b, q: 0.707, sampleRate: sampleRate)
            }
        } else if !wave.slapped && t >= tPeak {
            wave.slapped = true
            slap(pan: wave.panNow, breakAmp: breakAmp, s: &s)
        }

        // Backwash from u = 0.45: 0.45 · breakAmp · e^(−(u − 0.45)/τ), 0.2 s fade-in, gone by u = 1.1.
        var wash: Float = 0
        if u >= 0.45 && u < 1.1 {
            let tau: Float = variant == .lake ? 0.15 : 0.3
            wash = expf(-(u - 0.45) / tau) * min(1, (t - 0.45 * periodS) / 0.2)
            if u > 0.95 { wash *= 0.5 + 0.5 * cosf(Float.pi * (u - 0.95) / 0.15) }
        }
        wave.washShape = wash
        let a3 = 0.45 * breakAmp * powf(wash, c)

        // Pan drifts during the break.
        let drift = min(max((u - 0.37) / 0.43, 0), 1)
        wave.panNow = wave.panCentre + wave.panDrift * drift
        let g = Panner.gains(pan: wave.panNow)
        let pan = SIMD2(g.left, g.right)
        let mix = variant.mix
        wave.riseGain.aim(pan * (a1 * mix.rise * layer(2)))
        wave.breakGain.aim(pan * (a2 * mix.breaking * layer(4)))
        wave.washGain.aim(pan * (a3 * mix.wash * layer(8)))
        wave.riseOn = a1 > 1e-6 || !wave.riseGain.isSilent
        wave.breakOn = a2 > 1e-6 || !wave.breakGain.isSilent
        wave.washOn = a3 > 1e-6 || !wave.washGain.isSilent

        if variant == .lake && wave.bubblesLeft > 0 && wave.age >= wave.nextBubbleAge {
            wave.bubblesLeft -= 1
            wave.nextBubbleAge += wave.bubbleGap
            bubble(pan: wave.panNow, s: &s)
        }
        if u >= 1.1 && !wave.washOn && !wave.breakOn && !wave.riseOn { wave.active = false }
    }

    /// Lake: a slap on the water (noise burst) and the hull's "óc" (150 Hz ring), at the current control tick.
    private func slap(pan: Float, breakAmp: Float, s: inout State) {
        var rng = s.waveRng
        defer { s.waveRng = rng }
        let gains = Panner.gains(pan: pan)
        addNoiseBurst(time: s.now, offset: 0, seed: rng.next(), peak: 0.5 * breakAmp * variant.mix.slap * layer(32),
                      attackMs: 2, t60: 0.080,
                      hz: rng.range(300, 1200), q: 1.5, pan: gains)
        // Hull: 150 Hz band-pass Q 3 rung by a short pulse (attack 0.1 ms, T60 1 ms), kept for 0.25 s.
        let env = WavesEngine.envelope(attackMs: 0.1, t60: 0.001, peak: 0.4 * breakAmp * variant.mix.slap * layer(32),
                                       fs: fs)
        let bp = WavesEngine.bandpass(150, 3, fs)
        let area = max(1, 0.0001 * fs) / 2 + 1 / (1 - env.factor)
        var t = BurstTrigger()
        t.pulseGain = bp.b0 / (2 * bp.alpha) / area
        t.step = env.step
        t.decay = env.decay
        t.factor = env.factor
        t.a1 = bp.a1
        t.a2 = bp.a2
        t.gl = gains.left
        t.gr = gains.right
        hits.add(t, time: s.now, life: Int(0.25 * fs))
    }

    /// Lake bubble: f(t) = f0 · (1 + 0.5 · t/τ), ExpDecay(1 ms, τ); the voice ends at 1.2 τ, before the 2 τ limit.
    private func bubble(pan: Float, s: inout State) {
        var rng = s.waveRng
        defer { s.waveRng = rng }
        let f0 = rng.range(500, 1500)
        let tau = rng.range(0.010, 0.040)
        let x = rng.range(0.3, 1)
        let gains = Panner.gains(pan: min(max(pan + rng.range(-0.2, 0.2), -1), 1))
        let env = WavesEngine.envelope(attackMs: 1, t60: tau, peak: 0.25 * x * x * variant.mix.bubbles * layer(64), fs: fs)
        let w0 = 2 * Double.pi * Double(f0) / sampleRate
        let dw = 2 * Double.pi * Double(0.5 * f0 / tau) / (sampleRate * sampleRate)
        var t = ToneTrigger()
        t.rr = Float(cos(w0))
        t.ri = Float(sin(w0))
        t.dr = Float(cos(dw))
        t.di = Float(sin(dw))
        t.step = env.step
        t.decay = env.decay
        t.factor = env.factor
        t.gl = gains.left
        t.gr = gains.right
        bubbles.add(t, time: s.now, life: env.life)
    }

    // MARK: Segment

    private func renderSegment(_ s: inout State, _ left: UnsafeMutablePointer<Float>,
                               _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        // 1. Gravel clicks at their exact sample.
        while s.gravelDue < n {
            let at = s.gravelDue
            triggerGravel(&s, at: at)
            let interval = s.gravelClock.nextIntervalSamples()
            s.gravelDue = interval == Int.max ? Int.max : at + interval
        }
        if s.gravelDue != Int.max { s.gravelDue -= n }

        // 2. Waves into the stereo mix buffer.
        mix.update(repeating: SIMD2<Float>(), count: n)
        for w in 0..<WavesEngine.waveCapacity where waves[w].active {
            renderWave(waves + w, n)
        }

        // 3. Voices into the SIMD buses.
        hits.render(busL, busR, n)
        if variant == .lake { bubbles.render(busL, busR, n) }

        // 4. Bed + waves + voices → distance low-pass → gain → soft ceiling.
        let gain = kGain
        let bedMute = layer(1)
        for k in 0..<n {
            let bed = s.floorLP.process(s.floor.next()) * (s.floorGain.next() * bedMute)
            let y = s.distanceLP.process(bed + mix[k] + busSum(k)) * (gain * s.trim.next())
            left[k] = SoftClip.ceiling(y[0])
            right[k] = SoftClip.ceiling(y[1])
        }
    }

    private func renderWave(_ pointer: UnsafeMutablePointer<Wave>, _ n: Int) {
        var wave = pointer.pointee
        if wave.riseOn {
            for k in 0..<n {
                let x = 0.6 * wave.riseBrown.next() + 0.4 * wave.risePink.next()
                mix[k] += wave.riseLP.process(x).lp * wave.riseGain.next()
            }
        }
        if wave.breakOn {
            for k in 0..<n {
                mix[k] += wave.breakLP.lowpass(wave.breakNoise.next()) * wave.breakGain.next()
            }
        }
        if wave.washOn {
            for k in 0..<n {
                mix[k] += wave.washLP.process(wave.washHP.process(wave.washNoise.next())) * wave.washGain.next()
            }
        }
        wave.age += n
        pointer.pointee = wave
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

    /// RBJ band-pass (0 dB peak) as (b0, a1, a2) with b1 = 0 and b2 = −b0, plus α for ring normalisation.
    @inline(__always)
    private static func bandpass(_ hz: Float, _ q: Float, _ fs: Float) -> (b0: Float, a1: Float, a2: Float, alpha: Float) {
        let f = min(max(hz, 10), 0.49 * fs)
        let w = 2 * Float.pi * f / fs
        let alpha = sinf(w) / (2 * max(q, 1e-3))
        let inv = 1 / (1 + alpha)
        return (alpha * inv, -2 * cosf(w) * inv, (1 - alpha) * inv, alpha)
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

    private func addNoiseBurst(time: Int, offset: Int, seed: UInt64, peak: Float, attackMs: Float, t60: Float,
                               hz: Float, q: Float, pan: (left: Float, right: Float)) {
        let env = WavesEngine.envelope(attackMs: attackMs, t60: t60, peak: peak, fs: fs)
        let bp = WavesEngine.bandpass(hz, q, fs)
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
        hits.add(t, time: time, life: env.life)
    }

    /// Gravel click in the backwash: white × ExpDecay(0.1 ms, 1 ms) → band-pass 2–6 kHz Q 1.5.
    private func triggerGravel(_ s: inout State, at offset: Int) {
        var rng = s.gravelRng
        defer { s.gravelRng = rng }
        let centre = rng.range(2000, 6000)
        let amplitude = rng.range(0.05, 0.2) * variant.mix.gravel * layer(16)
        let spread = rng.range(-0.3, 0.3)
        let seedValue = rng.next()
        let gains = Panner.gains(pan: min(max(s.gravelPan + spread, -1), 1))
        addNoiseBurst(time: s.now + offset, offset: offset, seed: seedValue, peak: amplitude, attackMs: 0.1,
                      t60: 0.001, hz: centre, q: 1.5, pan: gains)
    }
}
