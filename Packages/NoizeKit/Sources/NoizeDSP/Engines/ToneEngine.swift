import Foundation

/// Engine "tone": pure sine, binaural pair, isochronic pulses. Owner: noize-sound-tonal. Spec: docs/04c, section 5.
///
/// Variants: pure, binaural, isochronic. The oscillators are written here (Double phase, Double polynomial sine)
/// instead of `SineOsc`: pitch error is below 0.01 Hz for hours and harmonic distortion is far below −100 dB.
/// Tones are descriptive only: nothing here claims any effect on sleep, focus or health.
public final class ToneEngine: SoundGenerator {
    private enum Mode { case pure, binaural, isochronic }

    private enum Slot {
        static let carrier = 0
        static let beat = 1
    }

    /// RMS −26 dBFS sine: 10^(−26/20) × √2 ≈ 0.0709.
    private static let sineAmplitude: Double = pow(10, -26.0 / 20.0) * 2.0.squareRoot()
    /// Isochronic gate: mean g² = 0.375, so ×1/√0.375 keeps the RMS at −26 dBFS.
    private static let gateCompensation: Double = 1.0 / 0.375.squareRoot()
    private static let controlInterval = 64

    /// Everything that changes while rendering lives in one value: `render` works on a local copy
    /// (no exclusivity checks on class properties inside the sample loop) and stores it back at the end.
    private struct State {
        let mode: Mode
        let sampleRate: Double
        let nyquistLimitHz: Double
        let stepCoefficient: Double      // one-pole coefficient per `controlInterval` samples (50 ms time constant)
        let fadeLength: Int
        var logCarrier: Double           // smoothed log2(carrier)
        var beat: Double                 // smoothed beat in Hz
        var phaseL = 0.0
        var phaseR = 0.0
        var gatePhase = 0.0
        var incrementL = 0.0
        var incrementR = 0.0
        var incrementGate = 0.0
        var shelfL = 1.0
        var shelfR = 1.0
        var controlPhase = 0
        var fadeCount = 0
        var cycles = 0
        var settled = false              // smoothed values equal their targets: no control work until a target moves
        var appliedCarrier: Float = 0
        var appliedBeat: Float = 0

        init(mode: Mode, sampleRate: Double, carrier: Float, beat: Float) {
            self.mode = mode
            self.sampleRate = sampleRate
            nyquistLimitHz = 0.49 * sampleRate
            stepCoefficient = exp(-Double(ToneEngine.controlInterval) / (0.050 * sampleRate))
            fadeLength = max(1, Int((0.020 * sampleRate).rounded()))
            logCarrier = log2(min(Double(carrier), 0.49 * sampleRate))
            self.beat = Double(beat)
            updateIncrements()
        }

        /// Smooths the parameters (log2 carrier, beat) by one control step, then recomputes increments.
        mutating func advanceControl(carrierTarget: Float, beatTarget: Float) {
            if settled && carrierTarget == appliedCarrier && beatTarget == appliedBeat { return }
            appliedCarrier = carrierTarget
            appliedBeat = beatTarget
            let targetLog = log2(min(Double(carrierTarget), nyquistLimitHz))
            logCarrier = targetLog + stepCoefficient * (logCarrier - targetLog)
            if abs(logCarrier - targetLog) < 1e-12 { logCarrier = targetLog }
            let targetBeat = Double(beatTarget)
            beat = targetBeat + stepCoefficient * (beat - targetBeat)
            if abs(beat - targetBeat) < 1e-9 { beat = targetBeat }
            settled = logCarrier == targetLog && beat == targetBeat
            updateIncrements()
        }

        mutating func updateIncrements() {
            let carrier = exp2(logCarrier)
            switch mode {
            case .pure:
                incrementL = carrier / sampleRate
                incrementR = incrementL
                shelfL = ToneEngine.highFrequencyGain(carrier)
                shelfR = shelfL
            case .binaural:
                let fL = max(carrier - beat / 2, 0)
                let fR = min(carrier + beat / 2, nyquistLimitHz)
                incrementL = fL / sampleRate
                incrementR = fR / sampleRate
                shelfL = ToneEngine.highFrequencyGain(fL)
                shelfR = ToneEngine.highFrequencyGain(fR)
            case .isochronic:
                incrementL = carrier / sampleRate
                incrementR = incrementL
                incrementGate = beat / sampleRate
                shelfL = ToneEngine.highFrequencyGain(carrier)
                shelfR = shelfL
            }
        }

