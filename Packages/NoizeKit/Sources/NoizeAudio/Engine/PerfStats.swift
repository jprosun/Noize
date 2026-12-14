import Darwin

/// Render-time statistics (docs/03 mục 18). Render threads write preallocated cells; the control queue reads
/// every 5 s, logs, and turns the spectrum off when a render cycle used more than 80% of its time.
/// Enabled in Debug builds only; in Release `begin`/`end` return immediately.
final class PerfStats: @unchecked Sendable {
    struct Snapshot {
        let calls: UInt64
        let averageCallMs: Double
        let maxCallMs: Double
        let maxCycleMs: Double
        /// Largest share of a block's duration spent rendering one cycle (1 = 100%).
        let maxCycleLoad: Double
    }

    let isEnabled: Bool
    // [0] total ticks, [1] calls, [2] max call ticks, [3] current cycle ticks, [4] max cycle ticks,
    // [5] current cycle clock bits, [6] current cycle frames, [7] frames of the max cycle
    private let cells: UnsafeMutablePointer<UInt64>
    private let tickToMs: Double

    init(enabled: Bool) {
        isEnabled = enabled
        cells = UnsafeMutablePointer<UInt64>.allocate(capacity: 8)
        cells.initialize(repeating: 0, count: 8)
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        tickToMs = Double(info.numer) / Double(max(1, info.denom)) / 1_000_000
    }

    deinit {
        cells.deallocate()
    }

    /// Enabled in Debug builds only.
    static func makeDefault() -> PerfStats {
        #if DEBUG
        return PerfStats(enabled: true)
        #else
        return PerfStats(enabled: false)
        #endif
    }

    @inline(__always)
    func begin() -> UInt64 {
        isEnabled ? mach_absolute_time() : 0
    }

    /// Render thread. Every node of one graph renders on the same thread, so plain stores are race-free.
    @inline(__always)
    func end(_ start: UInt64, clock: Double, frames: Int) {
        guard isEnabled else { return }
        let elapsed = mach_absolute_time() &- start
        cells[0] &+= elapsed
        cells[1] &+= 1
        if elapsed > cells[2] { cells[2] = elapsed }
        let bits = clock.bitPattern
        if bits != cells[5] {
            if cells[3] > cells[4] {
                cells[4] = cells[3]
                cells[7] = cells[6]
            }
            cells[3] = 0
            cells[5] = bits
            cells[6] = UInt64(max(0, frames))
        }
        cells[3] &+= elapsed
    }

    /// Control queue. Reads and resets the counters (racy by design; good enough for statistics).
    func takeSnapshot(sampleRate: Double) -> Snapshot {
        let calls = cells[1]
        let total = Double(cells[0]) * tickToMs
        var maxCycle = cells[4]
        var maxFrames = cells[7]
        if cells[3] > maxCycle {
            maxCycle = cells[3]
            maxFrames = cells[6]
        }
        let maxCycleMs = Double(maxCycle) * tickToMs
        let blockMs = sampleRate > 0 ? Double(maxFrames) / sampleRate * 1000 : 0
        let snapshot = Snapshot(
            calls: calls,
            averageCallMs: calls > 0 ? total / Double(calls) : 0,
            maxCallMs: Double(cells[2]) * tickToMs,
            maxCycleMs: maxCycleMs,
            maxCycleLoad: blockMs > 0 ? maxCycleMs / blockMs : 0
        )
        cells[0] = 0
        cells[1] = 0
        cells[2] = 0
        cells[4] = 0
        cells[7] = 0
        return snapshot
    }
}
