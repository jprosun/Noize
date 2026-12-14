import Foundation

/// Giọng chuông và âm báo dùng cho BellNode (chuông thiền, chuông Pomodoro, âm báo bài thở, nghe thử chuông).
/// Chủ sở hữu: noize-sound-tonal. Spec: docs/04c-AM-THIEN-VA-NHAC.md, section 6.
///
/// `strike` and `cue` are called on the render thread right before `render`; everything is preallocated in `init`.
/// `render(addingTo:)` ADDS the voice's own (soft-limited) sound to the buffers, never overwrites.
/// The bells (all four kinds) ring in a wide `HallReverb` (wave 5: bells need space); the breathing cues, the hold cue
/// and the tick stay dry so they keep their level and stop when they end.
public final class BellVoice {
    /// Mã loại chuông (khớp NoizeCore.BellKind: singing_bowl, temple_bell, gong, chime).
    public enum Kind {
        public static let singingBowl: Int32 = 0
        public static let templeBell: Int32 = 1
        public static let gong: Int32 = 2
        public static let chime: Int32 = 3
    }

    /// Mã âm báo (khớp NoizeAudio.CueSound: breatheIn, breatheOut, hold, tick).
    public enum Cue {
        public static let breatheIn: Int32 = 0
        public static let breatheOut: Int32 = 1
        public static let hold: Int32 = 2
        public static let tick: Int32 = 3
    }

    public let sampleRate: Double

    // MARK: Levels (measured with BellVoiceTests so that velocity 1 meets the targets in 04c section 6)

    /// Output gain per bell kind 0…3 at velocity 1 (applied to partials and mallet together).
    /// With the hall (dry level made up for the equal-power mix, wet tail on top; was 0.36, 0.33, 0.21, 0.235 dry);
    /// the bowl's gain is for its 165 Hz root.
    private static let kindGains: [Float] = [0.370, 0.415, 0.246, 0.245]
    /// Hall of the bells: long (T60 4.5 s), wide, 24 ms pre-delay; the dry strike keeps its attack.
    static let hallDecaySeconds: Float = 4.5
    static let hallDampingHz: Float = 4_000
    static let hallPreDelayMs: Float = 24
    static let hallMix: Float = 0.42
    private static let breatheGain: Float = 0.144
    private static let holdGain: Float = 0.627
    private static let tickGain: Float = 2.54

    private static let chunk = 1024
    private static let chimeRatios: [Float] = [1, 2.756, 5.404, 8.933]
    private static let chimeAmps: [Float] = [1, 0.15, 0.05, 0.01]
    private static let chimeT60: [Float] = [2.5, 1.2, 0.6, 0.3]

    private struct GlideVoice {
        var fundamental: SineOsc
        var octave: SineOsc
        var active = false
        var age = 0
        var startHz: Float = 220
        var endHz: Float = 330
    }

    private struct TickVoice {
        var noise: WhiteNoise
        var sine: SineOsc
        var noiseEnvelope = ExpDecay()
        var sineEnvelope = ExpDecay()
        var filter = Biquad()
    }

    private let recipe = BellRecipe()
    private let bank: PartialBank
    private let gongBank: PartialBank
    /// Hold cue partials (dry, outside the hall).
    private let cueBank: PartialBank
    private let hall: HallReverb
    /// Frames the hall has had no input; it stops (and is cleared) after `hall.tailFrames`.
    private var hallIdle = Int.max
    private let malletMain: BellMallet
    private let malletGong: BellMallet
    private var bloom: GongBloom
    private var rng: Rng

    private let scratchL: UnsafeMutablePointer<Float>
    private let scratchR: UnsafeMutablePointer<Float>
    private let scratchGongL: UnsafeMutablePointer<Float>
    private let scratchGongR: UnsafeMutablePointer<Float>

    // Chime second-note queue (4 slots): due sample (Int64.max = free), velocity.
    private let chimeDue: UnsafeMutablePointer<Int64>
    private let chimeVelocity: UnsafeMutablePointer<Float>
    private let chimeFrequency: UnsafeMutablePointer<Float>
    private let chimeTable: UnsafeMutablePointer<Float>     // ratios, amps, T60 (4 each)
    private let kindGain: UnsafeMutablePointer<Float>
    private let holdTable: UnsafeMutablePointer<Float>      // ratios, amps, T60 (3 each)
    private var chimePending = 0

    private let glide: UnsafeMutablePointer<GlideVoice>
    private var glideCursor = 0
    private let ticks: UnsafeMutablePointer<TickVoice>
    private var tickCursor = 0
    private let glideLength: Int
    private var clock: Int64 = 0
    private var controlPhase = 0

