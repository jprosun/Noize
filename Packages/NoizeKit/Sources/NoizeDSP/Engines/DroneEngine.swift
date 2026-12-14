import Foundation

/// Engine "drone": long sustained beds. Owner: noize-sound-tonal. Spec: docs/04c, section 3.
///
/// Variants: om (harmonic stack through a moving "m"↔"o" vowel), warm (soft-clipped detuned chord), space (warm chord
/// plus sparkles through a big reverb), deep (a very low note and its sub-octave).
/// All slow movement comes from random walks, never from periodic LFOs. Parameters are smoothed at control rate
/// (every 32 samples); `rootHz` glides on a log-frequency axis without ever resetting oscillator phase.
///
/// Oscillators are phase rotors (a cos, sin pair rotated by a fixed angle per sample): cheaper than a sine per voice,
/// phase-continuous when the frequency changes, renormalised at every control step. They are plain scalar structs in a
/// preallocated array (a SIMD4 version measured 2× slower).
public final class DroneEngine: SoundGenerator {
    private enum Mode { case om, warm, space, deep }

    private enum Slot {
        static let rootHz = 0
        static let movement = 1
        static let rootLog2 = 2
    }

    /// One phase rotor.
    private struct Rotor {
        var c: Float = 1
        var s: Float = 0
        var cr: Float = 1
        var sr: Float = 0

        @inline(__always)
        mutating func advance() {
            let nc = c * cr - s * sr
            s = c * sr + s * cr
            c = nc
        }

        mutating func renormalize() {
            let k = 1.5 - 0.5 * (c * c + s * s)
            c *= k
            s *= k
        }
    }

    /// Smooth random curve in 0…1 whose speed can change while it runs: segment lengths are drawn in "units"
    /// (cycles or seconds) and the caller advances by any number of units per call.
    private struct Walk {
        private var rng: Rng
        private let minLength: Double
        private let maxLength: Double
        private let seed: UInt64
        private var v0: Float = 0.5
        private var v1: Float = 0.5
        private var position: Double = 0
        private var length: Double = 0

        init(seed: UInt64, minLength: Double, maxLength: Double) {
            self.seed = seed
            rng = Rng(seed: seed)
            self.minLength = minLength
            self.maxLength = maxLength
        }

        mutating func next(advance: Double) -> Float {
            if position >= length {
                v0 = v1
                v1 = rng.uniform()
                length = max(1e-6, minLength + (maxLength - minLength) * Double(rng.uniform()))
                position = 0
            }
            let shape = 0.5 - 0.5 * cosf(Float.pi * Float(position / length))
            position += advance
            return v0 + (v1 - v0) * shape
        }

        mutating func reset() {
            self = Walk(seed: seed, minLength: minLength, maxLength: maxLength)
        }
    }

    /// x(27 + x²)/(27 + 9x²) on |x| ≤ 3, ±1 beyond: the soft clipper of 04-DSP (`SoftClip.process`).
    @inline(__always)
    private static func clip(_ x: Float) -> Float {
        let d = min(max(x, -3), 3)
        return d * (27 + d * d) / (27 + 9 * d * d)
    }

    private static let controlInterval = 32
    private static let rotorCount = 12
    private static let chordVoices = 8

    private let mode: Mode
    private let sampleRate: Double
    private let kGain: Float
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>
    private let rootStep: Float            // one-pole coefficient per control interval, rootHz
    private let movementStep: Float        // same for movement

    private var rootLog2: Float
    private var movement: Float
    private var controlPhase = 0
    private var controlTicks = 0

    // Rotors: om → 0…7 harmonics 1–8, 8 sub-octave; warm/space → 0…3 voices at −4 cent (one per note),
    // 4…7 voices at +4 cent, 8…10 sparkles (space); deep → 0…3.
    private let rotors: UnsafeMutablePointer<Rotor>
    private let applied: UnsafeMutablePointer<Double>      // frequency each rotor is tuned to
    private let ratio: UnsafeMutablePointer<Double>        // frequency ratio of each rotor (before detune)
    private let amp: UnsafeMutablePointer<Float>
    private let baseAmp: UnsafeMutablePointer<Float>       // warm: note balance before the movement-dependent voicing
    private let drive: UnsafeMutablePointer<Float>
    private let cents: UnsafeMutablePointer<Double>        // detune of each chord voice, drifting slowly
    private let driftWalks: UnsafeMutablePointer<Walk>
    private var voiceCount = 0                             // rotors in use for the main stack
    private var noteCount = 4                              // chord notes per detuned group
    private let panA: (left: Float, right: Float)
    private let panB: (left: Float, right: Float)

