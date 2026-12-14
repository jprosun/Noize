import Foundation

/// Handle of delayed or repeating work. `cancel()` stops it; safe to call more than once.
final class ScheduledWork: @unchecked Sendable {
    private var onCancel: (() -> Void)?
    private(set) var isCancelled = false

    init(onCancel: (() -> Void)? = nil) {
        self.onCancel = onCancel
    }

    func cancel() {
        guard !isCancelled else { return }
        isCancelled = true
        onCancel?()
        onCancel = nil
    }
}

/// Where control-plane work runs (docs/03 mục 2): a serial queue with timers in the app,
/// or inline with a manual clock in offline tests (`pumpControl`).
protocol ControlScheduler: AnyObject {
    func async(_ work: @escaping () -> Void)
    @discardableResult
    func after(_ seconds: Double, _ work: @escaping () -> Void) -> ScheduledWork
    func repeating(every interval: Double, leeway: Double, _ work: @escaping () -> Void) -> ScheduledWork
}

/// Serial dispatch queue with dispatch timers. Used by the real engine.
final class QueueScheduler: ControlScheduler, @unchecked Sendable {
    let queue: DispatchQueue

    init(label: String, qos: DispatchQoS) {
        queue = DispatchQueue(label: label, qos: qos)
    }

    func async(_ work: @escaping () -> Void) {
        queue.async(execute: work)
    }

    @discardableResult
    func after(_ seconds: Double, _ work: @escaping () -> Void) -> ScheduledWork {
        let item = DispatchWorkItem(block: work)
        queue.asyncAfter(deadline: .now() + max(0, seconds), execute: item)
        return ScheduledWork { item.cancel() }
    }

    func repeating(every interval: Double, leeway: Double, _ work: @escaping () -> Void) -> ScheduledWork {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let nanos = Int(max(0, leeway) * 1_000_000_000)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .nanoseconds(nanos))
        timer.setEventHandler(handler: work)
        timer.resume()
        return ScheduledWork { timer.cancel() }
    }
}

/// Runs work inline and fires delayed work when the test advances the clock. Single-threaded (tests run on main).
final class ManualScheduler: ControlScheduler {
    private struct Item {
        let id: Int
        var due: Date
        let interval: Double?
        let work: () -> Void
        let handle: ScheduledWork
    }

    private let clock: TestClock
    private var items: [Item] = []
    private var nextID = 0

    init(clock: TestClock) {
        self.clock = clock
    }

    func async(_ work: @escaping () -> Void) {
        work()
    }

    @discardableResult
    func after(_ seconds: Double, _ work: @escaping () -> Void) -> ScheduledWork {
        add(due: clock.now.addingTimeInterval(max(0, seconds)), interval: nil, work: work)
    }

    func repeating(every interval: Double, leeway: Double, _ work: @escaping () -> Void) -> ScheduledWork {
        add(due: clock.now.addingTimeInterval(interval), interval: max(0.001, interval), work: work)
    }

    /// Advances the clock by `seconds`, running every timer and delayed job that falls due, in time order.
    func advance(by seconds: Double) {
        let target = clock.now.addingTimeInterval(seconds)
        while true {
            items.removeAll { $0.handle.isCancelled }
            guard let index = earliestIndex(), items[index].due <= target else { break }
            let item = items[index]
            clock.set(item.due)
            if let interval = item.interval {
                items[index].due = item.due.addingTimeInterval(interval)
            } else {
                items.remove(at: index)
            }
            item.work()
        }
        clock.set(target)
    }

    private func earliestIndex() -> Int? {
        var best: Int?
        for index in items.indices {
            guard let current = best else {
                best = index
                continue
            }
            let candidate = items[index]
            let chosen = items[current]
            if candidate.due < chosen.due || (candidate.due == chosen.due && candidate.id < chosen.id) {
                best = index
            }
        }
        return best
    }

    private func add(due: Date, interval: Double?, work: @escaping () -> Void) -> ScheduledWork {
        let handle = ScheduledWork()
        items.append(Item(id: nextID, due: due, interval: interval, work: work, handle: handle))
        nextID += 1
        return handle
    }
}
