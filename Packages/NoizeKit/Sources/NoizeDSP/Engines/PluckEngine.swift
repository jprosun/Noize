import Foundation

/// Engine "pluck": tanpura, kalimba, music box. Owner: noize-sound-tonal. Spec: docs/04c, section 4.
///
/// - tanpura: four strings plucked in a loop (Pa, Sa, Sa, low Sa), two Karplus–Strong voices per string used
///   alternately so tails are never cut, plus the "jawari" buzz that follows each string's own envelope.
/// - kalimba / music_box: a random pentatonic melody (small steps, phrases and rests, occasional second notes
///   or arpeggios) played by an additive tine model, through a small reverb.
///
/// `debugEventCount` counts plucks (tanpura) or main melody notes. The debug rings record (sample, string index)
/// for plucks, (sample, scale degree 0…9) for main notes and (sample, semitones above rootHz) for every note.
public final class PluckEngine: SoundGenerator {
    private enum Mode { case tanpura, kalimba, musicBox }

    private enum Slot {
        static let rootHz = 0
        static let tempo = 1
    }

    private struct Touch {
        var noise: WhiteNoise
        var envelope = ExpDecay()
        var filter = Biquad()
        var gainL: Float = 0
        var gainR: Float = 0
        var level: Float = 0
    }

    /// One plucked string: Karplus–Strong with a first-order allpass for the fractional delay (algorithm of 04-DSP,
    /// "KarplusStrong"). Written here as a plain struct living in a preallocated array, because the shared
    /// `KarplusStrong` class pays a dynamic exclusivity check on each of its fields on every sample, and the tanpura
    /// runs eight strings.
    private struct StringVoice {
        let buffer: UnsafeMutablePointer<Float>
        let size: Int
        let mask: Int
        let maxDelay: Int
        var writeIndex = 0
        var delay = 1
        var eta: Float = 0
        var gain: Float = 0
        var previousInput: Float = 0
        var previousAllpass: Float = 0

        init(maxDelaySamples: Int) {
            var n = 8
            while n < maxDelaySamples + 4 { n <<= 1 }
            size = n
            mask = n - 1
            maxDelay = max(maxDelaySamples, 2)
            buffer = .allocate(capacity: n)
            buffer.initialize(repeating: 0, count: n)
        }

        /// Gain `g` makes the loop lose 60 dB in `decayS` at the fundamental; the burst is `brightness`-filtered noise.
        mutating func pluck(frequencyHz: Float, brightness: Float, decayS: Float, amplitude: Float, sampleRate fs: Double,
                            rng: inout Rng) {
            let minF = fs / Double(min(maxDelay, size - 4) - 1)
            let f = min(max(Double(frequencyHz), minF), 0.45 * fs)
            let d = fs / f - 0.5
            var m = Int((d - 0.1).rounded(.down))
            if m < 1 { m = 1 }
            let fractional = d - Double(m)
            delay = m
            eta = Float((1 - fractional) / (1 + fractional))
            let t60 = max(Double(decayS), 1e-3)
            gain = Float(min(0.999_95, pow(10, -3 / (t60 * f)) / cos(Double.pi * f / fs)))
            previousInput = 0
            previousAllpass = 0
            buffer.update(repeating: 0, count: size)

            var lowpass = OnePole()
            let b = Double(min(max(brightness, 0), 1))
            lowpass.setLowpass(cutoffHz: Float(500 + b * (0.45 * fs - 500)), sampleRate: fs)
            let count = m + 2
            let start = writeIndex
            var sum: Float = 0
            for k in 0..<count {
                let v = lowpass.process(rng.bipolar())
                buffer[(start + k) & mask] = v
                sum += v
            }
            let mean = sum / Float(count)
            var peak: Float = 0
            for k in 0..<count {
                let v = buffer[(start + k) & mask] - mean
                buffer[(start + k) & mask] = v
                peak = max(peak, abs(v))
            }
            let scale = peak > 0 ? amplitude / peak : 0
            for k in 0..<count { buffer[(start + k) & mask] *= scale }
            writeIndex = start + count
        }

        @inline(__always)
        mutating func next() -> Float {
            let x = buffer[(writeIndex - delay) & mask]
            let ap = eta * x + previousInput - eta * previousAllpass + 1e-20
            let y = gain * 0.5 * (ap + previousAllpass)
            previousInput = x
            previousAllpass = ap
            buffer[writeIndex & mask] = y
            writeIndex += 1
            return y
        }

