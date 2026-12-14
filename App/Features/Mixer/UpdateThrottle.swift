// Giới hạn tần suất gọi AppModel khi kéo thanh (docs/02: tối đa 30 lần mỗi giây).
// Lần đầu chạy ngay; các lần sau trong cùng khoảng được gộp, chạy lần cuối khi hết khoảng hoặc khi `flush()`.

import Foundation

final class UpdateThrottle {
    private let interval: TimeInterval
    private var lastFire = Date.distantPast
    private var pending: (() -> Void)?
    private var task: Task<Void, Never>?

    init(perSecond: Double = 30) {
        interval = 1 / perSecond
    }

    func submit(_ action: @escaping () -> Void) {
        let elapsed = Date().timeIntervalSince(lastFire)
        if elapsed >= interval {
            task?.cancel()
            task = nil
            pending = nil
            lastFire = Date()
            action()
            return
        }
        pending = action
        guard task == nil else { return }
        let delay = interval - elapsed
        task = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Chạy ngay lệnh đang chờ (gọi khi thả tay).
    func flush() {
        task?.cancel()
        task = nil
        guard let action = pending else { return }
        pending = nil
        lastFire = Date()
        action()
    }
}