    // Mode-specific state.
    private var walk: Walk
    private var sparkleWalk0: Walk
    private var sparkleWalk1: Walk
    private var sparkleWalk2: Walk
    private var mouth = Biquad()
    private var formant1 = Biquad()
    private var formant2 = Biquad()
    private var lowpass = Biquad()
    private var svfL = SVF()
    private var svfR = SVF()
    private var breath: PinkNoise
    private var breathFilter = Biquad()
    private var breathLevel: Float = 0
    private var deepAmplitude: Float = 1
    private var delayPhase = 0.0
    private var delaySamples: Float = 0
    private let delay: DelayLine
    private let reverb: FDNReverb?

    /// Number of control updates since init or `reset()` (drones have no discrete events).
    internal var debugEventCount: Int { controlTicks }

    public init(config: GeneratorConfig) {
        switch config.variant {
        case "warm": mode = .warm
        case "space": mode = .space
        case "deep": mode = .deep
        default: mode = .om
        }
        sampleRate = max(config.sampleRate, 1)
        switch mode {
        case .om: kGain = 0.089
        case .warm: kGain = 0.102
        case .space: kGain = 0.0355
        case .deep: kGain = 0.126
        }
        seed = config.seed
        let fs = sampleRate
        let interval = Double(DroneEngine.controlInterval)
        rootStep = Float(exp(-interval / (0.150 * fs)))
        movementStep = Float(exp(-interval / (1.0 * fs)))

        targets = .allocate(capacity: 3)
        let root = min(max(config.value("rootHz", 110), 40), 400)
        let move = min(max(config.value("movement", 0.4), 0), 1)
        targets[Slot.rootHz] = root
        targets[Slot.movement] = move
        targets[Slot.rootLog2] = log2f(root)
        rootLog2 = log2f(root)
        movement = move

        let count = DroneEngine.rotorCount
        rotors = .allocate(capacity: count)
        rotors.initialize(repeating: Rotor(), count: count)
        applied = .allocate(capacity: count)
        applied.initialize(repeating: -1, count: count)
        ratio = .allocate(capacity: count)
        ratio.initialize(repeating: 1, count: count)
        amp = .allocate(capacity: count)
        amp.initialize(repeating: 0, count: count)
        baseAmp = .allocate(capacity: count)
        baseAmp.initialize(repeating: 0, count: count)
        drive = .allocate(capacity: count)
        drive.initialize(repeating: 1, count: count)
        cents = .allocate(capacity: DroneEngine.chordVoices)
        cents.initialize(repeating: 0, count: DroneEngine.chordVoices)
        panA = (Panner.gains(pan: -0.3).left, Panner.gains(pan: -0.3).right)
        panB = (Panner.gains(pan: 0.3).left, Panner.gains(pan: 0.3).right)

        switch mode {
        case .om:
            voiceCount = 9
            for n in 1...8 {
                ratio[n - 1] = Double(n)
                amp[n - 1] = 1 / Float(n)
            }
            ratio[8] = 0.5                                // sub-octave
            amp[8] = 0.35
        case .warm, .space:
            let notes: [Double] = mode == .warm ? [1, 1.5, 2, 2.5] : [1, 1.5, 2]
            let noteAmps: [Float] = mode == .warm ? [1, 0.7, 0.6, 0.4] : [1, 0.7, 0.6]
            noteCount = notes.count
            voiceCount = 2 * noteCount
            for n in 0..<noteCount {
                ratio[n] = notes[n]
                ratio[4 + n] = notes[n]
                amp[n] = noteAmps[n]
                amp[4 + n] = noteAmps[n] * 0.3             // unequal voices keep the beating shallow
            }
            for k in 0..<count { baseAmp[k] = amp[k] }
            if mode == .space {
                for k in 0..<3 { ratio[8 + k] = Double(4 + 2 * k) }
            }
        case .deep:
            voiceCount = 4
            let ratios: [Double] = [1, 0.5, 2, 3]
            let amps: [Float] = [1, 0.5, 0.12, 0.05]
            for k in 0..<4 {
                ratio[k] = ratios[k]
                amp[k] = amps[k]
            }
        }
        DroneEngine.randomizePhases(rotors, seed: Rng.derive(config.seed, 6))

        driftWalks = .allocate(capacity: DroneEngine.chordVoices)
        for k in 0..<DroneEngine.chordVoices {
            (driftWalks + k).initialize(to: Walk(seed: Rng.derive(config.seed, 10 + UInt64(k)), minLength: 12, maxLength: 30))
        }
        switch mode {
        case .om:
            walk = Walk(seed: Rng.derive(config.seed, 0), minLength: 0.6, maxLength: 1.4)
        case .deep:
            walk = Walk(seed: Rng.derive(config.seed, 0), minLength: 8, maxLength: 20)
        default:
            walk = Walk(seed: Rng.derive(config.seed, 0), minLength: 6, maxLength: 20)
        }
        sparkleWalk0 = Walk(seed: Rng.derive(config.seed, 1), minLength: 6, maxLength: 18)
        sparkleWalk1 = Walk(seed: Rng.derive(config.seed, 2), minLength: 6, maxLength: 18)
        sparkleWalk2 = Walk(seed: Rng.derive(config.seed, 3), minLength: 6, maxLength: 18)
        breath = PinkNoise(seed: Rng.derive(config.seed, 4))
        delay = DelayLine(maxSamples: Int(0.02 * fs) + 4)
        if mode == .space {
            let r = FDNReverb(sampleRate: fs, seed: Rng.derive(config.seed, 5))
            r.set(size: 0.95, decayS: 8, damping: 0.3, mix: 0.55)
            reverb = r
        } else {
            reverb = nil
        }
        breathFilter.setBandpass(500, q: 0.7, sampleRate: fs)
        lowpass.setLowpass(300, q: 0.7071, sampleRate: fs)
        resetDetune()
        controlUpdate()
        controlTicks = 0
    }