    public init(sampleRate: Double) {
        self.sampleRate = max(sampleRate, 1)
        let fs = self.sampleRate
        bank = PartialBank(capacity: 128, sampleRate: fs)
        gongBank = PartialBank(capacity: 96, sampleRate: fs)
        cueBank = PartialBank(capacity: 12, sampleRate: fs)
        hall = HallReverb(sampleRate: fs, seed: 0x4841_4C4C_564F_4943)
        hall.set(decayS: BellVoice.hallDecaySeconds, dampingHz: BellVoice.hallDampingHz,
                 preDelayMs: BellVoice.hallPreDelayMs, mix: BellVoice.hallMix)
        malletMain = BellMallet(voices: 3, sampleRate: fs, seed: 0x4D41_4C4C_4D41_494E)
        malletGong = BellMallet(voices: 3, sampleRate: fs, seed: 0x4D41_4C4C_474F_4E47)
        bloom = GongBloom(sampleRate: fs, seed: 0x424C_4F4F_4D00_0001)
        rng = Rng(seed: 0x4245_4C4C_564F_4943)
        glideLength = Int((1.2 * fs).rounded())
        scratchL = .allocate(capacity: BellVoice.chunk)
        scratchR = .allocate(capacity: BellVoice.chunk)
        scratchGongL = .allocate(capacity: BellVoice.chunk)
        scratchGongR = .allocate(capacity: BellVoice.chunk)
        for p in [scratchL, scratchR, scratchGongL, scratchGongR] { p.initialize(repeating: 0, count: BellVoice.chunk) }

        chimeDue = .allocate(capacity: 4)
        chimeDue.initialize(repeating: Int64.max, count: 4)
        chimeVelocity = .allocate(capacity: 4)
        chimeVelocity.initialize(repeating: 0, count: 4)
        chimeFrequency = .allocate(capacity: 4)
        chimeFrequency.initialize(repeating: 0, count: 4)
        chimeTable = .allocate(capacity: 12)
        for k in 0..<4 {
            chimeTable[k] = BellVoice.chimeRatios[k]
            chimeTable[4 + k] = BellVoice.chimeAmps[k]
            chimeTable[8 + k] = BellVoice.chimeT60[k]
        }
        kindGain = .allocate(capacity: 4)
        for k in 0..<4 { kindGain[k] = BellVoice.kindGains[k] }
        holdTable = .allocate(capacity: 9)
        let holdRatios: [Float] = [1, 2.756, 5.404]
        let holdAmps: [Float] = [1, 0.35, 0.12]
        let holdT60: [Float] = [1.2, 0.6, 0.3]
        for k in 0..<3 {
            holdTable[k] = holdRatios[k]
            holdTable[3 + k] = holdAmps[k]
            holdTable[6 + k] = holdT60[k]
        }

        glide = .allocate(capacity: 2)
        ticks = .allocate(capacity: 2)
        for k in 0..<2 {
            (glide + k).initialize(to: GlideVoice(fundamental: SineOsc(sampleRate: fs), octave: SineOsc(sampleRate: fs)))
            (ticks + k).initialize(to: TickVoice(noise: WhiteNoise(seed: 0x5449_434B_0000 + UInt64(k)),
                                                 sine: SineOsc(sampleRate: fs)))
            ticks[k].filter.setBandpass(2_500, q: 1.2, sampleRate: fs)
        }
    }

    deinit {
        for p in [scratchL, scratchR, scratchGongL, scratchGongR] { p.deallocate() }
        chimeDue.deallocate()
        chimeVelocity.deallocate()
        chimeFrequency.deallocate()
        chimeTable.deallocate()
        kindGain.deallocate()
        holdTable.deallocate()
        glide.deinitialize(count: 2)
        glide.deallocate()
        ticks.deinitialize(count: 2)
        ticks.deallocate()
    }

    /// Luồng render. kind: 0 singing_bowl, 1 temple_bell, 2 gong, 3 chime.
    public func strike(kind: Int32, velocity: Float) {
        let v = min(max(velocity.isFinite ? velocity : 1, 0), 1)
        guard v > 0 else { return }
        switch kind {
        case Kind.singingBowl, Kind.templeBell:
            let k = Int(kind)
            // Wave 5: the bowl rings at 165 Hz (was 220), a warmer, lower bowl (owner feedback and the SoundAsleep
            // study: bowls were heard as too high); a fourth below the 220 Hz breathing cue.
            let root: Float = kind == Kind.singingBowl ? 165 : 82
            recipe.strike(kind: k, rootHz: root, velocity: v * kindGain[k], bank: bank, rng: &rng)
            malletMain.trigger(kind: k, velocity: v * kindGain[k])
        case Kind.gong:
            recipe.strike(kind: BellRecipe.gong, rootHz: 70, velocity: v * kindGain[2], bank: gongBank, rng: &rng)
            malletGong.trigger(kind: BellRecipe.gong, velocity: v * kindGain[2])
            bloom.restart(velocity: v * kindGain[2])      // the shimmer follows the same output level as the partials
        case Kind.chime:
            addChimeNote(frequency: 1_046.5, velocity: v)
            queueChimeNote(frequency: 784, velocity: v, delaySeconds: 0.140)
        default:
            break
        }
    }

