import Foundation
import CNoizeAtomics

/// State shared by every node of one audio graph: continuous sample clock, master gain and the master fade.
///
/// Owner: noize-dsp. Spec: docs/03-AM-THANH.md section 8.
/// - Master gain: written by main, read by render (one aligned 64-bit cell).
/// - Fade (`from`, `to`, `startSample`, `lengthSamples`, `active`, `fadeID`): single writer (control queue),
///   read by render once per cycle through a seqlock (`CNoizeAtomics`); render never spins.
/// - `currentSampleTime`, `currentFadeLevel`, completion counters: written by render, read by others.
/// - Render-private copies (fade snapshot, last raw time, clock start) are only touched on the render thread.
/// No call allocates, locks or logs.
public final class SharedEngineState: @unchecked Sendable {
    public let sampleRate: Double

    // Shared cells, each group on its own cache line (128-byte stride).
    private let memory: UnsafeMutableRawPointer
    private let masterGainCell: UnsafeMutablePointer<Int64>        // Double bits
    private let seqCell: UnsafeMutablePointer<Int64>
    private let fadeFromCell: UnsafeMutablePointer<Int64>          // Double bits
    private let fadeToCell: UnsafeMutablePointer<Int64>            // Double bits
    private let fadeStartCell: UnsafeMutablePointer<Int64>         // Double bits
    private let fadeLengthCell: UnsafeMutablePointer<Int64>        // Double bits
    private let fadeActiveCell: UnsafeMutablePointer<Int64>        // 0 / 1
    private let fadeIDCell: UnsafeMutablePointer<Int64>
    private let sampleTimeCell: UnsafeMutablePointer<Int64>        // Double bits
    private let fadeLevelCell: UnsafeMutablePointer<Int64>         // Double bits
    private let completedIDCell: UnsafeMutablePointer<Int64>
    private let zeroCountCell: UnsafeMutablePointer<Int64>         // fades that completed at 0
    private let discontinuityCell: UnsafeMutablePointer<Int64>

    // Writer-private (control queue).
    private var nextFadeID: Int64 = 0
    // Reader-private (whoever calls consumeReachedZero: the control queue).
    private var consumedZeroCount: Int64 = 0

