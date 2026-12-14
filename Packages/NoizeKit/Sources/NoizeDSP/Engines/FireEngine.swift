import Foundation

/// Engine "fire". Owner: noize-sound-nature. Spec: docs/04a-AM-THIEN-NHIEN.md §9.
/// Variants: campfire, fireplace. A flickering brown-noise roar, resin hiss, Poisson clusters of
/// band-passed crackles (heavy-tailed sizes), occasional loud pops and faint sizzle;
/// fireplace is warmer, narrower and goes through a small room reverb.
public final class FireEngine: SoundGenerator {
    private enum Variant {
        case campfire, fireplace

        init(name: String) {
            self = name == "fireplace" ? .fireplace : .campfire
        }

        /// Output gain to −20 dBFS RMS at the catalog params (measured by NatureEngineTests).
        var gain: Float {
            switch self {
            case .campfire: return 3.389
            case .fireplace: return 2.772
            }
        }
    }

    /// Noise burst: white × envelope → band-pass → pan (crackles, sizzle).
    private struct Click {
        var noise = WhiteNoise(seed: 0)
        var env = ExpDecay()
        var bp = Biquad()
        var gl: Float = 0
        var gr: Float = 0
        var level: Float = 0
        var active = false
    }

    /// Low sine thump of a loud pop.
    private struct Pop {
        var osc = SineOsc(sampleRate: 48_000)
        var env = ExpDecay()
        var gl: Float = 0
        var gr: Float = 0
        var active = false
    }

    /// Secondary crackle of a cluster, waiting for its time.
    private struct Pending {
        var due = 0
        var amplitude: Float = 0
        var pan: Float = 0
        var used = false
    }

    private struct Ramp {
        var value: Float
        var step: Float = 0
        init(_ value: Float) { self.value = value }
        mutating func aim(_ target: Float) { step = (target - value) * (1 / Float(FireEngine.controlPeriod)) }
        @inline(__always) mutating func next() -> Float {
            value += step
            return value
        }
    }

    private struct State {
        var crackleSmoother: Smoother
        var roarSmoother: Smoother
        var crackle: Float
        var roar: Float
        var appliedRoar: Float = -1
        var controlPhase = 0
        var now = 0                       // absolute sample index of the segment start

        var flicker: RandomWalk
        var hissWalk: RandomWalk
        var bodyL: BrownNoise
        var bodyR: BrownNoise
        var bodyHPL = Biquad()
        var bodyHPR = Biquad()
        var bodyLPL = Biquad()
        var bodyLPR = Biquad()
        var bodyGain = Ramp(0)
        var hissL: WhiteNoise
        var hissR: WhiteNoise
        var hissBPL = Biquad()
        var hissBPR = Biquad()
        var hissGain = Ramp(0)

        var clusterClock: PoissonClock
        var popClock: PoissonClock
        var sizzleClock: PoissonClock
        var rng: Rng
        var eventCount = 0