    deinit {
        targets.deallocate()
        rotors.deallocate()
        applied.deallocate()
        ratio.deallocate()
        amp.deallocate()
        baseAmp.deallocate()
        drive.deallocate()
        cents.deallocate()
        driftWalks.deinitialize(count: DroneEngine.chordVoices)
        driftWalks.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "rootHz":
            let v = min(max(value, 40), 400)
            targets[Slot.rootHz] = v
            targets[Slot.rootLog2] = log2f(v)
        case "movement":
            targets[Slot.movement] = min(max(value, 0), 1)
        default:
            break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var done = 0
        while done < frameCount {
            if controlPhase == 0 { advanceControl() }
            let n = min(frameCount - done, DroneEngine.controlInterval - controlPhase)
            switch mode {
            case .om: renderOm(left + done, right + done, n)
            case .warm, .space: renderChord(left + done, right + done, n)
            case .deep: renderDeep(left + done, right + done, n)
            }
            controlPhase = (controlPhase + n) & (DroneEngine.controlInterval - 1)
            done += n
        }
    }

    public func reset() {
        rootLog2 = targets[Slot.rootLog2]
        movement = targets[Slot.movement]
        for k in 0..<DroneEngine.rotorCount {
            rotors[k] = Rotor()
            applied[k] = -1
        }
        DroneEngine.randomizePhases(rotors, seed: Rng.derive(seed, 6))
        for k in 0..<DroneEngine.rotorCount { amp[k] = baseAmp[k] }
        if mode == .om || mode == .deep { restoreStaticAmplitudes() }
        walk.reset()
        sparkleWalk0.reset()
        sparkleWalk1.reset()
        sparkleWalk2.reset()
        for k in 0..<DroneEngine.chordVoices { driftWalks[k].reset() }
        resetDetune()
        breath = PinkNoise(seed: Rng.derive(seed, 4))
        mouth.reset()
        formant1.reset()
        formant2.reset()
        lowpass.reset()
        breathFilter.reset()
        svfL.reset()
        svfR.reset()
        delay.reset()
        reverb?.reset()
        delayPhase = 0
        controlPhase = 0
        controlTicks = 0
        controlUpdate()
        controlTicks = 0
    }

