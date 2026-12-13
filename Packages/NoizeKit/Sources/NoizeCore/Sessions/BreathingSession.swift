import Foundation

/// Bài thở (F12): các pha hít, giữ, thở ra, giữ; kết thúc khi đủ thời lượng và vừa hết một chu kỳ.
public struct BreathingSession: SessionMachine {
    private struct Step { let phase: BreathPhase; let seconds: Double }

    public let kind: SessionKind = .breathing
    public private(set) var isFinished = false

    private let config: BreathingConfig
    private let steps: [Step]
    private let cycleSeconds: Double
    private let cycles: Int
    private var clock = SessionClock()
    private var started = false
    private var lastStepNumber = -1

    public init(config: BreathingConfig, secondsPerMinute: Double = 60) {
        let spm = max(secondsPerMinute, 0.001)
        let scale = spm / 60
        self.config = config
        let p = config.pattern
        // Pha có thời gian 0 thì bỏ qua (R-F12-2).
        var list = [Step(phase: .inhale, seconds: p.inhale * scale), Step(phase: .holdIn, seconds: p.holdIn * scale),
                    Step(phase: .exhale, seconds: p.exhale * scale), Step(phase: .holdOut, seconds: p.holdOut * scale)]
        list.removeAll { $0.seconds <= 0 }
        if list.isEmpty { list = [Step(phase: .inhale, seconds: 4 * scale), Step(phase: .exhale, seconds: 6 * scale)] }
        self.steps = list
        self.cycleSeconds = list.reduce(0) { $0 + $1.seconds }
        let target = Double(max(config.minutes, 0)) * spm
        self.cycles = max(1, Int((target / cycleSeconds - 1e-9).rounded(.up)))
    }

    private var totalSeconds: Double { Double(cycles) * cycleSeconds }
    private var running: Bool { started && !isFinished && clock.isRunning }

    /// Vị trí trong bài: số thứ tự pha từ đầu bài, pha, tiến độ trong pha.
    private func position(elapsed: Double) -> (number: Int, step: Step, progress: Double) {
        let e = min(max(elapsed, 0), totalSeconds - 1e-9)
        let cycle = Int(e / cycleSeconds)
        var t = e - Double(cycle) * cycleSeconds
        for (i, step) in steps.enumerated() {
            if t < step.seconds || i == steps.count - 1 {
                return (cycle * steps.count + i, step, min(1, max(0, t / step.seconds)))
            }
            t -= step.seconds
        }
        return (0, steps[0], 0)
    }

    private func label(_ phase: BreathPhase) -> String {
        switch phase {
        case .inhale: return "Hít vào"
        case .holdIn, .holdOut: return "Giữ"
        case .exhale: return "Thở ra"
        }
    }

    private func phaseEvents(_ step: Step) -> [SessionEvent] {
        var events: [SessionEvent] = [.phaseChanged(label: label(step.phase))]
        if config.toneCues || config.haptics { events.append(.breathCue(step.phase)) }
        return events
    }

    public mutating func start(at now: Date) -> [SessionEvent] {
        guard !started, !isFinished else { return [] }
        started = true
        clock.start(at: now)
        let pos = position(elapsed: 0)
        lastStepNumber = pos.number
        return phaseEvents(pos.step)
    }

    public mutating func tick(now: Date) -> [SessionEvent] {
        guard running else { return [] }
        let elapsed = clock.elapsed(at: now)
        if elapsed >= totalSeconds {
            isFinished = true
            clock.pause(at: now)
            return [.finished]
        }
        let pos = position(elapsed: elapsed)
        guard pos.number != lastStepNumber else { return [] }
        lastStepNumber = pos.number
        return phaseEvents(pos.step)
    }

    public mutating func pause(at now: Date) -> [SessionEvent] {
        guard running else { return [] }
        clock.pause(at: now)
        return []
    }

    public mutating func resume(at now: Date) -> [SessionEvent] {
        guard started, !isFinished, !clock.isRunning else { return [] }
        clock.resume(at: now)
        return []
    }

    public mutating func cancel(at now: Date) -> [SessionEvent] {
        guard !isFinished else { return [] }
        isFinished = true
        clock.pause(at: now)
        return []
    }

    public mutating func skipPhase(at now: Date) -> [SessionEvent] { [] }

    public func snapshot(now: Date) -> SessionSnapshot {
        let elapsed = min(clock.elapsed(at: now), totalSeconds)
        let pos = position(elapsed: elapsed)
        return SessionSnapshot(kind: .breathing, title: config.pattern.name, phaseLabel: label(pos.step.phase),
                               remainingSeconds: max(0, totalSeconds - elapsed), progress: min(1, elapsed / totalSeconds),
                               isPaused: started && !isFinished && !clock.isRunning,
                               breathPhase: pos.step.phase, breathPhaseProgress: pos.progress)
    }
}