        mutating func reset() {
            buffer.update(repeating: 0, count: size)
            previousInput = 0
            previousAllpass = 0
            gain = 0
            writeIndex = 0
        }
    }

    /// Per-string "jawari" buzz and soft-pluck smoothing, scalar state of one string.
    private struct Jawari {
        var smooth: Float = 0                  // lowpass that softens the pluck itself
        var smoothCoefficient: Float = 0       // its one-pole coefficient: starts dark, opens after a pluck
        var envelope: Float = 0                // |string| through a 20 Hz lowpass
        var below800: Float = 0                // 800 Hz lowpass; string − this = highpass
        var buzz: Float = 0                    // 6 kHz lowpass of the clipped buzz

        @inline(__always)
        mutating func process(_ x: Float, open: Float, opening: Float, envelopeCoefficient: Float,
                              splitCoefficient: Float, buzzCoefficient: Float) -> Float {
            smoothCoefficient += (open - smoothCoefficient) * opening
            smooth = smoothCoefficient * smooth + (1 - smoothCoefficient) * x + 1e-20
            let xs = smooth
            envelope = envelopeCoefficient * envelope + (1 - envelopeCoefficient) * abs(xs) + 1e-20
            below800 = splitCoefficient * below800 + (1 - splitCoefficient) * xs + 1e-20
            // 6 × envelope × highpass, then a cubic soft clip 1.5 d − 0.5 d³ that reaches ±1 at |d| = 1.
            let d = min(max(6 * envelope * (xs - below800), -1), 1)
            buzz = buzzCoefficient * buzz + (1 - buzzCoefficient) * (d * (1.5 - 0.5 * d * d)) + 1e-20
            return xs + 0.2 * buzz
        }
    }

    /// Strings are plucked softly: each pluck starts through a 200 Hz one-pole lowpass that opens to 2.5 kHz within about
    /// 20 ms, so the attack is a smooth swell with no step, and the bright pick noise blooms right after it.
    private static let pluckBrightness: Float = 0.55
    private static let pluckSmoothingHz = 2_500.0
    private static let taperHz: Float = 500
    private static let degreeSemitones: [Float] = [0, 2, 4, 7, 9, 12, 14, 16, 19, 21]
    private static let pendingCapacity = 16
    private static let touchVoices = 4
    private static let stringCount = 4

    private let mode: Mode
    private let sampleRate: Double
    private let kGain: Float
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>
    private let reverb: FDNReverb
    private var rng: Rng
    private var sampleClock: Int64 = 0
    private let mainLog = TonalEventLog()
    private let noteLog = TonalEventLog()

    /// Plucks (tanpura) or main melody notes since init or the last `reset()`.
    internal var debugEventCount = 0

    // Scale and timing tables (copied into pointers in init: never touch a static array on the render thread).
    private let semitones: UnsafeMutablePointer<Float>       // semitones of degree 0…9
    private let durationFactors: UnsafeMutablePointer<Float> // {1, 1, 1, 2, 0.5}

    // tanpura
    private let strings: UnsafeMutablePointer<StringVoice>   // 8 voices: 2 per string
    private let stringEnd: UnsafeMutablePointer<Int64>        // sample at which each voice has decayed away
    private let stringNext: UnsafeMutablePointer<Int>         // which voice of each string plucks next (0/1)
    private var jawari0 = Jawari(), jawari1 = Jawari(), jawari2 = Jawari(), jawari3 = Jawari()
    private let smoothOpen: Float          // 2.5 kHz one-pole coefficient (fully open)
    private let smoothDark: Float          // 200 Hz coefficient (right after a pluck)
    private let smoothOpening: Float       // how fast the coefficient moves from dark to open (18 ms time constant)
    private let envelopeCoefficient: Float
    private let splitCoefficient: Float
    private let buzzCoefficient: Float
    private let stringPanL: UnsafeMutablePointer<Float>
    private let stringPanR: UnsafeMutablePointer<Float>
    private var pluckRng: Rng
    private var cycleStart: Int64 = 0
    private var cycleLength: Int64 = 0
    private var step = 0
    private var nextPluck: Int64 = 0