        /// Renders `n` samples (never crossing a control step) with the hot state held in locals.
        mutating func run(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
            var pL = phaseL, pR = phaseR, gatePosition = gatePhase
            let iL = incrementL, iR = incrementR, iGate = incrementGate
            let hL = shelfL, hR = shelfR
            var fade = fadeCount
            var completed = 0
            let amplitude = ToneEngine.sineAmplitude
            let compensation = ToneEngine.gateCompensation
            let fadeScale = Double.pi / Double(fadeLength)
            let fadeEnd = fadeLength
            for i in 0..<n {
                var l: Double
                var r: Double
                switch mode {
                case .pure:
                    l = ToneEngine.sinCycle(pL) * hL
                    r = l
                case .binaural:
                    l = ToneEngine.sinCycle(pL) * hL
                    r = ToneEngine.sinCycle(pR) * hR
                case .isochronic:
                    let gate = ToneEngine.gate(gatePosition) * compensation
                    l = ToneEngine.sinCycle(pL) * hL * gate
                    r = l
                    gatePosition += iGate
                    if gatePosition >= 1 {
                        gatePosition -= 1
                        completed += 1
                    }
                }
                pL += iL
                if pL >= 1 { pL -= 1 }
                pR += iR
                if pR >= 1 { pR -= 1 }
                var gain = amplitude
                if fade < fadeEnd {
                    gain *= 0.5 - 0.5 * cos(fadeScale * Double(fade))
                    fade += 1
                }
                left[i] = SoftClip.ceiling(Float(l * gain))
                right[i] = SoftClip.ceiling(Float(r * gain))
            }
            phaseL = pL
            phaseR = pR
            gatePhase = gatePosition
            fadeCount = fade
            cycles += completed
        }
    }

    private let targets: UnsafeMutablePointer<Float>
    private var state: State

    /// Completed isochronic gate cycles (0 for the other variants).
    internal var debugEventCount: Int { state.cycles }

    public init(config: GeneratorConfig) {
        let mode: Mode
        switch config.variant {
        case "binaural": mode = .binaural
        case "isochronic": mode = .isochronic
        default: mode = .pure
        }
        let sampleRate = max(config.sampleRate, 1)
        targets = UnsafeMutablePointer<Float>.allocate(capacity: 2)
        targets[Slot.carrier] = min(max(config.value("carrierHz", 432), 20), 20_000)
        targets[Slot.beat] = min(max(config.value("beatHz", 10), 0.5), 40)
        state = State(mode: mode, sampleRate: sampleRate, carrier: targets[Slot.carrier], beat: targets[Slot.beat])
    }

    deinit {
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "carrierHz": targets[Slot.carrier] = min(max(value, 20), 20_000)
        case "beatHz": targets[Slot.beat] = min(max(value, 0.5), 40)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var s = state
        let carrierTarget = targets[Slot.carrier]
        let beatTarget = targets[Slot.beat]
        var done = 0
        while done < frameCount {
            if s.controlPhase == 0 { s.advanceControl(carrierTarget: carrierTarget, beatTarget: beatTarget) }
            let n = min(frameCount - done, ToneEngine.controlInterval - s.controlPhase)
            s.run(left + done, right + done, n)
            s.controlPhase = (s.controlPhase + n) & (ToneEngine.controlInterval - 1)
            done += n
        }
        state = s
    }

    public func reset() {
        let carrier = min(max(targets[Slot.carrier], 20), 20_000)
        state = State(mode: state.mode, sampleRate: state.sampleRate, carrier: carrier, beat: targets[Slot.beat])
    }

    /// Smoothed value of a parameter (carrierHz in Hz, beatHz in Hz).
    internal func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "carrierHz": return Float(exp2(state.logCarrier))
        case "beatHz": return Float(state.beat)
        default: return 0
        }
    }

    // MARK: - Maths

    /// 0 dB up to 12 kHz, then linear in log frequency down to −6 dB at 20 kHz.
    @inline(__always)
    private static func highFrequencyGain(_ hz: Double) -> Double {
        guard hz > 12_000 else { return 1 }
        let octaves = log2(min(hz, 20_000) / 12_000) / log2(20_000.0 / 12_000.0)
        return pow(10, -6 * octaves / 20)
    }

    /// Isochronic gate over one cycle: raised-cosine rise [0, 0.1), on [0.1, 0.4), fall [0.4, 0.5), off after.
    @inline(__always)
    private static func gate(_ theta: Double) -> Double {
        if theta < 0.1 { return 0.5 - 0.5 * cos(Double.pi * theta / 0.1) }
        if theta < 0.4 { return 1 }
        if theta < 0.5 { return 0.5 + 0.5 * cos(Double.pi * (theta - 0.4) / 0.1) }
        return 0
    }

    /// sin(2π · p) for p in [0, 1), Double precision (error below 1e-9, far under the Float output resolution).
    @inline(__always)
    static func sinCycle(_ p: Double) -> Double {
        let y: Double
        if p < 0.25 {
            y = p
        } else if p < 0.75 {
            y = 0.5 - p
        } else {
            y = p - 1
        }
        let t = y * (2 * Double.pi)
        let t2 = t * t
        // Taylor series up to t^13 on |t| ≤ π/2: truncation error ≤ 7e-10.
        var s = (-1.0 / 39_916_800.0).addingProduct(1.0 / 6_227_020_800.0, t2)
        s = (1.0 / 362_880.0).addingProduct(s, t2)
        s = (-1.0 / 5_040.0).addingProduct(s, t2)
        s = (1.0 / 120.0).addingProduct(s, t2)
        s = (-1.0 / 6.0).addingProduct(s, t2)
        s = (1.0).addingProduct(s, t2)
        return t * s
    }
}
