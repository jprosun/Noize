import Foundation

/// Hẹn giờ ngủ (F09): đếm ngược, lên lịch nhỏ dần cho engine, tạm dừng khi dừng phát.
public struct SleepSession: SessionMachine {
    public static let maxMinutes = 720

    public let kind: SessionKind = .sleep
    public private(set) var isFinished = false

    private let secondsPerMinute: Double
    private let fadeSeconds: Double
    private var totalSeconds: Double
    private var clock = SessionClock()
    private var started = false
    private var lastFading = false

    /// - Parameters:
    ///   - minutes: thời lượng (5–720 phút, UI kiểm).
    ///   - fadeOutSeconds: thời gian nhỏ dần; lớn hơn thời lượng thì nhỏ dần bắt đầu ngay.
    ///   - secondsPerMinute: 60 bình thường; 1 cho chế độ thử nhanh (co cả thời gian nhỏ dần).
    public init(minutes: Int, fadeOutSeconds: Int, secondsPerMinute: Double = 60) {
        self.secondsPerMinute = max(secondsPerMinute, 0.001)
        self.totalSeconds = max(Double(minutes), 0) * self.secondsPerMinute
        self.fadeSeconds = max(Double(fadeOutSeconds), 0) * self.secondsPerMinute / 60
    }

    private func remaining(at now: Date) -> Double { max(0, totalSeconds - clock.elapsed(at: now)) }
    private func isFading(remaining: Double) -> Bool { remaining <= fadeSeconds }
    private var running: Bool { started && !isFinished && clock.isRunning }

    private func label(fading: Bool) -> String { fading ? "Đang nhỏ dần" : "Đang đếm" }

    private func fadeEvent(remaining: Double) -> SessionEvent {
        .scheduleFadeOut(afterSeconds: max(0, remaining - fadeSeconds), durationSeconds: min(fadeSeconds, remaining))
    }

    public mutating func start(at now: Date) -> [SessionEvent] {
        guard !started, !isFinished else { return [] }
        started = true
        clock.start(at: now)
        let rem = remaining(at: now)
        lastFading = isFading(remaining: rem)
        return [fadeEvent(remaining: rem), .phaseChanged(label: label(fading: lastFading))]
    }

    public mutating func tick(now: Date) -> [SessionEvent] {
        guard running else { return [] }
        let rem = remaining(at: now)
        if rem <= 0 {
            isFinished = true
            clock.pause(at: now)
            return [.finished]
        }
        let fading = isFading(remaining: rem)
        guard fading != lastFading else { return [] }
        lastFading = fading
        return [.phaseChanged(label: label(fading: fading))]
    }

    public mutating func pause(at now: Date) -> [SessionEvent] {
        guard running else { return [] }
        clock.pause(at: now)
        return [.cancelFadeOut]
    }

    /// Tiếp tục sau tạm dừng, hoặc (R-F09-10) khi đang ở pha nhỏ dần: hủy nhỏ dần cũ rồi hẹn lại theo thời gian còn lại.
    public mutating func resume(at now: Date) -> [SessionEvent] {
        guard started, !isFinished else { return [] }
        if !clock.isRunning {
            clock.resume(at: now)
            let rem = remaining(at: now)
            lastFading = isFading(remaining: rem)
            return [fadeEvent(remaining: rem), .phaseChanged(label: label(fading: lastFading))]
        }
        let rem = remaining(at: now)
        guard isFading(remaining: rem), rem > 0 else { return [] }
        return [.cancelFadeOut, fadeEvent(remaining: rem)]
    }

    public mutating func cancel(at now: Date) -> [SessionEvent] {
        guard !isFinished else { return [] }
        isFinished = true
        clock.pause(at: now)
        return started ? [.cancelFadeOut] : []
    }

    public mutating func skipPhase(at now: Date) -> [SessionEvent] { [] }

    /// "+15 phút" (R-F09-8): cộng vào thời gian còn lại, tổng không quá 720 phút, hẹn lại nhỏ dần.
    public mutating func extend(byMinutes minutes: Int, at now: Date) -> [SessionEvent] {
        guard started, !isFinished, minutes > 0 else { return [] }
        let cap = Double(Self.maxMinutes) * secondsPerMinute
        totalSeconds = min(totalSeconds + Double(minutes) * secondsPerMinute, cap)
        guard clock.isRunning else { return [] }
        let rem = remaining(at: now)
        lastFading = isFading(remaining: rem)
        return [.cancelFadeOut, fadeEvent(remaining: rem), .phaseChanged(label: label(fading: lastFading))]
    }

    public func snapshot(now: Date) -> SessionSnapshot {
        let elapsed = clock.elapsed(at: now)
        let rem = max(0, totalSeconds - elapsed)
        let progress = totalSeconds > 0 ? min(1, max(0, elapsed / totalSeconds)) : 1
        return SessionSnapshot(kind: .sleep, title: "Hẹn giờ ngủ", phaseLabel: label(fading: isFading(remaining: rem)),
                               remainingSeconds: rem, progress: progress, isPaused: started && !isFinished && !clock.isRunning)
    }
}
