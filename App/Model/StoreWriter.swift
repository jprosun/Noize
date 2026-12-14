// Chủ sở hữu: lead. Ghi file JSON của người dùng ngoài main (docs/05 "Ghi file").

import Foundation
import NoizeCore

/// Ghi qua `PersistenceStoring` trên hàng đợi nối tiếp `noize.store` (R-W-2). Lệnh ghi trùng file trong lúc
/// đang chờ chỉ giữ bản mới nhất (R-W-3). Kết quả từng lần ghi báo về main actor.
final class StoreWriter: @unchecked Sendable {
    typealias ResultHandler = @MainActor @Sendable (StoreFile, Error?) -> Void

    private let store: PersistenceStoring
    private let queue = DispatchQueue(label: "noize.store", qos: .utility)
    private let lock = NSLock()
    private var pending: [StoreFile: () throws -> Void] = [:]
    private let onResult: ResultHandler

    init(store: PersistenceStoring, onResult: @escaping ResultHandler) {
        self.store = store
        self.onResult = onResult
    }

    /// Đưa bản sao `value` vào hàng ghi. Gọi từ main; không chặn.
    func save<T: Encodable>(_ value: T, to file: StoreFile) {
        let store = self.store
        let job: () throws -> Void = { try store.save(value, to: file) }
        lock.lock()
        let alreadyQueued = pending[file] != nil
        pending[file] = job
        lock.unlock()
        guard !alreadyQueued else { return }
        queue.async { self.flush(file) }
    }

    /// Gọi `completion` trên main khi mọi lệnh ghi đã đưa vào trước đó xong.
    func whenIdle(_ completion: @escaping @MainActor @Sendable () -> Void) {
        queue.async {
            Task { @MainActor in completion() }
        }
    }

    private func flush(_ file: StoreFile) {
        lock.lock()
        let job = pending.removeValue(forKey: file)
        lock.unlock()
        guard let job else { return }
        var failure: Error?
        do {
            try job()
        } catch {
            failure = error
        }
        let onResult = self.onResult
        Task { @MainActor in onResult(file, failure) }
    }
}
