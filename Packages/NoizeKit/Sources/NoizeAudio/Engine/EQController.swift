import AVFoundation
import NoizeCore

/// Drives `masterEQ` on the control queue: small changes are written directly,
/// large ones are ramped over 120 ms in 8 steps of 15 ms (docs/03 mục 7).
final class EQController {
    static let rampSteps = 8
    static let rampInterval = 0.015

    private struct Ramp {
        var start: [EQBandTarget]
        var end: [EQBandTarget]
        var finalBypass: [Bool]
        var startGlobal: Float
        var endGlobal: Float
        var step: Int
    }

    private let unit: AVAudioUnitEQ
    private let bands: [AVAudioUnitEQFilterParameters]
    private let scheduler: ControlScheduler
    private let sampleRate: Double
    private var applied: [EQBandTarget]
    private var appliedGlobal: Float = 0
    private var ramp: Ramp?
    private var timer: ScheduledWork?

    init(unit: AVAudioUnitEQ, scheduler: ControlScheduler, sampleRate: Double) {
        self.unit = unit
        self.bands = unit.bands
        self.scheduler = scheduler
        self.sampleRate = sampleRate
        applied = EQMapper.targets(for: .flat, sampleRate: sampleRate)
        let count = min(bands.count, applied.count)
        for index in 0..<count {
            bands[index].filterType = applied[index].filterType
            write(index, applied[index])
        }
        unit.globalGain = 0
    }

    deinit {
        timer?.cancel()
    }

    var currentTargets: [EQBandTarget] { applied }
    var isRamping: Bool { ramp != nil }

    func apply(_ settings: EQSettings) {
        let target = EQMapper.targets(for: settings, sampleRate: sampleRate)
        let global = EQMapper.globalGain(for: settings)
        if EQMapper.isLargeChange(from: applied, to: target, sampleRate: sampleRate) || abs(global - appliedGlobal) > 3 {
            startRamp(to: target, global: global)
        } else {
            cancelRamp()
            for index in target.indices { write(index, target[index]) }
            setGlobal(global)
        }
    }

    private func startRamp(to target: [EQBandTarget], global: Float) {
        cancelRamp()
        var start = applied
        var end = target
        var finalBypass = target.map(\.bypass)
        for index in target.indices {
            let current = applied[index]
            let wanted = target[index]
            if current.bypass && !wanted.bypass {
                // Turning a band on: start from its neutral value, un-bypass, then ramp.
                start[index] = EQMapper.neutral(of: wanted, sampleRate: sampleRate)
                write(index, start[index])
            } else if !current.bypass && wanted.bypass {
                // Turning a band off: ramp to neutral, bypass on the last step.
                end[index] = EQMapper.neutral(of: wanted, sampleRate: sampleRate)
                end[index].bypass = false
            } else if current.bypass && wanted.bypass {
                start[index] = wanted
                end[index] = wanted
                finalBypass[index] = true
                write(index, wanted)
            }
        }
        ramp = Ramp(start: start, end: end, finalBypass: finalBypass, startGlobal: appliedGlobal, endGlobal: global, step: 0)
        timer = scheduler.repeating(every: Self.rampInterval, leeway: 0.002) { [weak self] in
            self?.rampTick()
        }
    }

    private func rampTick() {
        guard var current = ramp else {
            cancelRamp()
            return
        }
        current.step += 1
        let fraction = Float(current.step) / Float(Self.rampSteps)
        for index in current.end.indices where !(current.finalBypass[index] && current.start[index] == current.end[index]) {
            write(index, EQMapper.interpolate(current.start[index], current.end[index], fraction: fraction))
        }
        setGlobal(current.startGlobal + (current.endGlobal - current.startGlobal) * fraction)
        if current.step >= Self.rampSteps {
            for index in current.finalBypass.indices where current.finalBypass[index] && index < bands.count {
                bands[index].bypass = true
                applied[index].bypass = true
            }
            cancelRamp()
        } else {
            ramp = current
        }
    }

    private func cancelRamp() {
        ramp = nil
        timer?.cancel()
        timer = nil
    }

    private func write(_ index: Int, _ value: EQBandTarget) {
        guard index < bands.count else { return }
        let band = bands[index]
        if band.filterType != value.filterType { band.filterType = value.filterType }
        band.frequency = value.frequency
        band.bandwidth = value.bandwidth
        band.gain = value.gain
        band.bypass = value.bypass
        applied[index] = value
    }

    private func setGlobal(_ gain: Float) {
        unit.globalGain = gain
        appliedGlobal = gain
    }
}