    // kalimba / music box
    private let bank: PartialBank
    private let touches: UnsafeMutablePointer<Touch>
    private var touchCursor = 0
    private let pendingDue: UnsafeMutablePointer<Int64>
    private let pendingFrequency: UnsafeMutablePointer<Float>
    private let pendingVelocity: UnsafeMutablePointer<Float>
    private let pendingPan: UnsafeMutablePointer<Float>
    private var pendingCount = 0
    private var nextGrid: Int64 = 0
    private var degree: Int
    private var notesPlayed = 0
    private var phraseLeft = 0
    private var beatAccumulator: Float = 0

    public init(config: GeneratorConfig) {
        switch config.variant {
        case "kalimba": mode = .kalimba
        case "music_box": mode = .musicBox
        default: mode = .tanpura
        }
        sampleRate = max(config.sampleRate, 1)
        seed = config.seed
        switch mode {
        case .tanpura: kGain = 1.18
        case .kalimba: kGain = 0.62
        case .musicBox: kGain = 0.72
        }
        let fs = sampleRate

        targets = .allocate(capacity: 2)
        targets[Slot.rootHz] = min(max(config.value("rootHz", 220), 60), 1_000)
        targets[Slot.tempo] = min(max(config.value("tempo", 0.4), 0), 1)

        // Seeds in a fixed order: melody/pluck decisions, plucked-string noise, touch noise, reverb.
        var seeder = Rng(seed: config.seed)
        rng = Rng(seed: seeder.next())
        pluckRng = Rng(seed: seeder.next())
        let touchSeed = seeder.next()
        let reverbSeed = seeder.next()

        reverb = FDNReverb(sampleRate: fs, seed: reverbSeed)
        switch mode {
        case .tanpura: reverb.set(size: 0.4, decayS: 1.5, damping: 0.4, mix: 0.15)
        case .kalimba: reverb.set(size: 0.4, decayS: 1.2, damping: 0.4, mix: 0.18)
        case .musicBox: reverb.set(size: 0.3, decayS: 0.9, damping: 0.4, mix: 0.12)
        }

        semitones = .allocate(capacity: 10)
        semitones.initialize(from: PluckEngine.degreeSemitones, count: 10)
        durationFactors = .allocate(capacity: 5)
        durationFactors.initialize(from: [1, 1, 1, 2, 0.5], count: 5)

        // tanpura voices
        let voices = PluckEngine.stringCount * 2
        strings = .allocate(capacity: voices)
        let maxDelay = Int((fs / 25).rounded(.up)) + 4
        for k in 0..<voices {
            (strings + k).initialize(to: StringVoice(maxDelaySamples: maxDelay))
        }
        stringEnd = .allocate(capacity: voices)
        stringEnd.initialize(repeating: 0, count: voices)
        stringNext = .allocate(capacity: PluckEngine.stringCount)
        stringNext.initialize(repeating: 0, count: PluckEngine.stringCount)
        smoothOpen = Float(exp(-2 * Double.pi * PluckEngine.pluckSmoothingHz / fs))
        smoothDark = Float(exp(-2 * Double.pi * 200 / fs))
        smoothOpening = Float(1 - exp(-1 / (0.018 * fs)))
        jawari0.smoothCoefficient = smoothOpen
        jawari1.smoothCoefficient = smoothOpen
        jawari2.smoothCoefficient = smoothOpen
        jawari3.smoothCoefficient = smoothOpen
        envelopeCoefficient = Float(exp(-2 * Double.pi * 20 / fs))
        splitCoefficient = Float(exp(-2 * Double.pi * 800 / fs))
        buzzCoefficient = Float(exp(-2 * Double.pi * 6_000 / fs))
        stringPanL = .allocate(capacity: PluckEngine.stringCount)
        stringPanR = .allocate(capacity: PluckEngine.stringCount)
        let pans: [Float] = [-0.3, 0, 0.15, 0.3]
        for k in 0..<PluckEngine.stringCount {
            let g = Panner.gains(pan: pans[k])
            stringPanL[k] = g.left
            stringPanR[k] = g.right
        }

        // melody voices
        bank = PartialBank(capacity: 48, sampleRate: fs)
        touches = .allocate(capacity: PluckEngine.touchVoices)
        for k in 0..<PluckEngine.touchVoices {
            var t = Touch(noise: WhiteNoise(seed: Rng.derive(touchSeed, UInt64(k))))
            t.filter.setBandpass(3_000, q: 1, sampleRate: fs)
            (touches + k).initialize(to: t)
        }
        pendingDue = .allocate(capacity: PluckEngine.pendingCapacity)
        pendingDue.initialize(repeating: 0, count: PluckEngine.pendingCapacity)
        pendingFrequency = .allocate(capacity: PluckEngine.pendingCapacity)
        pendingFrequency.initialize(repeating: 0, count: PluckEngine.pendingCapacity)
        pendingVelocity = .allocate(capacity: PluckEngine.pendingCapacity)
        pendingVelocity.initialize(repeating: 0, count: PluckEngine.pendingCapacity)
        pendingPan = .allocate(capacity: PluckEngine.pendingCapacity)
        pendingPan.initialize(repeating: 0, count: PluckEngine.pendingCapacity)
        degree = mode == .musicBox ? 4 : 2
        restartSchedule()
    }