    // Render-private.
    private var hasBlock = false
    private var lastRawSampleTime: Double = 0
    private var lastFrames = 0
    private var clockStart: Double = 0
    private var fadeFrom: Double = 1
    private var fadeTo: Double = 1
    private var fadeStart: Double = 0
    private var fadeLength: Double = 1
    private var fadeActive = false
    private var fadeID: Int64 = 0
    private var completedFadeID: Int64 = 0

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        let raw = UnsafeMutableRawPointer.allocate(byteCount: 384, alignment: 128)
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: 384)
        func cell(_ offset: Int) -> UnsafeMutablePointer<Int64> {
            (raw + offset).bindMemory(to: Int64.self, capacity: 1)
        }
        memory = raw
        masterGainCell = cell(0)
        seqCell = cell(128)
        fadeFromCell = cell(136)
        fadeToCell = cell(144)
        fadeStartCell = cell(152)
        fadeLengthCell = cell(160)
        fadeActiveCell = cell(168)
        fadeIDCell = cell(176)
        sampleTimeCell = cell(256)
        fadeLevelCell = cell(264)
        completedIDCell = cell(272)
        zeroCountCell = cell(280)
        discontinuityCell = cell(288)
        SharedEngineState.store(masterGainCell, 1)
        SharedEngineState.store(fadeFromCell, 1)
        SharedEngineState.store(fadeToCell, 1)
        SharedEngineState.store(fadeLengthCell, 1)
        SharedEngineState.store(fadeLevelCell, 1)
    }

    deinit {
        memory.deallocate()
    }

    // MARK: Render thread

    /// Called at the start of every render block by every node; the same `rawSampleTime` gives the same result.
    /// Takes the raw `mSampleTime` (NaN if invalid) and returns the continuous clock for the block's first frame.
    /// The clock never goes back or jumps when the engine restarts; it also loads the fade snapshot for this cycle.
    public func beginBlock(rawSampleTime: Double, frameCount: Int) -> Double {
        if hasBlock && rawSampleTime == lastRawSampleTime {
            return clockStart   // another node in the same render cycle
        }
        if !hasBlock {
            hasBlock = true
            clockStart = 0
        } else if rawSampleTime == lastRawSampleTime + Double(lastFrames) {
            clockStart += Double(lastFrames)
        } else {
            clockStart += Double(lastFrames)
            noize_store_release(discontinuityCell, noize_load_relaxed(discontinuityCell) + 1)
        }
        lastRawSampleTime = rawSampleTime
        lastFrames = max(frameCount, 0)
        let end = clockStart + Double(lastFrames)
        SharedEngineState.store(sampleTimeCell, end)
        loadFadeSnapshot()
        SharedEngineState.store(fadeLevelCell, fadeLevel(atSample: end))
        return clockStart
    }

    /// Gain (fade × master gain) at sample `sample` of the continuous clock. Uses this cycle's fade snapshot.
    @inline(__always)
    public func gain(atSample sample: Double) -> Float {
        Float(fadeLevel(atSample: sample) * SharedEngineState.load(masterGainCell))
    }

    // MARK: Read from other threads

    /// End of the block being rendered, on the continuous clock; used to schedule fades and bells.
    public var currentSampleTime: Double { SharedEngineState.load(sampleTimeCell) }

    /// Fade level 0…1 at `currentSampleTime` (master gain not applied).
    public var currentFadeLevel: Float { Float(SharedEngineState.load(fadeLevelCell)) }

    /// True while the latest scheduled fade is waiting or running (not completed, not cancelled).
    public var hasPendingFade: Bool {
        noize_load_acquire(fadeActiveCell) == 1 && noize_load_acquire(fadeIDCell) != noize_load_acquire(completedIDCell)
    }

    /// Number of times the raw sample time was not continuous (engine restart, invalid time stamp).
    public var discontinuityCount: Int { Int(noize_load_acquire(discontinuityCell)) }

    // MARK: Main thread

    /// Master gain already multiplied by the safety limit, 0…1.
    public func setMasterGain(_ gain: Float) {
        SharedEngineState.store(masterGainCell, Double(gain))
    }

    // MARK: Control queue (single writer of the fade)

    /// Schedules a raised-cosine fade from `from` to `to`, starting at `startSample` (continuous clock),
    /// lasting `lengthSamples`. Replaces any fade in effect.
    public func scheduleFade(from: Float, to: Float, startSample: Double, lengthSamples: Double) {
        nextFadeID += 1
        writeFade(from: Double(from), to: Double(to), start: startSample,
                  length: max(1, lengthSamples), active: 1, id: nextFadeID)
    }

    /// Cancels a waiting or running fade and holds at `gain`.
    public func cancelFade(holdAt gain: Float) {
        nextFadeID += 1
        writeFade(from: Double(gain), to: Double(gain), start: 0, length: 1, active: 0, id: nextFadeID)
    }

    /// True once after a fade to 0 has completed; reading clears the flag.
    public func consumeReachedZero() -> Bool {
        let count = noize_load_acquire(zeroCountCell)
        if count != consumedZeroCount {
            consumedZeroCount = count
            return true
        }
        return false
    }

    /// Render-thread fade snapshot (tests).
    var debugFadeSnapshot: (from: Double, to: Double, start: Double, length: Double, id: Int64) {
        (fadeFrom, fadeTo, fadeStart, fadeLength, fadeID)
    }

    // MARK: Private

    private func writeFade(from: Double, to: Double, start: Double, length: Double, active: Int64, id: Int64) {
        let s = noize_load_relaxed(seqCell)
        noize_store_release(seqCell, s + 1)     // odd: writing
        noize_fence_seq_cst()
        SharedEngineState.store(fadeFromCell, from)
        SharedEngineState.store(fadeToCell, to)
        SharedEngineState.store(fadeStartCell, start)
        SharedEngineState.store(fadeLengthCell, length)
        noize_store_release(fadeActiveCell, active)
        noize_store_release(fadeIDCell, id)
        noize_fence_seq_cst()
        noize_store_release(seqCell, s + 2)     // even: done
    }

    /// Seqlock read. Keeps the previous snapshot if a write is in progress or raced (at most one block late).
    private func loadFadeSnapshot() {
        let s1 = noize_load_acquire(seqCell)
        if s1 & 1 != 0 { return }
        let from = SharedEngineState.load(fadeFromCell)
        let to = SharedEngineState.load(fadeToCell)
        let start = SharedEngineState.load(fadeStartCell)
        let length = SharedEngineState.load(fadeLengthCell)
        let active = noize_load_relaxed(fadeActiveCell)
        let id = noize_load_relaxed(fadeIDCell)
        noize_fence_seq_cst()
        let s2 = noize_load_relaxed(seqCell)
        if s2 != s1 { return }
        fadeFrom = from
        fadeTo = to
        fadeStart = start
        fadeLength = max(length, 1)
        fadeActive = active == 1
        fadeID = id
    }

    /// Fade value at `sample` from the render snapshot; marks completion (once per fade).
    @inline(__always)
    private func fadeLevel(atSample sample: Double) -> Double {
        guard fadeActive else { return fadeTo }
        let t = (sample - fadeStart) / fadeLength
        if t <= 0 { return fadeFrom }
        if t >= 1 {
            if completedFadeID != fadeID {
                completedFadeID = fadeID
                noize_store_release(completedIDCell, fadeID)
                if fadeTo == 0 {
                    noize_store_release(zeroCountCell, noize_load_relaxed(zeroCountCell) + 1)
                }
            }
            return fadeTo
        }
        let shape = 0.5 - 0.5 * cos(Double.pi * t)
        return fadeFrom + (fadeTo - fadeFrom) * shape
    }

    @inline(__always)
    private static func load(_ cell: UnsafeMutablePointer<Int64>) -> Double {
        Double(bitPattern: UInt64(bitPattern: noize_load_relaxed(cell)))
    }

    @inline(__always)
    private static func store(_ cell: UnsafeMutablePointer<Int64>, _ value: Double) {
        noize_store_release(cell, Int64(bitPattern: value.bitPattern))
    }
}