    /// Smoothed parameter value (rootHz in Hz, movement 0…1).
    internal func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "rootHz": return exp2f(rootLog2)
        case "movement": return movement
        default: return 0
        }
    }

    /// Random starting phase of every rotor (deterministic per seed).
    private static func randomizePhases(_ rotors: UnsafeMutablePointer<Rotor>, seed: UInt64) {
        var rng = Rng(seed: seed)
        for k in 0..<rotorCount {
            let phase = 2 * Double.pi * Double(rng.uniform())
            rotors[k].c = Float(cos(phase))
            rotors[k].s = Float(sin(phase))
        }
    }

    /// om and deep use fixed amplitudes: the constants of the stack (harmonics 1/n and the sub, or the deep voicing).
    private func restoreStaticAmplitudes() {
        if mode == .om {
            for n in 1...8 { amp[n - 1] = 1 / Float(n) }
            amp[8] = 0.35
        } else {
            let amps: [Float] = [1, 0.5, 0.12, 0.05]
            for k in 0..<4 { amp[k] = amps[k] }
        }
    }

    /// Chord voices start detuned by exactly ±4 cents; the drift walks then move them by up to ±1.5 cents.
    private func resetDetune() {
        for k in 0..<DroneEngine.chordVoices { cents[k] = k < 4 ? -4 : 4 }
    }

    // MARK: - Control (every 32 samples)

    /// One control step of smoothing, then recomputation of frequencies and filter coefficients.
    private func advanceControl() {
        rootLog2 = targets[Slot.rootLog2] + rootStep * (rootLog2 - targets[Slot.rootLog2])
        movement = targets[Slot.movement] + movementStep * (movement - targets[Slot.movement])
        controlUpdate()
    }

    /// Tunes rotor `k` to `hz` (trigonometry only when the frequency really changed).
    @inline(__always)
    private func tune(_ k: Int, _ hz: Double) {
        guard abs(hz - applied[k]) > 1e-7 * max(hz, 1) else { return }
        applied[k] = hz
        let w = 2 * Double.pi * hz / sampleRate
        rotors[k].cr = Float(cos(w))
        rotors[k].sr = Float(sin(w))
    }

    private func controlUpdate() {
        controlTicks += 1
        let fs = sampleRate
        let root = Double(exp2f(rootLog2))
        let interval = Double(DroneEngine.controlInterval)
        let nyquistLimit = 0.45 * fs
        switch mode {
        case .om:
            for k in 0..<8 { tune(k, min(root * ratio[k], nyquistLimit)) }
            tune(8, root * 0.5)
            let cycle = Double(16 - 10 * movement)
            // The walk is stretched ×1.8 around its centre so the vowel really reaches both "m" and "o".
            let depth = 1.8 * (0.2 + 0.8 * movement)
            let m = clamp01(0.5 + depth * (walk.next(advance: interval / (cycle * fs)) - 0.5))
            // m = 0 is "m" (closed), m = 1 is "o" (open); all formant values interpolate linearly.
            formant1.setPeak(lerp(250, 450, m), q: lerp(3, 4, m), gainDb: lerp(10, 12, m), sampleRate: fs)
            formant2.setPeak(lerp(1_000, 800, m), q: lerp(2, 5, m), gainDb: lerp(-10, 8, m), sampleRate: fs)
            // A closed mouth ("m") is much darker than an open one ("o"): a gentle lowpass follows the vowel.
            mouth.setLowpass(400 * powf(3200 / 400, m), q: 0.7071, sampleRate: fs)
            breathLevel = 0.02 * (0.5 + 0.5 * m)
            delayPhase += interval * 0.1 / fs
            if delayPhase >= 1 { delayPhase -= 1 }
            delaySamples = Float((0.011 + 0.0005 * sin(2 * Double.pi * delayPhase)) * fs)
            for k in 0..<9 { rotors[k].renormalize() }
        case .warm, .space:
            // One voice's detune drifts per control step (round robin): beat rates never settle into a fixed pattern.
            let voice = controlTicks & (DroneEngine.chordVoices - 1)
            let w = Double(driftWalks[voice].next(advance: interval * Double(DroneEngine.chordVoices) / fs))
            cents[voice] = (voice < 4 ? -1 : 1) * (4 + 1.5 * (2 * w - 1))
            // More movement also means a faster wander (segments of 6–20 s at movement 0, 3–10 s at movement 1).
            let m = clamp01(0.5 + 1.8 * movement * (walk.next(advance: interval * Double(1 + movement) / fs) - 0.5))
            // "Bright ↔ dark": m opens the lowpass (spec) and also lets more harmonics through the soft clipper,
            // and the octave and the tenth swell with it, so the colour change is clearly audible (and measurable)
            // while movement 0 stays steady.
            let driveBase: Float = (mode == .warm ? 6.0 : 4.0) * (0.2 + 2.2 * m)
            let voicing = 0.3 + 1.4 * m
            for g in 0..<2 {
                for n in 0..<noteCount {
                    let k = 4 * g + n
                    let f = root * ratio[k] * exp2(cents[k] / 1200)
                    tune(k, f)
                    drive[k] = driveBase * min(1, 200 / Float(f))
                    if mode == .warm { amp[k] = baseAmp[k] * (n >= 2 ? voicing : 1) }
                }
            }
            let cutoff = min(Float(root) * (4 + 20 * m), Float(0.4 * fs))
            svfL.set(cutoffHz: cutoff, q: 0.7, sampleRate: fs)
            svfR.set(cutoffHz: cutoff, q: 0.7, sampleRate: fs)
            if mode == .space {
                let w0 = sparkleWalk0.next(advance: interval / fs)
                let w1 = sparkleWalk1.next(advance: interval / fs)
                let w2 = sparkleWalk2.next(advance: interval / fs)
                tune(8, min(root * 4, nyquistLimit))
                tune(9, min(root * 6, nyquistLimit))
                tune(10, min(root * 8, nyquistLimit))
                amp[8] = 0.15 * movement * w0 * w0
                amp[9] = 0.15 * movement * w1 * w1
                amp[10] = 0.15 * movement * w2 * w2
                for k in 8..<11 { rotors[k].renormalize() }
            }
            for g in 0..<2 {
                for n in 0..<noteCount { rotors[4 * g + n].renormalize() }
            }
        case .deep:
            for k in 0..<4 { tune(k, min(root * ratio[k], nyquistLimit)) }
            deepAmplitude = 1 + 0.05 * movement * (walk.next(advance: interval / fs) - 0.5)
            for k in 0..<4 { rotors[k].renormalize() }
        }
    }

    // MARK: - Rendering

    private func renderOm(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        var mouthFilter = mouth
        var f1 = formant1
        var f2 = formant2
        var noise = breath
        var bp = breathFilter
        let level = breathLevel
        let delaySamples = self.delaySamples
        let gain = kGain
        let rotors = self.rotors, amp = self.amp
        for i in 0..<n {
            var x: Float = 0
            for k in 0..<9 {
                rotors[k].advance()
                x += amp[k] * rotors[k].s
            }
            x = f2.process(f1.process(mouthFilter.process(x)))
            x += bp.process(noise.next()) * level
            delay.write(x)
            left[i] = SoftClip.ceiling(x * gain)
            right[i] = SoftClip.ceiling(delay.read(delaySamples: delaySamples) * gain)
        }
        mouth = mouthFilter
        formant1 = f1
        formant2 = f2
        breath = noise
        breathFilter = bp
    }

    private func renderChord(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        var lowL = svfL
        var lowR = svfR
        let gain = kGain
        let pA = panA
        let pB = panB
        let isSpace = mode == .space
        let notes = noteCount
        let rotors = self.rotors, amp = self.amp, drive = self.drive
        // The space reverb runs over the whole block afterwards (same per-sample arithmetic, state kept in locals).
        let tail = isSpace ? reverb : nil
        for i in 0..<n {
            // Each voice: SoftClip(drive · sin φ) + 0.3 · sin 2φ, with sin 2φ = 2 sin φ cos φ.
            var sumA: Float = 0
            var sumB: Float = 0
            for k in 0..<notes {
                rotors[k].advance()
                rotors[4 + k].advance()
                let sa = rotors[k].s, ca = rotors[k].c
                let sb = rotors[4 + k].s, cb = rotors[4 + k].c
                sumA += amp[k] * (DroneEngine.clip(drive[k] * sa) + 0.6 * sa * ca)
                sumB += amp[4 + k] * (DroneEngine.clip(drive[4 + k] * sb) + 0.6 * sb * cb)
            }
            var l = lowL.process(sumA * pA.left + sumB * pB.left).lp
            var r = lowR.process(sumA * pA.right + sumB * pB.right).lp
            if isSpace {
                var glitter: Float = 0
                for k in 8..<11 {
                    rotors[k].advance()
                    glitter += amp[k] * rotors[k].s
                }
                l += glitter
                r += glitter
            }
            if tail != nil {
                left[i] = l
                right[i] = r
            } else {
                left[i] = SoftClip.ceiling(l * gain)
                right[i] = SoftClip.ceiling(r * gain)
            }
        }
        if let tail {
            tail.process(left: left, right: right, frameCount: n)
            for i in 0..<n {
                left[i] = SoftClip.ceiling(left[i] * gain)
                right[i] = SoftClip.ceiling(right[i] * gain)
            }
        }
        svfL = lowL
        svfR = lowR
    }

    private func renderDeep(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        var filter = lowpass
        let gain = kGain
        let amplitude = deepAmplitude
        let rotors = self.rotors, amp = self.amp
        for i in 0..<n {
            var x: Float = 0
            for k in 0..<4 {
                rotors[k].advance()
                x += amp[k] * rotors[k].s
            }
            let y = SoftClip.ceiling(filter.process(x * amplitude) * gain)
            left[i] = y
            right[i] = y
        }
        lowpass = filter
    }

    // MARK: - Helpers

    @inline(__always) private func clamp01(_ x: Float) -> Float { min(max(x, 0), 1) }
    @inline(__always) private func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
}
