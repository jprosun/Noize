import Foundation
import CNoizeAtomics

// Owner: noize-dsp. Algorithm: docs/04-DSP-NEN-TANG.md, section "EventQueue và rào bộ nhớ".

/// One-shot event for the render thread (bell strike, cue, cancel).
public struct AudioEvent {
    /// Continuous sample clock (`SharedEngineState`) at which the event should start.
    public var sampleTime: Double
    /// 1 = bell, 2 = cue, 3 = cancel every pending bell.
    public var type: Int32
    /// Bell: 0 singing_bowl, 1 temple_bell, 2 gong, 3 chime. Cue: 0 breatheIn, 1 breatheOut, 2 hold, 3 tick.
    public var a: Int32
    /// Intensity 0…1.
    public var b: Float

    public init(sampleTime: Double, type: Int32, a: Int32, b: Float) {
        self.sampleTime = sampleTime
        self.type = type
        self.a = a
        self.b = b
    }
}

/// Lock-free single-producer single-consumer ring of `AudioEvent`, preallocated.
/// `push` from exactly one producer thread (main or control queue), `pop` from the render thread only.
/// Capacity is rounded up to a power of two. Neither call allocates, locks or waits.
public final class EventQueue: @unchecked Sendable {
    private let slots: UnsafeMutablePointer<AudioEvent>
    private let capacity: Int64
    private let mask: Int64
    private let indexStorage: UnsafeMutableRawPointer
    private let head: UnsafeMutablePointer<Int64>   // producer index, byte 0
    private let tail: UnsafeMutablePointer<Int64>   // consumer index, byte 128 (separate cache line)

    public init(capacity: Int) {
        var n = 2
        while n < capacity { n <<= 1 }
        self.capacity = Int64(n)
        mask = Int64(n - 1)
        slots = UnsafeMutablePointer<AudioEvent>.allocate(capacity: n)
        slots.initialize(repeating: AudioEvent(sampleTime: 0, type: 0, a: 0, b: 0), count: n)
        indexStorage = UnsafeMutableRawPointer.allocate(byteCount: 256, alignment: 128)
        indexStorage.initializeMemory(as: UInt8.self, repeating: 0, count: 256)
        head = indexStorage.bindMemory(to: Int64.self, capacity: 1)
        tail = (indexStorage + 128).bindMemory(to: Int64.self, capacity: 1)
    }

    deinit {
        slots.deinitialize(count: Int(capacity))
        slots.deallocate()
        indexStorage.deallocate()
    }

    /// Producer only. Returns false when the queue is full.
    @discardableResult
    public func push(_ event: AudioEvent) -> Bool {
        let h = noize_load_relaxed(head)
        let t = noize_load_acquire(tail)
        noize_fence_seq_cst()
        if h - t >= capacity { return false }
        slots[Int(h & mask)] = event
        noize_fence_seq_cst()
        noize_store_release(head, h + 1)
        return true
    }

    /// Consumer (render thread) only. Returns nil when the queue is empty.
    public func pop() -> AudioEvent? {
        let t = noize_load_relaxed(tail)
        let h = noize_load_acquire(head)
        if t == h { return nil }
        noize_fence_seq_cst()            // read the slot only after seeing the new head
        let event = slots[Int(t & mask)]
        noize_fence_seq_cst()            // finish reading the slot before releasing it
        noize_store_release(tail, t + 1)
        return event
    }

    /// Number of events waiting (approximate when the other side is active).
    public var count: Int {
        Int(noize_load_acquire(head) - noize_load_acquire(tail))
    }
}
