import Foundation

/// Engine "chimes": wind chimes. Owner: noize-sound-tonal. Spec: docs/04c, section 2.
///
/// Variants: metal (free-free bar partials, long ring) and bamboo (two partials plus a knock, short ring). Both ring in
/// a wide `HallReverb` (wave 5: bells need space); bamboo in a shorter, smaller one.
/// Wind sets a Poisson rate of main strikes; a strike may drag a short chain of neighbouring tubes behind it.
/// No two strikes are ever closer than 60 ms. `debugEventCount` counts main strikes (Poisson events), the debug
/// ring records every strike that actually sounds as (sample, tube index).
public final class ChimesEngine: SoundGenerator {
    private enum Slot {
        static let wind = 0
        static let rootHz = 1
    }

    private struct Knock {
        var noise: WhiteNoise
        var envelope = ExpDecay()
        var filter = Biquad()
        var gainL: Float = 0
        var gainR: Float = 0
        var level: Float = 0
    }

    /// Hall per variant (metal, bamboo).
    static let hallSettings: [(decayS: Float, dampingHz: Float, preDelayMs: Float, mix: Float)] = [
        (4.5, 5_000, 20, 0.42),
        (2.2, 3_500, 16, 0.32),
    ]
    /// Gain that keeps the active RMS at −20 dBFS with the hall (measured, see testPrintCalibration).
    static let hallGainCompensation: [Float] = [1.205, 1.373]

    private static let minGapSeconds = 0.060
    private static let pendingCapacity = 8
    private static let knockVoices = 6

    private let sampleRate: Double
    private let isBamboo: Bool
    private let tubeCount: Int
    private let kGain: Float
    private let seeds: (rng: UInt64, clock: UInt64, reverb: UInt64, noise: UInt64)
    private let minGap: Int64

    private let targets: UnsafeMutablePointer<Float>
    private let degrees: UnsafeMutablePointer<Float>       // semitone offset of each tube
    private let tubePan: UnsafeMutablePointer<Float>
    private let metalRatio: UnsafeMutablePointer<Float>    // 4 free-bar partial ratios
    private let metalAmp: UnsafeMutablePointer<Float>
    private let metalT60: UnsafeMutablePointer<Float>
    private let pendingDue: UnsafeMutablePointer<Int64>
    private let pendingTube: UnsafeMutablePointer<Int>
    private let pendingVelocity: UnsafeMutablePointer<Float>
    private let knocks: UnsafeMutablePointer<Knock>

    private let bank: PartialBank
    private let hall: HallReverb
    private var wind: Smoother
    private var windNow: Float               // last smoothed wind value, for tests
    private var poisson: PoissonClock
    private var rng: Rng
    private var pendingCount = 0
    private var lastStrike: Int64
    private var knockCursor = 0
    private var sampleClock: Int64 = 0
    private var controlPhase = 0
    private let log = TonalEventLog()

    /// Main strikes (Poisson events) since init or the last `reset()`.
    internal var debugEventCount = 0

    public init(config: GeneratorConfig) {
        sampleRate = max(config.sampleRate, 1)
        isBamboo = config.variant == "bamboo"
        kGain = isBamboo ? 1.37 * ChimesEngine.hallGainCompensation[1] : 0.546 * ChimesEngine.hallGainCompensation[0]
        let semitones: [Float] = isBamboo ? [0, 2, 4, 7, 9] : [0, 2, 4, 7, 9, 12]
        tubeCount = semitones.count
        minGap = Int64((ChimesEngine.minGapSeconds * sampleRate).rounded(.up))
        lastStrike = -minGap

        var seeder = Rng(seed: config.seed)
        seeds = (seeder.next(), seeder.next(), seeder.next(), seeder.next())
        rng = Rng(seed: seeds.rng)
        poisson = PoissonClock(seed: seeds.clock, sampleRate: sampleRate)
        hall = HallReverb(sampleRate: sampleRate, seed: seeds.reverb)
        let space = ChimesEngine.hallSettings[isBamboo ? 1 : 0]
        hall.set(decayS: space.decayS, dampingHz: space.dampingHz, preDelayMs: space.preDelayMs, mix: space.mix)
        bank = PartialBank(capacity: 48, sampleRate: sampleRate)

        targets = .allocate(capacity: 2)
        let initialWind = min(max(config.value("wind", 0.4), 0), 1)
        targets[Slot.wind] = initialWind
        targets[Slot.rootHz] = min(max(config.value("rootHz", isBamboo ? 330 : 520), 200), 1_200)
        wind = Smoother(timeMs: 1_000, sampleRate: sampleRate, initial: initialWind)
        windNow = initialWind
        poisson.setRate(ChimesEngine.strikeRate(wind: initialWind))

        degrees = .allocate(capacity: tubeCount)
        tubePan = .allocate(capacity: tubeCount)
        for k in 0..<tubeCount {
            degrees[k] = semitones[k]
            tubePan[k] = -0.5 + Float(k) / Float(tubeCount - 1)
        }
        metalRatio = .allocate(capacity: 4)
        metalAmp = .allocate(capacity: 4)
        metalT60 = .allocate(capacity: 4)
        let ratios: [Float] = [1, 2.756, 5.404, 8.933]
        let amps: [Float] = [1, 0.5, 0.25, 0.12]
        let t60s: [Float] = [6, 3, 1.5, 0.8]
        for k in 0..<4 {
            metalRatio[k] = ratios[k]
            metalAmp[k] = amps[k]
            metalT60[k] = t60s[k]
        }
        pendingDue = .allocate(capacity: ChimesEngine.pendingCapacity)
        pendingDue.initialize(repeating: 0, count: ChimesEngine.pendingCapacity)
        pendingTube = .allocate(capacity: ChimesEngine.pendingCapacity)
        pendingTube.initialize(repeating: 0, count: ChimesEngine.pendingCapacity)
        pendingVelocity = .allocate(capacity: ChimesEngine.pendingCapacity)
        pendingVelocity.initialize(repeating: 0, count: ChimesEngine.pendingCapacity)
        knocks = .allocate(capacity: ChimesEngine.knockVoices)
        for k in 0..<ChimesEngine.knockVoices {
            (knocks + k).initialize(to: Knock(noise: WhiteNoise(seed: Rng.derive(seeds.noise, UInt64(k)))))
        }
    }