    deinit {
        targets.deallocate()
        semitones.deallocate()
        durationFactors.deallocate()
        for k in 0..<(PluckEngine.stringCount * 2) { strings[k].buffer.deallocate() }
        strings.deinitialize(count: PluckEngine.stringCount * 2)
        strings.deallocate()
        stringEnd.deallocate()
        stringNext.deallocate()
        stringPanL.deallocate()
        stringPanR.deallocate()
        touches.deinitialize(count: PluckEngine.touchVoices)
        touches.deallocate()
        pendingDue.deallocate()
        pendingFrequency.deallocate()
        pendingVelocity.deallocate()
        pendingPan.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "rootHz": targets[Slot.rootHz] = min(max(value, 60), 1_000)
        case "tempo": targets[Slot.tempo] = min(max(value, 0), 1)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        switch mode {
        case .tanpura:
            renderTanpura(left, right, frameCount)
        case .kalimba, .musicBox:
            renderMelody(left, right, frameCount)
        }
    }

    public func reset() {
        var seeder = Rng(seed: seed)
        rng = Rng(seed: seeder.next())
        pluckRng = Rng(seed: seeder.next())
        let touchSeed = seeder.next()
        reverb.reset()
        bank.reset()
        for k in 0..<(PluckEngine.stringCount * 2) {
            strings[k].reset()
            stringEnd[k] = 0
        }
        for k in 0..<PluckEngine.stringCount { stringNext[k] = 0 }
        jawari0 = Jawari(); jawari1 = Jawari(); jawari2 = Jawari(); jawari3 = Jawari()
        jawari0.smoothCoefficient = smoothOpen
        jawari1.smoothCoefficient = smoothOpen
        jawari2.smoothCoefficient = smoothOpen
        jawari3.smoothCoefficient = smoothOpen
        for k in 0..<PluckEngine.touchVoices {
            touches[k].noise = WhiteNoise(seed: Rng.derive(touchSeed, UInt64(k)))
            touches[k].envelope = ExpDecay()
            touches[k].filter.reset()
        }
        touchCursor = 0
        pendingCount = 0
        sampleClock = 0
        debugEventCount = 0
        mainLog.reset()
        noteLog.reset()
        degree = mode == .musicBox ? 4 : 2
        restartSchedule()
    }

