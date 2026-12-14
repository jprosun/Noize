import Foundation

/// Wall clock used for sleep timers, bells and keep-alive bookkeeping. Injected so tests can drive time.
protocol EngineClock: AnyObject {
    var now: Date { get }
}

/// Real wall clock.
final class SystemEngineClock: EngineClock, @unchecked Sendable {
    var now: Date { Date() }
}

/// Manually advanced clock for offline tests. Thread-safe because the spectrum tap may read it.
final class TestClock: EngineClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(start: Date = Date(timeIntervalSinceReferenceDate: 800_000_000)) {
        current = start
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(_ seconds: Double) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }

    func set(_ date: Date) {
        lock.lock()
        if date > current { current = date }
        lock.unlock()
    }
}
