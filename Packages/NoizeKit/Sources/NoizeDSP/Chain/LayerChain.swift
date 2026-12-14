import Foundation
import CNoizeAtomics

/// Processing chain of one layer:
/// generator → per-layer low cut, high cut → volume, pan, mute (smoothed) → "animate" → loudness calibration → master fade.
///
/// Owner: noize-dsp. Spec: docs/03-AM-THANH.md section 9.
/// Setters run on the main thread and only write target values into preallocated cells;
/// `render` runs on the render thread, smooths everything per sample and never allocates, locks or logs.
public final class LayerChain: @unchecked Sendable {
    public let generator: SoundGenerator
    public let sampleRate: Double
    private let shared: SharedEngineState
    private let calibration: Float
    private let maxFrames: Int

    /// Main → render targets and render → main flags, one aligned Float each.
    private let cells: UnsafeMutablePointer<Float>
    private let state: UnsafeMutablePointer<RenderState>

    // Cell indices.
    private static let volumeCell = 0
    private static let panCell = 1
    private static let mutedCell = 2
    private static let lowCutCell = 3
    private static let highCutCell = 4
    private static let animateCell = 5
    private static let removalSecondsCell = 6
    private static let removalRequestedCell = 7
    private static let removalFinishedCell = 8
    private static let cellCount = 9

    /// Butterworth 4th order = two biquads at the same frequency with these Q values (−3 dB at the cutoff).
    static let butterworthQ1: Float = 0.541_196_1
    static let butterworthQ2: Float = 1.306_563
    static let lowCutBypassHz: Float = 20.5
    static let crossfadeFrames: Float = 256
    static let controlInterval = 32

    /// Creates a chain. Uses animate seed 0; prefer `init(…, seed:)` with the layer seed.
    public convenience init(generator: SoundGenerator, sampleRate: Double, maxFrames: Int, calibrationGainDb: Float,
                            shared: SharedEngineState) {
        self.init(generator: generator, sampleRate: sampleRate, maxFrames: maxFrames,
                  calibrationGainDb: calibrationGainDb, shared: shared, seed: 0)
    }

    /// `seed` is the layer seed (docs/05): the "animate" random walk uses `seed ^ 0xA5A5`.
    public init(generator: SoundGenerator, sampleRate: Double, maxFrames: Int, calibrationGainDb: Float,
                shared: SharedEngineState, seed: UInt64) {
        self.generator = generator
        self.sampleRate = max(sampleRate, 1)
        self.shared = shared
        self.calibration = powf(10, calibrationGainDb / 20)
        self.maxFrames = max(maxFrames, 1)
        cells = UnsafeMutablePointer<Float>.allocate(capacity: LayerChain.cellCount)
        cells.initialize(repeating: 0, count: LayerChain.cellCount)
        cells[LayerChain.volumeCell] = 0.5
        cells[LayerChain.lowCutCell] = 20
        cells[LayerChain.highCutCell] = 20_000
        state = UnsafeMutablePointer<RenderState>.allocate(capacity: 1)
        state.initialize(to: RenderState(sampleRate: self.sampleRate, seed: seed))
    }

    deinit {
        state.deinitialize(count: 1)
        state.deallocate()
        cells.deallocate()
    }

    // MARK: Main thread

    /// 0…1; the chain applies the curve `gain = v²`.
    public func setVolume(_ value: Float) { cells[LayerChain.volumeCell] = LayerChain.clamp(value, 0, 1) }
    /// −1 (left) … 1 (right), balance law.
    public func setPan(_ value: Float) { cells[LayerChain.panCell] = LayerChain.clamp(value, -1, 1) }
    public func setMuted(_ value: Bool) { cells[LayerChain.mutedCell] = value ? 1 : 0 }
    /// 20…2000 Hz; 20 = off.
    public func setLowCut(_ hz: Float) { cells[LayerChain.lowCutCell] = LayerChain.clamp(hz, 20, 2000) }
    /// 200…20 000 Hz; 20 000 = off.
    public func setHighCut(_ hz: Float) { cells[LayerChain.highCutCell] = LayerChain.clamp(hz, 200, 20_000) }
    /// 0…1; 0 = off. Slow random level drift of up to ±6 dB.
    public func setAnimate(_ amount: Float) { cells[LayerChain.animateCell] = LayerChain.clamp(amount, 0, 1) }
    /// Forwards a sound-specific parameter to the generator.
    public func setParameter(_ key: String, value: Float) { generator.setParameter(key, value: value) }

