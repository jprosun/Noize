import Foundation

/// Message from the control queue to the main actor.
enum CoreNotice {
    /// Forward to `events`.
    case event(EngineEvent)
    /// Mirror into `isPlaying`.
    case playing(Bool)
    /// Current output is headphones; main emits `.routeChanged` when it differs from `isHeadphoneRoute`.
    case headphoneRoute(Bool)
    /// The layer's node is detached; main drops its last reference (never on the render thread).
    case releaseLayer(LayerRuntime)
    /// A new graph replaced the old one: main recreates every active layer for it, then resumes if asked.
    case graphRebuilt(GraphContext, resume: Bool)
    /// The engine wants to pause itself (headphones unplugged); main runs `pause` and then emits `followUp`.
    case requestPause(fadeOutSeconds: Double, followUp: EngineEvent?)
}

/// Thread-safe FIFO of `CoreNotice`. The control queue posts; the main actor drains. In the app the first post
/// into an empty mailbox wakes the main actor; in offline tests the facade drains after each call.
final class NoticeMailbox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [CoreNotice] = []
    private var waker: (() -> Void)?

    func setWaker(_ waker: (() -> Void)?) {
        lock.lock()
        self.waker = waker
        lock.unlock()
    }

    func post(_ notice: CoreNotice) {
        lock.lock()
        let wasEmpty = items.isEmpty
        items.append(notice)
        let waker = self.waker
        lock.unlock()
        if wasEmpty { waker?() }
    }

    func drain() -> [CoreNotice] {
        lock.lock()
        defer { lock.unlock() }
        let drained = items
        items.removeAll()
        return drained
    }
}