        init(seed: UInt64, sampleRate: Double, variant: Variant, crackle: Float, roar: Float) {
            let controlRate = sampleRate / Double(FireEngine.controlPeriod)
            self.crackle = crackle
            self.roar = roar
            crackleSmoother = Smoother(timeMs: 300, sampleRate: controlRate, initial: crackle)
            roarSmoother = Smoother(timeMs: 1000, sampleRate: controlRate, initial: roar)
            var seeder = Rng(seed: seed)
            flicker = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 0.5, maxPeriodS: 3)
            hissWalk = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 0.05, maxPeriodS: 0.2)
            bodyL = BrownNoise(seed: seeder.next(), sampleRate: sampleRate)
            bodyR = BrownNoise(seed: seeder.next(), sampleRate: sampleRate)
            hissL = WhiteNoise(seed: seeder.next())
            hissR = WhiteNoise(seed: seeder.next())
            clusterClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            popClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            sizzleClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            rng = Rng(seed: seeder.next())
            var hissRng = Rng(seed: seeder.next())
            let hissCentre = hissRng.range(3000, 6000)
            bodyHPL.setHighpass(40, q: 0.707, sampleRate: sampleRate)
            bodyHPR.setHighpass(40, q: 0.707, sampleRate: sampleRate)
            hissBPL.setBandpass(hissCentre, q: 0.8, sampleRate: sampleRate)
            hissBPR.setBandpass(hissCentre, q: 0.8, sampleRate: sampleRate)
            bodyGain = Ramp(FireEngine.bodyLevel(variant: variant, roar: roar, flicker: 0.5))
            hissGain = Ramp(FireEngine.hissLevel * 0.125)
        }
    }

    // MARK: Constants

    private static let controlPeriod = 32
    private static let unitNoise: Float = 1 / 0.173_205_08
    private static let clickCapacity = 24
    private static let popCapacity = 4
    private static let sizzleCapacity = 16
    private static let pendingCapacity = 16
    private static let eventCapacity = 4 * 32 + 16
    /// Hiss level. The spec's 0.06 leaves the hiss ~30 dB under the roar and the spectral centroid near 150 Hz;
    /// 0.55 puts the hiss ~11 dB under the roar, which gives the 300–1500 Hz centroid of docs/04a §9.8.
    private static let hissLevel: Float = 0.55
    /// Crackle level relative to the spec amplitudes: loud crackles peak near 0.45 so the crest stays under 18 dB.
    private static let clickScale: Float = 1.14
    /// Loud pop (sine and its click) level relative to the spec amplitudes: peaks near 0.5.
    private static let popScale: Float = 0.31
    /// Sizzle level relative to the spec amplitudes (at the spec level it sits 40 dB under the roar).
    private static let sizzleScale: Float = 4

    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Variant
    private let kGain: Float
    /// [0] crackle, [1] roar.
    private let targets: UnsafeMutablePointer<Float>
    private let clicks: UnsafeMutablePointer<Click>
    private let pops: UnsafeMutablePointer<Pop>
    private let sizzles: UnsafeMutablePointer<Click>
    private let pending: UnsafeMutablePointer<Pending>
    /// Sorted per-segment events: offset << 16 | kind << 8 | index.
    private let events: UnsafeMutablePointer<Int>
    private let reverb: FDNReverb?
    private var state: State

    internal var debugEventCount: Int { state.eventCount }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        seed = config.seed
        variant = Variant(name: config.variant)
        kGain = variant.gain
        targets = .allocate(capacity: 2)
        targets[0] = min(max(config.value("crackle", 0.6), 0), 1)
        targets[1] = min(max(config.value("roar", 0.5), 0), 1)
        clicks = .allocate(capacity: FireEngine.clickCapacity)
        clicks.initialize(repeating: Click(), count: FireEngine.clickCapacity)
        pops = .allocate(capacity: FireEngine.popCapacity)
        pops.initialize(repeating: Pop(), count: FireEngine.popCapacity)
        sizzles = .allocate(capacity: FireEngine.sizzleCapacity)
        sizzles.initialize(repeating: Click(), count: FireEngine.sizzleCapacity)
        pending = .allocate(capacity: FireEngine.pendingCapacity)
        pending.initialize(repeating: Pending(), count: FireEngine.pendingCapacity)
        events = .allocate(capacity: FireEngine.eventCapacity)
        events.initialize(repeating: 0, count: FireEngine.eventCapacity)
        if variant == .fireplace {
            let room = FDNReverb(sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 99))
            room.set(size: 0.25, decayS: 0.4, damping: 0.5, mix: 0.12)
            reverb = room
        } else {
            reverb = nil
        }
        state = State(seed: config.seed, sampleRate: config.sampleRate, variant: variant,
                      crackle: targets[0], roar: targets[1])
    }

    deinit {
        targets.deallocate()
        clicks.deinitialize(count: FireEngine.clickCapacity)
        clicks.deallocate()
        pops.deinitialize(count: FireEngine.popCapacity)
        pops.deallocate()
        sizzles.deinitialize(count: FireEngine.sizzleCapacity)
        sizzles.deallocate()
        pending.deinitialize(count: FireEngine.pendingCapacity)
        pending.deallocate()
        events.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "crackle": targets[0] = min(max(value, 0), 1)
        case "roar": targets[1] = min(max(value, 0), 1)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var s = state
        defer { state = s }
        var offset = 0
        while offset < frameCount {
            if s.controlPhase == 0 { updateControl(&s) }
            let n = min(frameCount - offset, FireEngine.controlPeriod - s.controlPhase)
            renderSegment(&s, left + offset, right + offset, n)
            s.controlPhase = (s.controlPhase + n) & (FireEngine.controlPeriod - 1)
            s.now += n
            offset += n
        }
    }

    public func reset() {
        for i in 0..<FireEngine.clickCapacity { clicks[i] = Click() }
        for i in 0..<FireEngine.popCapacity { pops[i] = Pop() }
        for i in 0..<FireEngine.sizzleCapacity { sizzles[i] = Click() }
        for i in 0..<FireEngine.pendingCapacity { pending[i] = Pending() }
        if let room = reverb {
            room.reset()
            room.set(size: 0.25, decayS: 0.4, damping: 0.5, mix: 0.12)
        }
        state = State(seed: seed, sampleRate: sampleRate, variant: variant, crackle: targets[0], roar: targets[1])
    }

    /// Current smoothed value of a parameter (tests only).
    /// Bit mask of layers rendered (tests and tuning): 1 roar, 2 hiss, 4 crackle clicks, 8 loud pops (sine and
    /// click), 16 sizzle. Muted voices still take their slots, so the other layers render exactly as in the mix.
    internal var debugLayers = 31

    @inline(__always)
    private func layer(_ bit: Int) -> Float { debugLayers & bit != 0 ? 1 : 0 }

    internal func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "crackle": return state.crackle
        case "roar": return state.roar
        default: return 0
        }
    }

    // MARK: Control

    private static func bodyLevel(variant: Variant, roar: Float, flicker: Float) -> Float {
        let level = (0.2 + 0.6 * roar) * (variant == .fireplace ? 1.2 : 1)
        return level * powf(10, (flicker - 0.5) * 8 / 20)    // ±4 dB flicker
    }

    private func updateControl(_ s: inout State) {
        let fs = sampleRate
        s.crackle = s.crackleSmoother.next(targets[0])
        s.roar = s.roarSmoother.next(targets[1])
        if abs(s.roar - s.appliedRoar) > 1e-5 {
            s.appliedRoar = s.roar
            let fc = 300 + 300 * s.roar + (variant == .fireplace ? 100 : 0)
            s.bodyLPL.setLowpass(fc, q: 0.707, sampleRate: fs)
            s.bodyLPR.setLowpass(fc, q: 0.707, sampleRate: fs)
        }
        s.bodyGain.aim(FireEngine.bodyLevel(variant: variant, roar: s.roar, flicker: s.flicker.next()))
        let h = s.hissWalk.next()
        s.hissGain.aim(FireEngine.hissLevel * h * h * h)
        let c = s.crackle
        s.clusterClock.setRate((0.5 + 14 * c * c) * (variant == .fireplace ? 0.6 : 1))
        s.popClock.setRate(0.05 + 0.25 * c)
        s.sizzleClock.setRate(30 + 90 * c)
    }

    // MARK: Segment

    private enum Kind {
        static let cluster = 0
        static let secondary = 1
        static let pop = 2
        static let sizzle = 3
    }

    private func renderSegment(_ s: inout State, _ left: UnsafeMutablePointer<Float>,
                               _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        // 1. Collect events (each clock draws exactly one number per sample) and sort them by time.
        var count = 0
        for k in 0..<n {
            if s.clusterClock.tick() { events[count] = k << 16 | Kind.cluster << 8; count += 1 }
            if s.popClock.tick() { events[count] = k << 16 | Kind.pop << 8; count += 1 }
            if s.sizzleClock.tick() { events[count] = k << 16 | Kind.sizzle << 8; count += 1 }
        }
        for p in 0..<FireEngine.pendingCapacity where pending[p].used {
            let at = pending[p].due - s.now
            if at >= 0 && at < n && count < FireEngine.eventCapacity {
                events[count] = at << 16 | Kind.secondary << 8 | p
                count += 1
            }
        }
        if count > 1 {
            for i in 1..<count {
                let key = events[i]
                var j = i - 1
                while j >= 0 && events[j] > key {
                    events[j + 1] = events[j]
                    j -= 1
                }
                events[j + 1] = key
            }
        }

        // 2. Roar and hiss overwrite the output.
        let bodyMute = layer(1), hissMute = layer(2)
        for k in 0..<n {
            let bg = s.bodyGain.next() * bodyMute
            let hg = s.hissGain.next() * hissMute
            left[k] = s.bodyLPL.process(s.bodyHPL.process(s.bodyL.next())) * bg + s.hissBPL.process(s.hissL.next()) * hg
            right[k] = s.bodyLPR.process(s.bodyHPR.process(s.bodyR.next())) * bg + s.hissBPR.process(s.hissR.next()) * hg
        }

        // 3. Voices, interleaved with events at their exact sample.
        var position = 0
        for e in 0..<count {
            let key = events[e]
            let at = key >> 16
            renderVoices(left, right, from: position, to: at)
            position = at
            switch (key >> 8) & 0xFF {
            case Kind.cluster: triggerCluster(&s, at: at)
            case Kind.secondary:
                let p = key & 0xFF
                startClick(amplitude: pending[p].amplitude * layer(4), pan: pending[p].pan, rng: &s.rng)
                pending[p].used = false
            case Kind.pop: triggerPop(&s)
            default: triggerSizzle(&s)
            }
        }
        renderVoices(left, right, from: position, to: n)

        // 4. Room (fireplace), gain, ceiling.
        let gain = kGain
        if let room = reverb {
            for k in 0..<n {
                let out = room.process(left[k], right[k])
                left[k] = SoftClip.ceiling(out.0 * gain)
                right[k] = SoftClip.ceiling(out.1 * gain)
            }
        } else {
            for k in 0..<n {
                left[k] = SoftClip.ceiling(left[k] * gain)
                right[k] = SoftClip.ceiling(right[k] * gain)
            }
        }
    }

    @inline(__always)
    private func renderVoices(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, from: Int, to: Int) {
        guard to > from else { return }
        FireEngine.renderClicks(clicks, FireEngine.clickCapacity, left, right, from: from, to: to)
        FireEngine.renderClicks(sizzles, FireEngine.sizzleCapacity, left, right, from: from, to: to)
        for v in 0..<FireEngine.popCapacity where pops[v].active {
            var p = pops[v]
            for k in from..<to {
                let y = p.osc.next() * p.env.next()
                left[k] += y * p.gl
                right[k] += y * p.gr
                if !p.env.isActive {
                    p.active = false
                    break
                }
            }
            pops[v] = p
        }
    }

    private static func renderClicks(_ pool: UnsafeMutablePointer<Click>, _ capacity: Int,
                                     _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>,
                                     from: Int, to: Int) {
        // A voice ends at the sample its envelope does, not at the end of the call, so the output does not depend
        // on how the host splits blocks.
        for v in 0..<capacity where pool[v].active {
            var c = pool[v]
            var e: Float = 0
            for k in from..<to {
                e = c.env.next()
                let y = c.bp.process(c.noise.next() * e)
                left[k] += y * c.gl
                right[k] += y * c.gr
                if !c.env.isActive {
                    c.active = false
                    break
                }
            }
            c.level = e
            pool[v] = c
        }
    }

    // MARK: Triggers

    @inline(__always)
    private static func freeSlot(_ pool: UnsafeMutablePointer<Click>, _ capacity: Int) -> Int {
        var quietest = 0
        var lowest = Float.greatestFiniteMagnitude
        for v in 0..<capacity {
            if !pool[v].active { return v }
            if pool[v].level < lowest {
                lowest = pool[v].level
                quietest = v
            }
        }
        return quietest
    }

    private func triggerCluster(_ s: inout State, at offset: Int) {
        s.eventCount += 1
        var rng = s.rng
        defer { s.rng = rng }
        // Heavy-tailed size: mostly small, rarely loud.
        let a = 0.5 * min(1, 0.1 * powf(max(rng.uniform(), 1e-6), -0.6))
        let width: Float = variant == .fireplace ? 0.4 : 0.8
        let pan = rng.range(-width, width)
        startClick(amplitude: a * layer(4), pan: pan, rng: &rng)
        let extra = min(4, Int(rng.exponential(mean: 1.2)))
        var delay = 0.0
        for _ in 0..<extra {
            delay += Double(rng.range(0.005, 0.060))
            let p = rng.range(-0.1, 0.1)
            for q in 0..<FireEngine.pendingCapacity where !pending[q].used {
                pending[q] = Pending(due: s.now + offset + Int(delay * sampleRate), amplitude: 0.6 * a,
                                     pan: min(max(pan + p, -1), 1), used: true)
                break
            }
        }
    }

    private func startClick(amplitude: Float, pan: Float, rng: inout Rng) {
        let fs = sampleRate
        let decayMs = rng.range(0.3, 1.5)
        let centre = variant == .fireplace ? rng.range(1000, 4000) : rng.range(1500, 6000)
        let q = rng.range(0.8, 2)
        let seedValue = rng.next()
        let gains = Panner.gains(pan: pan)
        let v = FireEngine.freeSlot(clicks, FireEngine.clickCapacity)
        var c = Click()
        c.noise = WhiteNoise(seed: seedValue)
        c.env.trigger(attackMs: 0.05, decayS: decayMs / 1000,
                      peak: amplitude * FireEngine.clickScale * FireEngine.unitNoise, sampleRate: fs)
        c.bp.setBandpass(centre, q: q, sampleRate: fs)
        c.gl = gains.left
        c.gr = gains.right
        c.level = 1
        c.active = true
        clicks[v] = c
    }

    private func triggerPop(_ s: inout State) {
        var rng = s.rng
        defer { s.rng = rng }
        let f = rng.range(200, 600)
        let width: Float = variant == .fireplace ? 0.4 : 0.8
        let pan = rng.range(-width, width)
        let gains = Panner.gains(pan: pan)
        var slot = 0
        for v in 0..<FireEngine.popCapacity where !pops[v].active {
            slot = v
            break
        }
        var p = Pop()
        p.osc = SineOsc(sampleRate: sampleRate)
        p.osc.setFrequency(f)
        p.env.trigger(attackMs: 1, decayS: 0.020, peak: 0.4 * FireEngine.popScale * layer(8), sampleRate: sampleRate)
        p.gl = gains.left
        p.gr = gains.right
        p.active = true
        pops[slot] = p
        startClick(amplitude: 0.9 * FireEngine.popScale / FireEngine.clickScale * layer(8), pan: pan, rng: &rng)
    }

    private func triggerSizzle(_ s: inout State) {
        var rng = s.rng
        defer { s.rng = rng }
        let fs = sampleRate
        let amplitude = rng.range(0.01, 0.03) * FireEngine.sizzleScale * layer(16)
        let centre = rng.range(4000, 8000)
        let gains = Panner.gains(pan: rng.range(-0.6, 0.6))
        let seedValue = rng.next()
        let v = FireEngine.freeSlot(sizzles, FireEngine.sizzleCapacity)
        var c = Click()
        c.noise = WhiteNoise(seed: seedValue)
        c.env.trigger(attackMs: 0.05, decayS: 0.0002, peak: amplitude * FireEngine.unitNoise, sampleRate: fs)
        c.bp.setBandpass(centre, q: 1.5, sampleRate: fs)
        c.gl = gains.left
        c.gr = gains.right
        c.level = 1
        c.active = true
        sizzles[v] = c
    }
}