    /// Starts a linear fade to 0 to remove the layer. When done, `isFinishedRemoving` becomes true.
    public func beginRemoval(fadeSeconds: Float) {
        cells[LayerChain.removalSecondsCell] = fadeSeconds.isFinite ? max(fadeSeconds, 0) : 0
        noize_fence_release()
        cells[LayerChain.removalRequestedCell] = 1
    }

    public var isFinishedRemoving: Bool {
        let requested = cells[LayerChain.removalRequestedCell] == 1
        noize_fence_acquire()
        return requested && cells[LayerChain.removalFinishedCell] == 1
    }

    // MARK: Render thread

    /// `sampleTime` is the continuous clock returned by `SharedEngineState.beginBlock` for the block's first frame.
    /// Pan is a balance law: each channel only gets its own gain, left is never mixed into right (keeps binaural).
    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int, sampleTime: Double) {
        var offset = 0
        while offset < frameCount {
            let n = min(frameCount - offset, maxFrames)
            renderChunk(left: left + offset, right: right + offset, frameCount: n, sampleTime: sampleTime + Double(offset))
            offset += n
        }
    }

    // MARK: Private

    private func renderChunk(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount n: Int,
                             sampleTime: Double) {
        var st = state.pointee
        let fs = Float(sampleRate)

        // Targets for this chunk.
        let volume = cells[LayerChain.volumeCell]
        let muted = cells[LayerChain.mutedCell] != 0
        let layerTarget: Float = muted ? 0 : volume * volume
        let pan = Panner.gains(pan: cells[LayerChain.panCell])
        let panLeftTarget = min(1, pan.left * 1.414_213_6)
        let panRightTarget = min(1, pan.right * 1.414_213_6)
        st.lowCutTarget = cells[LayerChain.lowCutCell]
        st.highCutTarget = cells[LayerChain.highCutCell]
        st.animateTarget = cells[LayerChain.animateCell]
        if !st.removing && cells[LayerChain.removalRequestedCell] == 1 {
            noize_fence_acquire()
            let seconds = cells[LayerChain.removalSecondsCell]
            st.removing = true
            st.removalStep = seconds * fs >= 1 ? 1 / (seconds * fs) : 1
        }

        // Master gain, linearly interpolated over the chunk; continuous with the previous chunk.
        let g0: Float
        if st.hasRendered && sampleTime == st.lastEnd {
            g0 = st.lastG1
        } else {
            g0 = shared.gain(atSample: sampleTime)
        }
        let g1 = shared.gain(atSample: sampleTime + Double(n))
        let masterSilent = g0 == 0 && g1 == 0 && st.lastMasterSilent
        st.lastMasterSilent = g0 == 0 && g1 == 0
        st.lastG1 = g1
        st.lastEnd = sampleTime + Double(n)
        st.hasRendered = true

        let layerSilent = st.finished || (layerTarget == 0 && st.silentFrames >= st.fadeInLength)
        let audible = !(masterSilent || layerSilent)
        if audible {
            generator.render(left: left, right: right, frameCount: n)
            st.generatorCalls &+= 1
        }

        let gStep = (g1 - g0) / Float(n)
        let calibration = self.calibration
        // Steady state (smoothers at an exact fixed point, no fade, no removal, no cut filter and none about to
        // start): the same arithmetic as the general loop below without the per-sample smoother updates, bit for bit.
        let edge = Float(min(19_900, 0.45 * sampleRate))
        if audible && !st.removing && st.fadeInCount >= st.fadeInLength && !st.lowEnabled && !st.highEnabled
            && st.lowCutTarget <= LayerChain.lowCutBypassHz && st.highCutTarget >= edge
            && st.layerSmoother.isSettled(at: layerTarget) && st.panLeft.isSettled(at: panLeftTarget)
            && st.panRight.isSettled(at: panRightTarget) {
            let fadeIn: Float = 1
            let envelope = st.layerSmoother.current * fadeIn * st.removalLevel
            let panLeft = st.panLeft.current, panRight = st.panRight.current
            if envelope < 1e-6 {
                st.silentFrames = st.silentFrames > Int.max - n ? Int.max : st.silentFrames + n
            } else {
                st.silentFrames = 0
            }
            // Runs end on control-tick boundaries, so the tick happens at the same frames as in the loop below.
            let interval = LayerChain.controlInterval
            var i = 0
            while i < n {
                let phase = Int(st.frame & Int64(interval - 1))
                if phase == 0 { LayerChain.controlTick(&st, sampleRate: sampleRate) }
                let end = min(n, i + interval - phase)
                var animateGain = st.animateGain
                let animateStep = st.animateStep
                for j in i..<end {
                    animateGain += animateStep
                    let master = g0 + gStep * Float(j)
                    let g = envelope * animateGain * calibration * master
                    left[j] = left[j] * (panLeft * g)
                    right[j] = right[j] * (panRight * g)
                }
                st.animateGain = animateGain
                st.frame += Int64(end - i)
                i = end
            }
            state.pointee = st
            return
        }
        for i in 0..<n {
            if st.frame & Int64(LayerChain.controlInterval - 1) == 0 {
                LayerChain.controlTick(&st, sampleRate: sampleRate)
            }
            st.frame += 1

            // Layer gain: v² and mute (smoothed), fade in, removal, animate, calibration.
            let smoothed = st.layerSmoother.next(layerTarget)
            var fadeIn: Float = 1
            if st.fadeInCount < st.fadeInLength {
                st.fadeInCount += 1
                fadeIn = Float(st.fadeInCount) / Float(st.fadeInLength)
            }
            if st.removing && st.removalLevel > 0 {
                st.removalLevel -= st.removalStep
                if st.removalLevel <= 0 {
                    st.removalLevel = 0
                    st.finished = true
                }
            }
            let envelope = smoothed * fadeIn * st.removalLevel
            if envelope < 1e-6 {
                if st.silentFrames < Int.max { st.silentFrames += 1 }
            } else {
                st.silentFrames = 0
            }
            st.animateGain += st.animateStep
            let master = g0 + gStep * Float(i)
            let g = envelope * st.animateGain * calibration * master
            let gl = st.panLeft.next(panLeftTarget) * g
            let gr = st.panRight.next(panRightTarget) * g

            guard audible else {
                left[i] = 0
                right[i] = 0
                continue
            }
            var l = left[i]
            var r = right[i]
            if st.lowEnabled {
                let fl = st.lowL2.process(st.lowL1.process(l))
                let fr = st.lowR2.process(st.lowR1.process(r))
                LayerChain.stepMix(&st.lowMix, direction: st.lowMixDirection)
                l += (fl - l) * st.lowMix
                r += (fr - r) * st.lowMix
            }
            if st.highEnabled {
                let fl = st.highL2.process(st.highL1.process(l))
                let fr = st.highR2.process(st.highR1.process(r))
                LayerChain.stepMix(&st.highMix, direction: st.highMixDirection)
                l += (fl - l) * st.highMix
                r += (fr - r) * st.highMix
            }
            left[i] = l * gl
            right[i] = r * gr
        }

        if st.finished && cells[LayerChain.removalFinishedCell] == 0 {
            noize_fence_release()
            cells[LayerChain.removalFinishedCell] = 1
        }
        state.pointee = st
    }

    @inline(__always)
    private static func stepMix(_ mix: inout Float, direction: Float) {
        if direction > 0 {
            if mix < 1 { mix = min(1, mix + 1 / crossfadeFrames) }
        } else if mix > 0 {
            mix = max(0, mix - 1 / crossfadeFrames)
        }
    }

    /// Every 32 frames (absolute frame index): animate walk, cutoff smoothing in log2 domain, filter coefficients,
    /// bypass and crossfade decisions.
    private static func controlTick(_ st: inout RenderState, sampleRate: Double) {
        // Animate: dB = (2w − 1) × 6 × amount, interpolated linearly to the next tick.
        let w = st.walk.next()
        let amount = st.animateSmoother.next(st.animateTarget)
        let target = powf(10, (2 * w - 1) * 6 * amount / 20)
        st.animateStep = (target - st.animateGain) / Float(controlInterval)

        // Low cut. log2f only when the target changes (same input, same result).
        if !(st.lowCutTarget == st.lowLogSource) {
            st.lowLogSource = st.lowCutTarget
            st.lowLogTarget = log2f(st.lowCutTarget)
        }
        let lowTarget = st.lowLogTarget
        if !st.lowEnabled {
            if st.lowCutTarget > lowCutBypassHz {
                st.lowEnabled = true
                st.lowMix = 0
                st.lowMixDirection = 1
                st.lowL1.reset(); st.lowL2.reset(); st.lowR1.reset(); st.lowR2.reset()
                st.lowLogSmoother.snap(log2f(20))
                st.lowDesignedLog = .nan
            }
        }
        if st.lowEnabled {
            var current = st.lowLogSmoother.next(lowTarget)
            if abs(current - lowTarget) < 1e-4 {
                st.lowLogSmoother.snap(lowTarget)
                current = lowTarget
            }
            if !(abs(current - st.lowDesignedLog) < 1e-5) {
                designLowCut(&st, hz: exp2f(current), sampleRate: sampleRate)
                st.lowDesignedLog = current
            }
            let off = st.lowCutTarget <= lowCutBypassHz && exp2f(current) <= lowCutBypassHz
            st.lowMixDirection = off ? -1 : 1
            if off && st.lowMix <= 0 { st.lowEnabled = false }
        }

        // High cut.
        let edge = Float(min(19_900, 0.45 * sampleRate))
        let highClamped = min(st.highCutTarget, edge)
        if !(highClamped == st.highLogSource) {
            st.highLogSource = highClamped
            st.highLogTarget = log2f(highClamped)
        }
        let highTarget = st.highLogTarget
        if !st.highEnabled {
            if st.highCutTarget < edge {
                st.highEnabled = true
                st.highMix = 0
                st.highMixDirection = 1
                st.highL1.reset(); st.highL2.reset(); st.highR1.reset(); st.highR2.reset()
                st.highLogSmoother.snap(log2f(edge))
                st.highDesignedLog = .nan
            }
        }
        if st.highEnabled {
            var current = st.highLogSmoother.next(highTarget)
            if abs(current - highTarget) < 1e-4 {
                st.highLogSmoother.snap(highTarget)
                current = highTarget
            }
            if !(abs(current - st.highDesignedLog) < 1e-5) {
                designHighCut(&st, hz: exp2f(current), sampleRate: sampleRate)
                st.highDesignedLog = current
            }
            let off = st.highCutTarget >= edge && exp2f(current) >= edge * 0.999_9
            st.highMixDirection = off ? -1 : 1
            if off && st.highMix <= 0 { st.highEnabled = false }
        }
    }

    private static func designLowCut(_ st: inout RenderState, hz: Float, sampleRate: Double) {
        var stage1 = Biquad()
        var stage2 = Biquad()
        stage1.setHighpass(hz, q: butterworthQ1, sampleRate: sampleRate)
        stage2.setHighpass(hz, q: butterworthQ2, sampleRate: sampleRate)
        st.lowL1.copyCoefficients(from: stage1)
        st.lowR1.copyCoefficients(from: stage1)
        st.lowL2.copyCoefficients(from: stage2)
        st.lowR2.copyCoefficients(from: stage2)
    }

    private static func designHighCut(_ st: inout RenderState, hz: Float, sampleRate: Double) {
        var stage1 = Biquad()
        var stage2 = Biquad()
        stage1.setLowpass(hz, q: butterworthQ1, sampleRate: sampleRate)
        stage2.setLowpass(hz, q: butterworthQ2, sampleRate: sampleRate)
        st.highL1.copyCoefficients(from: stage1)
        st.highR1.copyCoefficients(from: stage1)
        st.highL2.copyCoefficients(from: stage2)
        st.highR2.copyCoefficients(from: stage2)
    }

    @inline(__always)
    private static func clamp(_ x: Float, _ lo: Float, _ hi: Float) -> Float {
        x.isNaN ? lo : min(max(x, lo), hi)
    }

    // MARK: Test hooks

    /// Number of chunks in which the generator was called (silence saving skips it).
    var debugGeneratorCalls: Int { state.pointee.generatorCalls }
    var debugLowCutEnabled: Bool { state.pointee.lowEnabled }
    var debugHighCutEnabled: Bool { state.pointee.highEnabled }

    /// Render-thread state, kept behind a pointer and copied to a local per chunk (no exclusivity checks per sample).
    private struct RenderState {
        var frame: Int64 = 0
        var hasRendered = false
        var lastEnd: Double = 0
        var lastG1: Float = 0
        var lastMasterSilent = false
        var generatorCalls = 0

        var layerSmoother: Smoother
        var panLeft: Smoother
        var panRight: Smoother
        var fadeInCount = 0
        let fadeInLength: Int
        var removing = false
        var removalLevel: Float = 1
        var removalStep: Float = 0
        var finished = false
        var silentFrames = 0

        var walk: RandomWalk
        var animateSmoother: Smoother
        var animateTarget: Float = 0
        var animateGain: Float = 1
        var animateStep: Float = 0

        var lowCutTarget: Float = 20
        var lowEnabled = false
        var lowMix: Float = 0
        var lowMixDirection: Float = -1
        var lowLogSmoother: Smoother
        var lowDesignedLog: Float = .nan
        var lowLogSource: Float = .nan
        var lowLogTarget: Float = 0
        var lowL1 = Biquad(), lowL2 = Biquad(), lowR1 = Biquad(), lowR2 = Biquad()

        var highCutTarget: Float = 20_000
        var highEnabled = false
        var highMix: Float = 0
        var highMixDirection: Float = -1
        var highLogSmoother: Smoother
        var highDesignedLog: Float = .nan
        var highLogSource: Float = .nan
        var highLogTarget: Float = 0
        var highL1 = Biquad(), highL2 = Biquad(), highR1 = Biquad(), highR2 = Biquad()

        init(sampleRate: Double, seed: UInt64) {
            let controlRate = sampleRate / Double(LayerChain.controlInterval)
            layerSmoother = Smoother(timeMs: 20, sampleRate: sampleRate, initial: 0)
            panLeft = Smoother(timeMs: 20, sampleRate: sampleRate, initial: 1)
            panRight = Smoother(timeMs: 20, sampleRate: sampleRate, initial: 1)
            fadeInLength = max(1, Int(sampleRate.rounded()))
            walk = RandomWalk(seed: seed ^ 0xA5A5, sampleRate: controlRate, minPeriodS: 8, maxPeriodS: 40)
            animateSmoother = Smoother(timeMs: 20, sampleRate: controlRate, initial: 0)
            lowLogSmoother = Smoother(timeMs: 30, sampleRate: controlRate, initial: log2f(20))
            highLogSmoother = Smoother(timeMs: 30, sampleRate: controlRate, initial: log2f(20_000))
        }
    }
}