    deinit {
        targets.deallocate()
        degrees.deallocate()
        tubePan.deallocate()
        metalRatio.deallocate()
        metalAmp.deallocate()
        metalT60.deallocate()
        pendingDue.deallocate()
        pendingTube.deallocate()
        pendingVelocity.deallocate()
        knocks.deinitialize(count: ChimesEngine.knockVoices)
        knocks.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "wind": targets[Slot.wind] = min(max(value, 0), 1)
        case "rootHz": targets[Slot.rootHz] = min(max(value, 200), 1_200)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        left.update(repeating: 0, count: frameCount)
        right.update(repeating: 0, count: frameCount)
        var segmentStart = 0
        var windSmoother = wind
        var clock = poisson
        var phase = controlPhase
        var w = windNow
        for i in 0..<frameCount {
            w = windSmoother.next(targets[Slot.wind])
            if phase == 0 { clock.setRate(ChimesEngine.strikeRate(wind: w)) }
            phase = (phase + 1) & 31
            if clock.tick() { trigger(wind: w) }
            if pendingCount > 0 {
                var j = 0
                while j < pendingCount {
                    if pendingDue[j] <= sampleClock {
                        bank.render(addingTo: left + segmentStart, right: right + segmentStart, frameCount: i - segmentStart)
                        segmentStart = i
                        sound(tube: pendingTube[j], velocity: pendingVelocity[j])
                        pendingCount -= 1
                        pendingDue[j] = pendingDue[pendingCount]
                        pendingTube[j] = pendingTube[pendingCount]
                        pendingVelocity[j] = pendingVelocity[pendingCount]
                    } else {
                        j += 1
                    }
                }
            }
            if isBamboo {
                var knock: Float = 0
                var knockL: Float = 0
                var knockR: Float = 0
                for k in 0..<ChimesEngine.knockVoices where knocks[k].envelope.isActive {
                    knock = knocks[k].filter.process(knocks[k].noise.next() * knocks[k].envelope.next()) * knocks[k].level
                    knockL += knock * knocks[k].gainL
                    knockR += knock * knocks[k].gainR
                }
                left[i] += knockL
                right[i] += knockR
            }
            sampleClock += 1
        }
        bank.render(addingTo: left + segmentStart, right: right + segmentStart, frameCount: frameCount - segmentStart)
        wind = windSmoother
        windNow = w
        poisson = clock
        controlPhase = phase
        hall.process(left: left, right: right, frameCount: frameCount)
        let gain = kGain
        for i in 0..<frameCount {
            left[i] = SoftClip.ceiling(left[i] * gain)
            right[i] = SoftClip.ceiling(right[i] * gain)
        }
    }

    public func reset() {
        rng = Rng(seed: seeds.rng)
        poisson = PoissonClock(seed: seeds.clock, sampleRate: sampleRate)
        wind.snap(targets[Slot.wind])
        windNow = targets[Slot.wind]
        poisson.setRate(ChimesEngine.strikeRate(wind: targets[Slot.wind]))
        bank.reset()
        hall.reset()
        for k in 0..<ChimesEngine.knockVoices {
            knocks[k] = Knock(noise: WhiteNoise(seed: Rng.derive(seeds.noise, UInt64(k))))
        }
        pendingCount = 0
        lastStrike = -minGap
        knockCursor = 0
        sampleClock = 0
        controlPhase = 0
        debugEventCount = 0
        log.reset()
    }

