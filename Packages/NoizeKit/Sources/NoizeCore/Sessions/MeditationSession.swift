import Foundation

/// Thiền (F11): chuẩn bị, chuông bắt đầu, chuông giữa, chuông kết thúc; mọi chuông lên lịch trước.
public struct MeditationSession: SessionMachine {
    public let kind: SessionKind = .meditation
    public private(set) var isFinished = false

    private let config: MeditationConfig
    private let warmup: Double
    private let duration: Double
    private let intervalSeconds: Double
    private var clock = SessionClock()
    private var started = false
    private var lastMeditating = false

    public init(config: MeditationConfig, secondsPerMinute: Double = 60) {
        let spm = max(secondsPerMinute, 0.001)
        self.config = config
        self.warmup = max(Double(config.warmupSeconds), 0) * spm / 60
        self.duration = max(Double(config.minutes), 0) * spm
        self.intervalSeconds = max(Double(config.intervalMinutes), 0) * spm
    }

    private var endTime: Double { warmup + duration }
    private var running: Bool { started && !isFinished && clock.isRunning }
    private func label(elapsed: Double) -> String { elapsed < warmup ? "Chuẩn bị" : "Đang thiền" }

    /// Mọi chuông có mốc t ≥ `elapsed`, tính từ lúc bấm Bắt đầu (R-F11-2).
    private func bellEvents(from elapsed: Double) -> [SessionEvent] {
        var events: [SessionEvent] = []
        func add(_ t: Double, _ strikes: Int) {
            if t >= elapsed - 1e-9 { events.append(.scheduleBell(config.bell, strikes: strikes, afterSeconds: max(0, t - elapsed))) }
        }
        add(warmup, config.startStrikes)
        if intervalSeconds > 0 {
            var k = 1.0
            while warmup + k * intervalSeconds < endTime - 1e-9 {
                add(warmup + k * intervalSeconds, 1)
                k += 1
            }
        }
        add(endTime, config.endStrikes)
        return events
    }

    public mutating func start(at now: Date) -> [SessionEvent] {
        guard !started, !isFinished else { return [] }
        started = true
        clock.start(at: now)
        lastMeditating = warmup <= 0
        return [.phaseChanged(label: label(elapsed: 0))] + bellEvents(from: 0)
    }

    public mutating func tick(now: Date) -> [SessionEvent] {
        guard running else { return [] }
        let elapsed = clock.elapsed(at: now)
        if elapsed >= endTime {
            isFinished = true
            clock.pause(at: now)
            return [.finished]
        }
        let meditating = elapsed >= warmup
        guard meditating != lastMeditating else { return [] }
        lastMeditating = meditating
        return [.phaseChanged(label: label(elapsed: elapsed))]
    }

    public mutating func pause(at now: Date) -> [SessionEvent] {
        guard running else { return [] }
        clock.pause(at: now)
        return [.cancelBells]
    }

    public mutating func resume(at now: Date) -> [SessionEvent] {
        guard started, !isFinished, !clock.isRunning else { return [] }
        clock.resume(at: now)
        return bellEvents(from: clock.elapsed(at: now))
    }

    public mutating func cancel(at now: Date) -> [SessionEvent] {
        guard !isFinished else { return [] }
        isFinished = true
        clock.pause(at: now)
        return started ? [.cancelBells] : []
    }

    public mutating func skipPhase(at now: Date) -> [SessionEvent] { [] }

    public func snapshot(now: Date) -> SessionSnapshot {
        let elapsed = min(clock.elapsed(at: now), endTime)
        let inWarmup = elapsed < warmup
        let remaining = inWarmup ? warmup - elapsed : max(0, endTime - elapsed)
        let progress = inWarmup || duration <= 0 ? 0 : min(1, (elapsed - warmup) / duration)
        return SessionSnapshot(kind: .meditation, title: "Thiền", phaseLabel: label(elapsed: elapsed), remainingSeconds: remaining,
                               progress: isFinished ? 1 : progress, isPaused: started && !isFinished && !clock.isRunning)
    }
}