    /// Luồng render. cue: 0 breatheIn, 1 breatheOut, 2 hold, 3 tick.
    public func cue(_ cue: Int32) {
        let fs = sampleRate
        switch cue {
        case Cue.breatheIn, Cue.breatheOut:
            let i = glideCursor
            glideCursor = (glideCursor + 1) & 1
            glide[i].fundamental = SineOsc(sampleRate: fs)
            glide[i].octave = SineOsc(sampleRate: fs)
            glide[i].age = 0
            glide[i].startHz = cue == Cue.breatheIn ? 220 : 330
            glide[i].endHz = cue == Cue.breatheIn ? 330 : 220
            glide[i].active = true
        case Cue.hold:
            for k in 0..<3 {
                cueBank.addPartial(frequencyHz: 660 * holdTable[k], amplitude: holdTable[3 + k] * 0.2 * BellVoice.holdGain,
                                   decayS: holdTable[6 + k], beatHz: 0, pan: 0)
            }
        case Cue.tick:
            let i = tickCursor
            tickCursor = (tickCursor + 1) & 1
            ticks[i].noiseEnvelope.trigger(attackMs: 0.1, decayS: 0.002, peak: 1, sampleRate: fs)
            ticks[i].sine = SineOsc(sampleRate: fs)
            ticks[i].sine.setFrequency(1_800)
            ticks[i].sineEnvelope.trigger(attackMs: 0.1, decayS: 0.001, peak: 1, sampleRate: fs)
        default:
            break
        }
    }

    /// Luồng render. CỘNG vào left, right (khác SoundGenerator là ghi đè).
    public func render(addingTo left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        guard frameCount > 0, !isSilent else {
            if frameCount > 0 { clock += Int64(frameCount) }
            return
        }
        var done = 0
        while done < frameCount {
            var n = min(frameCount - done, BellVoice.chunk)
            // Second chime note: split the chunk at its due sample.
            if chimePending > 0 { fireDueChimeNotes(); n = min(n, nextChimeGap()) }
            renderChunk(left + done, right + done, n)
            clock += Int64(n)
            done += n
        }
    }

    /// True when nothing is sounding: no partials, no queued chime note, no cue or tick, no mallet or shimmer tail,
    /// and the hall tail has died away.
    public var isSilent: Bool {
        if bank.activeCount > 0 || gongBank.activeCount > 0 || cueBank.activeCount > 0 || chimePending > 0 { return false }
        if hallIdle < hall.tailFrames { return false }
        if glide[0].active || glide[1].active { return false }
        if ticks[0].noiseEnvelope.isActive || ticks[0].sineEnvelope.isActive { return false }
        if ticks[1].noiseEnvelope.isActive || ticks[1].sineEnvelope.isActive { return false }
        if malletMain.isActive || malletGong.isActive || bloom.isShimmerActive { return false }
        return true
    }

    // MARK: - Chime

    private func addChimeNote(frequency: Float, velocity: Float) {
        let gain = velocity * kindGain[3]
        for k in 0..<4 {
            bank.addPartial(frequencyHz: frequency * chimeTable[k], amplitude: chimeTable[4 + k] * gain,
                            decayS: chimeTable[8 + k], beatHz: 0, pan: 0)
        }
    }

    private func queueChimeNote(frequency: Float, velocity: Float, delaySeconds: Double) {
        for k in 0..<4 where chimeDue[k] == Int64.max {
            chimeDue[k] = clock + Int64((delaySeconds * sampleRate).rounded())
            chimeVelocity[k] = velocity
            chimeFrequency[k] = frequency
            chimePending += 1
            return
        }
    }

    private func fireDueChimeNotes() {
        for k in 0..<4 where chimeDue[k] != Int64.max && chimeDue[k] <= clock {
            addChimeNote(frequency: chimeFrequency[k], velocity: chimeVelocity[k])
            chimeDue[k] = Int64.max
            chimePending -= 1
        }
    }

    /// Samples until the earliest queued chime note (at least 1).
    private func nextChimeGap() -> Int {
        var gap = Int.max
        for k in 0..<4 where chimeDue[k] != Int64.max {
            gap = min(gap, Int(max(chimeDue[k] - clock, 1)))
        }
        return gap
    }