    /// Smoothed value of a parameter. rootHz is not smoothed (applies from the next strike).
    internal func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "wind": return windNow
        case "rootHz": return targets[Slot.rootHz]
        default: return 0
        }
    }

    /// Tests: sets the hall's mix (0 = dry), to measure the chimes themselves.
    internal func debugSetHallMix(_ mix: Float) {
        let space = ChimesEngine.hallSettings[isBamboo ? 1 : 0]
        hall.set(decayS: space.decayS, dampingHz: space.dampingHz, preDelayMs: space.preDelayMs, mix: mix)
    }

    /// Last 512 strikes that sounded: (sample index, tube index).
    internal func debugEvents() -> [(sample: Int64, value: Int32)] {
        log.snapshot()
    }

    /// Frequency of tube `k` for the current rootHz.
    internal func debugTubeFrequency(_ k: Int, rootHz: Float) -> Float {
        rootHz * exp2f(degrees[k] / 12)
    }

    internal var debugTubeCount: Int { tubeCount }

    // MARK: - Events

    /// Strikes per second: 0.2 + 3.0 × wind² (0.4 → 0.68).
    private static func strikeRate(wind: Float) -> Float {
        0.2 + 3.0 * wind * wind
    }

    /// A Poisson event: schedule the main strike now and maybe a chain of 1–3 neighbouring tubes behind it.
    private func trigger(wind w: Float) {
        debugEventCount += 1
        let tube = min(Int(rng.uniform() * Float(tubeCount)), tubeCount - 1)
        var velocity = rng.range(0.3, 1.0) * (0.5 + 0.5 * w)
        enqueue(due: sampleClock, tube: tube, velocity: velocity)
        if rng.chance(0.3 + 0.4 * w) {
            let followUps = 1 + min(Int(rng.uniform() * 3), 2)
            var due = sampleClock
            var current = tube
            for _ in 0..<followUps {
                due += Int64((Double(rng.range(60, 250)) * 0.001 * sampleRate).rounded())
                let step = (rng.chance(0.5) ? 1 : -1) * (rng.chance(0.5) ? 1 : 2)
                current += step
                if current < 0 { current = -current }
                if current >= tubeCount { current = 2 * (tubeCount - 1) - current }
                current = min(max(current, 0), tubeCount - 1)
                velocity *= 0.7
                enqueue(due: due, tube: current, velocity: velocity)
            }
        }
    }

    /// Queues a strike, pushing it later until it is at least 60 ms away from the last strike and every pending one.
    /// Drops it when the queue is full (only possible in a storm of strikes).
    private func enqueue(due: Int64, tube: Int, velocity: Float) {
        guard pendingCount < ChimesEngine.pendingCapacity else { return }
        var t = max(due, lastStrike + minGap)
        var moved = true
        while moved {
            moved = false
            for j in 0..<pendingCount where abs(t - pendingDue[j]) < minGap {
                t = pendingDue[j] + minGap
                moved = true
            }
        }
        pendingDue[pendingCount] = t
        pendingTube[pendingCount] = tube
        pendingVelocity[pendingCount] = velocity
        pendingCount += 1
    }

    /// Makes one tube sound now.
    private func sound(tube: Int, velocity: Float) {
        lastStrike = sampleClock
        log.record(sampleClock, Int32(tube))
        let f = targets[Slot.rootHz] * exp2f(degrees[tube] / 12)
        let pan = tubePan[tube]
        if isBamboo {
            bank.addPartial(frequencyHz: f, amplitude: velocity, decayS: rng.range(0.3, 0.8), beatHz: 0, pan: pan)
            bank.addPartial(frequencyHz: f * 2.5, amplitude: 0.3 * velocity, decayS: 0.2, beatHz: 0, pan: pan)
            let i = knockCursor
            knockCursor = (knockCursor + 1) % ChimesEngine.knockVoices
            knocks[i].envelope.trigger(attackMs: 0.2, decayS: 0.005, peak: 1, sampleRate: sampleRate)
            knocks[i].filter.setBandpass(min(2 * f, Float(0.45 * sampleRate)), q: 3, sampleRate: sampleRate)
            let gains = Panner.gains(pan: pan)
            knocks[i].gainL = gains.left
            knocks[i].gainR = gains.right
            knocks[i].level = 0.3 * velocity
        } else {
            let tilt = sqrtf(520 / f)
            for k in 0..<4 {
                bank.addPartial(frequencyHz: f * metalRatio[k], amplitude: metalAmp[k] * velocity,
                                decayS: metalT60[k] * tilt, beatHz: 0, pan: pan)
            }
        }
    }
}
