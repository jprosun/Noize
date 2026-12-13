import Foundation

/// Đồng hồ phiên thuần: cộng dồn thời gian chạy, đóng băng khi tạm dừng. Thời điểm `now` luôn truyền từ ngoài vào.
struct SessionClock {
    private(set) var base: Double = 0
    private(set) var runningSince: Date?

    var isRunning: Bool { runningSince != nil }

    func elapsed(at now: Date) -> Double {
        guard let since = runningSince else { return base }
        return base + max(0, now.timeIntervalSince(since))
    }

    mutating func start(at now: Date) {
        base = 0
        runningSince = now
    }

    mutating func pause(at now: Date) {
        base = elapsed(at: now)
        runningSince = nil
    }

    mutating func resume(at now: Date) {
        guard runningSince == nil else { return }
        runningSince = now
    }

    /// Đặt lại thời gian đã chạy (Pomodoro: sang pha mới, giữ phần dư).
    mutating func reset(to elapsed: Double, at now: Date) {
        base = elapsed
        if runningSince != nil { runningSince = now }
    }
}