    /// Current value of a parameter (both apply from the next pluck or note; nothing is smoothed).
    internal func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "rootHz": return targets[Slot.rootHz]
        case "tempo": return targets[Slot.tempo]
        default: return 0
        }
    }

    /// Main events: tanpura plucks as (sample, string 0…3); kalimba and music box as (sample, scale degree 0…9).
    internal func debugEvents() -> [(sample: Int64, value: Int32)] {
        mainLog.snapshot()
    }

    /// Every sounded melody note as (sample, semitones above rootHz). Empty for the tanpura.
    internal func debugNotes() -> [(sample: Int64, value: Int32)] {
        noteLog.snapshot()
    }

    /// Semitones above rootHz of scale degree `index` (0…9).
    internal func debugSemitones(ofDegree index: Int) -> Int {
        Int(semitones[min(max(index, 0), 9)])
    }

    // MARK: - Scheduling

    private func restartSchedule() {
        notesPlayed = 0
        phraseLeft = 0
        beatAccumulator = 0
        step = 0
        switch mode {
        case .tanpura:
            cycleStart = Int64(0.2 * sampleRate)
            cycleLength = tanpuraCycleLength()
            nextPluck = cycleStart + jitteredOffset(0)
        case .kalimba, .musicBox:
            nextGrid = Int64(0.4 * sampleRate)
        }
    }

    private func tanpuraCycleLength() -> Int64 {
        Int64(((6.5 - 4 * Double(targets[Slot.tempo])) * sampleRate).rounded())
    }

    /// Start of pluck `index` of the current cycle: cycleStart + (0, 0.22, 0.44, 0.66 + U(−0.03, 0.03)) × T.
    private func jitteredOffset(_ index: Int) -> Int64 {
        let fraction = Double(index) * 0.22 + Double(pluckRng.range(-0.03, 0.03))
        return Int64((fraction * Double(cycleLength)).rounded())
    }

    // MARK: - Tanpura

    private func renderTanpura(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        var clock = sampleClock
        let gain = kGain
        let tail = reverb
        let strings = self.strings
        let ends = stringEnd
        var j0 = jawari0, j1 = jawari1, j2 = jawari2, j3 = jawari3
        let open = smoothOpen, dark = smoothDark, opening = smoothOpening
        let aEnvelope = envelopeCoefficient, aSplit = splitCoefficient, aBuzz = buzzCoefficient
        let pl0 = stringPanL[0], pl1 = stringPanL[1], pl2 = stringPanL[2], pl3 = stringPanL[3]
        let pr0 = stringPanR[0], pr1 = stringPanR[1], pr2 = stringPanR[2], pr3 = stringPanR[3]
        for i in 0..<n {
            if clock >= nextPluck {
                sampleClock = clock
                switch pluckNext() {
                case 0: j0.smoothCoefficient = dark
                case 1: j1.smoothCoefficient = dark
                case 2: j2.smoothCoefficient = dark
                default: j3.smoothCoefficient = dark
                }
            }
            var v0: Float = 0, v1: Float = 0, v2: Float = 0, v3: Float = 0
            if clock < ends[0] { v0 += strings[0].next() }
            if clock < ends[1] { v0 += strings[1].next() }
            if clock < ends[2] { v1 += strings[2].next() }
            if clock < ends[3] { v1 += strings[3].next() }
            if clock < ends[4] { v2 += strings[4].next() }
            if clock < ends[5] { v2 += strings[5].next() }
            if clock < ends[6] { v3 += strings[6].next() }
            if clock < ends[7] { v3 += strings[7].next() }
            // Soft pluck, then the jawari: the buzz follows the string's own envelope, so it fades as the string dies away.
            let y0 = j0.process(v0, open: open, opening: opening, envelopeCoefficient: aEnvelope, splitCoefficient: aSplit, buzzCoefficient: aBuzz)
            let y1 = j1.process(v1, open: open, opening: opening, envelopeCoefficient: aEnvelope, splitCoefficient: aSplit, buzzCoefficient: aBuzz)
            let y2 = j2.process(v2, open: open, opening: opening, envelopeCoefficient: aEnvelope, splitCoefficient: aSplit, buzzCoefficient: aBuzz)
            let y3 = j3.process(v3, open: open, opening: opening, envelopeCoefficient: aEnvelope, splitCoefficient: aSplit, buzzCoefficient: aBuzz)
            let inL = y0 * pl0 + y1 * pl1 + y2 * pl2 + y3 * pl3
            let inR = y0 * pr0 + y1 * pr1 + y2 * pr2 + y3 * pr3
            let (l, r) = tail.process(inL, inR)
            left[i] = SoftClip.ceiling(l * gain)
            right[i] = SoftClip.ceiling(r * gain)
            clock += 1
        }
        jawari0 = j0
        jawari1 = j1
        jawari2 = j2
        jawari3 = j3
        sampleClock = clock
    }

    /// Plucks the string of the current step and schedules the next pluck.
    @discardableResult
    private func pluckNext() -> Int {
        let root = targets[Slot.rootHz]
        let frequency: Float
        let decay: Float
        switch step {
        case 0: frequency = 0.75 * root; decay = 7
        case 1: frequency = root; decay = 7
        case 2: frequency = root; decay = 7
        default: frequency = 0.5 * root; decay = 9
        }
        let string = step
        let voice = 2 * string + stringNext[string]
        stringNext[string] ^= 1
        let amplitude = pluckRng.range(0.85, 1.0)
        strings[voice].pluck(frequencyHz: frequency, brightness: PluckEngine.pluckBrightness, decayS: decay,
                             amplitude: amplitude, sampleRate: sampleRate, rng: &pluckRng)
        stringEnd[voice] = sampleClock + Int64(Double(decay) * 0.9 * sampleRate)   // ≈ −54 dB: inaudible, not worth the CPU
        debugEventCount += 1
        mainLog.record(sampleClock, Int32(string))

        if step < 3 {
            step += 1
            nextPluck = max(cycleStart + jitteredOffset(step), sampleClock + 1)
        } else {
            step = 0
            cycleStart += cycleLength
            cycleLength = tanpuraCycleLength()
            nextPluck = max(cycleStart + jitteredOffset(0), sampleClock + 1)
        }
        return string
    }

    // MARK: - Kalimba and music box

    private func renderMelody(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        left.update(repeating: 0, count: n)
        right.update(repeating: 0, count: n)
        var segmentStart = 0
        var clock = sampleClock
        let isKalimba = mode == .kalimba
        for i in 0..<n {
            if clock >= nextGrid {
                sampleClock = clock
                planMelody()
            }
            if pendingCount > 0 {
                var j = 0
                while j < pendingCount {
                    if pendingDue[j] <= clock {
                        bank.render(addingTo: left + segmentStart, right: right + segmentStart, frameCount: i - segmentStart)
                        segmentStart = i
                        sampleClock = clock
                        sound(frequency: pendingFrequency[j], velocity: pendingVelocity[j], pan: pendingPan[j])
                        pendingCount -= 1
                        pendingDue[j] = pendingDue[pendingCount]
                        pendingFrequency[j] = pendingFrequency[pendingCount]
                        pendingVelocity[j] = pendingVelocity[pendingCount]
                        pendingPan[j] = pendingPan[pendingCount]
                    } else {
                        j += 1
                    }
                }
            }
            if isKalimba {
                var touchL: Float = 0
                var touchR: Float = 0
                for k in 0..<PluckEngine.touchVoices where touches[k].envelope.isActive {
                    let t = touches[k].filter.process(touches[k].noise.next() * touches[k].envelope.next()) * touches[k].level
                    touchL += t * touches[k].gainL
                    touchR += t * touches[k].gainR
                }
                left[i] += touchL
                right[i] += touchR
            }
            clock += 1
        }
        bank.render(addingTo: left + segmentStart, right: right + segmentStart, frameCount: n - segmentStart)
        sampleClock = clock
        let gain = kGain
        for i in 0..<n {
            let (l, r) = reverb.process(left[i], right[i])
            left[i] = SoftClip.ceiling(l * gain)
            right[i] = SoftClip.ceiling(r * gain)
        }
    }

    /// Plans one main note (and its extras) at the current grid time, then the next grid time.
    private func planMelody() {
        let tempo = targets[Slot.tempo]
        let beatRate: Float = mode == .kalimba ? 0.8 + 2.4 * tempo : 0.6 + 1.8 * tempo
        let beatSeconds = Double(1 / beatRate)
        let root = targets[Slot.rootHz]
        let now = sampleClock
        if phraseLeft == 0 { phraseLeft = 4 + min(Int(rng.uniform() * 5), 4) }

        // Melody step: 10 % repeat, otherwise ±1 or ±2 degrees (reflected at the ends of the 10-degree range).
        if notesPlayed > 0 {
            var delta = 0
            if !rng.chance(0.10) {
                let u = rng.uniform()
                if u < 0.15 { delta = -2 } else if u < 0.50 { delta = -1 } else if u < 0.85 { delta = 1 } else { delta = 2 }
            }
            var next = degree + delta
            if next > 9 { next = 18 - next }
            if next < 0 { next = -next }
            degree = min(max(next, 0), 9)
        }
        notesPlayed += 1
        let velocity = rng.range(0.5, 1.0)
        let due = now + Int64(((0.012 + Double(rng.range(-0.012, 0.012))) * sampleRate).rounded())
        mainLog.record(due, Int32(degree))
        debugEventCount += 1
        schedule(degree: degree, at: due, root: root, velocity: velocity)

        let factor = durationFactors[min(Int(rng.uniform() * 5), 4)]
        if mode == .kalimba {
            // Sometimes a second note at the same moment, two degrees below or three above.
            if rng.chance(0.15) {
                var second = rng.chance(0.5) ? degree - 2 : degree + 3
                if second < 0 || second > 9 { second = second < 0 ? degree + 3 : degree - 2 }
                if second >= 0 && second <= 9 {
                    schedule(degree: second, at: due, root: root, velocity: velocity * 0.8)
                }
            }
        } else {
            // 25 %: a three-note arpeggio [i, i+2, i+4] (downwards when it would leave the scale), half a beat apart.
            if rng.chance(0.25) {
                let direction = degree + 4 <= 9 ? 1 : -1
                let half = Int64((0.5 * beatSeconds * sampleRate).rounded())
                schedule(degree: degree + 2 * direction, at: due + half, root: root, velocity: velocity * 0.9)
                schedule(degree: degree + 4 * direction, at: due + 2 * half, root: root, velocity: velocity * 0.8)
            }
            // A low bass note every 4 beats (tonic or fifth, one octave down).
            beatAccumulator += factor
            if beatAccumulator >= 4 {
                beatAccumulator -= 4
                let semis: Float = (rng.chance(0.5) ? 0 : 7) - 12
                scheduleSemitones(semis, pan: 0, at: due, root: root, velocity: 0.35)
            }
        }

        var length = beatSeconds * Double(factor)
        if mode == .musicBox {
            length *= Double(rng.range(0.92, 1.08))
            if phraseLeft <= 2 { length *= 1.3 }
        }
        phraseLeft -= 1
        var next = now + Int64((length * sampleRate).rounded())
        if phraseLeft == 0 { next += Int64((Double(rng.range(1.5, 4)) * sampleRate).rounded()) }
        nextGrid = max(next, now + 1)
    }

    private func schedule(degree d: Int, at due: Int64, root: Float, velocity: Float) {
        let pan = -0.4 + 0.8 * Float(d) / 9
        scheduleSemitones(semitones[d], pan: pan, at: due, root: root, velocity: velocity)
    }

    private func scheduleSemitones(_ semis: Float, pan: Float, at due: Int64, root: Float, velocity: Float) {
        guard pendingCount < PluckEngine.pendingCapacity else { return }
        pendingDue[pendingCount] = due
        pendingFrequency[pendingCount] = root * exp2f(semis / 12)
        pendingVelocity[pendingCount] = velocity
        pendingPan[pendingCount] = pan
        pendingCount += 1
        noteLog.record(due, Int32(semis.rounded()))
    }

    /// Tine partials roll off above ~900 Hz (first-order shape): high notes and overtones stay gentle on the ear and the
    /// sample-to-sample step of the top notes stays small (no ticks when a high note starts).
    @inline(__always)
    private func taper(_ hz: Float) -> Float {
        1 / sqrtf(1 + (hz / PluckEngine.taperHz) * (hz / PluckEngine.taperHz))
    }

    /// Adds the tine partials of one note (and, for the kalimba, its finger touch).
    private func sound(frequency f: Float, velocity v: Float, pan: Float) {
        if mode == .kalimba {
            let tilt = powf(261.6 / f, 0.3)
            bank.addPartial(frequencyHz: f, amplitude: v * taper(f), decayS: 2.5 * tilt, beatHz: 0, pan: pan)
            bank.addPartial(frequencyHz: f * 3.9, amplitude: 0.18 * v * taper(f * 3.9), decayS: 0.4 * tilt, beatHz: 0, pan: pan)
            bank.addPartial(frequencyHz: f * 8.2, amplitude: 0.06 * v * taper(f * 8.2), decayS: 0.15 * tilt, beatHz: 0, pan: pan)
            let i = touchCursor
            touchCursor = (touchCursor + 1) % PluckEngine.touchVoices
            touches[i].envelope.trigger(attackMs: 0.1, decayS: 0.003, peak: 1, sampleRate: sampleRate)
            let gains = Panner.gains(pan: pan)
            touches[i].gainL = gains.left
            touches[i].gainR = gains.right
            touches[i].level = 0.05 * v
        } else {
            bank.addPartial(frequencyHz: f, amplitude: v * taper(f), decayS: 1.8, beatHz: 0, pan: pan)
            bank.addPartial(frequencyHz: f * 2, amplitude: 0.3 * v * taper(f * 2), decayS: 0.9, beatHz: 0, pan: pan)
            bank.addPartial(frequencyHz: f * 4.2, amplitude: 0.15 * v * taper(f * 4.2), decayS: 0.5, beatHz: 0, pan: pan)
            bank.addPartial(frequencyHz: f * 5.4, amplitude: 0.1 * v * taper(f * 5.4), decayS: 0.35, beatHz: 0, pan: pan)
        }
    }
}
