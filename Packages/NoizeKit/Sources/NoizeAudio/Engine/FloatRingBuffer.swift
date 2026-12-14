import CNoizeAtomics

/// Lock-free stereo ring of `Float` frames: one writer (feeder queue), one reader (render thread).
/// Used by `FileLoopGenerator` to stream imported files (docs/03 mục 16).
final class FloatRingBuffer: @unchecked Sendable {
    let capacity: Int
    private let left: UnsafeMutablePointer<Float>
    private let right: UnsafeMutablePointer<Float>
    private let indexStorage: UnsafeMutableRawPointer
    private let head: UnsafeMutablePointer<Int64>
    private let tail: UnsafeMutablePointer<Int64>

    init(capacity: Int) {
        self.capacity = max(1, capacity)
        left = UnsafeMutablePointer<Float>.allocate(capacity: self.capacity)
        left.initialize(repeating: 0, count: self.capacity)
        right = UnsafeMutablePointer<Float>.allocate(capacity: self.capacity)
        right.initialize(repeating: 0, count: self.capacity)
        indexStorage = UnsafeMutableRawPointer.allocate(byteCount: 256, alignment: 128)
        let indices = indexStorage.bindMemory(to: Int64.self, capacity: 32)
        indices.initialize(repeating: 0, count: 32)
        head = indices
        tail = indices + 16
    }

    deinit {
        left.deallocate()
        right.deallocate()
        indexStorage.deallocate()
    }

    /// Frames the writer may add now.
    var availableToWrite: Int {
        let h = noize_load_relaxed(head)
        let t = noize_load_acquire(tail)
        return capacity - Int(h - t)
    }

    /// Frames the reader may take now.
    var availableToRead: Int {
        let t = noize_load_relaxed(tail)
        let h = noize_load_acquire(head)
        return Int(h - t)
    }

    /// Writer only. Copies up to `count` frames; returns how many were written.
    @discardableResult
    func write(left source: UnsafePointer<Float>, right sourceRight: UnsafePointer<Float>, count: Int) -> Int {
        let h = noize_load_relaxed(head)
        let t = noize_load_acquire(tail)
        let free = capacity - Int(h - t)
        let n = min(count, free)
        guard n > 0 else { return 0 }
        let start = Int(h % Int64(capacity))
        let first = min(n, capacity - start)
        (left + start).update(from: source, count: first)
        (right + start).update(from: sourceRight, count: first)
        if n > first {
            left.update(from: source + first, count: n - first)
            right.update(from: sourceRight + first, count: n - first)
        }
        noize_store_release(head, h + Int64(n))
        return n
    }

    /// Reader only (render thread, allocation-free). Copies up to `count` frames; returns how many were read.
    func read(left destination: UnsafeMutablePointer<Float>, right destinationRight: UnsafeMutablePointer<Float>, count: Int) -> Int {
        let t = noize_load_relaxed(tail)
        let h = noize_load_acquire(head)
        let n = min(count, Int(h - t))
        guard n > 0 else { return 0 }
        let start = Int(t % Int64(capacity))
        let first = min(n, capacity - start)
        destination.update(from: left + start, count: first)
        destinationRight.update(from: right + start, count: first)
        if n > first {
            (destination + first).update(from: left, count: n - first)
            (destinationRight + first).update(from: right, count: n - first)
        }
        noize_store_release(tail, t + Int64(n))
        return n
    }
}