    // MARK: - Rendering

    private func renderChunk(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let l = scratchL
        let r = scratchR
        l.update(repeating: 0, count: n)
        r.update(repeating: 0, count: n)
        let hallFed = bank.activeCount > 0 || gongBank.activeCount > 0 || malletMain.isActive || malletGong.isActive
            || bloom.isShimmerActive
        bank.render(addingTo: l, right: r, frameCount: n)

        // Gong path (own bank so the bloom filter only colours gongs).
        let gongActive = gongBank.activeCount > 0 || malletGong.isActive || bloom.isShimmerActive
        if gongActive {
            scratchGongL.update(repeating: 0, count: n)
            scratchGongR.update(repeating: 0, count: n)
            gongBank.render(addingTo: scratchGongL, right: scratchGongR, frameCount: n)
            var bloom = self.bloom
            var phase = controlPhase
            for i in 0..<n {
                if phase == 0 { bloom.updateControl() }
                phase = (phase + 1) & 31
                let thump = malletGong.next()
                let (gl, gr) = bloom.process(scratchGongL[i] + thump, scratchGongR[i] + thump)
                l[i] += gl
                r[i] += gr
            }
            self.bloom = bloom
        }
        controlPhase = (controlPhase + n) & 31

        if malletMain.isActive {
            for i in 0..<n {
                let thump = malletMain.next()
                l[i] += thump
                r[i] += thump
            }
        }
        // The bells into the hall; it runs on for its tail after the last input, then is cleared and skipped.
        if hallFed {
            hallIdle = 0
            hall.process(left: l, right: r, frameCount: n)
        } else if hallIdle < hall.tailFrames {
            hall.process(left: l, right: r, frameCount: n)
            hallIdle += n
            if hallIdle >= hall.tailFrames { hall.reset() }
        }
        // Dry cues.
        cueBank.render(addingTo: l, right: r, frameCount: n)
        if glide[0].active || glide[1].active { addGlide(l, r, n) }
        if ticks[0].noiseEnvelope.isActive || ticks[0].sineEnvelope.isActive
            || ticks[1].noiseEnvelope.isActive || ticks[1].sineEnvelope.isActive {
            addTicks(l, r, n)
        }
        for i in 0..<n {
            left[i] += SoftClip.ceiling(l[i])
            right[i] += SoftClip.ceiling(r[i])
        }
    }

    /// breatheIn / breatheOut: one sine gliding exponentially between 220 and 330 Hz plus a quiet octave,
    /// raised-cosine envelope (0.25 s up, hold, 0.35 s down, 1.2 s in total).
    private func addGlide(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        let total = glideLength
        let up = Int((0.25 * sampleRate).rounded())
        let down = Int((0.35 * sampleRate).rounded())
        for v in 0..<2 where glide[v].active {
            var voice = glide[v]
            for i in 0..<n {
                if voice.age & 7 == 0 {
                    let progress = Float(voice.age) / Float(total)
                    let f = voice.startHz * powf(voice.endHz / voice.startHz, progress)
                    voice.fundamental.setFrequency(f)
                    voice.octave.setFrequency(2 * f)
                }
                var envelope: Float = 1
                if voice.age < up {
                    envelope = 0.5 - 0.5 * cosf(Float.pi * Float(voice.age) / Float(up))
                } else if voice.age >= total - down {
                    envelope = 0.5 + 0.5 * cosf(Float.pi * Float(voice.age - (total - down)) / Float(down))
                }
                let s = (voice.fundamental.next() + 0.25 * voice.octave.next()) * envelope * BellVoice.breatheGain
                l[i] += s
                r[i] += s
                voice.age += 1
                if voice.age >= total {
                    voice.active = false
                    break
                }
            }
            glide[v] = voice
        }
    }

    /// tick: a short noise burst through a 2.5 kHz bandpass plus a very short 1.8 kHz blip.
    private func addTicks(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        for v in 0..<2 {
            var voice = ticks[v]
            if !(voice.noiseEnvelope.isActive || voice.sineEnvelope.isActive) { continue }
            for i in 0..<n {
                var s: Float = 0
                if voice.noiseEnvelope.isActive {
                    s += voice.filter.process(voice.noise.next() * voice.noiseEnvelope.next()) * 0.06
                }
                if voice.sineEnvelope.isActive {
                    s += voice.sine.next() * voice.sineEnvelope.next() * 0.03
                }
                s *= BellVoice.tickGain
                l[i] += s
                r[i] += s
            }
            ticks[v] = voice
        }
    }
}
