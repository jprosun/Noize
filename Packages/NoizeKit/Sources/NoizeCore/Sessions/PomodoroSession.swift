import Foundation

/// Pomodoro (F10): chuỗi T1, N1, T2, ..., TN; chuông lên lịch trước; đổi bộ âm khi nghỉ.
public struct PomodoroSession: SessionMachine {
    private enum PhaseKind { case focus, shortBreak, longBreak }
    private struct Phase { let kind: PhaseKind; let seconds: Double }

    public let kind: SessionKind = .pomodoro
    public private(set) var isFinished = false

    private let config: PomodoroConfig
    private let phases: [Phase]
    private var index = 0
    private var clock = SessionClock()
    private var started = false
    /// true khi `autoStartNext` = false và đang chờ người dùng bấm "Bắt đầu" pha kế.
    private var awaitingStart = false
    /// true khi đã `switchToScene` mà chưa `restorePreviousMix`.
    private var sceneSwitched = false

    public init(config: PomodoroConfig, secondsPerMinute: Double = 60) {
        let spm = max(secondsPerMinute, 0.001)
        self.config = config
        let total = max(config.totalCycles, 1)
        let every = max(config.cyclesBeforeLongBreak, 1)
        var list: [Phase] = []
        for i in 1...total {
            list.append(Phase(kind: .focus, seconds: Double(config.focusMinutes) * spm))
            if i < total {
                let isLong = i % every == 0
                list.append(Phase(kind: isLong ? .longBreak : .shortBreak,
                                  seconds: Double(isLong ? config.longBreakMinutes : config.shortBreakMinutes) * spm))
            }
        }
        self.phases = list
    }

    // MARK: Helpers

    private var current: Phase { phases[index] }
    private var isLastPhase: Bool { index == phases.count - 1 }
    private var running: Bool { started && !isFinished && !awaitingStart && clock.isRunning }

    private func name(of phase: Phase) -> String {
        switch phase.kind {
        case .focus: return "Tập trung"
        case .shortBreak: return "Nghỉ ngắn"
        case .longBreak: return "Nghỉ dài"
        }
    }

    private func strikes(of phase: Phase) -> Int { phase.kind == .focus ? 1 : 2 }
    private func phaseRemaining(at now: Date) -> Double { max(0, current.seconds - clock.elapsed(at: now)) }

    private func currentLabel() -> String {
        awaitingStart ? "Sẵn sàng: \(name(of: current))" : name(of: current)
    }

    /// Chuông ở cuối pha hiện tại: 3 tiếng nếu là pha cuối; tiếng bắt đầu pha kế nếu tự chạy tiếp.
    private func boundaryBell(remaining: Double) -> [SessionEvent] {
        if isLastPhase { return [.scheduleBell(config.chime, strikes: 3, afterSeconds: remaining)] }
        guard config.autoStartNext else { return [] }
        return [.scheduleBell(config.chime, strikes: strikes(of: phases[index + 1]), afterSeconds: remaining)]
    }

    /// Vào pha hiện tại: nhãn, đổi bộ âm (nghỉ) hoặc trả mix (tập trung), chuông bắt đầu pha nếu `bellNow`.
    private mutating func enter(bellNow: Bool) -> [SessionEvent] {
        var events: [SessionEvent] = [.phaseChanged(label: name(of: current))]
        if current.kind == .focus {
            if sceneSwitched { events.append(.restorePreviousMix) }
            sceneSwitched = false
        } else if let sceneID = config.breakSceneID {
            events.append(.switchToScene(id: sceneID))
            sceneSwitched = true
        }
        if bellNow { events.append(.scheduleBell(config.chime, strikes: strikes(of: current), afterSeconds: 0)) }
        return events
    }

    // MARK: SessionMachine

    public mutating func start(at now: Date) -> [SessionEvent] {
        guard !started, !isFinished else { return [] }
        started = true
        clock.start(at: now)
        return enter(bellNow: true) + boundaryBell(remaining: current.seconds)
    }

    public mutating func tick(now: Date) -> [SessionEvent] {
        guard running else { return [] }
        var events: [SessionEvent] = []
        var advanced = false
        var elapsed = clock.elapsed(at: now)
        while elapsed >= current.seconds {
            if isLastPhase {
                isFinished = true
                clock.pause(at: now)
                events.append(.finished)
                return events
            }
            elapsed -= current.seconds
            index += 1
            advanced = true
            if !config.autoStartNext {
                awaitingStart = true
                clock.pause(at: now)
                clock.reset(to: 0, at: now)
                events.append(.phaseChanged(label: currentLabel()))
                return events
            }
            events.append(contentsOf: enter(bellNow: false))
        }
        if advanced {
            clock.reset(to: elapsed, at: now)
            events.append(contentsOf: boundaryBell(remaining: current.seconds - elapsed))
        }
        return events
    }

    public mutating func pause(at now: Date) -> [SessionEvent] {
        guard running else { return [] }
        clock.pause(at: now)
        return [.cancelBells]
    }

    /// Tiếp tục sau tạm dừng, hoặc bắt đầu pha kế khi đang "Sẵn sàng" (chuông pha kế kêu lúc này).
    public mutating func resume(at now: Date) -> [SessionEvent] {
        guard started, !isFinished else { return [] }
        if awaitingStart {
            awaitingStart = false
            clock.reset(to: 0, at: now)
            clock.resume(at: now)
            return enter(bellNow: true) + boundaryBell(remaining: current.seconds)
        }
        guard !clock.isRunning else { return [] }
        clock.resume(at: now)
        return boundaryBell(remaining: phaseRemaining(at: now))
    }

    /// Hủy phiên; nếu đang ở pha nghỉ đã đổi bộ âm thì trả lại mix tập trung.
    public mutating func cancel(at now: Date) -> [SessionEvent] {
        guard !isFinished else { return [] }
        isFinished = true
        clock.pause(at: now)
        guard started else { return [] }
        var events: [SessionEvent] = [.cancelBells]
        if sceneSwitched { events.append(.restorePreviousMix) }
        sceneSwitched = false
        return events
    }

    /// Sang pha kế ngay, chuông của pha kế kêu ngay (R-F10-8). Ở pha cuối: kêu 3 tiếng rồi kết thúc.
    /// Bỏ qua khi đang tạm dừng thì phiên chạy tiếp ở pha mới.
    public mutating func skipPhase(at now: Date) -> [SessionEvent] {
        guard started, !isFinished else { return [] }
        var events: [SessionEvent] = [.cancelBells]
        if isLastPhase {
            isFinished = true
            clock.pause(at: now)
            events.append(.scheduleBell(config.chime, strikes: 3, afterSeconds: 0))
            events.append(.finished)
            return events
        }
        index += 1
        awaitingStart = false
        clock.reset(to: 0, at: now)
        clock.resume(at: now)
        events.append(contentsOf: enter(bellNow: true))
        events.append(contentsOf: boundaryBell(remaining: current.seconds))
        return events
    }

    public func snapshot(now: Date) -> SessionSnapshot {
        let elapsed = awaitingStart ? 0 : clock.elapsed(at: now)
        let rem = max(0, current.seconds - elapsed)
        let progress = current.seconds > 0 ? min(1, max(0, elapsed / current.seconds)) : 1
        return SessionSnapshot(kind: .pomodoro, title: "Pomodoro", phaseLabel: currentLabel(), remainingSeconds: rem,
                               progress: progress, isPaused: started && !isFinished && !clock.isRunning,
                               cycle: index / 2 + 1, totalCycles: max(config.totalCycles, 1))
    }
}
